import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

part 'nexpdf_generated.dart';
part 'nexpdf_worker.dart';

/// NexPDF Flutter SDK (iOS, Android, macOS, Windows, Linux) via dart:ffi over libnexpdf_ffi.
final class NexPdfBytes extends Struct {
  external Pointer<Uint8> ptr;
  @Size()
  external int len;
}

/// A NexPDF call failed; [message] is the engine's error.
class NexPdfException implements Exception {
  final String message;
  const NexPdfException(this.message);
  @override
  String toString() => 'NexPdfException: $message';
}

typedef _OpenBytesNative = Pointer<Void> Function(Pointer<Uint8>, Size);
typedef _OpenBytesDart = Pointer<Void> Function(Pointer<Uint8>, int);
typedef _OpenPasswordNative = Pointer<Void> Function(Pointer<Uint8>, Size, Pointer<Utf8>);
typedef _OpenPasswordDart = Pointer<Void> Function(Pointer<Uint8>, int, Pointer<Utf8>);
typedef _PageCountNative = Int32 Function(Pointer<Void>);
typedef _PageCountDart = int Function(Pointer<Void>);
typedef _PageDimNative = Double Function(Pointer<Void>, Size);
typedef _PageDimDart = double Function(Pointer<Void>, int);
typedef _PageStringNative = Pointer<Utf8> Function(Pointer<Void>, Size);
typedef _PageStringDart = Pointer<Utf8> Function(Pointer<Void>, int);
typedef _RenderPngNative = NexPdfBytes Function(Pointer<Void>, Size, Double);
typedef _RenderPngDart = NexPdfBytes Function(Pointer<Void>, int, double);
typedef _DocBytesNative = NexPdfBytes Function(Pointer<Void>);
typedef _DocBytesDart = NexPdfBytes Function(Pointer<Void>);
typedef _DocStringNative = Pointer<Utf8> Function(Pointer<Void>);
typedef _DocStringDart = Pointer<Utf8> Function(Pointer<Void>);
typedef _DocQueryNative = Pointer<Utf8> Function(Pointer<Void>, Pointer<Utf8>);
typedef _DocQueryDart = Pointer<Utf8> Function(Pointer<Void>, Pointer<Utf8>);
typedef _AskNative = Pointer<Utf8> Function(Pointer<Void>, Pointer<Utf8>, Uint32, Uint32);
typedef _AskDart = Pointer<Utf8> Function(Pointer<Void>, Pointer<Utf8>, int, int);
typedef _ActivateNative = Int32 Function(Pointer<Utf8>, Pointer<Utf8>, Pointer<Utf8>);
typedef _ActivateDart = int Function(Pointer<Utf8>, Pointer<Utf8>, Pointer<Utf8>);
typedef _LastErrorNative = Pointer<Utf8> Function();
typedef _LastErrorDart = Pointer<Utf8> Function();
typedef _FreeNative = Void Function(Pointer<Void>);
typedef _FreeDart = void Function(Pointer<Void>);
typedef _FreeStringNative = Void Function(Pointer<Utf8>);
typedef _FreeStringDart = void Function(Pointer<Utf8>);
typedef _FreeBytesNative = Void Function(NexPdfBytes);
typedef _FreeBytesDart = void Function(NexPdfBytes);

// NexPDF 1.1 and the generic entry point.
typedef _StrToStrNative = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _StrToStrDart = Pointer<Utf8> Function(Pointer<Utf8>);
typedef _VoidToStrNative = Pointer<Utf8> Function();
typedef _VoidToStrDart = Pointer<Utf8> Function();
typedef _StrToIntNative = Int32 Function(Pointer<Utf8>);
typedef _StrToIntDart = int Function(Pointer<Utf8>);
typedef _DocToIntNative = Int32 Function(Pointer<Void>);
typedef _DocToIntDart = int Function(Pointer<Void>);
typedef _DocStrToIntNative = Int32 Function(Pointer<Void>, Pointer<Utf8>);
typedef _DocStrToIntDart = int Function(Pointer<Void>, Pointer<Utf8>);
typedef _DocStr2ToIntNative = Int32 Function(Pointer<Void>, Pointer<Utf8>, Pointer<Utf8>);
typedef _DocStr2ToIntDart = int Function(Pointer<Void>, Pointer<Utf8>, Pointer<Utf8>);
typedef _DocStr2ToStrNative = Pointer<Utf8> Function(Pointer<Void>, Pointer<Utf8>, Pointer<Utf8>);
typedef _DocStr2ToStrDart = Pointer<Utf8> Function(Pointer<Void>, Pointer<Utf8>, Pointer<Utf8>);
typedef _DocPageStrToStrNative = Pointer<Utf8> Function(Pointer<Void>, Int32, Pointer<Utf8>);
typedef _DocPageStrToStrDart = Pointer<Utf8> Function(Pointer<Void>, int, Pointer<Utf8>);
typedef _DocDocStrToStrNative = Pointer<Utf8> Function(Pointer<Void>, Pointer<Void>, Pointer<Utf8>);
typedef _DocDocStrToStrDart = Pointer<Utf8> Function(Pointer<Void>, Pointer<Void>, Pointer<Utf8>);
typedef _DocDocStrToBytesNative = NexPdfBytes Function(Pointer<Void>, Pointer<Void>, Pointer<Utf8>);
typedef _DocDocStrToBytesDart = NexPdfBytes Function(Pointer<Void>, Pointer<Void>, Pointer<Utf8>);
typedef _DocStrToBytesNative = NexPdfBytes Function(Pointer<Void>, Pointer<Utf8>);
typedef _DocStrToBytesDart = NexPdfBytes Function(Pointer<Void>, Pointer<Utf8>);
typedef _BufStrToBytesNative = NexPdfBytes Function(Pointer<Uint8>, Size, Pointer<Utf8>);
typedef _BufStrToBytesDart = NexPdfBytes Function(Pointer<Uint8>, int, Pointer<Utf8>);
typedef _BufBufToBytesNative = NexPdfBytes Function(Pointer<Uint8>, Size, Pointer<Uint8>, Size);
typedef _BufBufToBytesDart = NexPdfBytes Function(Pointer<Uint8>, int, Pointer<Uint8>, int);
typedef _BufStrToStrNative = Pointer<Utf8> Function(Pointer<Uint8>, Size, Pointer<Utf8>);
typedef _BufStrToStrDart = Pointer<Utf8> Function(Pointer<Uint8>, int, Pointer<Utf8>);
typedef _BufStr2ToDocNative = Pointer<Void> Function(Pointer<Uint8>, Size, Pointer<Utf8>, Pointer<Utf8>);
typedef _BufStr2ToDocDart = Pointer<Void> Function(Pointer<Uint8>, int, Pointer<Utf8>, Pointer<Utf8>);
typedef _Str3ToDocNative = Pointer<Void> Function(Pointer<Utf8>, Pointer<Utf8>, Pointer<Utf8>);
typedef _Str3ToDocDart = Pointer<Void> Function(Pointer<Utf8>, Pointer<Utf8>, Pointer<Utf8>);
typedef _ThreadPostNative = Int32 Function(Pointer<Void>, Size, Uint32, Uint16, Pointer<Utf8>, Pointer<Utf8>);
typedef _ThreadPostDart = int Function(Pointer<Void>, int, int, int, Pointer<Utf8>, Pointer<Utf8>);
typedef _ThreadReadNative = Pointer<Utf8> Function(Pointer<Void>, Size, Uint32, Uint16);
typedef _ThreadReadDart = Pointer<Utf8> Function(Pointer<Void>, int, int, int);
typedef _AddBarcodeNative = Int32 Function(Pointer<Void>, Size, Double, Double, Double, Double, Pointer<Utf8>, Pointer<Utf8>);
typedef _AddBarcodeDart = int Function(Pointer<Void>, int, double, double, double, double, Pointer<Utf8>, Pointer<Utf8>);
typedef _OcrLoadNative = Int32 Function(Pointer<Utf8>, Pointer<Uint8>, Size, Pointer<Utf8>);
typedef _OcrLoadDart = int Function(Pointer<Utf8>, Pointer<Uint8>, int, Pointer<Utf8>);
typedef _DocU64ToStrNative = Pointer<Utf8> Function(Pointer<Void>, Uint64);
typedef _DocU64ToStrDart = Pointer<Utf8> Function(Pointer<Void>, int);

