import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'nexpdf.dart';
import 'nexpdf_ui_config.dart';

/// A reader event: the same names and fields as the web viewer and the native readers.
typedef NexPdfEventCallback = void Function(String type, Map<String, Object?> data);

/// Pure-Flutter PDF viewer (iOS, Android, desktop) over dart:ffi, customised with the shared
/// [NexPdfUIConfig]. For the complete native reader screen use `NexPdfReader.open`.
class NexPdfViewerWidget extends StatefulWidget {
  /// The document to show (from [NexPdfFlutter.open]); the widget does not dispose it.
  final NexPdfDocument document;
  final NexPdfUIConfig config;
  final NexPdfEventCallback? onEvent;

  const NexPdfViewerWidget({
    super.key,
    required this.document,
    this.config = const NexPdfUIConfig(),
    this.onEvent,
  });

  @override
  State<NexPdfViewerWidget> createState() => _NexPdfViewerWidgetState();
}

class _NexPdfViewerWidgetState extends State<NexPdfViewerWidget> {
  static const _modes = {'viewer': 'Viewer', 'annotations': 'Annotations', 'content': 'Content Editor', 'pages': 'Docs Editor'};

  /// Schema tool id → label.
  static const _annotTools = {
    'note': 'Note', 'ink': 'Ink', 'inkHighlight': 'Freehand Highlight', 'eraser': 'Eraser',
    'highlight': 'Highlight', 'underline': 'Underline', 'strikeout': 'Strikeout', 'squiggly': 'Squiggly',
    'circle': 'Circle', 'arc': 'Arc', 'square': 'Rectangle', 'polygon': 'Polygon', 'cloud': 'Cloud',
    'polyline': 'PolyLine', 'arrow': 'Arrow', 'line': 'Line', 'freetext': 'FreeText', 'callout': 'Callout',
    'stamp': 'Stamp', 'signature': 'Signature', 'image': 'Image', 'link': 'Link',
  };
  static const _docsActions = ['Insert', 'Replace', 'Extract', 'Reverse', 'Copy', 'Rotate', 'Delete'];

  late String _mode;
  int _page = 0;
  late PageController _pager = PageController();
  /// Rendered pages by (page, dpi); kept small, pages re-render when scrolled back.
  final Map<(int, int), Uint8List> _renders = {};

  // Search
  bool _searching = false;
  final TextEditingController _searchCtl = TextEditingController();
  List<NexPdfSearchHit> _hits = const [];
  int _hit = -1;
  bool _searched = false;
  String? _tool;
  final Set<int> _selectedPages = {0};

  NexPdfUIConfig get _cfg => widget.config;
  List<String> get _allowedModes => _modes.keys.where(_cfg.modeAllowed).toList();
  List<String> get _tools => _annotTools.keys.where(_cfg.annotationToolAllowed).toList();

  String _t(String key, String fallback) {
    final lang = _cfg.language ?? Localizations.maybeLocaleOf(context)?.languageCode ?? 'en';
    return _cfg.string(key, lang) ?? fallback;
  }

  void _emit(String type, [Map<String, Object?> data = const {}]) => widget.onEvent?.call(type, data);

