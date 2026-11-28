// Runs against the desktop engine: cargo build --release -p nexpdf-ffi
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexpdf_flutter/nexpdf_flutter.dart';

void main() {
  final root = Directory.current.parent.parent.path;
  final libPath = '$root/target/release/${Platform.isMacOS ? 'libnexpdf_ffi.dylib' : Platform.isWindows ? 'nexpdf_ffi.dll' : 'libnexpdf_ffi.so'}';
  final pdfPath = '$root/sdks/flutter/test/fixtures/contrato.pdf';
  final skip = !File(libPath).existsSync() || !File(pdfPath).existsSync() ? 'engine or sample not built' : null;

  late NexPdfFlutter sdk;
  setUpAll(() {
    if (skip == null) sdk = NexPdfFlutter(DynamicLibrary.open(libPath));
  });

  test('opens, measures, renders, searches and saves', () async {
    final doc = await sdk.openFile(pdfPath);
    expect(doc.pageCount, 3);
    expect(doc.pageSize(0).width, closeTo(595.3, 0.5));
    final png = doc.renderPagePng(1, dpi: 72);
    expect(png.sublist(1, 4), 'PNG'.codeUnits);
    expect(doc.toMarkdown(), contains('renda mensal'));
    final hits = doc.search('mensal');
    expect(hits.single.page, 1);
    expect(hits.single.context, contains('renda mensal'));
    expect(hits.single.urx, greaterThan(hits.single.llx));
    expect(doc.search('contrato').map((h) => h.page), [0, 2]);
    expect((doc.ask('quando termina o contrato?')['passages'] as List).first['page'], 2);
    final saved = doc.save();
    expect(String.fromCharCodes(saved.sublist(0, 5)), '%PDF-');
    doc.dispose();
    expect(doc.isDisposed, isTrue);
    expect(() => doc.pageCount, throwsStateError);
  }, skip: skip);

  test('reports why a document does not open', () {
    expect(() => sdk.open(Uint8List.fromList('not a pdf'.codeUnits)), throwsA(isA<NexPdfException>()));
  }, skip: skip);

  testWidgets('viewer widget pages through the document', (tester) async {
    final doc = await tester.runAsync(() => sdk.openFile(pdfPath));
    final events = <String>[];
    await tester.pumpWidget(MaterialApp(home: NexPdfViewerWidget(document: doc!, onEvent: (t, d) => events.add('$t:${d['page'] ?? ''}'))));
    await tester.pump();
    expect(find.text('1 / 3'), findsOneWidget);
    await tester.fling(find.byType(PageView), const Offset(-600, 0), 2000);
    await tester.pumpAndSettle();
    expect(find.text('2 / 3'), findsOneWidget);
    expect(events, contains('pageChanged:2'));
    doc.dispose();
  }, skip: skip != null);

  testWidgets('search button finds matches, steps through them and highlights them', (tester) async {
    final doc = await tester.runAsync(() => sdk.openFile(pdfPath));
    final events = <String>[];
    await tester.pumpWidget(MaterialApp(home: NexPdfViewerWidget(document: doc!, onEvent: (t, d) => events.add(t))));
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('search')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('search.field')), 'contrato');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.text('1 / 2'), findsOneWidget);
    expect(find.text('1 / 3'), findsOneWidget); // still on page 1
    expect(find.byKey(const ValueKey('hits.0')), findsOneWidget);
    expect(events, contains('searchCompleted'));

    await tester.tap(find.byKey(const ValueKey('search.next')));
    await tester.pumpAndSettle();
    expect(find.text('2 / 2'), findsOneWidget);
    expect(find.text('3 / 3'), findsOneWidget); // jumped to page 3
    expect(find.byKey(const ValueKey('hits.2')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('search.next'))); // wraps around
    await tester.pumpAndSettle();
    expect(find.text('1 / 2'), findsOneWidget);
    expect(find.text('1 / 3'), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('search.field')), 'inexistente');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(find.text('No matches'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('search.close')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('search.field')), findsNothing);
    expect(find.byKey(const ValueKey('search')), findsOneWidget);
    doc.dispose();
  }, skip: skip != null);

  // Runs last: the license is process-wide. NEXPDF_LICENSE is a key or license.xml path for platform
  // $NEXPDF_PLATFORM (default "server") and app id $NEXPDF_APP_ID (default "sdk-tests").
  final license = Platform.environment['NEXPDF_LICENSE'] ?? '';
  test('activates trial and commercial licenses', () {
    expect(() => sdk.activateLicense('garbage', appId: 'x', platform: 'server'), throwsA(isA<NexPdfException>()));
    final key = File(license).existsSync() ? File(license).readAsStringSync() : license;
    final code = sdk.activateLicense(key,
        appId: Platform.environment['NEXPDF_APP_ID'] ?? 'sdk-tests', platform: Platform.environment['NEXPDF_PLATFORM'] ?? 'server');
    // 2 = commercial, 1 = trial: both are a successful activation.
    expect(code, inInclusiveRange(1, 2));
  }, skip: skip ?? (license.isEmpty ? 'set NEXPDF_LICENSE' : null));
}