/// Entry point: loads the engine, activates the license and opens documents.
///
/// ```dart
/// final sdk = NexPdfFlutter();
/// sdk.activateLicense(licenseXml, appId: 'com.acme.app');
/// final doc = sdk.open(await File(path).readAsBytes());
/// final png = doc.renderPagePng(0);
/// doc.dispose();
/// ```
class NexPdfFlutter {
  final DynamicLibrary _lib;
  // Every other C function (nexpdf_generated.dart).
  late final _gen = _Generated(_lib);
  late final _OpenBytesDart _openBytes;
  late final _OpenPasswordDart _openWithPassword;
  late final _PageCountDart _pageCount;
  late final _PageDimDart _pageWidth;
  late final _PageDimDart _pageHeight;
  late final _PageStringDart _pageView;
  late final _RenderPngDart _renderPng;
  late final _DocBytesDart _saveBytes;
  late final _DocStringDart _markdown;
  late final _DocQueryDart _search;
  late final _AskDart _ask;
  late final _ActivateDart _activate;
  late final _LastErrorDart _lastError;
  late final _FreeDart _free;
  late final _FreeStringDart _freeString;
  late final _FreeBytesDart _freeBytes;
  late final Finalizer<Pointer<Void>> _finalizer;

  /// The path the library was opened from with [NexPdfFlutter.fromPath], or null (the platform's default
  /// library, or one passed to the constructor). A [NexPdfWorker] reopens the library by it in its isolate.
  final String? libraryPath;

  /// Opens the engine from [path] (`libnexpdf_ffi.so`, `.dylib` or `nexpdf_ffi.dll`).
  NexPdfFlutter.fromPath(String path) : this._(DynamicLibrary.open(path), path);

  NexPdfFlutter([DynamicLibrary? library]) : this._(library ?? _defaultLibrary(), null);

  NexPdfFlutter._(DynamicLibrary library, this.libraryPath) : _lib = library {
    _openBytes = _lib.lookupFunction<_OpenBytesNative, _OpenBytesDart>('nexpdf_open_bytes');
    _openWithPassword = _lib.lookupFunction<_OpenPasswordNative, _OpenPasswordDart>('nexpdf_open_bytes_with_password');
    _pageCount = _lib.lookupFunction<_PageCountNative, _PageCountDart>('nexpdf_page_count');
    _pageWidth = _lib.lookupFunction<_PageDimNative, _PageDimDart>('nexpdf_page_width');
    _pageHeight = _lib.lookupFunction<_PageDimNative, _PageDimDart>('nexpdf_page_height');
    _pageView = _lib.lookupFunction<_PageStringNative, _PageStringDart>('nexpdf_page_view_json');
    _renderPng = _lib.lookupFunction<_RenderPngNative, _RenderPngDart>('nexpdf_render_page_png');
    _saveBytes = _lib.lookupFunction<_DocBytesNative, _DocBytesDart>('nexpdf_save_bytes');
    _markdown = _lib.lookupFunction<_DocStringNative, _DocStringDart>('nexpdf_extract_markdown');
    _search = _lib.lookupFunction<_DocQueryNative, _DocQueryDart>('nexpdf_search_json');
    _ask = _lib.lookupFunction<_AskNative, _AskDart>('nexpdf_ask_document');
    _activate = _lib.lookupFunction<_ActivateNative, _ActivateDart>('nexpdf_license_activate');
    _lastError = _lib.lookupFunction<_LastErrorNative, _LastErrorDart>('nexpdf_last_error');
    _free = _lib.lookupFunction<_FreeNative, _FreeDart>('nexpdf_free');
    _freeString = _lib.lookupFunction<_FreeStringNative, _FreeStringDart>('nexpdf_free_string');
    _freeBytes = _lib.lookupFunction<_FreeBytesNative, _FreeBytesDart>('nexpdf_free_bytes');
    _finalizer = Finalizer<Pointer<Void>>(_free);
  }