  @override
  void initState() {
    super.initState();
    _mode = _startMode();
    _tool = _tools.isEmpty ? null : (_tools.contains('highlight') ? 'highlight' : _tools.first);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _emit('documentLoaded', {'filename': '', 'pageCount': widget.document.pageCount, 'canUndo': false, 'canRedo': false});
    });
  }

  String _startMode() {
    final allowed = _allowedModes;
    final want = _cfg.initialMode;
    if (want != null && allowed.contains(want)) return want;
    return allowed.isEmpty ? 'viewer' : allowed.first;
  }

  @override
  void dispose() {
    _pager.dispose();
    _searchCtl.dispose();
    super.dispose();
  }

  Uint8List _render(int page, int dpi) {
    final key = (page, dpi);
    final hit = _renders.remove(key);
    if (hit != null) return _renders[key] = hit; // most recently used last
    final png = widget.document.renderPagePng(page, dpi: dpi.toDouble());
    _renders[key] = png;
    while (_renders.length > 24) {
      _renders.remove(_renders.keys.first);
    }
    return png;
  }

  void _openSearch() {
    setState(() => _searching = true);
    _emit('searchOpened');
  }

  void _closeSearch() {
    setState(() {
      _searching = false;
      _hits = const [];
      _hit = -1;
      _searched = false;
      _searchCtl.clear();
    });
  }

  void _runSearch(String query) {
    final q = query.trim();
    final hits = q.isEmpty ? const <NexPdfSearchHit>[] : widget.document.search(q);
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
    _emit('pageChanged', {'page': page + 1, 'pageCount': widget.document.pageCount});
  }

  /// Shows a 0-based page.
  void goToPage(int page) {
    final n = widget.document.pageCount;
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
    if (!identical(old.document, widget.document)) {
      _renders.clear();
      _page = 0;
      _hits = const [];
      _hit = -1;
      _searched = false;
      _pager.dispose();
      _pager = PageController();
    }
    if (!_allowedModes.contains(_mode)) _setMode(_startMode());
    if (_tool != null && !_tools.contains(_tool)) _tool = _tools.isEmpty ? null : _tools.first;
  }

  void _setMode(String m) {
    if (!_cfg.modeAllowed(m) || m == _mode) return;
    setState(() => _mode = m);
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
    final pageCount = widget.document.pageCount.clamp(1, 9999);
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

  /// A page image with the search matches on it drawn on top.
  Widget _pageWithHits(int i) {
    final view = widget.document.pageView(i);
    final onPage = [for (var k = 0; k < _hits.length; k++) if (_hits[k].page == i) (k, _hits[k])];
    return AspectRatio(
      aspectRatio: view.width / (view.height == 0 ? 1 : view.height),
      child: Stack(fit: StackFit.expand, children: [
        Image.memory(_render(i, 144), fit: BoxFit.fill, gaplessPlayback: true),
        if (onPage.isNotEmpty)
          CustomPaint(key: ValueKey('hits.$i'), painter: _HitPainter(onPage, _hit, view)),
      ]),
    );
  }

  Widget _pagesBody(int pageCount, ColorScheme cs, Color barColor) => Column(
        children: [
          Expanded(
            child: GridView.builder(
              padding: const EdgeInsets.all(12),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3, crossAxisSpacing: 10, mainAxisSpacing: 10, childAspectRatio: 0.72,
              ),
              itemCount: pageCount,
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
                      Positioned.fill(child: Padding(padding: const EdgeInsets.all(4), child: Image.memory(_render(i, 36), fit: BoxFit.contain))),
                      Positioned(right: 6, bottom: 4, child: Text('${i + 1}', style: const TextStyle(color: Colors.black54, fontSize: 11))),
                    ]),
                  ),
                );
              },
            ),
          ),
          Container(
            color: barColor,
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: _docsActions.map((a) => Text(a, style: TextStyle(color: cs.onSurface, fontSize: 11))).toList(),
            ),
          ),
        ],
      );

  Widget _readerBody(ColorScheme cs, Color barColor) {
    final custom = _cfg.customItemsAt('toolbar', mode: _mode);
    final showTools = _mode == 'annotations' && (_tools.isNotEmpty || custom.isNotEmpty);
    final showCustom = _mode != 'annotations' && custom.isNotEmpty;
    return Stack(
      children: [
        PageView.builder(
          controller: _pager,
          itemCount: widget.document.pageCount,
          onPageChanged: _onPage,
          itemBuilder: (_, i) => InteractiveViewer(
            minScale: 0.5,
            maxScale: 5.0,
            child: Center(child: _pageWithHits(i)),
          ),
        ),
        if (widget.document.pageCount > 1)
          Align(
            alignment: Alignment.topCenter,
            child: Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.55), borderRadius: BorderRadius.circular(12)),
              child: Text('${_page + 1} / ${widget.document.pageCount}', style: const TextStyle(color: Colors.white, fontSize: 12)),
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
                children: [
                  if (showTools)
                    for (final id in _tools)
                      GestureDetector(
                        onTap: () => setState(() => _tool = id),
                        child: Text(
                          _t(id, _annotTools[id]!),
                          style: TextStyle(
                            color: _tool == id ? cs.primary : cs.onSurface,
                            fontWeight: _tool == id ? FontWeight.w600 : FontWeight.normal,
                            fontSize: 10,
                          ),
                        ),
                      ),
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
