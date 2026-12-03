import 'dart:async';
import 'dart:collection';
import 'dart:isolate';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'nexpdf.dart';
import 'nexpdf_form_overlay.dart';
import 'nexpdf_signature_dialog.dart';
import 'nexpdf_ui_config.dart';

export 'nexpdf_form_overlay.dart';
export 'nexpdf_signature_dialog.dart';

/// A reader event: the same names and fields as the web viewer and the native readers.
typedef NexPdfEventCallback = void Function(String type, Map<String, Object?> data);

/// Reads the edited document out of a [NexPdfViewerWidget] and tells when it is safe to dispose it.
///
/// While the widget is mounted, every engine call for its document runs on the widget's background
/// isolate, so do not call methods of the document from the UI isolate meanwhile: use [save] here.
/// After removing the widget, `await controller.released` before `document.dispose()`.
class NexPdfViewerController {
  _NexPdfViewerWidgetState? _state;
  final Completer<void> _released = Completer<void>();

  /// True once the user changed the document in the viewer (an annotation, a form field, a page).
  bool get modified => _state?._modified ?? _wasModified;
  bool _wasModified = false;

  /// The document with the user's edits, as PDF bytes (the engine call runs off the UI isolate).
  Future<Uint8List> save() {
    final s = _state;
    if (s == null) throw StateError('the viewer is not mounted');
    return s._call<Uint8List>('save');
  }

  /// Completes when the viewer's background isolate has exited, i.e. when the document can be disposed.
  Future<void> get released => _released.future;
}

/// Pure-Flutter PDF viewer (iOS, Android, desktop) over dart:ffi, customised with the shared
/// [NexPdfUIConfig]. For the complete native reader screen use `NexPdfReader.open`.
///
/// Rendering and every other engine call for [document] run on a background isolate (pages show a
/// placeholder until their image arrives, requests for pages that scrolled away are cancelled, and
/// rendered pages are kept in a small LRU cache). The tools of the Annotations mode (markup, shapes,
/// ink, lines, notes, free text, stamps, signature and picture stamps, eraser), the Content mode's
/// Add text and the page actions of the Docs Editor edit [document] in place; read the result with
/// [NexPdfViewerController.save].
class NexPdfViewerWidget extends StatefulWidget {
  /// The document to show (from [NexPdfFlutter.open]); the widget does not dispose it.
  final NexPdfDocument document;
  final NexPdfUIConfig config;
  final NexPdfEventCallback? onEvent;

  /// Fill AcroForm fields on the page (text, check boxes, radio buttons, choices) and add a
  /// drawn, typed or imported picture to signature fields. Off when false or when the
  /// configuration is read-only (`modeConfig.readOnly`).
  final bool formEditing;

  /// Supplies image bytes for the Image tab of the "Add signature" dialog (picking files needs a
  /// plugin such as image_picker or file_picker); without it the tab is hidden.
  final NexPdfSignatureImagePicker? signatureImagePicker;

  /// The Type tab's font family; defaults to a script font that ships with the platform.
  final String? signatureFontFamily;

  /// Reads the edited document and reports when the viewer has released [document].
  final NexPdfViewerController? controller;

  const NexPdfViewerWidget({
    super.key,
    required this.document,
    this.config = const NexPdfUIConfig(),
    this.onEvent,
    this.formEditing = true,
    this.signatureImagePicker,
    this.signatureFontFamily,
    this.controller,
  });

  @override
  State<NexPdfViewerWidget> createState() => _NexPdfViewerWidgetState();
}

/// How a tool's drag is read: a rectangle, a free stroke, a straight line or a single tap.
enum _Gesture { box, ink, line, tap }

/// What an annotation tool does: the engine's annotation kind, its gesture, colour, opacity and stroke
/// width, and the size (display points) of the box a plain tap makes.
class _ToolSpec {
  final _Gesture gesture;
  final String kind;
  final String color;
  final double opacity;
  final double width;
  final (double, double) tapSize;

  /// Asks for text first (note, free text, callout), or for a stamp label.
  final bool askText;
  const _ToolSpec(this.gesture, this.kind, {this.color = '#E5484D', this.opacity = 1, this.width = 2, this.tapSize = (140, 28), this.askText = false});
}

/// A finished gesture on a page layer, in the layer's pixels.
class _Drawn {
  final Size size;
  final List<Offset> points;
  final bool tap;
  const _Drawn(this.size, this.points, this.tap);
}

/// One requested render: shared by every tile that wants the same page at the same size.
class _Req {
  final int id;
  final Future<Uint8List?> future;
  int refs = 0;
  bool prefetch = false;
  _Req(this.id, this.future);
}

/// Renders pages on the worker isolate with de-duplicated, cancellable requests and an LRU cache.
class _PageRenderer {
  final Future<NexPdfWorker> _worker;
  /// Pages kept rendered (the current, its neighbours and recently seen ones).
  static const capacity = 24;
  _PageRenderer(this._worker);

  /// Bumped when the document changes: results of an older epoch are never shown again.
  int epoch = 0;
  final LinkedHashMap<(int, int, int), Uint8List> _lru = LinkedHashMap();
  final Map<(int, int, int), _Req> _inflight = {};
  bool _disposed = false;

  (int, int, int) _key(int page, int dpi) => (page, dpi, epoch);

  /// The cached image, marked as most recently used.
  Uint8List? peek(int page, int dpi) {
    final k = _key(page, dpi);
    final v = _lru.remove(k);
    if (v != null) _lru[k] = v;
    return v;
  }

  /// Asks for a page image; call [release] with the same arguments when the tile goes away.
  Future<Uint8List?> acquire(int page, int dpi) {
    final cached = peek(page, dpi);
    if (cached != null) return Future.value(cached);
    final req = _start(page, dpi);
    req.refs++;
    return req.future;
  }

  void release(int page, int dpi, int forEpoch) {
    final k = (page, dpi, forEpoch);
    final req = _inflight[k];
    if (req == null) return;
    if (req.refs > 0) req.refs--;
    _maybeCancel(k, req);
  }

