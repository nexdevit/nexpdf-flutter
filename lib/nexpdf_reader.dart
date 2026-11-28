import 'dart:async';
import 'dart:convert';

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

  /// Closes the reader if it is open.
  static Future<void> close() => _methods.invokeMethod<void>('close');
}
