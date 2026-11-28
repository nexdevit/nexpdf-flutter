import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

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

  NexPdfFlutter([DynamicLibrary? library]) : _lib = library ?? _defaultLibrary() {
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

  NexPdfDocument._(this._sdk, this._handle) {
    _sdk._finalizer.attach(this, _handle, detach: this);
  }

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

  /// Frees the native document. Further calls throw [StateError].
  void dispose() {
    if (_handle == nullptr) return;
    _sdk._finalizer.detach(this);
    _sdk._free(_handle);
    _handle = nullptr;
  }
}