  /// Renders [wanted] ahead of need and cancels earlier look-aheads that are no longer wanted.
  void setPrefetch(Set<(int, int)> wanted) {
    for (final e in _inflight.entries.toList()) {
      if (e.value.prefetch && !wanted.contains((e.key.$1, e.key.$2))) {
        e.value.prefetch = false;
        _maybeCancel(e.key, e.value);
      }
    }
    for (final (page, dpi) in wanted) {
      if (peek(page, dpi) != null) continue;
      final req = _start(page, dpi);
      req.prefetch = true;
      req.future.catchError((Object _) => null);
    }
  }

  _Req _start(int page, int dpi) {
    final k = _key(page, dpi);
    final existing = _inflight[k];
    if (existing != null) return existing;
    final id = _nextId++;
    final future = _run(k, id);
    final req = _Req(id, future);
    _inflight[k] = req;
    return req;
  }

  int _nextId = 1 << 20; // request ids of the renderer, apart from those of the widget's own calls

  Future<Uint8List?> _run((int, int, int) k, int id) async {
    try {
      final w = await _worker;
      if (_disposed) return null;
      final png = await w.call<Uint8List>('render', [k.$1, k.$2], id);
      if (!_disposed && k.$3 == epoch) {
        _lru[k] = png;
        while (_lru.length > capacity) {
          _lru.remove(_lru.keys.first);
        }
      }
      return png;
    } on NexPdfCancelled {
      return null;
    } finally {
      _inflight.remove(k);
    }
  }

  void _maybeCancel((int, int, int) k, _Req req) {
    if (req.refs > 0 || req.prefetch) return;
    _worker.then((w) => w.cancel(req.id));
  }

  /// The document changed: forget cached pages and stop what is still queued.
  void invalidate() {
    epoch++;
    _lru.clear();
    for (final e in _inflight.entries.toList()) {
      if (e.key.$3 != epoch) {
        e.value.prefetch = false;
        _maybeCancel(e.key, e.value);
      }
    }
  }

  void dispose() {
    _disposed = true;
    _lru.clear();
  }
}

/// A page image from a [_PageRenderer]: a placeholder until it arrives, the previous image while a
/// new one (after an edit) is rendered, and a request cancelled when the tile is disposed.
class _PageImage extends StatefulWidget {
  final _PageRenderer renderer;
  final int page, dpi, epoch;
  final BoxFit fit;
  const _PageImage({super.key, required this.renderer, required this.page, required this.dpi, required this.epoch, this.fit = BoxFit.fill});

  @override
  State<_PageImage> createState() => _PageImageState();
}

class _PageImageState extends State<_PageImage> {
  Uint8List? _bytes;
  Object? _error;
  late int _page, _dpi, _epoch;

  @override
  void initState() {
    super.initState();
    _request();
  }

  void _request() {
    _page = widget.page;
    _dpi = widget.dpi;
    _epoch = widget.renderer.epoch;
    final cached = widget.renderer.peek(_page, _dpi);
    if (cached != null) {
      _bytes = cached;
      return;
    }
    final (page, dpi, epoch) = (_page, _dpi, _epoch);
    widget.renderer.acquire(page, dpi).then((png) {
      if (!mounted || (page, dpi, epoch) != (_page, _dpi, _epoch) || png == null) return;
      setState(() {
        _bytes = png;
        _error = null;
      });
    }, onError: (Object e) {
      if (mounted && (page, dpi, epoch) == (_page, _dpi, _epoch)) setState(() => _error = e);
    });
  }

  void _drop() => widget.renderer.release(_page, _dpi, _epoch);

  @override
  void didUpdateWidget(_PageImage old) {
    super.didUpdateWidget(old);
    if (old.page != widget.page || old.dpi != widget.dpi || old.epoch != widget.epoch) {
      _drop();
      _request();
    }
  }

  @override
  void dispose() {
    _drop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes;
    if (bytes != null) return Image.memory(bytes, fit: widget.fit, gaplessPlayback: true);
    return ColoredBox(
      color: Colors.white,
      child: Center(
        child: _error != null
            ? const Icon(Icons.broken_image_outlined, color: Colors.black38)
            : const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
      ),
    );
  }
}

class _NexPdfViewerWidgetState extends State<NexPdfViewerWidget> {
  static const _modes = {'viewer': 'Viewer', 'annotations': 'Annotations', 'content': 'Content Editor', 'pages': 'Docs Editor'};

  /// Schema tool id → label. Only tools the document API can back are here: the schema's arc,
  /// polyline and link tools have no engine call and are not offered.
  static const _annotTools = {
    'note': 'Note', 'ink': 'Ink', 'inkHighlight': 'Freehand Highlight', 'eraser': 'Eraser',
    'highlight': 'Highlight', 'underline': 'Underline', 'strikeout': 'Strikeout', 'squiggly': 'Squiggly',
    'circle': 'Circle', 'square': 'Rectangle', 'polygon': 'Polygon', 'cloud': 'Cloud',
    'arrow': 'Arrow', 'line': 'Line', 'freetext': 'FreeText', 'callout': 'Callout',
    'stamp': 'Stamp', 'signature': 'Signature', 'image': 'Image',
  };

  static const _toolSpecs = <String, _ToolSpec>{
    'note': _ToolSpec(_Gesture.tap, 'Text', color: '#E5372B', tapSize: (24, 24), askText: true),
    'ink': _ToolSpec(_Gesture.ink, 'Ink', color: '#2557D6', width: 2.5),
    'inkHighlight': _ToolSpec(_Gesture.ink, 'Ink', color: '#F8C45A', opacity: 0.4, width: 10),
    'highlight': _ToolSpec(_Gesture.box, 'Highlight', color: '#F8C45A', opacity: 0.5),
    'underline': _ToolSpec(_Gesture.box, 'Underline', color: '#5B6CF0'),
    'strikeout': _ToolSpec(_Gesture.box, 'StrikeOut', color: '#E5372B'),
    'squiggly': _ToolSpec(_Gesture.box, 'Squiggly', color: '#2FB344'),
    'circle': _ToolSpec(_Gesture.box, 'Circle', tapSize: (90, 70)),
    'square': _ToolSpec(_Gesture.box, 'Square', tapSize: (90, 70)),
    'polygon': _ToolSpec(_Gesture.box, 'Polygon', tapSize: (90, 70)),
    'cloud': _ToolSpec(_Gesture.box, 'Cloud', tapSize: (90, 70)),
    'arrow': _ToolSpec(_Gesture.line, 'Arrow'),
    'line': _ToolSpec(_Gesture.line, 'Line'),
    'freetext': _ToolSpec(_Gesture.box, 'FreeText', color: '#1F2328', askText: true),
    'callout': _ToolSpec(_Gesture.box, 'Callout', color: '#1F2328', askText: true),
    'stamp': _ToolSpec(_Gesture.tap, 'Stamp', color: '#30A46C', tapSize: (120, 36)),
    // Tap tools without an annotation kind of their own: handled in _toolDone.
    'eraser': _ToolSpec(_Gesture.tap, ''),
    'signature': _ToolSpec(_Gesture.tap, ''),
    'image': _ToolSpec(_Gesture.tap, ''),
    'addText': _ToolSpec(_Gesture.tap, ''),
  };