  static DynamicLibrary _defaultLibrary() {
    // iOS links NexPdfCore.xcframework statically into the app.
    if (Platform.isIOS) return DynamicLibrary.process();
    if (Platform.isMacOS) return DynamicLibrary.open('libnexpdf_ffi.dylib');
    if (Platform.isWindows) return DynamicLibrary.open('nexpdf_ffi.dll');
    return DynamicLibrary.open('libnexpdf_ffi.so');
  }

  /// The platform id licenses are issued for on this device.
  static String get platform => Platform.isIOS
      ? 'ios'
      : Platform.isAndroid
          ? 'android'
          : Platform.isMacOS
              ? 'macos'
              : Platform.isWindows
                  ? 'windows'
                  : 'linux';

  /// Activates a license (key or XML) for [appId] (bundle id / package name).
  /// Without a license the SDK is view-only and stamps a watermark.
  /// Returns 2 for a commercial license or 1 for a trial; throws [NexPdfException] otherwise.
  int activateLicense(String license, {required String appId, String? platform}) {
    final code = using((arena) => _activate(
          license.toNativeUtf8(allocator: arena),
          (platform ?? NexPdfFlutter.platform).toNativeUtf8(allocator: arena),
          appId.toNativeUtf8(allocator: arena),
        ));
    if (code < 1) throw NexPdfException(lastError() ?? 'license activation failed');
    return code;
  }

  /// The error message of the last failed call on this thread, if any.
  String? lastError() {
    final p = _lastError();
    if (p == nullptr) return null;
    try {
      return p.toDartString();
    } finally {
      _freeString(p);
    }
  }

  /// Opens a document from bytes: PDF, or JPEG/PNG/TIFF pictures (one page each).
  /// Pass [password] for encrypted PDFs. Throws [NexPdfException] when the file cannot be opened.
  NexPdfDocument open(Uint8List bytes, {String? password}) {
    if (bytes.isEmpty) throw const NexPdfException('empty document');
    final handle = using((arena) {
      final buf = arena<Uint8>(bytes.length);
      buf.asTypedList(bytes.length).setAll(0, bytes);
      return password == null
          ? _openBytes(buf, bytes.length)
          : _openWithPassword(buf, bytes.length, password.toNativeUtf8(allocator: arena));
    });
    if (handle == nullptr) throw NexPdfException(lastError() ?? 'could not open document');
    return NexPdfDocument._(this, handle);
  }

  /// Opens a document from a file path.
  Future<NexPdfDocument> openFile(String path, {String? password}) async =>
      open(await File(path).readAsBytes(), password: password);

  Uint8List _takeBytes(NexPdfBytes buf) {
    if (buf.ptr == nullptr || buf.len == 0) return Uint8List(0);
    final copy = Uint8List.fromList(buf.ptr.asTypedList(buf.len));
    _freeBytes(buf);
    return copy;
  }

  String? _takeString(Pointer<Utf8> p) {
    if (p == nullptr) return null;
    try {
      return p.toDartString();
    } finally {
      _freeString(p);
    }
  }

  // ── Helpers for the calls below ──────────────────────────────────────────────────────────

  static Pointer<Utf8> _cstr(Arena arena, String? s) => s == null ? nullptr : s.toNativeUtf8(allocator: arena);

  /// [value] as JSON (a String is passed as is), or NULL.
  static Pointer<Utf8> _cjson(Arena arena, Object? value) =>
      value == null ? nullptr : (value is String ? value : jsonEncode(value)).toNativeUtf8(allocator: arena);

  static Pointer<Uint8> _cbuf(Arena arena, Uint8List bytes) {
    final buf = arena<Uint8>(bytes.isEmpty ? 1 : bytes.length);
    if (bytes.isNotEmpty) buf.asTypedList(bytes.length).setAll(0, bytes);
    return buf;
  }

  NexPdfException _error(String what) => NexPdfException(lastError() ?? what);

  /// Decoded JSON from a returned C string; throws [NexPdfException] for NULL.
  Object? _json(Pointer<Utf8> p, String what) {
    final s = _takeString(p);
    if (s == null) throw _error(what);
    return jsonDecode(s);
  }

  Map<String, Object?> _jsonMap(Pointer<Utf8> p, String what) => _json(p, what) as Map<String, Object?>;
  List<Object?> _jsonList(Pointer<Utf8> p, String what) => _json(p, what) as List<Object?>;

  /// Returned bytes; throws [NexPdfException] when the engine returned none.
  Uint8List _bytes(NexPdfBytes b, String what) {
    final out = _takeBytes(b);
    if (out.isEmpty) throw _error(what);
    return out;
  }

  /// Throws [NexPdfException] when [code] is negative (the engine's error convention).
  int _count(int code, String what) {
    if (code < 0) throw _error(what);
    return code;
  }

  NexPdfDocument _doc(Pointer<Void> handle, String what) {
    if (handle == nullptr) throw _error(what);
    return NexPdfDocument._(this, handle);
  }

