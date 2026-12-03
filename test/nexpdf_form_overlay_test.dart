// Pure-Flutter tests of the form overlay and the signature dialog (no engine needed).
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexpdf_flutter/nexpdf_flutter.dart';

Map<String, Object?> _w(int page, double llx, double lly, double urx, double ury, [String? on]) =>
    {'num': 10, 'gen': 0, 'page': page, 'llx': llx, 'lly': lly, 'urx': urx, 'ury': ury, 'on_state': on};

final _json = [
  {'name': 'name', 'kind': 'text', 'value': 'Ann', 'page': 0, 'widgets': [_w(0, 10, 60, 110, 80)], 'align': 'center', 'font_size': 10, 'max_len': 5},
  {'name': 'locked', 'kind': 'text', 'value': 'x', 'read_only': true, 'page': 0, 'widgets': [_w(0, 10, 10, 50, 20)]},
  {'name': 'agree', 'kind': 'checkbox', 'value': 'Off', 'page': 0, 'widgets': [_w(0, 120, 60, 130, 70, 'Yes')]},
  {'name': 'size', 'kind': 'radio', 'value': 'S', 'page': 0, 'widgets': [_w(0, 140, 60, 150, 70, 'S'), _w(0, 155, 60, 165, 70, 'M')]},
  {
    'name': 'country', 'kind': 'choice', 'value': 'pt', 'combo': true, 'page': 0, 'widgets': [_w(0, 10, 30, 90, 45)],
    'options': [{'value': 'pt', 'text': 'Portugal'}, {'value': 'br', 'text': 'Brasil'}],
  },
  {
    'name': 'langs', 'kind': 'choice', 'value': ['en'], 'multi_select': true, 'page': 0, 'widgets': [_w(0, 100, 20, 140, 50)],
    'options': [{'value': 'en', 'text': 'English'}, {'value': 'pt', 'text': 'Português'}],
  },
  {'name': 'sig', 'kind': 'signature', 'page': 0, 'widgets': [_w(0, 150, 5, 195, 25)], 'signed': false, 'has_appearance': false},
  {'name': 'signed', 'kind': 'signature', 'page': 0, 'widgets': [_w(0, 150, 30, 195, 50)], 'signed': true},
  {'name': 'other', 'kind': 'text', 'page': 1, 'widgets': [_w(1, 10, 10, 50, 20)]},
];