  /// The Docs Editor actions: id → label.
  static const _docsActions = {'insert': 'Insert', 'extract': 'Extract', 'reverse': 'Reverse', 'copy': 'Copy', 'rotate': 'Rotate', 'delete': 'Delete'};

  late String _mode;
  int _page = 0;
  late PageController _pager = PageController();
  late int _pageCount;
  bool _modified = false;

  late Future<NexPdfWorker> _workerFuture;
  late _PageRenderer _renderer;
  final Map<int, NexPdfPageView> _views = {};
  final Set<int> _viewsLoading = {};
  int _viewEpoch = 0;

  // Search
  bool _searching = false;
  final TextEditingController _searchCtl = TextEditingController();
  List<NexPdfSearchHit> _hits = const [];
  int _hit = -1;
  bool _searched = false;
  int _searchSeq = 0;
  String? _tool;
  final Set<int> _selectedPages = {0};

  // Forms
  List<NexPdfFormField> _fields = const [];
  bool _fieldsRead = false;

  NexPdfUIConfig get _cfg => widget.config;
  List<String> get _allowedModes => _modes.keys.where(_cfg.modeAllowed).toList();
  List<String> get _tools => _annotTools.keys.where((id) => _cfg.annotationToolAllowed(id) && (id != 'image' || widget.signatureImagePicker != null)).toList();
  bool get _canEdit => !_cfg.readOnly;

  String _t(String key, String fallback) {
    final lang = _cfg.language ?? Localizations.maybeLocaleOf(context)?.languageCode ?? 'en';
    return _cfg.string(key, lang) ?? fallback;
  }

  void _emit(String type, [Map<String, Object?> data = const {}]) => widget.onEvent?.call(type, data);

  /// An engine call on the background isolate.
  Future<T> _call<T>(String method, [List<Object?> args = const []]) async => (await _workerFuture).call<T>(method, args);

