/// Real-time collaboration with a NexPDF WebViewer server (`/api/sync/*`): every annotation,
/// comment, form value, bookmark and page change made in the document is pushed to the server,
/// and changes from other people are applied as they happen. Same protocol and shape as the web,
/// Swift and Android clients (crates/nexpdf-annot/SYNC.md, "Server protocol" and "Clients").
///
/// It talks WebSocket (`/api/sync/ws`) and falls back to Server-Sent Events plus POST when the
/// socket never reaches `hello` (a proxy that does not pass upgrades, for example).
/// [NexPdfSyncTransport.sse] or [NexPdfSyncTransport.websocket] forces one.
///
/// ```dart
/// final dl = NexPdfSync(NexPdfSyncEngine.none, NexPdfSyncOptions(url: base));
/// final doc = sdk.open(await dl.downloadDocument());       // start from the server's copy
/// final sync = NexPdfSync(NexPdfSyncEngine.document(doc), NexPdfSyncOptions(url: base, name: 'Ana', since: dl.seq));
/// sync.onRemote.listen((_) => redraw());
/// sync.onPresence.listen(showCursors);
/// await sync.connect();
/// // after a local edit (or let the timer do it):
/// await sync.flush();
/// ```
///
/// Engine calls (pushes and remote applies) run one at a time through a queue, so the document
/// is never used by two of them at once; do your own edits between awaits (the isolate is single
/// threaded) or inside [NexPdfSync.run].
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'nexpdf.dart';

/// The engine calls the client uses: a [NexPdfDocument] ([NexPdfSyncEngine.document]), or a stub.
abstract class NexPdfSyncEngine {
  const NexPdfSyncEngine();

  /// The engine behind an open document.
  factory NexPdfSyncEngine.document(NexPdfDocument doc) = _DocumentEngine;

  /// An engine without a document (only to call [NexPdfSync.downloadDocument] first).
  static const NexPdfSyncEngine none = _NoEngine();

  void syncSetClientId(String clientId);

  /// This copy's own changes above [sinceVersion], as NexPDF Sync JSON.
  String syncExportLocalJson(int sinceVersion);

  /// Applies a change set (JSON); the apply report as JSON.
  String syncApplyJson(String changesJson);
}

class _DocumentEngine extends NexPdfSyncEngine {
  final NexPdfDocument doc;
  const _DocumentEngine(this.doc);
  @override
  void syncSetClientId(String clientId) => doc.syncSetClientId(clientId);
  @override
  String syncExportLocalJson(int sinceVersion) => jsonEncode(doc.syncExportLocal(sinceVersion: sinceVersion));
  @override
  String syncApplyJson(String changesJson) => jsonEncode(doc.syncApply(changesJson));
}

class _NoEngine extends NexPdfSyncEngine {
  const _NoEngine();
  @override
  void syncSetClientId(String clientId) {}
  @override
  String syncExportLocalJson(int sinceVersion) => '{"changes":[]}';
  @override
  String syncApplyJson(String changesJson) => throw StateError('NexPdfSync: no document attached');
}

enum NexPdfSyncStatus { connecting, online, offline, closed }

enum NexPdfSyncTransport { auto, websocket, sse }

/// A sync request failed; [status] is the HTTP status when there was one.
class NexPdfSyncException implements Exception {
  final String message;
  final int? status;

  /// Retrying will not help (bad token, read-only, unlicensed, no such session).
  bool get fatal => status == 401 || status == 402 || status == 403 || status == 404;

  const NexPdfSyncException(this.message, [this.status]);
  @override
  String toString() => 'NexPdfSyncException: $message';
}

class NexPdfSyncOptions {
  /// Server base URL: `https://host` (local mode) or `https://host/s/<session id>`.
  final String url;

  /// Stable id of this device ([A-Za-z0-9-_.:@], at most 64). Random when null.
  final String? clientId;

  /// Shown to the others (the server uses the token's name when it has one).
  final String? name;

  /// `#RRGGBB` for this person's cursor and selection.
  final String? color;

  /// Session token, sent as `Authorization: Bearer` (and the `bearer.<token>` subprotocol).
  final String? token;

  /// Sequence to catch up from (a previous [NexPdfSync.seq]); 0 = everything.
  final int since;

  /// How often local edits are looked for and pushed ([Duration.zero] = only on [NexPdfSync.flush]).
  final Duration flushInterval;

  /// First reconnect delay (doubles up to 30 s).
  final Duration reconnectDelay;

  final NexPdfSyncTransport transport;

