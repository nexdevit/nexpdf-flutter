import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// A signature picture: [width] × [height] straight (not premultiplied) RGBA pixels, trimmed to
/// what was drawn, typed or imported, with a transparent background. Pass it to
/// `NexPdfDocument.setSignatureAppearance(name, rgba, width, height)`.
class NexPdfSignatureImage {
  final Uint8List rgba;
  final int width, height;
  const NexPdfSignatureImage(this.rgba, this.width, this.height);
}

/// Returns the bytes of an image file (PNG, JPEG, GIF, WebP, BMP) for the Image tab, or null when
/// the user cancels. Picking files needs a plugin, so the app supplies it, for example with
/// `image_picker`:
///
/// ```dart
/// signatureImagePicker: (context) async {
///   final f = await ImagePicker().pickImage(source: ImageSource.gallery);
///   return f?.readAsBytes();
/// },
/// ```
typedef NexPdfSignatureImagePicker = Future<Uint8List?> Function(BuildContext context);

/// Signature ink colours: black, blue, indigo.
const nexPdfSignatureColors = [Color(0xFF000000), Color(0xFF1D4ED8), Color(0xFF3F2A9C)];

/// A script-looking family that ships with the platform: Snell Roundhand (iOS, macOS), cursive
/// (Android, Dancing Script), Segoe Script (Windows), URW Chancery L (Linux).
const nexPdfSignatureFont = 'Snell Roundhand';
const nexPdfSignatureFontFallback = ['cursive', 'Segoe Script', 'Brush Script MT', 'URW Chancery L', 'Z003', 'Dancing Script', 'serif'];

/// Shows the "Add signature" dialog (Draw, Image, Type) and returns the trimmed picture, or null
/// on Cancel. The Image tab only appears when [pickImage] is given. [fontFamily] overrides the
/// Type tab's font (for example one bundled with the app).
Future<NexPdfSignatureImage?> showNexPdfSignatureDialog(
  BuildContext context, {
  NexPdfSignatureImagePicker? pickImage,
  String? fontFamily,
  String Function(String key, String fallback)? translate,
}) =>
    showDialog<NexPdfSignatureImage>(
      context: context,
      builder: (_) => NexPdfSignatureDialog(pickImage: pickImage, fontFamily: fontFamily, translate: translate),
    );

class NexPdfSignatureDialog extends StatefulWidget {
  final NexPdfSignatureImagePicker? pickImage;
  final String? fontFamily;
  final String Function(String key, String fallback)? translate;
  const NexPdfSignatureDialog({super.key, this.pickImage, this.fontFamily, this.translate});

  @override
  State<NexPdfSignatureDialog> createState() => _NexPdfSignatureDialogState();
}

class _Stroke {
  final Color color;
  final List<Offset> points;
  _Stroke(this.color, this.points);
}

enum _Tab { draw, image, type }

class _NexPdfSignatureDialogState extends State<NexPdfSignatureDialog> with SingleTickerProviderStateMixin {
  static const _strokeWidth = 3.0;
  static const _padSize = Size(480, 180);

  late final List<_Tab> _tabs = [_Tab.draw, if (widget.pickImage != null) _Tab.image, _Tab.type];
  late final TabController _tabCtl = TabController(length: _tabs.length, vsync: this)..addListener(_refresh);

  Color _color = nexPdfSignatureColors.first;
  final List<_Stroke> _strokes = [];
  Size _padArea = _padSize;
  final TextEditingController _typed = TextEditingController();
  ui.Image? _image;
  String? _imageError;
  bool _busy = false;

  String _t(String k, String fb) => widget.translate?.call(k, fb) ?? fb;
  void _refresh() => setState(() {});
  _Tab get _tab => _tabs[_tabCtl.index];
  String get _font => widget.fontFamily ?? nexPdfSignatureFont;

  @override
  void dispose() {
    _tabCtl.dispose();
    _typed.dispose();
    _image?.dispose();
    super.dispose();
  }

