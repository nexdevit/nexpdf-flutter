// NexPdfSync client logic against a scripted loopback server and a stub engine (no native library;
// the merge rules are tested in Rust). The real engine and server: test/nexpdf_sync_e2e_test.dart.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nexpdf_flutter/nexpdf_sync.dart';

/// Local edits get increasing lamport clocks; applies are recorded.
class StubEngine extends NexPdfSyncEngine {
  String? clientId;
  int clock = 0;
  final List<Map<String, Object?>> local = [];
  final List<Map<String, Object?>> applied = [];
  final List<String> log = [];
  bool failApply = false;

  void edit(String id) {
    clock++;
    local.add({'id': id, 'type': 'annotation', 'version': {'lamport': clock, 'client': clientId}, 'deleted': false, 'data': {}});
  }

  @override
  void syncSetClientId(String clientId) => this.clientId = clientId;

  @override
  String syncExportLocalJson(int sinceVersion) {
    log.add('export $sinceVersion');
    final changes = local.where((c) => ((c['version'] as Map)['lamport'] as int) > sinceVersion).toList();
    return jsonEncode({'format': 'nexpdf-sync/2', 'client': clientId, 'clock': clock, 'changes': changes});
  }

  @override
  String syncApplyJson(String changesJson) {
    log.add('apply');
    if (failApply) throw StateError('apply failed');
    final set = jsonDecode(changesJson) as Map<String, Object?>;
    applied.add(set);
    final ids = [for (final c in set['changes'] as List) (c as Map)['id']];
    return jsonEncode({'ok': true, 'clock': clock, 'applied': ids, 'ignored': [], 'conflicts': [], 'errors': []});
  }
}

/// A loopback server whose requests go to [handler].
class Server {
  final HttpServer http;
  final List<HttpRequest> requests = [];
  Future<void> Function(HttpRequest req) handler = (req) async {
    req.response.statusCode = 404;
    await req.response.close();
  };

  Server._(this.http) {
    http.listen((req) {
      requests.add(req);
      handler(req).catchError((Object e) => req.response.close());
    });
  }

  static Future<Server> start() async => Server._(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));

  String get url => 'http://127.0.0.1:${http.port}';
  Iterable<HttpRequest> at(String path) => requests.where((r) => r.uri.path == path);
  Future<void> close() => http.close(force: true);
}

String sse(String event, Object data) => 'event: $event\ndata: ${jsonEncode(data)}\n\n';

Map<String, Object?> change(String id, String client, int lamport) =>
    {'id': id, 'type': 'annotation', 'version': {'lamport': lamport, 'client': client}, 'deleted': false, 'data': {}};