  @override
  void initState() {
    super.initState();
    _startWorker();
    _mode = _startMode();
    if (_formsEnabled) _loadFields();
    widget.controller?._state = this;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _prefetchAround(_page);
      _emit('documentLoaded', {'filename': '', 'pageCount': _pageCount, 'canUndo': false, 'canRedo': false});
    });
  }

  void _startWorker() {
    // Before the worker exists nothing else touches the document, so this one read is safe.
    _pageCount = widget.document.pageCount;
    _workerFuture = NexPdfWorker.spawn(widget.document);
    _renderer = _PageRenderer(_workerFuture);
    // Surface a failed start in the tiles, not as an unhandled error.
    _workerFuture.then((_) {}, onError: (Object _) {});
  }

  /// Stops the worker; the controller's `released` completes when it has exited.
  void _stopWorker(NexPdfViewerController? controller) {
    _renderer.dispose();
    final f = _workerFuture;
    final done = f.then((w) => w.close(), onError: (Object _) {});
    if (controller != null) {
      controller._wasModified = _modified;
      done.whenComplete(() {
        if (!controller._released.isCompleted) controller._released.complete();
      });
    }
  }

  String _startMode() {
    final allowed = _allowedModes;
    final want = _cfg.initialMode;
    if (want != null && allowed.contains(want)) return want;
    return allowed.isEmpty ? 'viewer' : allowed.first;
  }

  @override
  void dispose() {
    widget.controller?._state = null;
    _stopWorker(widget.controller);
    _pager.dispose();
    _searchCtl.dispose();
    super.dispose();
  }

  bool get _formsEnabled => widget.formEditing && !_cfg.readOnly;
  bool get _formsOn => _formsEnabled && _tool == null && (_mode == 'viewer' || _mode == 'annotations');

  /// The page's geometry; null (and a request in flight) until the worker has answered.
  NexPdfPageView? _viewFor(int i) {
    final v = _views[i];
    if (v != null) return v;
    if (_viewsLoading.add(i)) {
      final epoch = _viewEpoch;
      _call<Map>('pageView', [i]).then((m) {
        if (!mounted || epoch != _viewEpoch) return;
        setState(() => _views[i] = NexPdfPageView.fromJson(Map<String, Object?>.from(m)));
      }, onError: (Object _) {
        // Fall back to a plain page so the tile is usable; the next edit retries.
        if (mounted && epoch == _viewEpoch) setState(() => _views[i] = NexPdfPageView.plain(595, 842));
      });
    }
    return null;
  }

  /// Reads the form fields (none when the document has no form or forms are unavailable).
  Future<void> _loadFields() async {
    _fieldsRead = true;
    final epoch = _viewEpoch;
    List<NexPdfFormField> fields;
    try {
      fields = NexPdfFormField.listFromJson(await _call<Object?>('formFields'));
    } catch (_) {
      fields = const [];
    }
    if (mounted && epoch == _viewEpoch) setState(() => _fields = fields);
  }

  /// After the engine changed the document: drop cached renders and geometry, read the page count
  /// and the form values back. [structural] edits (pages added, removed, rotated) also reset search.
  Future<void> _edited(String event, Map<String, Object?> data, {bool structural = false}) async {
    _modified = true;
    _viewEpoch++;
    _renderer.invalidate();
    _views.clear();
    _viewsLoading.clear();
    if (structural) {
      try {
        _pageCount = await _call<int>('pageCount');
      } catch (_) {}
      if (!mounted) return;
      _hits = const [];
      _hit = -1;
      _searched = false;
      _selectedPages.removeWhere((p) => p >= _pageCount);
      if (_selectedPages.isEmpty && _pageCount > 0) _selectedPages.add(_pageCount - 1);
      if (_page >= _pageCount) {
        _page = (_pageCount - 1).clamp(0, 1 << 30);
        _pager.dispose();
        _pager = PageController(initialPage: _page);
      }
    }
    if (!mounted) return;
    setState(() {});
    if (_formsEnabled) _loadFields();
    _emit(event, data);
    if (event != 'documentChanged') _emit('documentChanged', {'pageCount': _pageCount});
  }

  void _formError(Object e) {
    final msg = e is NexPdfException ? e.message : '$e';
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text(msg)));
  }

  /// Runs an editing call on the worker; false (with the engine's message shown) when it failed.
  Future<bool> _mutate(String method, List<Object?> args) async {
    try {
      final r = await _call<Object?>(method, args);
      if (r is int && r <= 0) throw NexPdfException(_t('actionFailed', 'The change could not be made'));
      return mounted;
    } catch (e) {
      if (mounted) _formError(e);
      return false;
    }
  }

  Future<void> _fillField(NexPdfFormField f, String value) async {
    if (!await _mutate('fillFormField', [f.name, value])) return;
    await _edited('formFieldChanged', {'name': f.name, 'value': value, 'page': _page + 1});
  }

  Future<void> _fillFieldMulti(NexPdfFormField f, List<String> values) async {
    if (!await _mutate('importFormJson', [{f.name: values}])) return;
    await _edited('formFieldChanged', {'name': f.name, 'value': values, 'page': _page + 1});
  }

  Future<void> _signField(NexPdfFormField f) async {
    final sig = await showNexPdfSignatureDialog(
      context,
      pickImage: widget.signatureImagePicker,
      fontFamily: widget.signatureFontFamily,
      translate: _t,
    );
    if (sig == null || !mounted) return;
    final ok = await _mutate('setSignatureAppearance', [f.name, TransferableTypedData.fromList([sig.rgba]), sig.width, sig.height]);
    if (!ok) return;
    await _edited('signatureAdded', {'name': f.name, 'page': _page + 1, 'width': sig.width, 'height': sig.height});
  }

  void _openSearch() {
    setState(() => _searching = true);
    _emit('searchOpened');
  }

  void _closeSearch() {
    _searchSeq++;
    setState(() {
      _searching = false;
      _hits = const [];
      _hit = -1;
      _searched = false;
      _searchCtl.clear();
    });
  }

  Future<void> _runSearch(String query) async {
    final q = query.trim();
    final seq = ++_searchSeq;
    var hits = const <NexPdfSearchHit>[];
    if (q.isNotEmpty) {
      try {
        final raw = await _call<List>('search', [q]);
        hits = [
          for (final m in raw.cast<Map>())
            NexPdfSearchHit(
              page: m['page'] as int,
              context: m['context'] as String,
              llx: (m['llx'] as num).toDouble(),
              lly: (m['lly'] as num).toDouble(),
              urx: (m['urx'] as num).toDouble(),
              ury: (m['ury'] as num).toDouble(),
            )
        ];
      } catch (e) {
        if (mounted) _formError(e);
      }
    }
    if (!mounted || seq != _searchSeq) return; // a newer search or a close took over
    setState(() {
      _hits = hits;
      _searched = q.isNotEmpty;
      _hit = -1;
    });
    _emit('searchCompleted', {'query': q, 'count': hits.length});
    if (hits.isNotEmpty) {
      // Start at the first match on or after the current page.
      final i = hits.indexWhere((h) => h.page >= _page);
      _goToHit(i < 0 ? 0 : i);
    }
  }

  void _stepHit(int d) {
    if (_hits.isEmpty) return;
    _goToHit((_hit + d) % _hits.length);
  }

  void _goToHit(int i) {
    setState(() => _hit = i);
    final page = _hits[i].page;
    if (page != _page || _mode == 'pages') goToPage(page);
  }

  void _onPage(int page) {
    if (page == _page) return;
    setState(() => _page = page);
    _prefetchAround(page);
    _emit('pageChanged', {'page': page + 1, 'pageCount': _pageCount});
  }

  /// Renders the neighbours of [page] ahead of the swipe (cancelled when the page changes again).
  void _prefetchAround(int page) {
    _renderer.setPrefetch({
      for (final p in [page - 1, page + 1])
        if (p >= 0 && p < _pageCount) (p, _readerDpi),
    });
  }

  static const _readerDpi = 144;

  /// Shows a 0-based page.
  void goToPage(int page) {
    final n = _pageCount;
    if (n == 0) return;
    final p = page.clamp(0, n - 1);
    if (_mode == 'pages') _setMode(_allowedModes.contains('viewer') ? 'viewer' : _mode);
    if (_pager.hasClients) {
      _pager.jumpToPage(p);
    } else {
      _onPage(p);
      _pager.dispose();
      _pager = PageController(initialPage: p);
    }
  }

  @override
  void didUpdateWidget(NexPdfViewerWidget old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller?._state = null;
      widget.controller?._state = this;
    }
    if (!identical(old.document, widget.document)) {
      _stopWorker(old.controller);
      _viewEpoch++;
      _views.clear();
      _viewsLoading.clear();
      _startWorker();
      _modified = false;
      _page = 0;
      _hits = const [];
      _hit = -1;
      _searched = false;
      _searchSeq++;
      _pager.dispose();
      _pager = PageController();
      _fields = const [];
      _fieldsRead = false;
      _selectedPages
        ..clear()
        ..add(0);
    }
    if (_formsEnabled && !_fieldsRead) _loadFields();
    if (!_allowedModes.contains(_mode)) _setMode(_startMode());
    if (_tool != null && !_toolAvailable(_tool!)) _tool = null;
  }

  bool _toolAvailable(String id) => id == 'addText' ? _mode == 'content' : _mode == 'annotations' && _tools.contains(id);

  void _setMode(String m) {
    if (!_cfg.modeAllowed(m) || m == _mode) return;
    setState(() {
      _mode = m;
      _tool = null;
    });
    _emit('modeChanged', {'mode': m});
  }

  void _tapped(String id) => _emit('customItemTapped', {'id': id, 'mode': _mode, 'page': _page + 1});

  @override
  Widget build(BuildContext context) {
    final base = Theme.of(context);
    final dark = switch (_cfg.themeMode) {
      ThemeMode.dark => true,
      ThemeMode.light => false,
      ThemeMode.system => MediaQuery.platformBrightnessOf(context) == Brightness.dark,
    };
    final accent = _cfg.accentColor ?? base.colorScheme.primary;
    final theme = ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(seedColor: accent, brightness: dark ? Brightness.dark : Brightness.light, primary: accent),
    );
    return Theme(data: theme, child: Builder(builder: _scaffold));
  }

  Widget _scaffold(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final pageCount = _pageCount.clamp(1, 9999);
    final modes = _allowedModes;
    final barColor = Color.alphaBlend(cs.primary.withValues(alpha: 0.08), cs.surface);
    return Scaffold(
      appBar: _searching ? _searchBar(cs) : AppBar(
        title: modes.length > 1 && !_cfg.hidden('modeSwitcher')
            ? DropdownButton<String>(
                value: _mode,
                underline: const SizedBox.shrink(),
                items: modes.map((m) => DropdownMenuItem(value: m, child: Text(_t(m, _modes[m]!)))).toList(),
                onChanged: (v) => _setMode(v ?? _mode),
              )
            : Text(_t(_mode, _modes[_mode]!)),
        actions: [
          for (final c in _cfg.customItemsAt('top'))
            IconButton(
              key: ValueKey('custom.${c.id}'),
              tooltip: c.title,
              icon: Icon(NexPdfUIConfig.icon(c.icon)),
              onPressed: () => _tapped(c.id),
            ),
          if (!_cfg.hidden('pages') && _cfg.modeAllowed('pages'))
            IconButton(icon: const Icon(Icons.layers_outlined), onPressed: () => _setMode('pages')),
          if (!_cfg.hidden('search'))
            IconButton(key: const ValueKey('search'), tooltip: _t('search', 'Search'), icon: const Icon(Icons.search), onPressed: _openSearch),
          if (_cfg.customItemsAt('more').isNotEmpty && !_cfg.hidden('more'))
            PopupMenuButton<String>(
              onSelected: _tapped,
              itemBuilder: (_) => [
                for (final c in _cfg.customItemsAt('more'))
                  PopupMenuItem(
                    value: c.id,
                    child: ListTile(leading: Icon(NexPdfUIConfig.icon(c.icon)), title: Text(c.title), dense: true),
                  ),
              ],
            ),
        ],
      ),
      body: _mode == 'pages' ? _pagesBody(pageCount, cs, barColor) : _readerBody(cs, barColor),
    );
  }

  PreferredSizeWidget _searchBar(ColorScheme cs) {
    final status = _hits.isNotEmpty
        ? '${_hit + 1} / ${_hits.length}'
        : _searched
            ? _t('searchNone', 'No matches')
            : '';
    return AppBar(
      leading: IconButton(key: const ValueKey('search.close'), tooltip: _t('close', 'Close'), icon: const Icon(Icons.arrow_back), onPressed: _closeSearch),
      title: TextField(
        key: const ValueKey('search.field'),
        controller: _searchCtl,
        autofocus: true,
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(hintText: _t('searchHint', 'Search document'), border: InputBorder.none),
        onSubmitted: (q) => _hits.isNotEmpty && q.trim().isNotEmpty && _searched ? _stepHit(1) : _runSearch(q),
        onChanged: (_) {
          if (_searched) setState(() { _searched = false; _hits = const []; _hit = -1; });
        },
      ),
      actions: [
        if (status.isNotEmpty)
          Center(child: Padding(padding: const EdgeInsets.symmetric(horizontal: 4), child: Text(status, key: const ValueKey('search.status'), style: const TextStyle(fontSize: 13)))),
        IconButton(key: const ValueKey('search.prev'), tooltip: _t('previous', 'Previous'), icon: const Icon(Icons.keyboard_arrow_up), onPressed: _hits.isEmpty ? null : () => _stepHit(-1)),
        IconButton(key: const ValueKey('search.next'), tooltip: _t('next', 'Next'), icon: const Icon(Icons.keyboard_arrow_down), onPressed: _hits.isEmpty ? null : () => _stepHit(1)),
      ],
    );
  }

  /// A page image with the search matches, the form fields (when editing forms) and the active
  /// tool's gesture layer on top.
  Widget _pageWithHits(int i) {
    final view = _viewFor(i);
    if (view == null) {
      // The geometry has not arrived: a page-shaped placeholder (the image tile shows its spinner).
      return AspectRatio(
        aspectRatio: 1 / 1.414,
        child: _PageImage(key: ValueKey('page.$i'), renderer: _renderer, page: i, dpi: _readerDpi, epoch: _renderer.epoch),
      );
    }
    final onPage = [for (var k = 0; k < _hits.length; k++) if (_hits[k].page == i) (k, _hits[k])];
    final fields = _formsOn ? [for (final f in _fields) if (f.canEdit && f.widgets.any((w) => w.page == i)) f] : const <NexPdfFormField>[];
    final spec = _tool == null ? null : _toolSpecs[_tool!];
    return AspectRatio(
      aspectRatio: view.width / (view.height == 0 ? 1 : view.height),
      child: Stack(fit: StackFit.expand, children: [
        _PageImage(key: ValueKey('page.$i'), renderer: _renderer, page: i, dpi: _readerDpi, epoch: _renderer.epoch),
        if (onPage.isNotEmpty)
          IgnorePointer(child: CustomPaint(key: ValueKey('hits.$i'), painter: _HitPainter(onPage, _hit, view))),
        if (fields.isNotEmpty)
          NexPdfFormOverlay(
            key: ValueKey('forms.$i'),
            page: i,
            view: view,
            fields: fields,
            onChanged: _fillField,
            onChangedMulti: _fillFieldMulti,
            onSignatureTap: _signField,
            translate: _t,
          ),
        if (spec != null && _canEdit)
          _ToolLayer(
            key: ValueKey('tool.$i.$_tool'),
            gesture: spec.gesture,
            color: _toolColor(_tool!),
            strokeWidth: _tool == 'inkHighlight' ? 10 : 3,
            onDone: (d) => _toolDone(i, view, d),
          ),
      ]),
    );
  }

  Color _toolColor(String id) {
    final spec = _toolSpecs[id]!;
    final c = _cfg.defaultColor ?? NexPdfUIConfig.parseColor(spec.color.isEmpty ? '#2557D6' : spec.color)!;
    return c.withValues(alpha: spec.opacity.clamp(0.3, 1.0));
  }

  String _hex(Color c) {
    String h(double v) => (v * 255).round().clamp(0, 255).toRadixString(16).padLeft(2, '0');
    return '#${h(c.r)}${h(c.g)}${h(c.b)}'.toUpperCase();
  }

  Future<String?> _askText(String title, {String initial = '', bool multiline = false}) {
    final ctl = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(controller: ctl, autofocus: true, minLines: 1, maxLines: multiline ? 5 : 1),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(_t('cancel', 'Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctl.text), child: Text(_t('ok', 'OK'))),
        ],
      ),
    ).whenComplete(ctl.dispose);
  }

  /// A finished gesture of the active tool on page [i]: the engine call that tool maps to.
  Future<void> _toolDone(int i, NexPdfPageView view, _Drawn d) async {
    final id = _tool;
    if (id == null || d.points.isEmpty) return;
    final spec = _toolSpecs[id]!;
    final s = d.size.width <= 0 ? 1.0 : d.size.width / view.width; // layer pixels per display point
    (double, double) pt(Offset o) => (o.dx / s, o.dy / s);

    // A box in display points: dragged, or a default-sized one centred on the tap.
    (double, double, double, double) boxPdf(double w, double h) {
      double l, t, r, b;
      if (d.tap || spec.gesture == _Gesture.tap || (d.points.last - d.points.first).distance < 8) {
        final (cx, cy) = pt(d.points.first);
        w = w.clamp(1, view.width);
        h = h.clamp(1, view.height);
        l = (cx - w / 2).clamp(0, view.width - w);
        t = (cy - h / 2).clamp(0, view.height - h);
        r = l + w;
        b = t + h;
      } else {
        final (x1, y1) = pt(d.points.first);
        final (x2, y2) = pt(d.points.last);
        l = x1 < x2 ? x1 : x2;
        r = x1 < x2 ? x2 : x1;
        t = y1 < y2 ? y1 : y2;
        b = y1 < y2 ? y2 : y1;
        if (r - l < 10) r = (l + 80).clamp(0, view.width);
        if (b - t < 12) b = (t + 16).clamp(0, view.height);
      }
      return view.rectToPdf(l, t, r, b);
    }

    final color = _hex(_cfg.defaultColor ?? NexPdfUIConfig.parseColor(spec.color.isEmpty ? '#2557D6' : spec.color)!);
    var ok = false;
    switch (id) {
      case 'ink':
      case 'inkHighlight':
        final coords = d.points.map((o) {
          final (x, y) = view.toPdf(o.dx, o.dy, s);
          return '${x.toStringAsFixed(2)},${y.toStringAsFixed(2)}';
        }).join(';');
        ok = await _mutate('addInk', [i, color, spec.width, spec.opacity, coords]);
      case 'line':
      case 'arrow':
        if (d.tap || d.points.length < 2) return;
        final (x1, y1) = view.toPdf(d.points.first.dx, d.points.first.dy, s);
        final (x2, y2) = view.toPdf(d.points.last.dx, d.points.last.dy, s);
        ok = await _mutate('addLine', [i, spec.kind, color, spec.opacity, spec.width, x1, y1, x2, y2]);
      case 'eraser':
        ok = await _erase(i, view, view.toPdf(d.points.first.dx, d.points.first.dy, s));
      case 'signature':
        final sig = await showNexPdfSignatureDialog(context, pickImage: widget.signatureImagePicker, fontFamily: widget.signatureFontFamily, translate: _t);
        if (sig == null || !mounted) return;
        ok = await _stamp(i, view, pt(d.points.first), sig.rgba, sig.width, sig.height, 150);
      case 'image':
        final bytes = await widget.signatureImagePicker!(context);
        if (bytes == null || !mounted) return;
        final img = await _decodeImage(bytes);
        if (img == null) {
          if (mounted) _formError(NexPdfException(_t('imageUnreadable', 'The picture could not be read')));
          return;
        }
        ok = await _stamp(i, view, pt(d.points.first), img.rgba, img.width, img.height, 180);
      case 'addText':
        final text = await _askText(_t('addText', 'Add text'), multiline: true);
        if (text == null || text.trim().isEmpty || !mounted) return;
        // The tap is the text's top-left; the baseline is one font size below it.
        const size = 14.0;
        final (x, y) = view.toPdf(d.points.first.dx, d.points.first.dy + size * s, s);
        ok = await _mutate('addPageText', [i, {'text': text, 'x': x, 'y': y, 'size': size, 'color': '#000000', 'family': 'Helvetica', 'bold': false, 'italic': false}]);
      default:
        String? contents;
        if (id == 'note' || spec.askText) {
          contents = await _askText(_t(id, _annotTools[id] ?? id), multiline: true);
          if (contents == null || !mounted) return;
        } else if (id == 'stamp') {
          contents = await _pickStamp();
          if (contents == null || !mounted) return;
        }
        final (llx, lly, urx, ury) = boxPdf(spec.tapSize.$1, spec.tapSize.$2);
        ok = await _mutate('addAnnotation', [i, spec.kind, color, spec.opacity, contents ?? '', llx, lly, urx, ury]);
    }
    if (ok) await _edited('annotationAdded', {'tool': id, 'page': i + 1});
  }

  Future<String?> _pickStamp() async {
    final stamps = _cfg.stamps;
    if (stamps.isEmpty) return _t('stampDefault', 'APPROVED');
    if (stamps.length == 1) return stamps.first;
    return showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(_t('stamp', 'Stamp')),
        children: [for (final s in stamps) SimpleDialogOption(onPressed: () => Navigator.pop(ctx, s), child: Text(s))],
      ),
    );
  }

  /// Removes the topmost annotation under [at] (PDF space); false when there is none.
  Future<bool> _erase(int page, NexPdfPageView view, (double, double) at) async {
    final list = await _call<Object?>('annotations', [page]);
    Map? best;
    var bestArea = double.infinity;
    const slop = 4.0;
    for (final a in (list is List ? list : const []).whereType<Map>()) {
      double n(String k) => (a[k] as num?)?.toDouble() ?? 0;
      final llx = n('llx') - slop, lly = n('lly') - slop, urx = n('urx') + slop, ury = n('ury') + slop;
      if (at.$1 < llx || at.$1 > urx || at.$2 < lly || at.$2 > ury) continue;
      final area = (urx - llx) * (ury - lly);
      if (area < bestArea) {
        best = a;
        bestArea = area;
      }
    }
    if (best == null) return false;
    return _mutate('removeAnnotation', [page, best['num'] as int, (best['gen'] as num?)?.toInt() ?? 0]);
  }

  /// A picture stamp centred on [centre] (display points), [maxWidth] points wide at most.
  Future<bool> _stamp(int page, NexPdfPageView view, (double, double) centre, Uint8List rgba, int w, int h, double maxWidth) {
    final aspect = h / (w == 0 ? 1 : w);
    var width = maxWidth.clamp(1, view.width).toDouble();
    var height = width * aspect;
    if (height > view.height / 2) {
      height = view.height / 2;
      width = height / (aspect == 0 ? 1 : aspect);
    }
    final l = (centre.$1 - width / 2).clamp(0, view.width - width).toDouble();
    final t = (centre.$2 - height / 2).clamp(0, view.height - height).toDouble();
    final (llx, lly, urx, ury) = view.rectToPdf(l, t, l + width, t + height);
    return _mutate('addImageStamp', [page, llx, lly, urx, ury, TransferableTypedData.fromList([rgba]), w, h, 1.0]);
  }

  /// Decodes a picture file to straight RGBA (at most 1200 pixels wide) without blocking the UI.
  Future<({Uint8List rgba, int width, int height})?> _decodeImage(Uint8List bytes) async {
    try {
      final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      final desc = await ui.ImageDescriptor.encoded(buffer);
      final codec = await desc.instantiateCodec(targetWidth: desc.width > 1200 ? 1200 : null);
      final frame = await codec.getNextFrame();
      final data = await frame.image.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
      final res = data == null ? null : (rgba: data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes), width: frame.image.width, height: frame.image.height);
      frame.image.dispose();
      codec.dispose();
      desc.dispose();
      buffer.dispose();
      return res;
    } catch (_) {
      return null;
    }
  }

  // ── Docs Editor ──
  Future<void> _docsAction(String id) async {
    final sel = _selectedPages.where((p) => p < _pageCount).toList()..sort();
    var changed = false;
    switch (id) {
      case 'insert':
        changed = await _mutate('addBlankPage', const []);
      case 'reverse':
        changed = await _mutate('reversePages', const []);
      case 'copy':
        // Highest first, so the earlier indices stay valid.
        for (final p in sel.reversed) {
          if (!await _mutate('duplicatePage', [p])) break;
          changed = true;
        }
      case 'rotate':
        for (final p in sel) {
          if (!await _mutate('rotatePage', [p, 90])) break;
          changed = true;
        }
      case 'delete':
        if (sel.length >= _pageCount) {
          _formError(NexPdfException(_t('keepOne', 'A document needs at least one page')));
          return;
        }
        final sure = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(_t('deleteTitle', 'Delete pages')),
            content: Text('${_t('delete', 'Delete')} ${sel.length}?'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(_t('cancel', 'Cancel'))),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(_t('delete', 'Delete'))),
            ],
          ),
        );
        if (sure != true || !mounted) return;
        for (final p in sel.reversed) {
          if (!await _mutate('deletePage', [p])) break;
          changed = true;
        }
        _selectedPages.clear();
      case 'extract':
        try {
          final bytes = await _call<Uint8List>('extractPages', [sel]);
          _emit('pagesExtracted', {'pages': [for (final p in sel) p + 1], 'bytes': bytes});
        } catch (e) {
          if (mounted) _formError(e);
        }
        return;
      default:
        return;
    }
    if (changed && mounted) await _edited('pagesChanged', {'action': id}, structural: true);
  }

  Widget _pagesBody(int pageCount, ColorScheme cs, Color barColor) {
    final any = _selectedPages.isNotEmpty;
    final actions = _docsActions.keys.where((a) => _canEdit || a == 'extract').where((a) => a != 'extract' || widget.onEvent != null).toList();
    return Column(
      children: [
        Expanded(
          child: GridView.builder(
            padding: const EdgeInsets.all(12),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3, crossAxisSpacing: 10, mainAxisSpacing: 10, childAspectRatio: 0.72,
            ),
            itemCount: _pageCount,
            itemBuilder: (_, i) {
              final sel = _selectedPages.contains(i);
              return GestureDetector(
                onTap: () => setState(() => sel ? _selectedPages.remove(i) : _selectedPages.add(i)),
                onDoubleTap: () => goToPage(i),
                child: Container(
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: sel ? cs.primary : cs.outlineVariant, width: sel ? 2 : 1),
                  ),
                  child: Stack(children: [
                    Positioned.fill(
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: _PageImage(key: ValueKey('thumb.$i'), renderer: _renderer, page: i, dpi: 36, epoch: _renderer.epoch, fit: BoxFit.contain),
                      ),
                    ),
                    Positioned(right: 6, bottom: 4, child: Text('${i + 1}', style: const TextStyle(color: Colors.black54, fontSize: 11))),
                  ]),
                ),
              );
            },
          ),
        ),
        if (actions.isNotEmpty)
          Container(
            color: barColor,
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                for (final a in actions)
                  Builder(builder: (_) {
                    final enabled = a == 'insert' || a == 'reverse' || any;
                    return InkWell(
                      key: ValueKey('docs.$a'),
                      onTap: enabled ? () => _docsAction(a) : null,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          Icon(_docsIcon(a), size: 20, color: enabled ? cs.onSurface : cs.onSurface.withValues(alpha: 0.38)),
                          const SizedBox(height: 2),
                          Text(_t(a, _docsActions[a]!), style: TextStyle(color: enabled ? cs.onSurface : cs.onSurface.withValues(alpha: 0.38), fontSize: 11)),
                        ]),
                      ),
                    );
                  }),
              ],
            ),
          ),
      ],
    );
  }

  IconData _docsIcon(String a) => switch (a) {
        'insert' => Icons.note_add_outlined,
        'extract' => Icons.file_download_outlined,
        'reverse' => Icons.swap_vert,
        'copy' => Icons.copy_outlined,
        'rotate' => Icons.rotate_right,
        _ => Icons.delete_outline,
      };

  Widget _readerBody(ColorScheme cs, Color barColor) {
    final custom = _cfg.customItemsAt('toolbar', mode: _mode);
    final tools = _canEdit && _mode == 'annotations' ? _tools : const <String>[];
    final contentTool = _canEdit && _mode == 'content';
    final showTools = tools.isNotEmpty || contentTool;
    final showCustom = custom.isNotEmpty;
    // A drawing tool owns one-finger drags: page swipes and pan/zoom wait for the Select tool.
    final drawing = _tool != null && _canEdit;
    return Stack(
      children: [
        PageView.builder(
          controller: _pager,
          physics: drawing ? const NeverScrollableScrollPhysics() : null,
          itemCount: _pageCount,
          onPageChanged: _onPage,
          itemBuilder: (_, i) => InteractiveViewer(
            minScale: 0.5,
            maxScale: 5.0,
            panEnabled: !drawing,
            scaleEnabled: !drawing,
            child: Center(child: _pageWithHits(i)),
          ),
        ),
        if (_pageCount > 1)
          Align(
            alignment: Alignment.topCenter,
            child: Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.55), borderRadius: BorderRadius.circular(12)),
              child: Text('${_page + 1} / $_pageCount', style: const TextStyle(color: Colors.white, fontSize: 12)),
            ),
          ),
        if (showTools || showCustom)
          Align(
            alignment: Alignment.bottomCenter,
            child: Container(
              margin: const EdgeInsets.all(8),
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(color: barColor, borderRadius: BorderRadius.circular(12)),
              child: Wrap(
                spacing: 10,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (showTools)
                    for (final id in <String?>[null, ...tools, if (contentTool) 'addText'])
                      _toolChip(id, cs),
                  for (final c in custom)
                    GestureDetector(
                      key: ValueKey('custom.${c.id}'),
                      onTap: () => _tapped(c.id),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(NexPdfUIConfig.icon(c.icon), size: 12, color: cs.primary),
                        const SizedBox(width: 3),
                        Text(c.title, style: TextStyle(color: cs.primary, fontSize: 10)),
                      ]),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  /// A tool in the tool row; null is the Select tool (swipe and zoom, edit form fields).
  Widget _toolChip(String? id, ColorScheme cs) {
    final on = _tool == id;
    final label = id == null ? _t('select', 'Select') : id == 'addText' ? _t('addText', 'Add text') : _t(id, _annotTools[id]!);
    return GestureDetector(
      key: ValueKey('tool.${id ?? 'select'}'),
      onTap: () => setState(() => _tool = id),
      child: Text(
        label,
        style: TextStyle(color: on ? cs.primary : cs.onSurface, fontWeight: on ? FontWeight.w600 : FontWeight.normal, fontSize: 10),
      ),
    );
  }
}

/// The gesture layer of the active tool on one page: collects a drag, a stroke, a line or a tap and
/// draws a preview while it runs. Reports the points in its own pixels.
class _ToolLayer extends StatefulWidget {
  final _Gesture gesture;
  final Color color;
  final double strokeWidth;
  final void Function(_Drawn) onDone;
  const _ToolLayer({super.key, required this.gesture, required this.color, required this.strokeWidth, required this.onDone});

  @override
  State<_ToolLayer> createState() => _ToolLayerState();
}

class _ToolLayerState extends State<_ToolLayer> {
  final List<Offset> _points = [];

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final size = Size(c.maxWidth, c.maxHeight);
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (d) => widget.onDone(_Drawn(size, [d.localPosition], true)),
        onPanStart: (d) => setState(() => _points..clear()..add(d.localPosition)),
        onPanUpdate: (d) => setState(() {
          if (widget.gesture == _Gesture.ink) {
            _points.add(d.localPosition);
          } else if (_points.length < 2) {
            _points.add(d.localPosition);
          } else {
            _points[1] = d.localPosition;
          }
        }),
        onPanEnd: (_) {
          final pts = List<Offset>.of(_points);
          setState(_points.clear);
          if (pts.length >= 2) widget.onDone(_Drawn(size, pts, false));
        },
        onPanCancel: () => setState(_points.clear),
        child: CustomPaint(painter: _StrokePainter(widget.gesture, List.of(_points), widget.color, widget.strokeWidth)),
      );
    });
  }
}