  // Looked up on first use, so an older engine without them still loads.
  late final _invoke = _lib.lookupFunction<_StrToStrNative, _StrToStrDart>('nexpdf_invoke');
  late final _templateDocxToPdf = _lib.lookupFunction<_BufStr2ToDocNative, _BufStr2ToDocDart>('nexpdf_template_docx_to_pdf');
  late final _templateDocxFill = _lib.lookupFunction<_BufStrToBytesNative, _BufStrToBytesDart>('nexpdf_template_docx_fill');
  late final _templateHtmlToPdf = _lib.lookupFunction<_Str3ToDocNative, _Str3ToDocDart>('nexpdf_template_html_to_pdf');
  late final _templateFillPdf = _lib.lookupFunction<_DocStr2ToIntNative, _DocStr2ToIntDart>('nexpdf_template_fill_pdf');
  late final _addDocumentTimestamp = _lib.lookupFunction<_DocStrToBytesNative, _DocStrToBytesDart>('nexpdf_add_document_timestamp');
  late final _addDocumentTimestampBytes = _lib.lookupFunction<_BufStrToBytesNative, _BufStrToBytesDart>('nexpdf_add_document_timestamp_bytes');
  late final _prepareDocumentTimestamp = _lib.lookupFunction<_DocStrToBytesNative, _DocStrToBytesDart>('nexpdf_prepare_document_timestamp');
  late final _documentTimestampRequest = _lib.lookupFunction<_BufStrToBytesNative, _BufStrToBytesDart>('nexpdf_document_timestamp_request');
  late final _completeDocumentTimestamp = _lib.lookupFunction<_BufBufToBytesNative, _BufBufToBytesDart>('nexpdf_complete_document_timestamp');
  late final _replyToAnnotation = _lib.lookupFunction<_ThreadPostNative, _ThreadPostDart>('nexpdf_reply_to_annotation');
  late final _annotationReplies = _lib.lookupFunction<_ThreadReadNative, _ThreadReadDart>('nexpdf_annotation_replies_json');
  late final _setAnnotationState = _lib.lookupFunction<_ThreadPostNative, _ThreadPostDart>('nexpdf_set_annotation_state');
  late final _extractTables = _lib.lookupFunction<_DocPageStrToStrNative, _DocPageStrToStrDart>('nexpdf_extract_tables_json');
  late final _extractKeyValues = _lib.lookupFunction<_DocQueryNative, _DocQueryDart>('nexpdf_extract_key_values_json');
  late final _extractionPrompt = _lib.lookupFunction<_DocStr2ToStrNative, _DocStr2ToStrDart>('nexpdf_extraction_prompt_json');
  late final _extractionValidate = _lib.lookupFunction<_DocStr2ToStrNative, _DocStr2ToStrDart>('nexpdf_extraction_validate_json');
  late final _classifyDocument = _lib.lookupFunction<_DocQueryNative, _DocQueryDart>('nexpdf_classify_document_json');
  late final _xfaInfo = _lib.lookupFunction<_DocStringNative, _DocStringDart>('nexpdf_xfa_info_json');
  late final _xfaExportData = _lib.lookupFunction<_DocQueryNative, _DocQueryDart>('nexpdf_xfa_export_data');
  late final _xfaImportData = _lib.lookupFunction<_DocStr2ToIntNative, _DocStr2ToIntDart>('nexpdf_xfa_import_data');
  late final _xfaToAcroform = _lib.lookupFunction<_DocToIntNative, _DocToIntDart>('nexpdf_xfa_to_acroform');
  late final _xfaFlatten = _lib.lookupFunction<_DocToIntNative, _DocToIntDart>('nexpdf_xfa_flatten');
  late final _xfaRemove = _lib.lookupFunction<_DocToIntNative, _DocToIntDart>('nexpdf_xfa_remove');
  late final _compareText = _lib.lookupFunction<_DocDocStrToStrNative, _DocDocStrToStrDart>('nexpdf_compare_text_json');
  late final _compareAnnotate = _lib.lookupFunction<_DocDocStrToBytesNative, _DocDocStrToBytesDart>('nexpdf_compare_annotate');
  late final _readBarcodes = _lib.lookupFunction<_DocPageStrToStrNative, _DocPageStrToStrDart>('nexpdf_read_barcodes_json');
  late final _readBarcodesImage = _lib.lookupFunction<_BufStrToStrNative, _BufStrToStrDart>('nexpdf_read_barcodes_image_json');
  late final _addBarcode = _lib.lookupFunction<_AddBarcodeNative, _AddBarcodeDart>('nexpdf_add_barcode');
  late final _ocrLoadModel = _lib.lookupFunction<_OcrLoadNative, _OcrLoadDart>('nexpdf_ocr_load_model');
  late final _ocrModels = _lib.lookupFunction<_VoidToStrNative, _VoidToStrDart>('nexpdf_ocr_models_json');
  late final _ocrUnloadModels = _lib.lookupFunction<_StrToIntNative, _StrToIntDart>('nexpdf_ocr_unload_models');
  late final _validatePdfa = _lib.lookupFunction<_DocQueryNative, _DocQueryDart>('nexpdf_validate_pdfa_json');
  late final _validatePdfua = _lib.lookupFunction<_DocStringNative, _DocStringDart>('nexpdf_validate_pdfua_json');
  late final _convertPdfaLevel = _lib.lookupFunction<_DocStrToIntNative, _DocStrToIntDart>('nexpdf_convert_pdfa_level');
  late final _syncExport = _lib.lookupFunction<_DocU64ToStrNative, _DocU64ToStrDart>('nexpdf_sync_export_json');
  late final _syncExportLocal = _lib.lookupFunction<_DocU64ToStrNative, _DocU64ToStrDart>('nexpdf_sync_export_local_json');
  late final _syncApply = _lib.lookupFunction<_DocQueryNative, _DocQueryDart>('nexpdf_sync_apply_json');
  late final _syncSnapshot = _lib.lookupFunction<_DocStringNative, _DocStringDart>('nexpdf_sync_snapshot_json');
  late final _syncSetClientId = _lib.lookupFunction<_DocStrToIntNative, _DocStrToIntDart>('nexpdf_sync_set_client_id');

