import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'nexpdf.dart';
import 'nexpdf_ui_config.dart';

/// One widget (the box on a page) of a form field, in PDF user space.
class NexPdfFormWidget {
  /// The widget annotation's object number and generation.
  final int number, generation;

  /// 0-based page, or null when the engine could not place it.
  final int? page;
  final double llx, lly, urx, ury;

  /// The export value of a check box / radio widget.
  final String? onState;

  const NexPdfFormWidget({this.number = 0, this.generation = 0, required this.page, required this.llx, required this.lly, required this.urx, required this.ury, this.onState});

  factory NexPdfFormWidget.fromJson(Map<String, Object?> j, {int? fallbackPage}) {
    double n(String k) => (j[k] as num?)?.toDouble() ?? 0;
    return NexPdfFormWidget(
      number: (j['num'] as num?)?.toInt() ?? 0,
      generation: (j['gen'] as num?)?.toInt() ?? 0,
      page: (j['page'] as num?)?.toInt() ?? fallbackPage,
      llx: n('llx'),
      lly: n('lly'),
      urx: n('urx'),
      ury: n('ury'),
      onState: j['on_state'] as String?,
    );
  }
}

/// A choice field option: the export [value] and the displayed [text].
class NexPdfFormOption {
  final String value, text;
  const NexPdfFormOption(this.value, this.text);
}

/// An AcroForm field as `formFields()` (nexpdf_form_fields_json) reports it.
class NexPdfFormField {
  final String name;

  /// text, checkbox, radio, choice, button or signature.
  final String kind;

  /// A string, or a list of strings for a multi-select list box (null = empty).
  final Object? value;
  final bool readOnly;
  final List<NexPdfFormWidget> widgets;

  // choice
  final bool combo, editable, multiSelect;
  final List<NexPdfFormOption> options;

  // every field, from /Q and /DA
  final String align;

  /// Points; null (or 0) = auto size.
  final double? fontSize;
  final Color? textColor;

  // text
  final bool multiline, password, comb;
  final int? maxLen;

  // signature
  final bool signed, hasAppearance;

  const NexPdfFormField({
    required this.name,
    required this.kind,
    this.value,
    this.readOnly = false,
    this.widgets = const [],
    this.combo = false,
    this.editable = false,
    this.multiSelect = false,
    this.options = const [],
    this.align = 'left',
    this.fontSize,
    this.textColor,
    this.multiline = false,
    this.password = false,
    this.comb = false,
    this.maxLen,
    this.signed = false,
    this.hasAppearance = false,
  });

  factory NexPdfFormField.fromJson(Map<String, Object?> j) {
    bool b(String k) => j[k] == true;
    final page = (j['page'] as num?)?.toInt();
    final ws = j['widgets'] is List
        ? [for (final w in (j['widgets'] as List).whereType<Map>()) NexPdfFormWidget.fromJson(w.cast<String, Object?>(), fallbackPage: page)]
        : (j['llx'] is num
            ? [NexPdfFormWidget.fromJson(j, fallbackPage: page)]
            : const <NexPdfFormWidget>[]);
    final opts = j['options'] is List
        ? [
            for (final o in (j['options'] as List))
              if (o is Map)
                NexPdfFormOption('${o['value'] ?? o['text'] ?? ''}', '${o['text'] ?? o['value'] ?? ''}')
              else if (o is String)
                NexPdfFormOption(o, o),
          ]
        : const <NexPdfFormOption>[];
    final fs = (j['font_size'] as num?)?.toDouble();
    return NexPdfFormField(
      name: j['name'] as String? ?? '',
      kind: j['kind'] as String? ?? 'text',
      value: j['value'],
      readOnly: b('read_only'),
      widgets: ws,
      combo: b('combo'),
      editable: b('editable'),
      multiSelect: b('multi_select'),
      options: opts,
      align: j['align'] as String? ?? 'left',
      fontSize: fs == null || fs <= 0 ? null : fs,
      textColor: NexPdfUIConfig.parseColor(j['text_color'] as String?),
      multiline: b('multiline'),
      password: b('password'),
      comb: b('comb'),
      maxLen: (j['max_len'] as num?)?.toInt(),
      signed: b('signed'),
      hasAppearance: b('has_appearance'),
    );
  }

  /// Parses the result of `NexPdfDocument.formFields()`; anything else gives no fields.
  static List<NexPdfFormField> listFromJson(Object? json) => json is List
      ? [for (final f in json.whereType<Map>()) NexPdfFormField.fromJson(f.cast<String, Object?>())]
      : const [];

  /// The value as one string (multi-select values joined with ", ").
  String get text => switch (value) {
        null => '',
        final String s => s,
        final List l => l.join(', '),
        final v => '$v',
      };