  /// A connection that delivers nothing for this long (the server pings every 15 s) is taken as
  /// dead and reopened from [NexPdfSync.seq]. [Duration.zero] turns the check off.
  final Duration idleTimeout;

  /// A push, presence or document request that gets no answer within this time fails (a push is
  /// then sent again with the next flush). [Duration.zero] = no limit.
  final Duration requestTimeout;

  const NexPdfSyncOptions({
    required this.url,
    this.clientId,
    this.name,
    this.color,
    this.token,
    this.since = 0,
    this.flushInterval = const Duration(seconds: 1),
    this.reconnectDelay = const Duration(seconds: 1),
    this.transport = NexPdfSyncTransport.auto,
    this.idleTimeout = const Duration(seconds: 45),
    this.requestTimeout = const Duration(seconds: 30),
  });
}

/// Someone else connected to the same document.
class NexPdfSyncPeer {
  final String client;
  final String name;
  final String color;
  final int page;

  /// In PDF points, or null.
  final ({double x, double y})? cursor;
  final String user;

  const NexPdfSyncPeer({required this.client, this.name = '', this.color = '', this.page = 0, this.cursor, this.user = ''});

  factory NexPdfSyncPeer.fromJson(Map<String, Object?> j) {
    final c = j['cursor'];
    return NexPdfSyncPeer(
      client: '${j['client'] ?? ''}',
      name: '${j['name'] ?? ''}',
      color: '${j['color'] ?? ''}',
      page: (j['page'] as num?)?.toInt() ?? 0,
      cursor: c is Map ? (x: (c['x'] as num?)?.toDouble() ?? 0, y: (c['y'] as num?)?.toDouble() ?? 0) : null,
      user: '${j['user'] ?? ''}',
    );
  }

  @override
  String toString() => 'NexPdfSyncPeer($client, page $page, cursor $cursor)';
}

/// A batch of other people's changes applied to the document.
class NexPdfSyncRemote {
  /// The engine's apply report: {"ok","clock","applied","ignored","conflicts","errors"}.
  final Map<String, Object?> report;

  /// The change set applied (own echoes removed).
  final Map<String, Object?> changes;
  const NexPdfSyncRemote(this.report, this.changes);
}

/// Incremental `text/event-stream` parser.
class NexPdfSseParser {
  final void Function(String event, String data) onEvent;
  String _buf = '';
  String _event = '';
  final List<String> _data = [];

  NexPdfSseParser(this.onEvent);

  void add(String chunk) {
    _buf += chunk;
    for (;;) {
      var nl = -1;
      for (var i = 0; i < _buf.length; i++) {
        final c = _buf.codeUnitAt(i);
        if (c == 10 || c == 13) {
          nl = i;
          break;
        }
      }
      if (nl < 0) return;
      final cr = _buf.codeUnitAt(nl) == 13;
      // A lone '\r' at the end may be the first half of '\r\n': wait for more.
      if (cr && nl == _buf.length - 1) return;
      final len = cr && _buf.codeUnitAt(nl + 1) == 10 ? 2 : 1;
      final line = _buf.substring(0, nl);
      _buf = _buf.substring(nl + len);
      _line(line);
    }
  }

  void _line(String line) {
    if (line.isEmpty) {
      if (_data.isNotEmpty) onEvent(_event.isEmpty ? 'message' : _event, _data.join('\n'));
      _event = '';
      _data.clear();
      return;
    }
    if (line.startsWith(':')) return;
    final colon = line.indexOf(':');
    final field = colon < 0 ? line : line.substring(0, colon);
    var value = colon < 0 ? '' : line.substring(colon + 1);
    if (value.startsWith(' ')) value = value.substring(1);
    if (field == 'event') {
      _event = value;
    } else if (field == 'data') {
      _data.add(value);
    }
  }
}