  /// Any C function by name, through `nexpdf_invoke`: `invoke('to_xlsx', [h])`. [name] is the C
  /// name with or without the `nexpdf_` prefix; arguments follow the C signature without the
  /// length parameters. Bytes ([Uint8List]) go as base64, `null` is NULL, booleans count as 1 / 0.
  ///
  /// Documents here are invoke handles (ints) returned by invoke calls such as
  /// `invoke('open_bytes', [bytes])`, not [NexPdfDocument] objects; free them with
  /// `invoke('close', [h])`. Returns the result as decoded JSON: strings for C strings (JSON
  /// results stay text: `jsonDecode` them), base64 strings for bytes, ints for integers and
  /// handles. Throws [NexPdfException] with the engine's error when the call fails.
  Object? invoke(String name, [List<Object?> args = const []]) {
    final request = jsonEncode({
      'fn': name,
      'args': [
        for (final a in args)
          if (a is Uint8List)
            base64Encode(a)
          else if (a is NexPdfDocument)
            throw ArgumentError('invoke takes invoke handles (ints), not NexPdfDocument; use the typed methods')
          else
            a,
      ],
    });
    final reply = using((arena) => _takeString(_invoke(request.toNativeUtf8(allocator: arena))));
    if (reply == null) throw const NexPdfException('invoke returned nothing');
    final map = jsonDecode(reply) as Map<String, Object?>;
    if (map['ok'] != true) throw NexPdfException(map['error'] as String? ?? 'call failed');
    return map['result'];
  }

  // ── Templates (module: conversion) ────────────────────────────────────────────────────────
  // {{customer.name}}, {{total | currency:"EUR"}}, {{#each items}}…{{/each}}, {{#if paid}}…{{/if}},
  // {{% logo}}. options: {"strict":false,"locale":"en","flatten":false,"fields":true,"text":true}.

  /// Fills a Word template with [data] and converts it to PDF.
  NexPdfDocument templateDocxToPdf(Uint8List template, Object? data, {Map<String, Object?>? options}) =>
      _doc(using((a) => _templateDocxToPdf(_cbuf(a, template), template.length, _cjson(a, data), _cjson(a, options))),
          'could not fill the Word template');

  /// Fills a Word template with [data]; the new .docx.
  Uint8List templateDocxFill(Uint8List template, Object? data) =>
      _bytes(using((a) => _templateDocxFill(_cbuf(a, template), template.length, _cjson(a, data))), 'could not fill the Word template');

  /// Fills an HTML template with [data] (values escaped, `{{{raw}}}` not) and lays it out as a PDF.
  NexPdfDocument templateHtmlToPdf(String html, Object? data, {Map<String, Object?>? options}) =>
      _doc(using((a) => _templateHtmlToPdf(_cstr(a, html), _cjson(a, data), _cjson(a, options))), 'could not fill the HTML template');

  // ── Document time-stamps from your own TSA / HSM (module: signatures) ─────────────────────

  /// Adds a document time-stamp to the bytes of a PDF (e.g. a file just signed).
  /// options: {"tsa_url" (required),"hash","field","reserved","ltv"}.
  Uint8List addDocumentTimestampBytes(Uint8List pdf, Map<String, Object?> options) =>
      _bytes(using((a) => _addDocumentTimestampBytes(_cbuf(a, pdf), pdf.length, _cjson(a, options))), 'could not time-stamp the document');

  /// Step 2: the DER TimeStampReq to POST as `application/timestamp-query` ([hash] null = SHA-256).
  Uint8List documentTimestampRequest(Uint8List prepared, {String? hash}) =>
      _bytes(using((a) => _documentTimestampRequest(_cbuf(a, prepared), prepared.length, _cstr(a, hash))), 'could not build the time-stamp request');

  /// Step 3: the time-stamped PDF; [token] is the DER TimeStampResp or TimeStampToken.
  Uint8List completeDocumentTimestamp(Uint8List prepared, Uint8List token) => _bytes(
      using((a) => _completeDocumentTimestamp(_cbuf(a, prepared), prepared.length, _cbuf(a, token), token.length)),
      'could not complete the time-stamp');

  // ── Extraction without a document, barcodes in pictures, OCR models ───────────────────────

  /// Validates a language model's [answer] against [schema] without grounding it on pages
  /// (see [NexPdfDocument.validateExtraction]).
  Map<String, Object?> validateExtraction(Object schema, String answer) =>
      _jsonMap(using((a) => _extractionValidate(nullptr, _cjson(a, schema), _cstr(a, answer))), 'could not validate the answer');

  /// Barcodes in a PNG or JPEG picture (module: conversion); rect and points in pixels.
  List<Object?> readBarcodesImage(Uint8List image, {Map<String, Object?>? options}) =>
      _jsonList(using((a) => _readBarcodesImage(_cbuf(a, image), image.length, _cjson(a, options))), 'could not read barcodes');

  /// Loads an ONNX OCR model (module: ocr). options: {"kind":"detection"|"recognition",
  /// "languages":"ar+fa","name",…}; recognition models need their [dictionary].
  void ocrLoadModel(Map<String, Object?> options, Uint8List model, {String? dictionary}) {
    final ok = using((a) => _ocrLoadModel(_cjson(a, options), _cbuf(a, model), model.length, _cstr(a, dictionary)));
    if (ok != 1) throw _error('could not load the OCR model');
  }

  /// The loaded OCR models: [{"kind","name","languages","symbols","size"}].
  List<Object?> ocrModels() => _jsonList(_ocrModels(), 'could not list the OCR models');

  /// Unloads the models of any of [languages] ("ar+fa"); null unloads all. The number removed.
  int ocrUnloadModels([String? languages]) =>
      _count(using((a) => _ocrUnloadModels(_cstr(a, languages))), 'could not unload the OCR models');

  // Raw-handle API, kept for code written against 0.1.0.
  int pageCount(Pointer<Void> doc) => _pageCount(doc);
  Uint8List renderPagePng(Pointer<Void> doc, int pageIndex, {double dpi = 150.0}) =>
      _takeBytes(_renderPng(doc, pageIndex, dpi));
  void disposeDocument(Pointer<Void> doc) => _free(doc);
}

/// How a page is displayed (crop box clipped to the media box, /Rotate, /UserUnit) and the
/// transform between PDF user space and the displayed page.
///
/// [toView] maps a PDF point to display coordinates (origin at the top-left of the page as shown,
/// y down) at [scale] pixels per point; [toPdf] is its inverse, e.g. to turn a tap into PDF
/// coordinates. Rects in PDF space are `(llx, lly, urx, ury)`.
class NexPdfPageView {
  /// Displayed size in points, after rotation and the user unit.
  final double width, height;
  final int rotation;
  final double userUnit;
  /// The crop box, in PDF user space.
  final (double, double, double, double) crop;
  /// PDF user space to display points: x' = a·x + c·y + e, y' = b·x + d·y + f.
  final List<double> toDisplay;