  bool get _ready => switch (_tab) {
        _Tab.draw => _strokes.any((s) => s.points.isNotEmpty),
        _Tab.image => _image != null,
        _Tab.type => _typed.text.trim().isNotEmpty,
      };

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 12),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(_t('addSignature', 'Add signature'), style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            TabBar(
              controller: _tabCtl,
              tabs: [
                for (final t in _tabs)
                  Tab(
                    key: ValueKey('signature.tab.${t.name}'),
                    text: switch (t) { _Tab.draw => _t('draw', 'Draw'), _Tab.image => _t('image', 'Image'), _Tab.type => _t('type', 'Type') },
                  ),
              ],
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: _padSize.height + 52,
              child: TabBarView(
                controller: _tabCtl,
                physics: const NeverScrollableScrollPhysics(),
                children: [for (final t in _tabs) switch (t) { _Tab.draw => _drawTab(cs), _Tab.image => _imageTab(cs), _Tab.type => _typeTab(cs) }],
              ),
            ),
            const SizedBox(height: 8),
            Row(mainAxisAlignment: MainAxisAlignment.end, children: [
              TextButton(key: const ValueKey('signature.cancel'), onPressed: () => Navigator.pop(context), child: Text(_t('cancel', 'Cancel'))),
              const SizedBox(width: 8),
              FilledButton(
                key: const ValueKey('signature.done'),
                onPressed: _ready && !_busy ? _done : null,
                child: Text(_t('done', 'Done')),
              ),
            ]),
          ]),
        ),
      ),
    );
  }

  Widget _colors({bool clear = false}) => Row(children: [
        for (final c in nexPdfSignatureColors)
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: InkWell(
              key: ValueKey('signature.color.${c.toARGB32().toRadixString(16)}'),
              customBorder: const CircleBorder(),
              onTap: () => setState(() => _color = c),
              child: Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: c,
                  shape: BoxShape.circle,
                  border: Border.all(color: _color == c ? Theme.of(context).colorScheme.primary : Colors.transparent, width: 3),
                ),
              ),
            ),
          ),
        const Spacer(),
        if (clear)
          TextButton.icon(
            key: const ValueKey('signature.clear'),
            onPressed: _strokes.isEmpty ? null : () => setState(_strokes.clear),
            icon: const Icon(Icons.delete_outline, size: 18),
            label: Text(_t('clear', 'Clear')),
          ),
      ]);

  BoxDecoration _padDecoration(ColorScheme cs) =>
      BoxDecoration(color: Colors.white, border: Border.all(color: cs.outlineVariant), borderRadius: BorderRadius.circular(8));

  Widget _drawTab(ColorScheme cs) => Column(children: [
        Expanded(
          child: Container(
            decoration: _padDecoration(cs),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LayoutBuilder(builder: (_, c) {
                _padArea = c.biggest;
                return GestureDetector(
                  key: const ValueKey('signature.pad'),
                  behavior: HitTestBehavior.opaque,
                  onPanStart: (d) => setState(() => _strokes.add(_Stroke(_color, [d.localPosition]))),
                  onPanUpdate: (d) => setState(() => _strokes.last.points.add(d.localPosition)),
                  child: CustomPaint(
                    painter: _InkPainter(_strokes, _strokeWidth, hint: _strokes.isEmpty ? _t('signHere', 'Sign here') : null),
                    size: Size.infinite,
                  ),
                );
              }),
            ),
          ),
        ),
        const SizedBox(height: 8),
        _colors(clear: true),
      ]);

  Widget _imageTab(ColorScheme cs) => Column(children: [
        Expanded(
          child: Container(
            width: double.infinity,
            decoration: _padDecoration(cs),
            padding: const EdgeInsets.all(8),
            child: _image != null
                ? RawImage(image: _image, fit: BoxFit.contain)
                : Center(
                    child: Text(_imageError ?? _t('signatureImageHint', 'Choose a picture of your signature'),
                        textAlign: TextAlign.center, style: TextStyle(color: _imageError != null ? cs.error : Colors.black54)),
                  ),
          ),
        ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            key: const ValueKey('signature.pickImage'),
            onPressed: _busy ? null : _pick,
            icon: const Icon(Icons.image_outlined),
            label: Text(_t('chooseImage', 'Choose image')),
          ),
        ),
      ]);

  Widget _typeTab(ColorScheme cs) => Column(children: [
        TextField(
          key: const ValueKey('signature.text'),
          controller: _typed,
          decoration: InputDecoration(labelText: _t('yourName', 'Your name'), isDense: true, border: const OutlineInputBorder()),
          onChanged: (_) => _refresh(),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: Container(
            width: double.infinity,
            decoration: _padDecoration(cs),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            alignment: Alignment.center,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(_typed.text.isEmpty ? ' ' : _typed.text, style: _typeStyle(44)),
            ),
          ),
        ),
        const SizedBox(height: 8),
        _colors(),
      ]);

  TextStyle _typeStyle(double size) => TextStyle(
        fontFamily: _font,
        fontFamilyFallback: nexPdfSignatureFontFallback,
        fontStyle: FontStyle.italic,
        fontSize: size,
        color: _color,
      );

  Future<void> _pick() async {
    final bytes = await widget.pickImage!(context);
    if (bytes == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      codec.dispose();
      _image?.dispose();
      _image = frame.image;
      _imageError = null;
    } catch (_) {
      _imageError = _t('signatureImageError', 'This file is not an image that can be read');
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _done() async {
    setState(() => _busy = true);
    NexPdfSignatureImage? sig;
    try {
      final image = switch (_tab) {
        _Tab.draw => await _drawImage(),
        _Tab.type => await _typeImage(),
        _Tab.image => _image!.clone(),
      };
      sig = await nexPdfSignatureFromImage(image);
      image.dispose();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (mounted && sig != null) Navigator.pop(context, sig);
  }

  /// The strokes at 3x on a transparent background.
  Future<ui.Image> _drawImage() {
    const k = 3.0;
    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec)..scale(k);
    _InkPainter(_strokes, _strokeWidth).paint(canvas, _padArea);
    return rec.endRecording().toImage((_padArea.width * k).ceil(), (_padArea.height * k).ceil());
  }

  Future<ui.Image> _typeImage() {
    final tp = TextPainter(text: TextSpan(text: _typed.text.trim(), style: _typeStyle(120)), textDirection: TextDirection.ltr)..layout();
    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec);
    // Script fonts overhang their advance box; leave room on every side.
    const m = 40.0;
    tp.paint(canvas, const Offset(m, m));
    final w = (tp.width + 2 * m).ceil(), h = (tp.height + 2 * m).ceil();
    tp.dispose();
    return rec.endRecording().toImage(w, h);
  }
}

