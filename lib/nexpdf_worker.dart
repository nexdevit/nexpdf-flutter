part of 'nexpdf.dart';

/// A request cancelled with [NexPdfWorker.cancel] before the worker started it.
class NexPdfCancelled implements Exception {
  const NexPdfCancelled();
  @override
  String toString() => 'NexPdfCancelled';
}

/// Runs the engine calls of one document on a background isolate, so rendering and editing never block
/// the UI isolate.
///
/// The native library is process-wide and a document handle is a plain address, so the worker opens the
/// same library in its own isolate and wraps the address of [document]. The document stays owned by the
/// caller (the worker never frees it). While a worker is running, make **every** engine call for that
/// document through it (`call`): the engine does not serialise calls on one document, and one isolate
/// handling one request at a time does.
///
/// Requests are served in order, but a request that has not started yet can be [cancel]led (a render
/// for a page that scrolled away); the worker looks at its inbox between requests.
class NexPdfWorker {
  final Isolate _isolate;
  final SendPort _send;
  final ReceivePort _recv;
  final Future<void> _exited;
  final Map<int, Completer<Object?>> _pending = {};
  int _nextId = 0;
  bool _closed = false;

  NexPdfWorker._(this._isolate, this._send, this._recv, this._exited) {
    _recv.listen((m) {
      final msg = m as List;
      final c = _pending.remove(msg[0] as int);
      if (c == null) return;
      switch (msg[1] as int) {
        case 0:
          c.complete(msg[2]);
        case 1:
          c.completeError(NexPdfException(msg[2] as String));
        default:
          c.completeError(const NexPdfCancelled());
      }
    });
  }

  /// Starts a worker for [document] (kept alive by the caller until [close] completes).
  static Future<NexPdfWorker> spawn(NexPdfDocument document) async {
    final handshake = ReceivePort();
    final replies = ReceivePort();
    final exit = ReceivePort();
    final isolate = await Isolate.spawn<List<Object?>>(
      _workerMain,
      [handshake.sendPort, replies.sendPort, document.handle.address, document._sdk.libraryPath],
      onExit: exit.sendPort,
      debugName: 'nexpdf-worker',
    );
    final send = await handshake.first as SendPort;
    handshake.close();
    final exited = exit.first.then((_) => exit.close());
    return NexPdfWorker._(isolate, send, replies, exited);
  }

  /// A fresh request id, for a caller that wants to [cancel] the request it is about to make.
  int newId() => _nextId++;

  /// Runs [method] (see `_dispatch` for the list) on the worker. Throws [NexPdfException] with the
  /// engine's message on failure, [NexPdfCancelled] when [cancel]led, [StateError] after [close].
  Future<T> call<T>(String method, [List<Object?> args = const [], int? id]) async {
    if (_closed) throw StateError('NexPdfWorker is closed');
    final rid = id ?? newId();
    final c = Completer<Object?>();
    _pending[rid] = c;
    _send.send([rid, method, args]);
    final v = await c.future;
    if (v is TransferableTypedData) return v.materialize().asUint8List() as T;
    return v as T;
  }

  /// Cancels request [id] if the worker has not started it (it then completes with [NexPdfCancelled]).
  void cancel(int id) {
    if (!_closed) _send.send([id, 'cancel']);
  }

  /// Stops the worker after the request in progress. The returned future completes once the isolate
  /// has exited, i.e. when it is safe to dispose the document.
  Future<void> close() {
    if (!_closed) {
      _closed = true;
      _send.send(const [-1, 'close']);
      for (final c in _pending.values) {
        c.completeError(const NexPdfCancelled());
      }
      _pending.clear();
      // A worker stuck in a very long call is not killed mid-call (that would leak the engine's
      // locks); it exits when the call returns.
      _exited.then((_) => _recv.close());
      Timer(const Duration(seconds: 30), () => _isolate.kill(priority: Isolate.beforeNextEvent));
    }
    return _exited;
  }
}

Future<void> _workerMain(List<Object?> init) async {
  final handshake = init[0] as SendPort;
  final replies = init[1] as SendPort;
  final inbox = ReceivePort();
  final sdk = init[3] == null ? NexPdfFlutter() : NexPdfFlutter.fromPath(init[3] as String);
  // Borrowed: this isolate never frees the handle; the owner does after close() completes.
  final doc = NexPdfDocument._borrowed(sdk, Pointer<Void>.fromAddress(init[2] as int));
  final queue = <List<Object?>>[];
  var busy = false;
  var closing = false;

  Future<void> pump() async {
    if (busy) return;
    busy = true;
    while (queue.isNotEmpty && !closing) {
      // Let cancels and new requests that arrived meanwhile in before the next engine call.
      await Future<void>.delayed(Duration.zero);
      if (queue.isEmpty || closing) break;
      final req = queue.removeAt(0);
      final id = req[0] as int;
      try {
        replies.send([id, 0, _dispatch(doc, req[1] as String, req[2] as List)]);
      } on NexPdfException catch (e) {
        replies.send([id, 1, e.message]);
      } catch (e) {
        replies.send([id, 1, '$e']);
      }
    }
    busy = false;
    if (closing) inbox.close();
  }

  inbox.listen((m) {
    final msg = m as List;
    final kind = msg[1] as String;
    if (kind == 'close') {
      closing = true;
      for (final r in queue) {
        replies.send([r[0], 2]);
      }
      queue.clear();
      if (!busy) inbox.close();
    } else if (kind == 'cancel') {
      final i = queue.indexWhere((r) => r[0] == msg[0]);
      if (i >= 0) {
        queue.removeAt(i);
        replies.send([msg[0], 2]);
      }
    } else {
      queue.add(msg);
      pump();
    }
  });
  handshake.send(inbox.sendPort);
}