  /// The value as a list (for list boxes).
  List<String> get values => switch (value) {
        null => const [],
        final List l => [for (final v in l) '$v'],
        final String s when s.isEmpty => const [],
        final v => ['$v'],
      };

  /// A check box is on (its value is anything but empty, "Off" or "false").
  bool get checked => !const {'', 'Off', 'off', 'false', 'False'}.contains(text);

  /// The user can change it on the page.
  bool get canEdit => !readOnly && kind != 'button' && !(kind == 'signature' && signed);
}

typedef NexPdfFormChanged = void Function(NexPdfFormField field, String value);
typedef NexPdfFormChangedMulti = void Function(NexPdfFormField field, List<String> values);
typedef NexPdfFormTapped = void Function(NexPdfFormField field);

/// Editable boxes over the form fields of one rendered page: text fields, check boxes, radio
/// buttons, combo and list boxes, and signature fields. Place it over the page image (same size)
/// in a [Stack]; it maps PDF coordinates through [view] and follows the page rotation.
///
/// Changes are reported, not applied: [onChanged] with the new value (check box "true"/"false",
/// radio the widget's on-state, choice the option value), [onChangedMulti] for multi-select list
/// boxes and [onSignatureTap] for an unsigned signature field. Read-only fields, push buttons
/// and digitally signed signatures get no box.
class NexPdfFormOverlay extends StatelessWidget {
  final int page;
  final NexPdfPageView view;
  final List<NexPdfFormField> fields;
  final NexPdfFormChanged onChanged;
  final NexPdfFormChangedMulti? onChangedMulti;
  final NexPdfFormTapped? onSignatureTap;

  /// Strings (key, fallback) for the few labels the overlay shows.
  final String Function(String key, String fallback)? translate;

  const NexPdfFormOverlay({
    super.key,
    required this.page,
    required this.view,
    required this.fields,
    required this.onChanged,
    this.onChangedMulti,
    this.onSignatureTap,
    this.translate,
  });

  static const idleFill = Color(0x3342A5F5);
  static const editFill = Color(0xF2E3F2FD);
  static const focusBorder = Color(0xFF1E88E5);

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final scale = view.width <= 0 || !c.maxWidth.isFinite ? 1.0 : c.maxWidth / view.width;
      final turns = ((view.rotation ~/ 90) % 4 + 4) % 4;
      return Stack(clipBehavior: Clip.none, children: [
        for (final f in fields)
          if (f.canEdit)
            for (var i = 0; i < f.widgets.length; i++)
              if (f.widgets[i].page == page) _positioned(f, i, scale, turns),
      ]);
    });
  }

  Widget _positioned(NexPdfFormField f, int i, double scale, int turns) {
    final w = f.widgets[i];
    final (l, t, r, b) = view.rectToView(w.llx, w.lly, w.urx, w.ury, scale);
    // Inside the RotatedBox the box has its unrotated (PDF) proportions.
    final boxH = turns.isOdd ? r - l : b - t;
    final pt = scale * view.userUnit;
    return Positioned(
      key: ValueKey('form.${f.name}.$i'),
      left: l,
      top: t,
      width: (r - l).clamp(1.0, double.infinity),
      height: (b - t).clamp(1.0, double.infinity),
      child: RotatedBox(
        quarterTurns: turns,
        child: _FieldBox(
          field: f,
          widget: w,
          fontPx: f.fontSize != null ? f.fontSize! * pt : (f.multiline ? 12 * pt : (boxH * 0.62).clamp(6.0, 48.0)),
          overlay: this,
        ),
      ),
    );
  }
}

class _FieldBox extends StatelessWidget {
  final NexPdfFormField field;
  final NexPdfFormWidget widget;
  final double fontPx;
  final NexPdfFormOverlay overlay;
  const _FieldBox({required this.field, required this.widget, required this.fontPx, required this.overlay});

  String _t(String k, String fb) => overlay.translate?.call(k, fb) ?? fb;