  const NexPdfPageView({required this.width, required this.height, this.rotation = 0, this.userUnit = 1, required this.crop, required this.toDisplay});

  /// An unrotated page of [width] × [height] points with its origin at 0,0.
  factory NexPdfPageView.plain(double width, double height) =>
      NexPdfPageView(width: width, height: height, crop: (0, 0, width, height), toDisplay: [1, 0, 0, -1, 0, height]);

  factory NexPdfPageView.fromJson(Map<String, Object?> j) {
    List<double> nums(String k) => (j[k] as List).map((v) => (v as num).toDouble()).toList();
    final c = nums('crop');
    return NexPdfPageView(
      width: (j['width'] as num).toDouble(),
      height: (j['height'] as num).toDouble(),
      rotation: (j['rotation'] as num?)?.toInt() ?? 0,
      userUnit: (j['user_unit'] as num?)?.toDouble() ?? 1,
      crop: (c[0], c[1], c[2], c[3]),
      toDisplay: nums('to_display'),
    );
  }

  double get _det => toDisplay[0] * toDisplay[3] - toDisplay[1] * toDisplay[2];

  /// PDF point to display pixels at [scale] pixels per point.
  (double, double) toView(double x, double y, [double scale = 1]) {
    final m = toDisplay;
    return ((m[0] * x + m[2] * y + m[4]) * scale, (m[1] * x + m[3] * y + m[5]) * scale);
  }

  /// Display pixels at [scale] pixels per point to a PDF point.
  (double, double) toPdf(double vx, double vy, [double scale = 1]) {
    final m = toDisplay;
    final x = vx / scale - m[4], y = vy / scale - m[5];
    return ((m[3] * x - m[2] * y) / _det, (m[0] * y - m[1] * x) / _det);
  }

  /// A displacement on screen (pixels) as a displacement in PDF space.
  (double, double) deltaToPdf(double dx, double dy, [double scale = 1]) {
    final m = toDisplay;
    return ((m[3] * dx - m[2] * dy) / (_det * scale), (m[0] * dy - m[1] * dx) / (_det * scale));
  }

  /// PDF rect to the display rect `(left, top, right, bottom)` in pixels.
  (double, double, double, double) rectToView(double llx, double lly, double urx, double ury, [double scale = 1]) {
    final (ax, ay) = toView(llx, lly, scale);
    final (bx, by) = toView(urx, ury, scale);
    return (ax < bx ? ax : bx, ay < by ? ay : by, ax > bx ? ax : bx, ay > by ? ay : by);
  }

  /// Display rect (any two corners, pixels) to PDF `(llx, lly, urx, ury)`.
  (double, double, double, double) rectToPdf(double x1, double y1, double x2, double y2, [double scale = 1]) {
    final (ax, ay) = toPdf(x1, y1, scale);
    final (bx, by) = toPdf(x2, y2, scale);
    return (ax < bx ? ax : bx, ay < by ? ay : by, ax > bx ? ax : bx, ay > by ? ay : by);
  }
}

/// A search match: the page, the line it is on and its box in PDF user space (map it onto the
/// displayed page with [NexPdfDocument.pageView]).
class NexPdfSearchHit {
  final int page;
  final String context;
  final double llx, lly, urx, ury;
  const NexPdfSearchHit({required this.page, required this.context, required this.llx, required this.lly, required this.urx, required this.ury});

  factory NexPdfSearchHit._fromJson(Map<String, Object?> j) {
    double n(String k) => (j[k] as num?)?.toDouble() ?? 0;
    return NexPdfSearchHit(page: (j['page'] as num).toInt(), context: j['context'] as String? ?? '', llx: n('llx'), lly: n('lly'), urx: n('urx'), ury: n('ury'));
  }

  @override
  String toString() => 'NexPdfSearchHit(page: $page, "$context")';
}

/// An open document. Call [dispose] when done (a finalizer frees it otherwise).
class NexPdfDocument {
  final NexPdfFlutter _sdk;
  Pointer<Void> _handle;
  final bool _owned;

  NexPdfDocument._(this._sdk, this._handle) : _owned = true {
    _sdk._finalizer.attach(this, _handle, detach: this);
  }

  /// A view of a document another isolate owns (see [NexPdfWorker]): never freed from here.
  NexPdfDocument._borrowed(this._sdk, this._handle) : _owned = false;

  /// The native handle, for calls not wrapped here (see nexpdf.h).
  Pointer<Void> get handle {
    if (_handle == nullptr) throw StateError('document was disposed');
    return _handle;
  }

  bool get isDisposed => _handle == nullptr;

  int get pageCount => _sdk._pageCount(handle);

  /// Displayed page size in points: the crop box (clipped to the media box), after /Rotate and
  /// /UserUnit. Use [pageView] to place PDF coordinates on it.
  ({double width, double height}) pageSize(int pageIndex) =>
      (width: _sdk._pageWidth(handle, pageIndex), height: _sdk._pageHeight(handle, pageIndex));

  /// How [pageIndex] is displayed and the transform between PDF and display coordinates.
  NexPdfPageView pageView(int pageIndex) {
    final json = _sdk._takeString(_sdk._pageView(handle, pageIndex));
    if (json == null || json.isEmpty) {
      final s = pageSize(pageIndex);
      return NexPdfPageView.plain(s.width, s.height);
    }
    return NexPdfPageView.fromJson(jsonDecode(json) as Map<String, Object?>);
  }

  /// Renders a page to PNG at [dpi].
  Uint8List renderPagePng(int pageIndex, {double dpi = 150.0}) {
    final png = _sdk._takeBytes(_sdk._renderPng(handle, pageIndex, dpi));
    if (png.isEmpty) throw NexPdfException(_sdk.lastError() ?? 'could not render page $pageIndex');
    return png;
  }