class _StrokePainter extends CustomPainter {
  final _Gesture gesture;
  final List<Offset> points;
  final Color color;
  final double width;
  _StrokePainter(this.gesture, this.points, this.color, this.width);

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2) return;
    final p = Paint()
      ..color = color
      ..strokeWidth = width
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    switch (gesture) {
      case _Gesture.ink:
        canvas.drawPath(Path()..addPolygon(points, false), p);
      case _Gesture.line:
        canvas.drawLine(points.first, points.last, p);
      case _Gesture.box:
        final r = Rect.fromPoints(points.first, points.last);
        canvas.drawRect(r, Paint()..color = color.withValues(alpha: 0.2));
        canvas.drawRect(r, p..strokeWidth = 1.5);
      case _Gesture.tap:
        break;
    }
  }

  @override
  bool shouldRepaint(_StrokePainter old) => true;
}

class _HitPainter extends CustomPainter {
  final List<(int, NexPdfSearchHit)> hits;
  final int current;
  final NexPdfPageView view;
  _HitPainter(this.hits, this.current, this.view);

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.width / view.width;
    for (final (k, h) in hits) {
      final active = k == current;
      // PDF boxes run from the baseline up; widen a little to cover descenders.
      final pad = (h.ury - h.lly) * 0.2;
      final (l, t, rr, b) = view.rectToView(h.llx, h.lly - pad, h.urx, h.ury + pad, scale);
      final r = Rect.fromLTRB(l, t, rr, b);
      canvas.drawRect(r, Paint()..color = (active ? const Color(0xFFFF9800) : const Color(0xFFFFEB3B)).withValues(alpha: 0.45));
      if (active) {
        canvas.drawRect(r, Paint()..color = const Color(0xFFE65100)..style = PaintingStyle.stroke..strokeWidth = 1.5);
      }
    }
  }

  @override
  bool shouldRepaint(_HitPainter old) => old.current != current || old.hits != hits;
}