  Widget _tapBox({required VoidCallback onTap, required String label, Widget? child, bool selected = false}) => Semantics(
        button: true,
        selected: selected,
        label: label,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: Container(
            decoration: BoxDecoration(color: NexPdfFormOverlay.idleFill, border: Border.all(color: NexPdfFormOverlay.focusBorder.withValues(alpha: 0.35), width: 0.5)),
            child: child,
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final f = field;
    switch (f.kind) {
      case 'checkbox':
        // A check box with several widgets of different on-states behaves like a radio group.
        final on = widget.onState;
        final group = on != null && f.widgets.map((w) => w.onState).toSet().length > 1;
        final checked = group ? f.text == on : f.checked;
        return _tapBox(
          label: f.name,
          selected: checked,
          onTap: () => overlay.onChanged(f, group ? (checked ? 'Off' : on) : (checked ? 'false' : 'true')),
        );
      case 'radio':
        final on = widget.onState ?? '';
        return _tapBox(label: f.name, selected: f.text == on, onTap: () {
          if (f.text != on && on.isNotEmpty) overlay.onChanged(f, on);
        });
      case 'choice':
        if (f.combo && !f.editable) return _tapBox(label: f.name, onTap: () => _comboMenu(context));
        if (f.combo) {
          return _TextBox(field: f, fontPx: fontPx, onCommit: (v) => overlay.onChanged(f, v), onMenu: () => _comboMenu(context));
        }
        return _tapBox(label: f.name, onTap: () => _listDialog(context));
      case 'signature':
        return _tapBox(
          label: _t('addSignature', 'Add signature'),
          onTap: () => overlay.onSignatureTap?.call(f),
          child: f.hasAppearance
              ? null
              : LayoutBuilder(
                  builder: (_, c) => c.maxHeight < 10
                      ? const SizedBox.shrink()
                      : FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Padding(
                            padding: const EdgeInsets.all(4),
                            child: Row(mainAxisSize: MainAxisSize.min, children: [
                              const Icon(Icons.draw_outlined, color: NexPdfFormOverlay.focusBorder),
                              const SizedBox(width: 4),
                              Text(_t('sign', 'Sign'), style: const TextStyle(color: NexPdfFormOverlay.focusBorder)),
                            ]),
                          ),
                        ),
                ),
        );
      default:
        return _TextBox(field: f, fontPx: fontPx, onCommit: (v) => overlay.onChanged(f, v));
    }
  }

  Future<void> _comboMenu(BuildContext context) async {
    final box = context.findRenderObject() as RenderBox?;
    final ov = Overlay.maybeOf(context)?.context.findRenderObject() as RenderBox?;
    if (box == null || ov == null || field.options.isEmpty) return;
    final topLeft = box.localToGlobal(Offset.zero, ancestor: ov);
    final bottomRight = box.localToGlobal(box.size.bottomRight(Offset.zero), ancestor: ov);
    final pos = RelativeRect.fromRect(Rect.fromPoints(topLeft, bottomRight), Offset.zero & ov.size);
    final current = field.text;
    final picked = await showMenu<String>(
      context: context,
      position: pos,
      items: [
        for (final o in field.options)
          PopupMenuItem(
            key: ValueKey('form.option.${o.value}'),
            value: o.value,
            child: Row(children: [
              SizedBox(width: 24, child: o.value == current ? const Icon(Icons.check, size: 18) : null),
              Flexible(child: Text(o.text.isEmpty ? o.value : o.text)),
            ]),
          ),
      ],
    );
    if (picked != null && picked != current) overlay.onChanged(field, picked);
  }

  Future<void> _listDialog(BuildContext context) async {
    final f = field;
    final picked = await showDialog<List<String>>(
      context: context,
      builder: (_) => _ListDialog(field: f, translate: _t),
    );
    if (picked == null) return;
    final before = f.values;
    if (picked.length == before.length && picked.every(before.contains)) return;
    if (f.multiSelect && overlay.onChangedMulti != null) {
      overlay.onChangedMulti!(f, picked);
    } else {
      overlay.onChanged(f, picked.isEmpty ? '' : picked.first);
    }
  }
}

class _ListDialog extends StatefulWidget {
  final NexPdfFormField field;
  final String Function(String, String) translate;
  const _ListDialog({required this.field, required this.translate});

  @override
  State<_ListDialog> createState() => _ListDialogState();
}

class _ListDialogState extends State<_ListDialog> {
  late final Set<String> _sel = widget.field.values.toSet();