  /// The document, with all changes, as PDF bytes.
  Uint8List save() {
    final bytes = _sdk._takeBytes(_sdk._saveBytes(handle));
    if (bytes.isEmpty) throw NexPdfException(_sdk.lastError() ?? 'could not save document');
    return bytes;
  }

  /// The text as Markdown (headings, lists, tables), ready for search or a language model.
  String toMarkdown() => _sdk._takeString(_sdk._markdown(handle)) ?? '';

  /// Finds [query] (case-insensitive) in reading order.
  List<NexPdfSearchHit> search(String query) {
    if (query.trim().isEmpty) return const [];
    final json = using((arena) => _sdk._takeString(_sdk._search(handle, query.toNativeUtf8(allocator: arena))));
    if (json == null || json.isEmpty) return const [];
    return (jsonDecode(json) as List).cast<Map<String, Object?>>().map(NexPdfSearchHit._fromJson).toList();
  }

  /// Document assistant retrieval, offline: the [k] most relevant passages and a page-tagged
  /// context of at most [maxChars] characters to send to a language model.
  Map<String, Object?> ask(String question, {int k = 5, int maxChars = 0}) {
    final json = using((arena) => _sdk._takeString(_sdk._ask(handle, question.toNativeUtf8(allocator: arena), k, maxChars)));
    if (json == null) throw NexPdfException(_sdk.lastError() ?? 'assistant unavailable');
    return jsonDecode(json) as Map<String, Object?>;
  }

  // ── NexPDF 1.1. Failures throw [NexPdfException] with the engine's error (e.g. a module the
  // license lacks). JSON results come back decoded. ────────────────────────────────────────

  /// Fills form fields (by name, dotted names follow [data]) and `{{…}}` placeholders in the page
  /// text in place (module: conversion). The number of fields and lines filled.
  int fillTemplate(Object? data, {Map<String, Object?>? options}) =>
      _sdk._count(using((a) => _sdk._templateFillPdf(handle, NexPdfFlutter._cjson(a, data), NexPdfFlutter._cjson(a, options))),
          'could not fill the template');

  /// This document with a PAdES document time-stamp from a TSA (module: signatures).
  /// options: {"tsa_url" (required),"hash","field","reserved","ltv"}.
  Uint8List addDocumentTimestamp(Map<String, Object?> options) =>
      _sdk._bytes(using((a) => _sdk._addDocumentTimestamp(handle, NexPdfFlutter._cjson(a, options))), 'could not time-stamp the document');

  /// Own TSA / HSM, step 1: a PDF with an empty time-stamp; then
  /// [NexPdfFlutter.documentTimestampRequest] and [NexPdfFlutter.completeDocumentTimestamp].
  Uint8List prepareDocumentTimestamp({Map<String, Object?>? options}) =>
      _sdk._bytes(using((a) => _sdk._prepareDocumentTimestamp(handle, NexPdfFlutter._cjson(a, options))), 'could not prepare the time-stamp');

  /// Replies to annotation [num] / [gen] on [pageIndex] (module: annotations); the reply's object number.
  int replyToAnnotation(int pageIndex, int num, int gen, {required String author, required String text}) {
    final r = using((a) => _sdk._replyToAnnotation(handle, pageIndex, num, gen, NexPdfFlutter._cstr(a, author), NexPdfFlutter._cstr(a, text)));
    if (r <= 0) throw _sdk._error('could not add the reply');
    return r;
  }

  /// The thread under an annotation, oldest first:
  /// [{"num","gen","in_reply_to","author","date","text","state","state_model"}].
  List<Object?> annotationReplies(int pageIndex, int num, int gen) =>
      _sdk._jsonList(_sdk._annotationReplies(handle, pageIndex, num, gen), 'could not read the replies');

  /// Sets a reviewer [state]: "Accepted", "Rejected", "Cancelled", "Completed", "None", "Marked"
  /// or "Unmarked". The state reply's object number.
  int setAnnotationState(int pageIndex, int num, int gen, {required String author, required String state}) {
    final r = using((a) => _sdk._setAnnotationState(handle, pageIndex, num, gen, NexPdfFlutter._cstr(a, author), NexPdfFlutter._cstr(a, state)));
    if (r <= 0) throw _sdk._error('could not set the state');
    return r;
  }

  /// Tables of [pageIndex] (every page when null; module: conversion): {"tables":[{"page","bbox",
  /// "kind","n_rows","n_cols","rows","csv","markdown"}]}.
  Map<String, Object?> extractTables({int? pageIndex, Map<String, Object?>? options}) =>
      _sdk._jsonMap(using((a) => _sdk._extractTables(handle, pageIndex ?? -1, NexPdfFlutter._cjson(a, options))), 'could not extract tables');

  /// Label / value pairs and typed entities: {"pairs":[…],"entities":[…]}.
  Map<String, Object?> extractKeyValues({Map<String, Object?>? options}) =>
      _sdk._jsonMap(using((a) => _sdk._extractKeyValues(handle, NexPdfFlutter._cjson(a, options))), 'could not extract key-values');

  /// A prompt for extracting [schema] with a language model: {"system","prompt","response_schema",…}.
  Map<String, Object?> extractionPrompt(Object schema, {Map<String, Object?>? options}) => _sdk._jsonMap(
      using((a) => _sdk._extractionPrompt(handle, NexPdfFlutter._cjson(a, schema), NexPdfFlutter._cjson(a, options))),
      'could not build the extraction prompt');

  /// Validates and coerces a model's [answer] against [schema], grounding values on these pages:
  /// {"valid","value","errors","warnings","fields"}.
  Map<String, Object?> validateExtraction(Object schema, String answer) => _sdk._jsonMap(
      using((a) => _sdk._extractionValidate(handle, NexPdfFlutter._cjson(a, schema), NexPdfFlutter._cstr(a, answer))),
      'could not validate the answer');

  /// Classifies the document into one of [labels] (strings or {"label","keywords","description"}).
  Map<String, Object?> classify(List<Object> labels) =>
      _sdk._jsonMap(using((a) => _sdk._classifyDocument(handle, NexPdfFlutter._cjson(a, labels))), 'could not classify the document');

