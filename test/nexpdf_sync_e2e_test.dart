// NexPdfSync with the real engine (libnexpdf_ffi) against a running NexPDF WebViewer server:
// WebSocket and SSE clients, annotation and page changes, presence, a late client catching up.
// Run by `scripts/sync-e2e.sh flutter`, which starts the server and sets NEXPDF_SYNC_E2E_URL,
// NEXPDF_SYNC_E2E_LICENSE (trial key, platform "server", app id "nexpdf-webviewer") and
// NEXPDF_FFI_LIB (the engine library; default <repo>/target/debug).
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexpdf_flutter/nexpdf_flutter.dart';

// Editing calls not wrapped by NexPdfDocument (see nexpdf.h).
typedef _AnnotNative = Int32 Function(Pointer<Void>, Size, Pointer<Utf8>, Pointer<Utf8>, Double, Pointer<Utf8>, Double, Double, Double, Double);
typedef _AnnotDart = int Function(Pointer<Void>, int, Pointer<Utf8>, Pointer<Utf8>, double, Pointer<Utf8>, double, double, double, double);
typedef _RotateNative = Int32 Function(Pointer<Void>, Size, Int32);
typedef _RotateDart = int Function(Pointer<Void>, int, int);
typedef _PageOpNative = Int32 Function(Pointer<Void>, Size);
typedef _PageOpDart = int Function(Pointer<Void>, int);
typedef _DocOpNative = Int32 Function(Pointer<Void>);
typedef _DocOpDart = int Function(Pointer<Void>);
typedef _PageJsonNative = Pointer<Utf8> Function(Pointer<Void>, Size);
typedef _PageJsonDart = Pointer<Utf8> Function(Pointer<Void>, int);
typedef _FreeStringNative = Void Function(Pointer<Utf8>);
typedef _FreeStringDart = void Function(Pointer<Utf8>);

class _Editor {
  final _AnnotDart addAnnotation;
  final _RotateDart rotatePage;
  final _DocOpDart addBlankPage;
  final _PageOpDart deletePage;
  final _PageJsonDart _annotations;
  final _FreeStringDart _freeString;

  _Editor(DynamicLibrary lib)
      : addAnnotation = lib.lookupFunction<_AnnotNative, _AnnotDart>('nexpdf_add_annotation'),
        rotatePage = lib.lookupFunction<_RotateNative, _RotateDart>('nexpdf_rotate_page'),
        addBlankPage = lib.lookupFunction<_DocOpNative, _DocOpDart>('nexpdf_add_blank_page'),
        deletePage = lib.lookupFunction<_PageOpNative, _PageOpDart>('nexpdf_delete_page'),
        _annotations = lib.lookupFunction<_PageJsonNative, _PageJsonDart>('nexpdf_annotations_json'),
        _freeString = lib.lookupFunction<_FreeStringNative, _FreeStringDart>('nexpdf_free_string');

  List<Object?> annotations(NexPdfDocument doc, int page) {
    final p = _annotations(doc.handle, page);
    if (p == nullptr) return const [];
    try {
      return jsonDecode(p.toDartString()) as List<Object?>;
    } finally {
      _freeString(p);
    }
  }
}

class _Client {
  final String id;
  final NexPdfDocument doc;
  final NexPdfSync sync;
  _Client._(this.id, this.doc, this.sync);

  static Future<_Client> open(NexPdfFlutter sdk, String url, String id, NexPdfSyncTransport transport) async {
    final dl = NexPdfSync(NexPdfSyncEngine.none, NexPdfSyncOptions(url: url, clientId: '$id-dl'));
    final doc = sdk.open(await dl.downloadDocument());
    final since = dl.seq;
    dl.dispose();
    final sync = NexPdfSync(
        NexPdfSyncEngine.document(doc),
        NexPdfSyncOptions(
            url: url,
            clientId: id,
            name: id,
            since: since,
            flushInterval: Duration.zero,
            reconnectDelay: const Duration(milliseconds: 200),
            transport: transport));
    sync.onError.listen((e) => stderr.writeln('sync $id: $e'));
    await sync.connect().timeout(const Duration(seconds: 20));
    return _Client._(id, doc, sync);
  }

  int get pages => doc.pageCount;
  int rotation(int page) => doc.pageView(page).rotation;
  bool hasAnnotation(_Editor ed, int page, String contents) =>
      ed.annotations(doc, page).any((a) => a is Map && a['contents'] == contents);

  /// Every record as "id lamport@client deleted hash", sorted.
  List<String> state() {
    final out = [
      for (final c in doc.syncSnapshot()['changes'] as List)
        if (c is Map)
          '${c['id']} ${(c['version'] as Map)['lamport']}@${(c['version'] as Map)['client']} ${c['deleted']} ${c['hash']}',
    ]..sort();
    return out;
  }

