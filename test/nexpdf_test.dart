// Runs against the desktop engine: cargo build --release -p nexpdf-ffi (or a debug build)
import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexpdf_flutter/nexpdf_flutter.dart';

void main() {
  final root = Directory.current.parent.parent.path;
  final libName = Platform.isMacOS ? 'libnexpdf_ffi.dylib' : Platform.isWindows ? 'nexpdf_ffi.dll' : 'libnexpdf_ffi.so';
  // The release engine, else a debug build.
  final libPath = ['release', 'debug'].map((p) => '$root/target/$p/$libName').firstWhere((p) => File(p).existsSync(),
      orElse: () => '$root/target/release/$libName');
  // NEXPDF_LICENSE is a key or license.xml path for platform $NEXPDF_PLATFORM (default "server")
  // and app id $NEXPDF_APP_ID (default "sdk-tests").
  final license = Platform.environment['NEXPDF_LICENSE'] ?? '';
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

  // The viewer renders on a worker isolate, whose replies arrive in real time: pumpAndSettle cannot
  // wait for them (the fake-async clock never settles the page's progress indicator).
  Future<void> settle(WidgetTester t) => t.runAsync(() async {
        for (var i = 0; i < 8; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 40));
          await t.pump(const Duration(milliseconds: 50));
        }
      });
  // Removes the viewer, waits for its worker to exit, then frees the document.
  Future<void> release(WidgetTester t, NexPdfViewerController c, NexPdfDocument d) async {
    var done = false;
    await t.runAsync(() async {
      await t.pumpWidget(const SizedBox());
      unawaited(c.released.then((_) => done = true));
      for (var i = 0; i < 200 && !done; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await t.pump();
      }
    });
    expect(done, isTrue, reason: 'the worker was not released within 10 s');
    d.dispose();
  }

  testWidgets('viewer widget pages through the document', (tester) async {
    final doc = await tester.runAsync(() => sdk.openFile(pdfPath));
    final events = <String>[];
    final ctl = NexPdfViewerController();
    await tester.pumpWidget(MaterialApp(home: NexPdfViewerWidget(document: doc!, controller: ctl, onEvent: (t, d) => events.add('$t:${d['page'] ?? ''}'))));
    await tester.pump();
    expect(find.text('1 / 3'), findsOneWidget);
    await tester.fling(find.byType(PageView), const Offset(-600, 0), 2000);
    await settle(tester);
    expect(find.text('2 / 3'), findsOneWidget);
    expect(events, contains('pageChanged:2'));
    await release(tester, ctl, doc);
  }, skip: skip != null);

  testWidgets('search button finds matches, steps through them and highlights them', (tester) async {
    final doc = await tester.runAsync(() => sdk.openFile(pdfPath));
    final events = <String>[];
    final ctl = NexPdfViewerController();
    await tester.pumpWidget(MaterialApp(home: NexPdfViewerWidget(document: doc!, controller: ctl, onEvent: (t, d) => events.add(t))));
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('search')));
    await settle(tester);
    await tester.enterText(find.byKey(const ValueKey('search.field')), 'contrato');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await settle(tester);
    expect(find.text('1 / 2'), findsOneWidget);
    expect(find.text('1 / 3'), findsOneWidget); // still on page 1
    expect(find.byKey(const ValueKey('hits.0')), findsOneWidget);
    expect(events, contains('searchCompleted'));

    await tester.tap(find.byKey(const ValueKey('search.next')));
    await settle(tester);
    expect(find.text('2 / 2'), findsOneWidget);
    expect(find.text('3 / 3'), findsOneWidget); // jumped to page 3
    expect(find.byKey(const ValueKey('hits.2')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('search.next'))); // wraps around
    await settle(tester);
    expect(find.text('1 / 2'), findsOneWidget);
    expect(find.text('1 / 3'), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('search.field')), 'inexistente');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await settle(tester);
    expect(find.text('No matches'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('search.close')));
    await settle(tester);
    expect(find.byKey(const ValueKey('search.field')), findsNothing);
    expect(find.byKey(const ValueKey('search')), findsOneWidget);
    await release(tester, ctl, doc);
  }, skip: skip != null);

  test('invoke reaches every C function by name', () {
    expect(sdk.invoke('version'), isA<String>());
    expect(sdk.invoke('nexpdf_version'), sdk.invoke('version'));
    final h = sdk.invoke('open_bytes', [File(pdfPath).readAsBytesSync()]) as int;
    expect(sdk.invoke('page_count', [h]), 3);
    expect(sdk.invoke('extract_page_text', [h, 1]), contains('renda mensal'));
    final png = base64Decode(sdk.invoke('render_thumb_png', [h, 0, 64]) as String);
    expect(png.sublist(1, 4), 'PNG'.codeUnits);
    final view = jsonDecode(sdk.invoke('page_view_json', [h, 0]) as String) as Map;
    expect(view['width'], closeTo(595.3, 0.5));
    expect(sdk.invoke('close', [h]), true);
    expect(() => sdk.invoke('page_count', [h]), throwsA(isA<NexPdfException>().having((e) => e.message, 'message', contains('handle'))));
    expect(() => sdk.invoke('no_such_function'), throwsA(isA<NexPdfException>()));
    final doc = sdk.open(File(pdfPath).readAsBytesSync());
    expect(() => sdk.invoke('page_count', [doc]), throwsArgumentError);
    doc.dispose();
  }, skip: skip);

  test('word comparison (viewer module) and the 1.1 calls', () {
    final a = sdk.open(_simplePdf(['The quick brown fox jumps over the lazy dog.', 'Payment is due in thirty days.']));
    final b = sdk.open(_simplePdf(['The quick red fox jumps over the lazy dog.', 'Payment is due in thirty days.']));
    final diff = a.compareText(b);
    final changes = (diff['changes'] as List).cast<Map<String, Object?>>();
    expect(changes.any((c) => '${c['old_text']}'.contains('brown') && '${c['new_text']}'.contains('red')), isTrue, reason: '$diff');
    final marked = sdk.open(a.compareAnnotate(b, options: {'output': 'both'}));
    expect(marked.pageCount, 2);
    marked.dispose();

    if (license.isEmpty) {
      // Licensed modules fail with the engine's license error, raised as NexPdfException.
      final licenseError = throwsA(isA<NexPdfException>().having((e) => e.message.toLowerCase(), 'message', contains('licen')));
      expect(() => sdk.templateHtmlToPdf('<p>{{name}}</p>', {'name': 'Ana'}), licenseError);
      expect(() => sdk.templateDocxToPdf(Uint8List.fromList([1, 2, 3]), {}), licenseError);
      expect(() => sdk.templateDocxFill(Uint8List.fromList([1, 2, 3]), {}), licenseError);
      expect(() => a.fillTemplate({'x': 1}), licenseError);
      expect(() => a.extractTables(), licenseError);
      expect(() => a.extractKeyValues(), licenseError);
      expect(() => a.extractionPrompt({'total': 'number'}), licenseError);
      expect(() => a.validateExtraction({'total': 'number'}, '{"total": 3}'), licenseError);
      expect(() => sdk.validateExtraction({'total': 'number'}, '{"total": 3}'), licenseError);
      expect(() => a.classify(['invoice', 'contract']), licenseError);
      expect(() => a.xfaInfo(), licenseError);
      expect(() => a.xfaExportData(format: 'json'), licenseError);
      expect(() => a.xfaImportData('{}', format: 'json'), licenseError);
      expect(() => a.xfaToAcroform(), licenseError);
      expect(() => a.xfaFlatten(), licenseError);
      expect(() => a.xfaRemove(), licenseError);
      expect(() => a.readBarcodes(), licenseError);
      expect(() => sdk.readBarcodesImage(Uint8List.fromList([0x89, 0x50, 0x4e, 0x47])), licenseError);
      expect(() => a.addBarcode(0, (72, 72, 172, 172), format: 'qr_code', text: 'hi'), licenseError);
      expect(() => a.replyToAnnotation(0, 1, 0, author: 'Ana', text: 'ok'), licenseError);
      expect(() => a.annotationReplies(0, 1, 0), licenseError);
      expect(() => a.setAnnotationState(0, 1, 0, author: 'Ana', state: 'Accepted'), licenseError);
      expect(() => a.addDocumentTimestamp({'tsa_url': 'http://127.0.0.1:9/'}), licenseError);
      expect(() => sdk.addDocumentTimestampBytes(Uint8List.fromList('%PDF-'.codeUnits), {'tsa_url': 'http://127.0.0.1:9/'}), licenseError);
      expect(() => a.prepareDocumentTimestamp(), licenseError);
      expect(() => sdk.documentTimestampRequest(Uint8List.fromList('%PDF-'.codeUnits)), licenseError);
      expect(() => sdk.completeDocumentTimestamp(Uint8List.fromList('%PDF-'.codeUnits), Uint8List.fromList([0x30])), licenseError);
      expect(() => a.validatePdfa(level: '2b'), licenseError);
      expect(() => a.validatePdfua(), licenseError);
      expect(a.convertPdfaLevel(), isFalse);
      expect(() => sdk.ocrLoadModel({'kind': 'detection'}, Uint8List(1)), licenseError);
      expect(() => sdk.ocrModels(), licenseError);
      expect(() => sdk.ocrUnloadModels(), licenseError);
      expect(() => a.syncExport(), licenseError);
      expect(() => a.syncExportLocal(), licenseError);
      expect(() => a.syncApply('{"format":"nexpdf-sync/1","changes":[]}'), licenseError);
      expect(() => a.syncSnapshot(), licenseError);
      expect(() => a.syncSetClientId('tablet-1'), licenseError);
      expect(() => sdk.invoke('xfa_info_json', [1]), throwsA(isA<NexPdfException>()));
    } else {
      // The licensed half: activate here (the license test at the end activates it again).
      final key = File(license).existsSync() ? File(license).readAsStringSync() : license;
      sdk.activateLicense(key,
          appId: Platform.environment['NEXPDF_APP_ID'] ?? 'sdk-tests', platform: Platform.environment['NEXPDF_PLATFORM'] ?? 'server');
      final t = sdk.templateHtmlToPdf('<h1>Invoice {{number}}</h1><p>{{customer.name | upper}}</p>', {
        'number': 'A-7',
        'customer': {'name': 'Ana'},
      });
      expect(t.toMarkdown(), allOf(contains('A-7'), contains('ANA')));
      t.addBarcode(0, (72, 72, 172, 172), format: 'qr_code', text: 'NEXPDF-1.1');
      expect(t.readBarcodes(pageIndex: 0).map((c) => (c as Map)['text']), contains('NEXPDF-1.1'));
      expect(t.extractTables(), contains('tables'));
      expect(t.extractKeyValues(), contains('pairs'));
      expect(t.validateExtraction({'number': 'string'}, '{"number":"A-7"}')['valid'], isTrue);
      expect(t.xfaInfo()['has_xfa'], isFalse);
      expect(t.validatePdfa(level: '2b'), contains('compliant'));
      expect(t.validatePdfua()['level'], startsWith('PDF/UA'));
      t.syncSetClientId('tablet-1');
      expect(t.syncExport(), contains('changes'));
      expect(t.syncSnapshot(), isA<Map>());
      expect(sdk.ocrModels(), isA<List>());
      t.dispose();
    }
    a.dispose();
    b.dispose();
  }, skip: skip);

  // Runs last: the license is process-wide.
  test('activates trial and commercial licenses', () {
    expect(() => sdk.activateLicense('garbage', appId: 'x', platform: 'server'), throwsA(isA<NexPdfException>()));
    final key = File(license).existsSync() ? File(license).readAsStringSync() : license;
    final code = sdk.activateLicense(key,
        appId: Platform.environment['NEXPDF_APP_ID'] ?? 'sdk-tests', platform: Platform.environment['NEXPDF_PLATFORM'] ?? 'server');
    // 2 = commercial, 1 = trial: both are a successful activation.
    expect(code, inInclusiveRange(1, 2));
  }, skip: skip ?? (license.isEmpty ? 'set NEXPDF_LICENSE' : null));
}