Object? _bytesOut(Uint8List b) => TransferableTypedData.fromList([b]);

/// The calls a [NexPdfWorker] serves. Arguments and results are what an isolate message can carry:
/// numbers, strings, lists, maps and (as [TransferableTypedData]) byte buffers.
Object? _dispatch(NexPdfDocument d, String m, List a) {
  switch (m) {
    case 'pageCount':
      return d.pageCount;
    case 'render': // page, dpi -> PNG
      return _bytesOut(d.renderPagePng(a[0] as int, dpi: (a[1] as num).toDouble()));
    case 'pageView': // page -> the JSON map of NexPdfPageView.fromJson
      final v = d.pageView(a[0] as int);
      return {
        'width': v.width,
        'height': v.height,
        'rotation': v.rotation,
        'user_unit': v.userUnit,
        'crop': [v.crop.$1, v.crop.$2, v.crop.$3, v.crop.$4],
        'to_display': v.toDisplay,
      };
    case 'search':
      return [
        for (final h in d.search(a[0] as String))
          {'page': h.page, 'context': h.context, 'llx': h.llx, 'lly': h.lly, 'urx': h.urx, 'ury': h.ury}
      ];
    case 'save':
      return _bytesOut(d.save());
    case 'formFields':
      return d.formFields();
    case 'annotations':
      return d.annotations(a[0] as int);
    case 'fillFormField':
      return d.fillFormField(a[0] as String?, a[1] as String?);
    case 'importFormJson':
      return d.importFormJson(a[0]);
    case 'setSignatureAppearance':
      return d.setSignatureAppearance(a[0] as String?, (a[1] as TransferableTypedData).materialize().asUint8List(), a[2] as int, a[3] as int);
    case 'addAnnotation': // page, kind, colorHex, opacity, contents, llx, lly, urx, ury
      return d.addAnnotation(a[0] as int, a[1] as String?, a[2] as String?, (a[3] as num).toDouble(), a[4] as String?,
          (a[5] as num).toDouble(), (a[6] as num).toDouble(), (a[7] as num).toDouble(), (a[8] as num).toDouble());
    case 'addInk': // page, colorHex, width, opacity, coords
      return d.addInk(a[0] as int, a[1] as String?, (a[2] as num).toDouble(), (a[3] as num).toDouble(), a[4] as String?);
    case 'addLine': // page, kind, colorHex, opacity, width, x1, y1, x2, y2
      return d.addLine(a[0] as int, a[1] as String?, a[2] as String?, (a[3] as num).toDouble(), (a[4] as num).toDouble(),
          (a[5] as num).toDouble(), (a[6] as num).toDouble(), (a[7] as num).toDouble(), (a[8] as num).toDouble());
    case 'addImageStamp': // page, llx, lly, urx, ury, rgba, width, height, opacity
      return d.addImageStamp(a[0] as int, (a[1] as num).toDouble(), (a[2] as num).toDouble(), (a[3] as num).toDouble(),
          (a[4] as num).toDouble(), (a[5] as TransferableTypedData).materialize().asUint8List(), a[6] as int, a[7] as int, (a[8] as num).toDouble());
    case 'removeAnnotation':
      return d.removeAnnotation(a[0] as int, a[1] as int, a[2] as int);
    case 'addPageText':
      return d.addPageText(a[0] as int, a[1]);
    case 'addBlankPage':
      return d.addBlankPage();
    case 'duplicatePage':
      return d.duplicatePage(a[0] as int);
    case 'rotatePage':
      return d.rotatePage(a[0] as int, a[1] as int);
    case 'deletePage':
      return d.deletePage(a[0] as int);
    case 'reversePages':
      return d.reversePages();
    case 'extractPages': // indices -> the new document's bytes
      final part = d.extractPages((a[0] as List).cast<int>());
      try {
        return _bytesOut(part.save());
      } finally {
        part.dispose();
      }
  }
  throw NexPdfException('unknown worker call $m');
}