  @override
  Widget build(BuildContext context) {
    final f = widget.field;
    final t = widget.translate;
    return AlertDialog(
      title: Text(f.name),
      contentPadding: const EdgeInsets.symmetric(vertical: 12),
      content: SizedBox(
        width: 360,
        child: ListView(shrinkWrap: true, children: [
          for (final o in f.options)
            f.multiSelect
                ? CheckboxListTile(
                    key: ValueKey('form.option.${o.value}'),
                    value: _sel.contains(o.value),
                    title: Text(o.text.isEmpty ? o.value : o.text),
                    onChanged: (v) => setState(() => v == true ? _sel.add(o.value) : _sel.remove(o.value)),
                  )
                : ListTile(
                    key: ValueKey('form.option.${o.value}'),
                    leading: Icon(_sel.contains(o.value) ? Icons.radio_button_checked : Icons.radio_button_unchecked),
                    title: Text(o.text.isEmpty ? o.value : o.text),
                    onTap: () => Navigator.pop(context, [o.value]),
                  ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(t('cancel', 'Cancel'))),
        if (f.multiSelect)
          FilledButton(
            key: const ValueKey('form.list.done'),
            // Keep the document's option order.
            onPressed: () => Navigator.pop(context, [for (final o in f.options) if (_sel.contains(o.value)) o.value]),
            child: Text(t('done', 'Done')),
          ),
      ],
    );
  }
}

/// A text box: a light-blue box over the rendered value; tapping it opens an editor that commits
/// on submit or when it loses focus.
class _TextBox extends StatefulWidget {
  final NexPdfFormField field;
  final double fontPx;
  final ValueChanged<String> onCommit;

  /// An editable combo box: opens the option menu.
  final VoidCallback? onMenu;
  const _TextBox({required this.field, required this.fontPx, required this.onCommit, this.onMenu});

  @override
  State<_TextBox> createState() => _TextBoxState();
}

class _TextBoxState extends State<_TextBox> {
  late final TextEditingController _ctl = TextEditingController(text: widget.field.text);
  final FocusNode _focus = FocusNode();
  bool _editing = false;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus && _editing) _commit();
    });
  }

  @override
  void didUpdateWidget(_TextBox old) {
    super.didUpdateWidget(old);
    if (!_editing && _ctl.text != widget.field.text) _ctl.text = widget.field.text;
  }

  @override
  void dispose() {
    _ctl.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _start() {
    _ctl.text = widget.field.text;
    _ctl.selection = TextSelection.collapsed(offset: _ctl.text.length);
    setState(() => _editing = true);
  }

  void _commit() {
    if (!mounted) return;
    setState(() => _editing = false);
    if (_ctl.text != widget.field.text) widget.onCommit(_ctl.text);
  }

  @override
  Widget build(BuildContext context) {
    final f = widget.field;
    if (!_editing) {
      return Semantics(
        textField: true,
        label: f.name,
        value: f.password ? null : f.text,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _start,
          child: Container(
            decoration: BoxDecoration(
              color: NexPdfFormOverlay.idleFill,
              border: Border.all(color: NexPdfFormOverlay.focusBorder.withValues(alpha: 0.35), width: 0.5),
            ),
          ),
        ),
      );
    }
    final align = switch (f.align) { 'center' => TextAlign.center, 'right' => TextAlign.right, _ => TextAlign.left };
    final multi = f.multiline && !f.password;
    final style = TextStyle(fontSize: widget.fontPx, height: 1.15, color: f.textColor ?? Colors.black);
    return TextField(
      key: const ValueKey('form.editor'),
      controller: _ctl,
      focusNode: _focus,
      autofocus: true,
      style: style,
      textAlign: align,
      textAlignVertical: multi ? TextAlignVertical.top : TextAlignVertical.center,
      obscureText: f.password,
      maxLength: f.maxLen != null && f.maxLen! > 0 ? f.maxLen : null,
      maxLengthEnforcement: MaxLengthEnforcement.enforced,
      buildCounter: (_, {required currentLength, required isFocused, maxLength}) => null,
      maxLines: multi ? null : 1,
      expands: multi,
      keyboardType: multi ? TextInputType.multiline : TextInputType.text,
      textInputAction: multi ? TextInputAction.newline : TextInputAction.done,
      cursorColor: NexPdfFormOverlay.focusBorder,
      onSubmitted: multi ? null : (_) => _focus.unfocus(),
      onTapOutside: (_) => _focus.unfocus(),
      decoration: InputDecoration(
        isDense: true,
        isCollapsed: true,
        filled: true,
        fillColor: NexPdfFormOverlay.editFill,
        contentPadding: EdgeInsets.symmetric(horizontal: (widget.fontPx * 0.15).clamp(1.0, 6.0), vertical: multi ? 2 : 0),
        enabledBorder: const OutlineInputBorder(borderRadius: BorderRadius.zero, borderSide: BorderSide(color: NexPdfFormOverlay.focusBorder)),
        focusedBorder: const OutlineInputBorder(borderRadius: BorderRadius.zero, borderSide: BorderSide(color: NexPdfFormOverlay.focusBorder, width: 1.5)),
        suffixIcon: widget.onMenu == null
            ? null
            : GestureDetector(onTap: widget.onMenu, child: Icon(Icons.arrow_drop_down, size: widget.fontPx * 1.2)),
        suffixIconConstraints: const BoxConstraints(),
      ),
    );
  }
}