/// A one-page PDF with [lines] of Helvetica text, built by hand (opening it needs no license).
Uint8List _simplePdf(List<String> lines) {
  final content = StringBuffer('BT /F1 14 Tf 72 720 Td 18 TL\n');
  for (final l in lines) {
    content.write('(${l.replaceAll(r'\', r'\\').replaceAll('(', r'\(').replaceAll(')', r'\)')}) Tj T*\n');
  }
  content.write('ET');
  final objs = [
    '<< /Type /Catalog /Pages 2 0 R >>',
    '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
    '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Resources << /Font << /F1 5 0 R >> >> /Contents 4 0 R >>',
    '<< /Length ${content.length} >>\nstream\n$content\nendstream',
    '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>',
  ];
  final sb = StringBuffer('%PDF-1.7\n');
  final offsets = <int>[];
  for (var i = 0; i < objs.length; i++) {
    offsets.add(sb.length);
    sb.write('${i + 1} 0 obj\n${objs[i]}\nendobj\n');
  }
  final xref = sb.length;
  sb.write('xref\n0 ${objs.length + 1}\n0000000000 65535 f \n');
  for (final o in offsets) {
    sb.write('${o.toString().padLeft(10, '0')} 00000 n \n');
  }
  sb.write('trailer\n<< /Size ${objs.length + 1} /Root 1 0 R >>\nstartxref\n$xref\n%%EOF\n');
  return Uint8List.fromList(latin1.encode(sb.toString()));
}