/// Reads [image] as straight RGBA and trims the transparent margin (see [nexPdfTrimRgba]).
/// Null when the image is fully transparent.
Future<NexPdfSignatureImage?> nexPdfSignatureFromImage(ui.Image image, {int pad = 4}) async {
  final data = await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
  if (data == null) return null;
  return nexPdfTrimRgba(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes), image.width, image.height, pad: pad);
}

/// Crops [width] × [height] RGBA pixels to the box of the non-transparent ones plus [pad]
/// pixels; null when every pixel is transparent.
NexPdfSignatureImage? nexPdfTrimRgba(Uint8List rgba, int width, int height, {int pad = 4}) {
  var minX = width, minY = height, maxX = -1, maxY = -1;
  for (var y = 0; y < height; y++) {
    final row = y * width * 4;
    for (var x = 0; x < width; x++) {
      if (rgba[row + x * 4 + 3] != 0) {
        if (x < minX) minX = x;
        if (x > maxX) maxX = x;
        if (y < minY) minY = y;
        if (y > maxY) maxY = y;
      }
    }
  }
  if (maxX < 0) return null;
  minX = (minX - pad).clamp(0, width - 1);
  minY = (minY - pad).clamp(0, height - 1);
  maxX = (maxX + pad).clamp(0, width - 1);
  maxY = (maxY + pad).clamp(0, height - 1);
  final w = maxX - minX + 1, h = maxY - minY + 1;
  if (w == width && h == height) return NexPdfSignatureImage(Uint8List.fromList(rgba), width, height);
  final out = Uint8List(w * h * 4);
  for (var y = 0; y < h; y++) {
    final src = ((minY + y) * width + minX) * 4;
    out.setRange(y * w * 4, (y + 1) * w * 4, rgba, src);
  }
  return NexPdfSignatureImage(out, w, h);
}

class _InkPainter extends CustomPainter {
  final List<_Stroke> strokes;
  final double width;
  final String? hint;
  _InkPainter(this.strokes, this.width, {this.hint});

  @override
  void paint(Canvas canvas, Size size) {
    if (hint != null) {
      final base = size.height * 0.72;
      canvas.drawLine(Offset(24, base), Offset(size.width - 24, base), Paint()..color = const Color(0x33000000));
      final tp = TextPainter(
        text: TextSpan(text: hint, style: const TextStyle(color: Color(0x66000000), fontSize: 14)),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset((size.width - tp.width) / 2, base + 6));
      tp.dispose();
    }
    for (final s in strokes) {
      final paint = Paint()
        ..color = s.color
        ..strokeWidth = width
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke
        ..isAntiAlias = true;
      if (s.points.length == 1) {
        canvas.drawCircle(s.points.first, width / 2, paint..style = PaintingStyle.fill);
        continue;
      }
      final path = Path()..moveTo(s.points.first.dx, s.points.first.dy);
      for (var i = 1; i < s.points.length - 1; i++) {
        // Smooth through the midpoints.
        final p = s.points[i], q = s.points[i + 1];
        path.quadraticBezierTo(p.dx, p.dy, (p.dx + q.dx) / 2, (p.dy + q.dy) / 2);
      }
      path.lineTo(s.points.last.dx, s.points.last.dy);
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(_InkPainter old) => true;
}