  void close() {
    sync.dispose();
    doc.dispose();
  }
}

Future<void> until(String what, bool Function() cond) async {
  for (var i = 0; i < 1000; i++) {
    if (cond()) return;
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
  fail('timed out waiting for $what');
}

void main() {
  final env = Platform.environment;
  final url = env['NEXPDF_SYNC_E2E_URL'] ?? '';
  final root = Directory.current.parent.parent.path;
  final libPath = env['NEXPDF_FFI_LIB'] ??
      '$root/target/debug/${Platform.isMacOS ? 'libnexpdf_ffi.dylib' : Platform.isWindows ? 'nexpdf_ffi.dll' : 'libnexpdf_ffi.so'}';
  final skip = url.isEmpty
      ? 'set NEXPDF_SYNC_E2E_URL (scripts/sync-e2e.sh flutter)'
      : !File(libPath).existsSync()
          ? 'no engine at $libPath'
          : null;

  test('WebSocket and SSE clients converge with the real engine', () async {
    final lib = DynamicLibrary.open(libPath);
    final sdk = NexPdfFlutter(lib);
    final ed = _Editor(lib);
    final license = env['NEXPDF_SYNC_E2E_LICENSE'];
    if (license != null && license.isNotEmpty) {
      expect(sdk.activateLicense(File(license).readAsStringSync().trim(), appId: 'nexpdf-webviewer', platform: 'server'),
          greaterThanOrEqualTo(1));
    }

    final alice = await _Client.open(sdk, url, 'alice-dart', NexPdfSyncTransport.auto);
    final bob = await _Client.open(sdk, url, 'bob-dart', NexPdfSyncTransport.websocket);
    expect(alice.sync.transport, NexPdfSyncTransport.websocket, reason: 'auto picks the socket');
    expect(bob.sync.transport, NexPdfSyncTransport.websocket);
    final pages0 = alice.pages;

    // Alice annotates, rotates page 0 and adds a page; Bob gets all three over his socket.
    await alice.sync.run(() {
      final ok = using((a) => ed.addAnnotation(alice.doc.handle, 0, 'Square'.toNativeUtf8(allocator: a),
          '#FF0000'.toNativeUtf8(allocator: a), 1, 'from flutter'.toNativeUtf8(allocator: a), 50, 50, 150, 120));
      expect(ok, isNot(0), reason: 'annotate: ${sdk.lastError()}');
      expect(ed.rotatePage(alice.doc.handle, 0, 90), isNot(0), reason: 'rotate');
      expect(ed.addBlankPage(alice.doc.handle), isNot(0), reason: 'add page');
    });
    final pushed = await alice.sync.flush();
    expect(pushed, isNotNull);
    expect(pushed!['errors'], isEmpty, reason: '$pushed');
    await until("Bob has Alice's edits",
        () => bob.pages == pages0 + 1 && bob.rotation(0) == 90 && bob.hasAnnotation(ed, 0, 'from flutter'));

    // Bob deletes the new page; Alice follows.
    await bob.sync.run(() => expect(ed.deletePage(bob.doc.handle, pages0), isNot(0), reason: 'delete page'));
    expect(await bob.sync.flush(), isNotNull);
    await until('Alice lost the page', () => alice.pages == pages0);

    // Presence over the socket.
    await bob.sync.setPresence(0, (x: 10, y: 20));
    await until('Alice sees Bob', () => alice.sync.peers.any((p) => p.client == 'bob-dart' && p.cursor?.y == 20));

    // A late SSE client catches up and pushes over POST.
    final carol = await _Client.open(sdk, url, 'carol-dart', NexPdfSyncTransport.sse);
    expect(carol.sync.transport, NexPdfSyncTransport.sse);
    await until('Carol caught up',
        () => carol.pages == pages0 && carol.rotation(0) == 90 && carol.hasAnnotation(ed, 0, 'from flutter'));
    await carol.sync.run(() => expect(ed.rotatePage(carol.doc.handle, 0, 180), isNot(0), reason: 'rotate'));
    expect(await carol.sync.flush(), isNotNull);
    await until('the rotation reached the socket clients', () => alice.rotation(0) == 270 && bob.rotation(0) == 270);

    // SSE presence goes over POST.
    await carol.sync.setPresence(1);
    await until('Bob sees Carol', () => bob.sync.peers.any((p) => p.client == 'carol-dart' && p.page == 1));

    expect(alice.state(), isNotEmpty);
    expect(bob.state(), alice.state(), reason: 'alice = bob');
    expect(carol.state(), alice.state(), reason: 'alice = carol');
    for (final c in [alice, bob, carol]) {
      c.close();
    }
  }, skip: skip, timeout: const Timeout(Duration(minutes: 2)));
}
