import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import 'nexpdf_ui_config.dart';

/// An event from the native reader: documentLoaded, documentChanged, modeChanged, pageChanged,
/// customItemTapped or closed, with the same fields as the web viewer.
class NexPdfReaderEvent {
  final String type;
  final Map<String, Object?> data;
  const NexPdfReaderEvent(this.type, this.data);

  @override
  String toString() => 'NexPdfReaderEvent($type, $data)';
}

/// What the reader hands back when it closes (see [NexPdfReader.openForResult]).
class NexPdfReaderResult {
  /// The document's file name.
  final String fileName;

  /// The document was changed in the reader (an edit, undo/redo, OCR, a signature).
  final bool modified;

  /// The saved PDF with every change applied; null when [modified] is false (keep your own copy).
  final Uint8List? bytes;

  const NexPdfReaderResult({required this.fileName, required this.modified, this.bytes});

  @override
  String toString() => 'NexPdfReaderResult($fileName, modified: $modified, ${bytes?.length ?? 0} bytes)';
}

/// The ready-made native reader of the NexPDF iOS / Android SDKs, customised with [NexPdfUIConfig]:
///
/// ```dart
/// NexPdfReader.events.listen((e) { if (e.type == 'customItemTapped') ... });
/// await NexPdfReader.open(document: bytes, fileName: 'contract.pdf', config: config);
/// ```
class NexPdfReader {
  NexPdfReader._();

  static const _methods = MethodChannel('nexpdf/reader');
  static const _events = EventChannel('nexpdf/reader/events');
  static Stream<NexPdfReaderEvent>? _stream;

  /// Every reader event (a broadcast stream).
  static Stream<NexPdfReaderEvent> get events => _stream ??= _events.receiveBroadcastStream().map((e) {
        final m = Map<String, Object?>.from(e as Map);
        final data = m['data'] is String ? jsonDecode(m['data'] as String) : const {};
        return NexPdfReaderEvent(m['type'] as String, Map<String, Object?>.from(data as Map));
      }).asBroadcastStream();

  /// Presents the reader full screen; [document] is a PDF (or DOCX / XLSX / PPTX). Without one the
  /// reader opens empty, with its Open button. Completes once the reader is shown.
  static Future<void> open({Uint8List? document, String fileName = 'document.pdf', NexPdfUIConfig config = const NexPdfUIConfig()}) {
    return _methods.invokeMethod<void>('open', {
      'document': document,
      'fileName': fileName,
      'config': config.toJsonString(),
    });
  }

  /// Like [open], but completes when the reader is closed, with the edited document: nothing the
  /// user changed is lost when the reader goes away. The saved bytes come through a temporary file
  /// that is read and deleted here. When the host activity is destroyed meanwhile (Android), the
  /// future fails and the edits stay in the reader's own recovery state, not in this app.
  static Future<NexPdfReaderResult> openForResult(
      {Uint8List? document, String fileName = 'document.pdf', NexPdfUIConfig config = const NexPdfUIConfig()}) async {
    final r = await _methods.invokeMapMethod<String, Object?>('openForResult', {
      'document': document,
      'fileName': fileName,
      'config': config.toJsonString(),
    });
    final name = (r?['fileName'] as String?) ?? fileName;
    final path = r?['path'] as String?;
    Uint8List? bytes;
    if (r?['modified'] == true && path != null) {
      final f = File(path);
      try {
        bytes = await f.readAsBytes();
      } finally {
        try {
          await f.delete();
          // iOS keeps each result in its own directory.
          final dir = f.parent;
          if (dir.path.contains('/NexPdfReader/results/')) await dir.delete(recursive: true);
        } catch (_) {}
      }
    }
    return NexPdfReaderResult(fileName: name, modified: bytes != null, bytes: bytes);
  }

  /// Closes the reader if it is open.
  static Future<void> close() => _methods.invokeMethod<void>('close');
}