Future<void> until(String what, bool Function() cond) async {
  for (var i = 0; i < 500; i++) {
    if (cond()) return;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  fail('timed out waiting for $what');
}

Future<Map<String, Object?>> readJson(HttpRequest req) async => jsonDecode(await utf8.decoder.bind(req).join()) as Map<String, Object?>;

Future<void> sendJson(HttpRequest req, int status, Object body) async {
  req.response.statusCode = status;
  req.response.headers.contentType = ContentType.json;
  req.response.write(jsonEncode(body));
  await req.response.close();
}

NexPdfSyncOptions opts(Server s,
        {NexPdfSyncTransport transport = NexPdfSyncTransport.auto,
        String? token,
        int since = 0,
        String? name,
        Duration idleTimeout = const Duration(seconds: 45)}) =>
    NexPdfSyncOptions(
        url: '${s.url}/',
        clientId: 'me',
        name: name,
        token: token,
        since: since,
        flushInterval: Duration.zero,
        reconnectDelay: const Duration(milliseconds: 20),
        transport: transport,
        idleTimeout: idleTimeout);

void main() {
  late Server server;
  late StubEngine engine;
  NexPdfSync? sync;

  setUp(() async {
    server = await Server.start();
    engine = StubEngine();
  });
  tearDown(() async {
    sync?.dispose();
    sync = null;
    await server.close();
  });

  test('SSE parser handles split chunks, CRLF, a lone CR, comments and multi-line data', () {
    final events = <String>[];
    final p = NexPdfSseParser((e, d) => events.add('$e=$d'));
    p.add(': ping\n\nevent: hel');
    p.add('lo\r\ndata: {"seq":1}\r');
    p.add('\n\r\ndata: a\ndata:b\n\nevent: x\n');
    p.add('data: 1\r\r');
    expect(events, hasLength(2), reason: 'a lone CR at the end may start a CRLF');
    p.add('\n');
    expect(events, ['hello={"seq":1}', 'message=a\nb', 'x=1']);
  });

  test('applies other people\'s changes, skips its own echoes, tracks seq, presence and reload', () async {
    final s = sync = NexPdfSync(engine, opts(server));
    expect(engine.clientId, 'me');
    final remote = <NexPdfSyncRemote>[];
    final peers = <List<NexPdfSyncPeer>>[];
    final reloads = <int>[];
    s.onRemote.listen(remote.add);
    s.onPresence.listen(peers.add);
    s.onReload.listen(reloads.add);

    await s.handleEvent('changes', jsonEncode({'seq': 3, 'changes': [change('a', 'bob', 1), change('b', 'me', 2)]}));
    expect(engine.applied.single['changes'], [change('a', 'bob', 1)]);
    expect(s.seq, 3);

    // Only echoes: nothing applied, seq still advances.
    await s.handleEvent('changes', {'seq': 5, 'changes': [change('c', 'me', 3)]});
    expect(engine.applied, hasLength(1));
    expect(s.seq, 5);

    // A failed apply leaves seq where it was (the batch comes again after a reconnect).
    engine.failApply = true;
    await expectLater(s.handleEvent('changes', {'seq': 9, 'changes': [change('d', 'bob', 4)]}), throwsStateError);
    expect(s.seq, 5);
    engine.failApply = false;

    await s.handleEvent('presence', {
      'peers': [
        {'client': 'me', 'name': 'Me', 'page': 0, 'cursor': null},
        {'client': 'bob', 'name': 'Bob', 'color': '#00FF00', 'page': 2, 'cursor': {'x': 10, 'y': 20.5}, 'user': 'u1'},
      ]
    });
    expect(s.peers.single.client, 'bob');
    expect(s.peers.single.cursor, (x: 10.0, y: 20.5));
    expect(s.peers.single.page, 2);

    await s.handleEvent('reload', '{"seq":7}');
    expect(s.seq, 7);
    await s.handleEvent('hello', {'seq': 7});
    expect(s.seq, 7);
    await s.handleEvent('hello', {'seq': 2});
    expect(s.seq, 0, reason: 'a server behind us: take everything again');

    await Future<void>.delayed(Duration.zero);
    expect(remote.single.report['applied'], ['a']);
    expect(peers, hasLength(1));
    expect(reloads, [7]);
  });

  test('flush pushes only new local changes over POST and retries after a failure', () async {
    var fail = true;
    final pushes = <Map<String, Object?>>[];
    server.handler = (req) async {
      expect(req.uri.path, '/api/sync/push');
      expect(req.headers.value('X-Client'), 'me');
      expect(req.headers.value('Authorization'), 'Bearer t0k');
      final body = await readJson(req);
      pushes.add(body);
      if (fail) return sendJson(req, 500, {'ok': false, 'error': 'boom'});
      await sendJson(req, 200, {'ok': true, 'seq': 4, 'applied': [], 'ignored': [], 'conflicts': [], 'errors': []});
    };
    final s = sync = NexPdfSync(engine, opts(server, token: 't0k'));
    expect(await s.flush(), isNull);
    expect(pushes, isEmpty);

    engine.edit('x1');
    engine.edit('x2');
    await expectLater(s.flush(), throwsA(isA<NexPdfSyncException>().having((e) => e.status, 'status', 500)));
    expect(s.pushedClock, 0);
    fail = false;
    final pushed = <Map<String, Object?>>[];
    s.onPushed.listen(pushed.add);
    final r = await s.flush();
    expect(r!['seq'], 4);
    expect(s.pushedClock, 2);
    expect([for (final c in pushes.last['changes'] as List) (c as Map)['id']], ['x1', 'x2']);

    engine.edit('x3');
    await s.flush();
    expect([for (final c in pushes.last['changes'] as List) (c as Map)['id']], ['x3']);
    expect(await s.flush(), isNull);
    expect(pushes, hasLength(3));
    await Future<void>.delayed(Duration.zero);
    expect(pushed, hasLength(2));
  });

  test('engine calls are serialized: a remote batch waits for a push in flight', () async {
    final release = Completer<void>();
    server.handler = (req) async {
      await readJson(req);
      await release.future;
      await sendJson(req, 200, {'ok': true, 'seq': 1, 'applied': [], 'ignored': [], 'conflicts': [], 'errors': []});
    };
    final s = sync = NexPdfSync(engine, opts(server));
    engine.edit('x1');
    final push = s.flush();
    await until('push sent', () => server.at('/api/sync/push').isNotEmpty);
    var applied = false;
    final apply = s.applyRemote({'seq': 2, 'changes': [change('a', 'bob', 1)]}).then((_) => applied = true);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(applied, isFalse);
    expect(engine.log, ['export 0']);
    release.complete();
    await push;
    await apply;
    expect(engine.log, ['export 0', 'apply']);
    expect(s.pushedClock, 1);
  });

  test('SSE: connects with the query, applies the stream, reconnects from the last seq', () async {
    var streams = 0;
    server.handler = (req) async {
      expect(req.uri.path, '/api/sync/stream');
      expect(req.headers.value('Accept'), 'text/event-stream');
      streams++;
      req.response.bufferOutput = false;
      req.response.headers.contentType = ContentType('text', 'event-stream');
      if (streams == 1) {
        req.response.write(sse('hello', {'seq': 0, 'transport': 'sse'}));
        req.response.write(sse('changes', {'seq': 6, 'changes': [change('a', 'bob', 1)]}));
      } else {
        req.response.write(sse('hello', {'seq': 6}));
        await Future<void>.delayed(const Duration(seconds: 5));
      }
      await req.response.close();
    };
    final s = sync = NexPdfSync(engine, opts(server, transport: NexPdfSyncTransport.sse, name: 'Ana Lu'));
    final statuses = <NexPdfSyncStatus>[];
    s.onStatus.listen(statuses.add);
    await s.connect();
    expect(s.transport, NexPdfSyncTransport.sse);
    final first = server.requests.first.uri.queryParameters;
    expect(first, {'since': '0', 'client': 'me', 'name': 'Ana Lu'});
    await until('second stream', () => streams == 2 && s.status == NexPdfSyncStatus.online);
    expect(engine.applied, hasLength(1));
    expect(server.requests[1].uri.queryParameters['since'], '6');
    await Future<void>.delayed(Duration.zero);
    expect(statuses, containsAllInOrder([NexPdfSyncStatus.connecting, NexPdfSyncStatus.online, NexPdfSyncStatus.offline, NexPdfSyncStatus.online]));
    expect(server.at('/api/sync/ws'), isEmpty, reason: 'forced SSE never tries the socket');
    s.close();
    expect(s.status, NexPdfSyncStatus.closed);
  });

  test('a stream that goes silent is taken as dead and reopened from the last seq', () async {
    var streams = 0;
    server.handler = (req) async {
      streams++;
      req.response.bufferOutput = false;
      req.response.headers.contentType = ContentType('text', 'event-stream');
      req.response.write(sse('hello', {'seq': 0}));
      if (streams == 1) req.response.write(sse('changes', {'seq': 4, 'changes': [change('a', 'bob', 1)]}));
      await req.response.flush();
      await Future<void>.delayed(const Duration(seconds: 3)); // silence
      await req.response.close();
    };
    final s = sync = NexPdfSync(
        engine, opts(server, transport: NexPdfSyncTransport.sse, idleTimeout: const Duration(milliseconds: 300)));
    final errors = <Object>[];
    s.onError.listen(errors.add);
    await s.connect();
    await until('reopened', () => streams >= 2 && s.status == NexPdfSyncStatus.online);
    expect(errors.map((e) => '$e'), anyElement(contains('silent')));
    expect(server.requests[1].uri.queryParameters['since'], '4');
  });

  test('a batch that fails to apply is not skipped: the stream is reopened from the old seq', () async {
    var streams = 0;
    server.handler = (req) async {
      streams++;
      req.response.bufferOutput = false;
      req.response.headers.contentType = ContentType('text', 'event-stream');
      req.response.write(sse('hello', {'seq': 0}));
      req.response.write(sse('changes', {'seq': 1, 'changes': [change('a', 'bob', 1)]}));
      if (streams == 1) req.response.write(sse('changes', {'seq': 2, 'changes': [change('b', 'bob', 2)]}));
      await req.response.flush();
      await Future<void>.delayed(const Duration(seconds: 2));
      await req.response.close();
    };
    engine.failApply = true;
    final s = sync = NexPdfSync(engine, opts(server, transport: NexPdfSyncTransport.sse));
    s.onError.listen((_) {});
    await s.connect();
    await until('first apply failed', () => streams >= 1 && engine.log.contains('apply'));
    engine.failApply = false;
    await until('resent', () => streams >= 2 && engine.applied.isNotEmpty);
    expect(server.requests[1].uri.queryParameters['since'], '0', reason: 'seq did not move past the failed batch');
    expect(s.seq, greaterThanOrEqualTo(1));
  });

  test('a rejected token is not retried', () async {
    server.handler = (req) async => sendJson(req, 401, {'error': 'bad token'});
    final s = sync = NexPdfSync(engine, opts(server, token: 'bad'));
    final errors = <Object>[];
    s.onError.listen(errors.add);
    await expectLater(s.connect(), throwsA(isA<NexPdfSyncException>().having((e) => e.status, 'status', 401)));
    expect(s.status, NexPdfSyncStatus.closed);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    // auto: the socket upgrade (refused) and then one SSE request, nothing more.
    expect(server.requests.map((r) => r.uri.path), ['/api/sync/ws', '/api/sync/stream']);
    expect(errors, isNotEmpty);
  });

  test('prefers a WebSocket: headers and subprotocols, pushes and presence over the socket', () async {
    final fromClient = <Map<String, Object?>>[];
    late WebSocket peer;
    final ready = Completer<void>();
    server.handler = (req) async {
      expect(req.uri.path, '/api/sync/ws');
      expect(req.headers.value('X-Client'), 'me');
      expect(req.headers.value('Authorization'), 'Bearer tk');
      expect(req.headers.value('Sec-WebSocket-Protocol'), 'nexpdf-sync, bearer.tk');
      expect(req.uri.queryParameters['since'], '2');
      peer = await WebSocketTransformer.upgrade(req, protocolSelector: (p) => 'nexpdf-sync');
      peer.listen((m) => fromClient.add(jsonDecode(m as String) as Map<String, Object?>));
      ready.complete();
    };
    void emit(String event, Object data) => peer.add(jsonEncode({'event': event, 'data': data}));

    final s = sync = NexPdfSync(engine, opts(server, token: 'tk', since: 2));
    final connected = s.connect();
    await ready.future;
    emit('hello', {'seq': 2, 'transport': 'websocket'});
    await connected;
    expect(s.transport, NexPdfSyncTransport.websocket);

    emit('changes', {'client': 'bob', 'seq': 4, 'changes': [change('b1', 'bob', 3)]});
    await until('applied', () => s.seq == 4);
    expect(engine.applied, hasLength(1));

    engine.edit('x1');
    final push = s.flush();
    await until('push sent', () => fromClient.isNotEmpty);
    final msg = fromClient.single;
    expect(msg['type'], 'push');
    expect(((msg['changes'] as Map)['changes'] as List).single['id'], 'x1');
    emit('pushed', {'id': msg['id'], 'status': 200, 'ok': true, 'seq': 5, 'applied': ['x1'], 'ignored': [], 'conflicts': [], 'errors': []});
    expect((await push)!['seq'], 5);
    expect(s.pushedClock, 1);

    engine.edit('x2');
    final rejected = s.flush();
    await until('second push', () => fromClient.length == 2);
    emit('pushed', {'id': fromClient[1]['id'], 'status': 403, 'ok': false, 'error': 'read-only access'});
    await expectLater(rejected, throwsA(isA<NexPdfSyncException>().having((e) => e.status, 'status', 403)));
    expect(s.pushedClock, 1, reason: 'x2 is still pending');

    await s.setPresence(1, (x: 3, y: 4));
    await until('presence sent', () => fromClient.length == 3);
    expect(fromClient[2], {'type': 'presence', 'client': 'me', 'name': '', 'color': '', 'page': 1, 'cursor': {'x': 3.0, 'y': 4.0}});
    expect(server.at('/api/sync/push'), isEmpty);
    expect(server.at('/api/sync/presence'), isEmpty);
    await peer.close();
  });

  test('falls back to SSE + POST when the socket never reaches hello', () async {
    server.handler = (req) async {
      switch (req.uri.path) {
        case '/api/sync/ws':
          await sendJson(req, 400, {'error': 'no upgrades here'});
        case '/api/sync/stream':
          req.response.bufferOutput = false;
      req.response.headers.contentType = ContentType('text', 'event-stream');
          req.response.write(sse('hello', {'seq': 0}));
          await req.response.flush();
          await Future<void>.delayed(const Duration(seconds: 5));
          await req.response.close();
        case '/api/sync/presence':
          expect(await readJson(req), containsPair('page', 3));
          await sendJson(req, 200, {'ok': true});
      }
    };
    final s = sync = NexPdfSync(engine, opts(server));
    await s.connect();
    expect(s.transport, NexPdfSyncTransport.sse);
    await s.setPresence(3);
    expect(server.at('/api/sync/presence'), hasLength(1));
  });

  test('a socket that was online reconnects as a socket, resuming from its seq', () async {
    final sockets = <WebSocket>[];
    server.handler = (req) async {
      expect(req.uri.path, '/api/sync/ws');
      final ws = await WebSocketTransformer.upgrade(req, protocolSelector: (p) => 'nexpdf-sync');
      sockets.add(ws);
      ws.listen((_) {});
      ws.add(jsonEncode({'event': 'hello', 'data': {'seq': 0}}));
    };
    final s = sync = NexPdfSync(engine, opts(server));
    await s.connect();
    sockets[0].add(jsonEncode({'event': 'changes', 'data': {'client': 'bob', 'seq': 9, 'changes': []}}));
    await until('seq 9', () => s.seq == 9);
    await sockets[0].close();
    await until('second socket', () => sockets.length == 2 && s.status == NexPdfSyncStatus.online);
    expect(s.transport, NexPdfSyncTransport.websocket);
    expect(server.requests[1].uri.queryParameters['since'], '9');
    expect(server.at('/api/sync/stream'), isEmpty);
    await sockets[1].close();
  });

  test('downloadDocument returns the bytes and takes X-Sync-Seq', () async {
    server.handler = (req) async {
      expect(req.uri.path, '/api/sync/document');
      req.response.headers.set('X-Sync-Seq', '12');
      req.response.add(utf8.encode('%PDF-1.7 fake'));
      await req.response.close();
    };
    final s = sync = NexPdfSync(NexPdfSyncEngine.none, opts(server));
    expect(utf8.decode(await s.downloadDocument()), '%PDF-1.7 fake');
    expect(s.seq, 12);
    s.attach(engine);
    expect(engine.clientId, 'me');
  });
}