String _randomId() {
  final r = Random.secure();
  final b = List<int>.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

/// Keeps one engine document in sync with a NexPDF server.
class NexPdfSync {
  final String clientId;
  final NexPdfSyncOptions options;

  /// Last server sequence seen (pass it as `since` to resume).
  int seq;

  /// Lamport clock of the last successful push (local changes after it are pending).
  int pushedClock = 0;

  List<NexPdfSyncPeer> peers = const [];
  NexPdfSyncStatus status = NexPdfSyncStatus.closed;

  /// The transport of the current connection ([NexPdfSyncTransport.websocket] or
  /// [NexPdfSyncTransport.sse]), null while offline.
  NexPdfSyncTransport? transport;

  NexPdfSyncEngine _engine;
  final String _base;
  final HttpClient _http = HttpClient();
  final _remote = StreamController<NexPdfSyncRemote>.broadcast();
  final _pushed = StreamController<Map<String, Object?>>.broadcast();
  final _conflict = StreamController<List<Object?>>.broadcast();
  final _presence = StreamController<List<NexPdfSyncPeer>>.broadcast();
  final _status = StreamController<NexPdfSyncStatus>.broadcast();
  final _reload = StreamController<int>.broadcast();
  final _error = StreamController<Object>.broadcast();

  Future<void> _queue = Future.value();
  bool _closed = true;
  Duration _delay;
  Timer? _timer;
  Timer? _retry;
  WebSocket? _socket;
  HttpClient? _stream;

  /// The socket never got to `hello` in this session (`auto` then stays on SSE).
  bool _socketFailed = false;
  final Map<int, Completer<Map<String, Object?>>> _requests = {};
  int _nextRequest = 1;
  int _page = 0;
  ({double x, double y})? _cursor;
  Completer<void>? _connected;
  Timer? _watchdog;
  DateTime _lastSeen = DateTime.now();

  /// A batch from the server failed to apply: later batches are not applied (and [seq] does not
  /// move past the failed one) until the connection is reopened and the server resends from [seq].
  bool _applyFailed = false;

  NexPdfSync(NexPdfSyncEngine engine, this.options)
      : clientId = options.clientId ?? _randomId(),
        seq = options.since,
        _delay = options.reconnectDelay,
        _engine = engine,
        _base = options.url.replaceFirst(RegExp(r'/+$'), '') {
    _engine.syncSetClientId(clientId);
  }

  /// Other people's changes, after they were applied.
  Stream<NexPdfSyncRemote> get onRemote => _remote.stream;

  /// Push results: {"ok","status","seq","applied","ignored","conflicts","errors"}.
  Stream<Map<String, Object?>> get onPushed => _pushed.stream;

  /// Conflicts reported by the engine (apply) or the server (push).
  Stream<List<Object?>> get onConflict => _conflict.stream;

  /// The other people connected, on every change.
  Stream<List<NexPdfSyncPeer>> get onPresence => _presence.stream;
  Stream<NexPdfSyncStatus> get onStatus => _status.stream;

  /// The server's document was replaced: [downloadDocument] again and [attach] it.
  Stream<int> get onReload => _reload.stream;
  Stream<Object> get onError => _error.stream;

  void _emitError(Object e) {
    if (!_error.isClosed) _error.add(e);
  }

  void _setStatus(NexPdfSyncStatus s) {
    if (s == status) return;
    status = s;
    if (!_status.isClosed) _status.add(s);
  }

  Map<String, String> _headers() => {
        'X-Client': clientId,
        if (options.token != null) 'Authorization': 'Bearer ${options.token}',
      };

  /// Runs [fn] in the engine queue (after pending pushes and applies, before later ones): use it
  /// to edit or read the document while syncing from several asynchronous places.
  Future<T> run<T>(FutureOr<T> Function() fn) {
    final done = _queue.then((_) => fn());
    _queue = done.then((_) {}, onError: (_) {});
    return done;
  }

  /// Opens the change stream; completes once the server said hello. Reconnects by itself.
  Future<void> connect() {
    _closed = false;
    if (options.flushInterval > Duration.zero && _timer == null) {
      _timer = Timer.periodic(options.flushInterval, (_) {
        if (status == NexPdfSyncStatus.online) flush().then((_) {}, onError: (Object e) => _emitError(e));
      });
    }
    final c = _connected = Completer<void>();
    _open();
    return c.future;
  }

  void _touch() => _lastSeen = DateTime.now();

  /// Starts the dead-connection check for the connection just opened ([drop] ends it).
  void _watch(void Function() drop) {
    _watchdog?.cancel();
    _touch();
    final limit = options.idleTimeout;
    if (limit <= Duration.zero) return;
    final tick = limit ~/ 3 > const Duration(milliseconds: 20) ? limit ~/ 3 : const Duration(milliseconds: 20);
    _watchdog = Timer.periodic(tick, (t) {
      if (DateTime.now().difference(_lastSeen) < limit) return;
      t.cancel();
      _emitError(const NexPdfSyncException('sync connection silent: reconnecting'));
      drop();
    });
  }

  void _settle([Object? err]) {
    final c = _connected;
    if (c == null || c.isCompleted) return;
    if (err != null) {
      c.completeError(err);
    } else {
      c.complete();
    }
  }

  Map<String, String> _query() => {
        'since': '$seq',
        'client': clientId,
        if (options.name != null) 'name': options.name!,
        if (options.color != null) 'color': options.color!,
      };

  Uri _uri(String path, [Map<String, String>? query]) {
    final u = Uri.parse('$_base$path');
    return query == null ? u : u.replace(queryParameters: query);
  }

  void _open() {
    if (_closed) return;
    _setStatus(NexPdfSyncStatus.connecting);
    final mode = options.transport;
    if (mode == NexPdfSyncTransport.websocket || (mode == NexPdfSyncTransport.auto && !_socketFailed)) {
      _openSocket();
    } else {
      _openStream();
    }
  }

  Future<void> _openSocket() async {
    final http = _uri('/api/sync/ws', _query());
    final url = http.replace(scheme: http.scheme == 'https' ? 'wss' : 'ws');
    final protocols = ['nexpdf-sync', if (options.token != null) 'bearer.${options.token}'];
    final WebSocket ws;
    try {
      ws = await WebSocket.connect(url.toString(), protocols: protocols, headers: _headers());
    } catch (e) {
      if (_closed) return;
      _emitError(e);
      if (options.transport == NexPdfSyncTransport.auto) {
        _socketFailed = true;
        _openStream();
      } else if (e is WebSocketException && NexPdfSyncException('', e.httpStatusCode).fatal) {
        _settle(NexPdfSyncException('sync socket: HTTP ${e.httpStatusCode}', e.httpStatusCode));
        close();
      } else {
        _reconnect();
      }
      return;
    }
    if (_closed) {
      ws.close(1000);
      return;
    }
    _socket = ws;
    var hello = false;
    _applyFailed = false;
    // Client pings: a server that does not answer closes the socket (onDone), and the server's
    // own pings and messages feed the silence check below.
    if (options.idleTimeout > Duration.zero) ws.pingInterval = options.idleTimeout ~/ 3;
    _watch(() => ws.close(1001).catchError((_) {}));
    ws.listen((m) {
      _touch();
      final Map<String, Object?> v;
      try {
        v = jsonDecode(m is String ? m : utf8.decode(m as List<int>)) as Map<String, Object?>;
      } catch (e) {
        _emitError(e);
        return;
      }
      final event = v['event'];
      final data = v['data'];
      if (event == 'pushed') {
        final d = data is Map<String, Object?> ? data : const <String, Object?>{};
        final r = _requests.remove((d['id'] as num?)?.toInt());
        r?.complete(d);
        return;
      }
      if (event == 'hello') {
        hello = true;
        transport = NexPdfSyncTransport.websocket;
        _delay = options.reconnectDelay;
        _setStatus(NexPdfSyncStatus.online);
        _settle();
      }
      if (event is String) _handle(event, data);
    }, onError: (Object _) {}, onDone: () {
      if (_socket == ws) {
        _socket = null;
        _watchdog?.cancel();
      }
      transport = null;
      _failRequests();
      if (_closed) return;
      if (!hello && options.transport == NexPdfSyncTransport.auto) {
        // Upgrades blocked, or the server refused (the SSE request will say why).
        _socketFailed = true;
        _openStream();
        return;
      }
      _reconnect();
    }, cancelOnError: false);
  }

  void _failRequests() {
    for (final r in _requests.values) {
      r.completeError(const NexPdfSyncException('sync socket closed'));
    }
    _requests.clear();
  }

  Future<void> _openStream() async {
    final client = HttpClient();
    _stream = client;
    try {
      final req = await client.getUrl(_uri('/api/sync/stream', _query()));
      _headers().forEach(req.headers.set);
      req.headers.set(HttpHeaders.acceptHeader, 'text/event-stream');
      final res = await req.close();
      if (res.statusCode != 200) {
        await res.drain<void>().catchError((_) {});
        throw NexPdfSyncException('sync stream: HTTP ${res.statusCode}', res.statusCode);
      }
      _applyFailed = false;
      _watch(() => client.close(force: true));
      final parser = NexPdfSseParser((ev, data) {
        if (ev == 'hello') {
          transport = NexPdfSyncTransport.sse;
          _delay = options.reconnectDelay;
          _setStatus(NexPdfSyncStatus.online);
          _settle();
        }
        _handle(ev, data);
      });
      await for (final chunk in res.transform(utf8.decoder)) {
        _touch();
        parser.add(chunk);
      }
      if (_stream != client || _closed) return;
      transport = null;
      _reconnect();
    } catch (e) {
      if (_stream != client || _closed) return;
      transport = null;
      _emitError(e);
      if (e is NexPdfSyncException && e.fatal) {
        _settle(e);
        close();
      } else {
        _reconnect();
      }
    } finally {
      client.close(force: true);
      if (_stream == client) _stream = null;
    }
  }

  void _reconnect() {
    if (_closed) return;
    _setStatus(NexPdfSyncStatus.offline);
    final wait = _delay;
    final next = _delay * 2;
    _delay = next > const Duration(seconds: 30) ? const Duration(seconds: 30) : next;
    _retry = Timer(wait, _open);
  }

  void _handle(String event, Object? data) {
    handleEvent(event, data).catchError((Object e) => _emitError(e));
  }

  /// Drops the connection so the server resends from [seq] (which a failed batch did not move).
  void _resync() {
    if (_closed) return;
    _watchdog?.cancel();
    _stream?.close(force: true);
    _socket?.close(1001).catchError((_) {});
  }

  /// Handles one server event, its data as JSON text or decoded (exposed for custom transports
  /// and tests). Completes after a `changes` batch was applied.
  Future<void> handleEvent(String event, Object? data) async {
    Object? v = data;
    if (data is String) {
      try {
        v = jsonDecode(data);
      } catch (e) {
        _emitError(e);
        return;
      }
    }
    final m = v is Map<String, Object?> ? v : const <String, Object?>{};
    switch (event) {
      case 'error':
        _emitError(NexPdfSyncException('sync server: ${m['error'] ?? 'error'}'));
      case 'changes':
        await applyRemote(m);
      case 'presence':
        peers = [
          for (final p in (m['peers'] as List?) ?? const [])
            if (p is Map<String, Object?> && p['client'] != clientId) NexPdfSyncPeer.fromJson(p),
        ];
        if (!_presence.isClosed) _presence.add(peers);
      case 'reload':
        seq = max(seq, (m['seq'] as num?)?.toInt() ?? 0);
        if (!_reload.isClosed) _reload.add(seq);
      case 'hello':
        final s = m['seq'];
        // The server lost changes we saw (restored without its log): take everything again.
        if (s is num && s < seq) seq = 0;
    }
  }

  /// Applies a batch from the server (skipping our own echoes), then advances [seq].
  Future<void> applyRemote(Map<String, Object?> set) => run(() {
        if (_applyFailed) return; // wait for the resend from the old seq
        final changes = [
          for (final c in (set['changes'] as List?) ?? const [])
            if (!(c is Map && c['version'] is Map && (c['version'] as Map)['client'] == clientId)) c,
        ];
        if (changes.isNotEmpty) {
          final applied = {...set, 'changes': changes};
          final String text;
          try {
            text = _engine.syncApplyJson(jsonEncode(applied));
          } catch (e) {
            // Do not move seq past a batch that was not applied: reconnect and take it again.
            _applyFailed = true;
            _resync();
            rethrow;
          }
          final report = jsonDecode(text) as Map<String, Object?>;
          final conflicts = report['conflicts'];
          if (conflicts is List && conflicts.isNotEmpty && !_conflict.isClosed) _conflict.add(conflicts);
          if (!_remote.isClosed) _remote.add(NexPdfSyncRemote(report, applied));
        }
        final s = set['seq'];
        if (s is num) seq = max(seq, s.toInt());
      });

  /// Pushes local changes made since the last push (over the socket when it is open, else POST
  /// /api/sync/push). The push result, or null when there was nothing to push.
  Future<Map<String, Object?>?> flush() => run(() async {
        final set = jsonDecode(_engine.syncExportLocalJson(pushedClock)) as Map<String, Object?>;
        final changes = set['changes'];
        final clock = (set['clock'] as num?)?.toInt() ?? 0;
        if (changes is! List || changes.isEmpty) {
          pushedClock = max(pushedClock, clock);
          return null;
        }
        final Map<String, Object?> result;
        final int code;
        final ws = _socket;
        if (ws != null && ws.readyState == WebSocket.open && transport == NexPdfSyncTransport.websocket) {
          final id = _nextRequest++;
          final reply = Completer<Map<String, Object?>>();
          _requests[id] = reply;
          ws.add(jsonEncode({'type': 'push', 'id': id, 'changes': set}));
          try {
            result = await _withTimeout(reply.future, 'sync push');
          } finally {
            _requests.remove(id);
          }
          code = (result['status'] as num?)?.toInt() ?? 200;
        } else {
          final res = await _post('/api/sync/push', set);
          result = res.$2 is Map<String, Object?> ? res.$2 as Map<String, Object?> : <String, Object?>{};
          code = res.$1;
        }
        if (code != 200 || result['ok'] != true) {
          throw NexPdfSyncException('sync push: HTTP $code ${result['error'] ?? ''}'.trim(), code);
        }
        // Only now are these changes safe on the server.
        pushedClock = max(pushedClock, clock);
        final conflicts = result['conflicts'];
        if (conflicts is List && conflicts.isNotEmpty && !_conflict.isClosed) _conflict.add(conflicts);
        if (!_pushed.isClosed) _pushed.add(result);
        return result;
      });

  Future<T> _withTimeout<T>(Future<T> f, String what) {
    final limit = options.requestTimeout;
    if (limit <= Duration.zero) return f;
    return f.timeout(limit, onTimeout: () => throw NexPdfSyncException('$what: no answer in ${limit.inSeconds} s'));
  }

  Future<(int, Object?)> _post(String path, Object body) =>
      _withTimeout(_postNow(path, body), 'sync $path');

  Future<(int, Object?)> _postNow(String path, Object body) async {
    final req = await _http.postUrl(_uri(path));
    _headers().forEach(req.headers.set);
    req.headers.contentType = ContentType.json;
    final bytes = utf8.encode(jsonEncode(body));
    // A plain body with its length (no chunked encoding).
    req.contentLength = bytes.length;
    req.add(bytes);
    final res = await req.close();
    final text = await res.transform(utf8.decoder).join();
    Object? json;
    try {
      json = text.isEmpty ? null : jsonDecode(text);
    } catch (_) {
      json = null;
    }
    return (res.statusCode, json);
  }

  /// Shares where this person is: [page], and a [cursor] in PDF points (null: none).
  Future<void> setPresence(int page, [({double x, double y})? cursor]) async {
    _page = page;
    _cursor = cursor;
    final body = {
      'client': clientId,
      'name': options.name ?? '',
      'color': options.color ?? '',
      'page': _page,
      'cursor': _cursor == null ? null : {'x': _cursor!.x, 'y': _cursor!.y},
    };
    final ws = _socket;
    if (ws != null && ws.readyState == WebSocket.open && transport == NexPdfSyncTransport.websocket) {
      ws.add(jsonEncode({'type': 'presence', ...body}));
      return;
    }
    final (code, _) = await _post('/api/sync/presence', body);
    if (code < 200 || code > 299) throw NexPdfSyncException('sync presence: HTTP $code', code);
  }

  /// The server's current document (start point for a new copy, or after a reload); sets [seq]
  /// from its `X-Sync-Seq`.
  Future<Uint8List> downloadDocument() async {
    final builder = BytesBuilder(copy: false);
    late final HttpClientResponse res;
    await _withTimeout(() async {
      final req = await _http.getUrl(_uri('/api/sync/document'));
      _headers().forEach(req.headers.set);
      res = await req.close();
      await for (final chunk in res) {
        builder.add(chunk);
      }
    }(), 'sync document');
    if (res.statusCode != 200) throw NexPdfSyncException('sync document: HTTP ${res.statusCode}', res.statusCode);
    final s = int.tryParse(res.headers.value('X-Sync-Seq') ?? '');
    if (s != null) seq = s;
    return builder.takeBytes();
  }

  /// Switches to another engine document (e.g. reopened after a reload).
  void attach(NexPdfSyncEngine engine) {
    _engine = engine;
    _engine.syncSetClientId(clientId);
    pushedClock = 0;
  }

  /// Stops syncing (pending local edits stay in the document; call [flush] first to send them).
  /// The client can [connect] again; [dispose] also closes the event streams.
  void close() {
    _closed = true;
    _timer?.cancel();
    _retry?.cancel();
    _timer = _retry = null;
    _watchdog?.cancel();
    _watchdog = null;
    final s = _stream;
    _stream = null;
    s?.close(force: true);
    final ws = _socket;
    _socket = null;
    transport = null;
    ws?.close(1000).catchError((_) {});
    _failRequests();
    _setStatus(NexPdfSyncStatus.closed);
  }

  /// [close], and frees the HTTP client and the event streams.
  void dispose() {
    close();
    _http.close(force: true);
    for (final c in [_remote, _pushed, _conflict, _presence, _status, _reload, _error]) {
      c.close();
    }
  }
}