  /// XFA summary (module: forms): {"has_xfa","dynamic","field_count",…}.
  Map<String, Object?> xfaInfo() => _sdk._jsonMap(_sdk._xfaInfo(handle), 'could not read XFA');

  /// The XFA data as XML ([format] "xml") or flat JSON text ("json").
  String xfaExportData({String format = 'xml'}) {
    final s = using((a) => _sdk._takeString(_sdk._xfaExportData(handle, NexPdfFlutter._cstr(a, format))));
    if (s == null) throw _sdk._error('the document has no XFA data');
    return s;
  }

  /// Imports XFA data (XML replaces it; JSON sets the given values). The number of values imported.
  int xfaImportData(String data, {String format = 'xml'}) => _sdk._count(
      using((a) => _sdk._xfaImportData(handle, NexPdfFlutter._cstr(a, data), NexPdfFlutter._cstr(a, format))), 'could not import XFA data');

  /// Converts to a plain AcroForm PDF; the number of AcroForm fields.
  int xfaToAcroform() => _sdk._count(_sdk._xfaToAcroform(handle), 'could not convert XFA');

  /// Converts and flattens the XFA form; the number of flattened widgets.
  int xfaFlatten() => _sdk._count(_sdk._xfaFlatten(handle), 'could not flatten XFA');

  /// Removes XFA, keeping the AcroForm; false when there was none.
  bool xfaRemove() => _sdk._count(_sdk._xfaRemove(handle), 'could not remove XFA') == 1;

  /// Word-level changes from this (old) document to [newer] (module: viewer):
  /// {"pages_old","pages_new","summary","changes":[…]}.
  Map<String, Object?> compareText(NexPdfDocument newer, {Map<String, Object?>? options}) =>
      _sdk._jsonMap(using((a) => _sdk._compareText(handle, newer.handle, NexPdfFlutter._cjson(a, options))), 'could not compare');

  /// The comparison as a PDF with highlights (deleted red, inserted green, moved blue); open it with
  /// [NexPdfFlutter.open]. options as for [compareText] plus "output", "author", colours.
  Uint8List compareAnnotate(NexPdfDocument newer, {Map<String, Object?>? options}) =>
      _sdk._bytes(using((a) => _sdk._compareAnnotate(handle, newer.handle, NexPdfFlutter._cjson(a, options))), 'could not compare');

  /// Reads the barcodes on [pageIndex] (every page when null; module: conversion):
  /// [{"format","text","bytes_base64","page","rect","points"}] in PDF points.
  List<Object?> readBarcodes({int? pageIndex, Map<String, Object?>? options}) =>
      _sdk._jsonList(using((a) => _sdk._readBarcodes(handle, pageIndex ?? -1, NexPdfFlutter._cjson(a, options))), 'could not read barcodes');

  /// Draws [text] as a vector barcode ("qr_code", "data_matrix", "code_128", "ean_13", …) into the
  /// rectangle in PDF points (module: editor).
  void addBarcode(int pageIndex, (double, double, double, double) rect, {required String format, required String text}) {
    final (llx, lly, urx, ury) = rect;
    final ok = using((a) => _sdk._addBarcode(handle, pageIndex, llx, lly, urx, ury, NexPdfFlutter._cstr(a, format), NexPdfFlutter._cstr(a, text)));
    if (ok != 1) throw _sdk._error('could not add the barcode');
  }

  /// PDF/A validation ([level] "1b" … "4f"; null = the declared level, else 2b; module: standards):
  /// {"compliant","level","failures":[{"clause","message","page","object"}]}.
  Map<String, Object?> validatePdfa({String? level}) =>
      _sdk._jsonMap(using((a) => _sdk._validatePdfa(handle, NexPdfFlutter._cstr(a, level))), 'could not validate');

  /// PDF/UA validation, same shape as [validatePdfa].
  Map<String, Object?> validatePdfua() => _sdk._jsonMap(_sdk._validatePdfua(handle), 'could not validate');

  /// Converts to a PDF/A [level] (null = 2b). True when the result validates; otherwise false and
  /// [NexPdfFlutter.lastError] lists the clauses still failed (the fixes made are kept).
  bool convertPdfaLevel({String? level}) => using((a) => _sdk._convertPdfaLevel(handle, NexPdfFlutter._cstr(a, level))) == 1;

  /// NexPDF Sync (module: annotations): changes from any client above [sinceVersion].
  Map<String, Object?> syncExport({int sinceVersion = 0}) => _sdk._jsonMap(_sdk._syncExport(handle, sinceVersion), 'could not export changes');

  /// Only this copy's own changes above [sinceVersion] (what a client pushes); pass the returned
  /// "clock" next time.
  Map<String, Object?> syncExportLocal({int sinceVersion = 0}) =>
      _sdk._jsonMap(_sdk._syncExportLocal(handle, sinceVersion), 'could not export changes');

  /// Applies remote changes (last writer wins): {"ok","clock","applied","ignored","conflicts","errors"}.
  /// [changes] is the JSON text or the decoded map.
  Map<String, Object?> syncApply(Object changes) =>
      _sdk._jsonMap(using((a) => _sdk._syncApply(handle, NexPdfFlutter._cjson(a, changes))), 'could not apply changes');

  /// Every record with its version, tombstones included.
  Map<String, Object?> syncSnapshot() => _sdk._jsonMap(_sdk._syncSnapshot(handle), 'could not read the snapshot');

  /// The client id ([A-Za-z0-9-_.:@], 1-64) this copy versions its changes under.
  void syncSetClientId(String clientId) {
    final ok = using((a) => _sdk._syncSetClientId(handle, NexPdfFlutter._cstr(a, clientId)));
    if (ok != 1) throw _sdk._error('could not set the client id');
  }

  /// Frees the native document. Further calls throw [StateError].
  void dispose() {
    if (_handle == nullptr) return;
    if (_owned) {
      _sdk._finalizer.detach(this);
      _sdk._free(_handle);
    }
    _handle = nullptr;
  }
}