void main() {
  final fields = NexPdfFormField.listFromJson(_json);
  final changes = <(String, Object)>[];
  final signed = <String>[];

  Future<void> pumpOverlay(WidgetTester tester, {NexPdfPageView? view}) async {
    changes.clear();
    signed.clear();
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            key: const ValueKey('page'),
            width: 400,
            height: 200,
            child: NexPdfFormOverlay(
              page: 0,
              view: view ?? NexPdfPageView.plain(200, 100),
              fields: fields,
              onChanged: (f, v) => changes.add((f.name, v)),
              onChangedMulti: (f, v) => changes.add((f.name, v)),
              onSignatureTap: (f) => signed.add(f.name),
            ),
          ),
        ),
      ),
    ));
  }

  Rect rectOf(WidgetTester tester, String key) {
    final origin = tester.getTopLeft(find.byKey(const ValueKey('page')));
    return tester.getRect(find.byKey(ValueKey(key))).shift(-origin);
  }

  test('parses the engine JSON', () {
    final f = fields.first;
    expect(f.kind, 'text');
    expect(f.fontSize, 10);
    expect(f.maxLen, 5);
    expect(f.widgets.single.number, 10);
    expect(fields[2].checked, isFalse);
    expect(fields[5].values, ['en']);
    expect(fields[1].canEdit, isFalse);
    expect(fields[7].canEdit, isFalse);
  });

  testWidgets('places a box per editable widget of the page, scaled', (tester) async {
    await pumpOverlay(tester);
    // 400 px for 200 pt: scale 2, y flipped.
    expect(rectOf(tester, 'form.name.0'), const Rect.fromLTWH(20, 40, 200, 40));
    expect(rectOf(tester, 'form.size.1'), const Rect.fromLTWH(310, 60, 20, 20));
    expect(find.byKey(const ValueKey('form.locked.0')), findsNothing);
    expect(find.byKey(const ValueKey('form.signed.0')), findsNothing);
    expect(find.byKey(const ValueKey('form.other.0')), findsNothing);
  });

  testWidgets('follows the page rotation', (tester) async {
    // A 100 x 200 pt page shown with /Rotate 90: 200 x 100 on screen.
    const view = NexPdfPageView(width: 200, height: 100, rotation: 90, crop: (0, 0, 100, 200), toDisplay: [0, 1, 1, 0, 0, 0]);
    await pumpOverlay(tester, view: view);
    final (l, t, r, b) = view.rectToView(10, 60, 110, 80, 2);
    expect(rectOf(tester, 'form.name.0'), Rect.fromLTRB(l, t, r, b));
    final rotated = tester.widget<RotatedBox>(find.descendant(of: find.byKey(const ValueKey('form.name.0')), matching: find.byType(RotatedBox)));
    expect(rotated.quarterTurns, 1);
  });

  testWidgets('edits a text field and commits on submit', (tester) async {
    await pumpOverlay(tester);
    await tester.tap(find.byKey(const ValueKey('form.name.0')));
    await tester.pump();
    final editor = find.byKey(const ValueKey('form.editor'));
    expect(editor, findsOneWidget);
    final tf = tester.widget<TextField>(editor);
    expect(tf.textAlign, TextAlign.center);
    expect(tf.maxLength, 5);
    expect(tf.style!.fontSize, 20); // 10 pt at scale 2
    expect(tf.controller!.text, 'Ann');
    await tester.enterText(editor, 'Beatrice');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(changes, [('name', 'Beatr')]); // max_len 5
    expect(editor, findsNothing);
  });

  testWidgets('toggles check boxes and radio buttons', (tester) async {
    await pumpOverlay(tester);
    await tester.tap(find.byKey(const ValueKey('form.agree.0')));
    await tester.tap(find.byKey(const ValueKey('form.size.0'))); // already S
    await tester.tap(find.byKey(const ValueKey('form.size.1')));
    expect(changes, [('agree', 'true'), ('size', 'M')]);
  });

  testWidgets('picks a combo box option from a menu', (tester) async {
    await pumpOverlay(tester);
    await tester.tap(find.byKey(const ValueKey('form.country.0')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Brasil'));
    await tester.pumpAndSettle();
    expect(changes, [('country', 'br')]);
  });

  testWidgets('picks several list box options in a dialog', (tester) async {
    await pumpOverlay(tester);
    await tester.tap(find.byKey(const ValueKey('form.langs.0')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Português'));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('form.list.done')));
    await tester.pumpAndSettle();
    expect(changes.single.$1, 'langs');
    expect(changes.single.$2, ['en', 'pt']);
  });

  testWidgets('a signature field asks for a signature', (tester) async {
    await pumpOverlay(tester);
    await tester.tap(find.byKey(const ValueKey('form.sig.0')));
    expect(signed, ['sig']);
  });

  test('trims transparent margins', () {
    final px = Uint8List(10 * 6 * 4);
    void set(int x, int y) => px[(y * 10 + x) * 4 + 3] = 255;
    set(3, 2);
    set(6, 4);
    final t = nexPdfTrimRgba(px, 10, 6, pad: 1)!;
    expect((t.width, t.height), (6, 5)); // x 2..7, y 1..5
    expect(t.rgba[((2 - 1) * 6 + (3 - 2)) * 4 + 3], 255);
    expect(nexPdfTrimRgba(Uint8List(16), 2, 2), isNull);
  });

  group('signature dialog', () {
    Future<Future<NexPdfSignatureImage?>> open(WidgetTester tester, {NexPdfSignatureImagePicker? pick}) async {
      late Future<NexPdfSignatureImage?> result;
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (c) => Scaffold(
            body: TextButton(onPressed: () => result = showNexPdfSignatureDialog(c, pickImage: pick), child: const Text('open')),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      return result;
    }

    Future<void> finish(WidgetTester tester) async {
      await tester.tap(find.byKey(const ValueKey('signature.done')));
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump();
      }
      await tester.pumpAndSettle();
    }

    testWidgets('Draw: strokes become a trimmed transparent picture', (tester) async {
      final result = await open(tester);
      expect(find.text('Add signature'), findsOneWidget);
      expect(find.byKey(const ValueKey('signature.tab.image')), findsNothing);
      final done = find.byKey(const ValueKey('signature.done'));
      expect(tester.widget<FilledButton>(done).onPressed, isNull);
      await tester.tap(find.byKey(ValueKey('signature.color.${nexPdfSignatureColors[1].toARGB32().toRadixString(16)}')));
      await tester.drag(find.byKey(const ValueKey('signature.pad')), const Offset(120, 30));
      await tester.pump();
      await finish(tester);
      final sig = await result;
      expect(sig, isNotNull);
      expect(sig!.rgba.length, sig.width * sig.height * 4);
      expect(sig.rgba[3], 0); // a transparent corner
      // ~120 x 30 logical px at 3x, plus the pen and padding; far smaller than the pad.
      expect(sig.width, inInclusiveRange(300, 420));
      expect(sig.height, lessThan(160));
    });

    testWidgets('Type: the typed name becomes a picture', (tester) async {
      final result = await open(tester);
      await tester.tap(find.byKey(const ValueKey('signature.tab.type')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('signature.text')), 'Ann Lee');
      await tester.pump();
      await finish(tester);
      final sig = await result;
      expect(sig, isNotNull);
      expect(sig!.width, greaterThan(sig.height));
    });

    testWidgets('Image tab uses the app picker; Cancel returns null', (tester) async {
      var asked = 0;
      final result = await open(tester, pick: (_) async {
        asked++;
        return null;
      });
      await tester.tap(find.byKey(const ValueKey('signature.tab.image')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('signature.pickImage')));
      await tester.pump();
      expect(asked, 1);
      await tester.tap(find.byKey(const ValueKey('signature.cancel')));
      await tester.pumpAndSettle();
      expect(await result, isNull);
    });
  });
}
