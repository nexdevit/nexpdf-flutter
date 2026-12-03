// The generated typed API (lib/nexpdf_generated.dart) against the desktop engine (a release or
// debug build of nexpdf-ffi). NEXPDF_LICENSE is a key or license.xml path for platform "server"
// and app id $NEXPDF_APP_ID (default "nexpdf-webviewer"); without it only the unlicensed calls run.
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nexpdf_flutter/nexpdf_flutter.dart';

void main() {
  final root = Directory.current.parent.parent.path;
  final libName = Platform.isMacOS ? 'libnexpdf_ffi.dylib' : Platform.isWindows ? 'nexpdf_ffi.dll' : 'libnexpdf_ffi.so';
  final libPath = ['release', 'debug'].map((p) => '$root/target/$p/$libName').firstWhere((p) => File(p).existsSync(),
      orElse: () => '$root/target/release/$libName');
  final license = Platform.environment['NEXPDF_LICENSE'] ?? '';
  final skip = !File(libPath).existsSync() ? 'engine not built' : null;
  final licensed = skip ?? (license.isEmpty ? 'set NEXPDF_LICENSE' : null);

  late NexPdfFlutter sdk;
  setUpAll(() {
    if (skip != null) return;
    sdk = NexPdfFlutter(DynamicLibrary.open(libPath));
    if (license.isNotEmpty) {
      final key = File(license).existsSync() ? File(license).readAsStringSync() : license;
      sdk.activateLicense(key, appId: Platform.environment['NEXPDF_APP_ID'] ?? 'nexpdf-webviewer', platform: 'server');
    }
  });

  test('every header function has a typed method', () {
    final header = File('$root/crates/nexpdf-ffi/include/nexpdf.h').readAsStringSync();
    final names = RegExp(r'\b(nexpdf_\w+)\s*\(').allMatches(header).map((m) => m[1]!).toSet()
      ..removeAll(['nexpdf_free', 'nexpdf_free_string', 'nexpdf_free_bytes', 'nexpdf_last_error', 'nexpdf_clear_error',
        'nexpdf_version', 'nexpdf_set_tsa_callback']);
    final lib = File('$root/sdks/flutter/lib/nexpdf.dart').readAsStringSync() +
        File('$root/sdks/flutter/lib/nexpdf_generated.dart').readAsStringSync();
    final bound = RegExp(r"'(nexpdf_\w+)'").allMatches(lib).map((m) => m[1]!).toSet();
    expect(names.difference(bound), isEmpty);
  }, skip: skip);

  test('text geometry, comparison and barcodes', () {
    final a = sdk.open(_textPdf('alpha beta gamma'));
    final b = sdk.open(_textPdf('alpha delta gamma'));
    final words = a.pageWords(0) as Map<String, Object?>;
    expect((words['words'] as List).map((w) => (w as Map)['text']), containsAll(['alpha', 'beta', 'gamma']));
    expect(a.extractPageText(0), contains('beta'));
    expect(jsonEncode(a.compareText(b)), contains('delta'));
    if (licensed == null) {
      expect(a.addBarcodeEx(0, 72, 400, 272, 600, 'qr_code', 'Flutter ✓', {'quiet_zone': 4}), 1);
      expect(jsonEncode(a.readBarcodes(pageIndex: 0)), contains('Flutter ✓'));
    }
    a.dispose();
    b.dispose();
  }, skip: skip);

  test('errors become NexPdfException', () {
    final plain = sdk.open(_textPdf('no xfa'));
    expect(() => plain.xfaToAcroformJson(), throwsA(isA<NexPdfException>()));
    expect(() => sdk.signatureTimestampRequest(Uint8List.fromList([1, 2, 3]), null), throwsA(isA<NexPdfException>()));
    plain.dispose();
  }, skip: skip);

  test('1.1 conversions, conformance, XFA, templates, signatures and sync', () {
    final doc = sdk.open(_textPdf('conformance'));
    expect((doc.convertPdfaJson('2b', 0, 1) as Map).containsKey('compliant'), isTrue);
    expect((sdk.open(_textPdf('accessible')).convertPdfua(1, 'en-US') as Map)['profile'], isNotNull);
    expect((doc.validatePdfuaPart(2) as Map).containsKey('compliant'), isTrue);
    expect(sdk.ocrModels(), isA<List>());

    final xfa = sdk.open(_xfaPdf());
    expect((xfa.xfaRunScripts() as Map).containsKey('data_changed'), isTrue);
    expect(xfa.xfaExportData(format: 'json'), contains('42'));
    expect((xfa.xfaToAcroformJson({'scripts': true}) as Map).containsKey('fields'), isTrue);

    final docx = File('$root/sdks/android/src/test/resources/office.docx').readAsBytesSync();
    final word = sdk.openDocxWithOptionsJson(docx, {'show_comments': true});
    expect(word.pageCount, greaterThanOrEqualTo(1));
    final sheet = sdk.openXlsxWithClock(word.toXlsx(), 1.7e9);
    expect(sheet.pageCount, greaterThanOrEqualTo(1));
    final t = sdk.templateHtmlToPdf('<p>Hello {{name}}</p>', {'name': 'Ana ✓'});
    expect(t.extractPageText(0), contains('Ana'));

    final signed = doc.signPkcs12(Uint8List(0), null, {'name': 'Ana'});
    expect(sdk.signatureTimestampRequest(signed, null).first, 0x30);
    expect(sdk.ltvRequests(signed), isA<List>());
    expect(sdk.validateLta(signed, null), isA<Map>());

    final a = sdk.open(_textPdf('sync a'));
    final b = sdk.open(_textPdf('sync b'));
    a.syncSetClientId('flutter-a');
    b.syncSetClientId('flutter-b');
    expect(a.addAnnotation(0, 'highlight', '#ffcc00', 0.5, 'note ✓', 70, 715, 200, 740), 1);
    final applied = b.syncApply(a.syncExportLocal());
    expect(applied['ok'], isTrue);
    expect(jsonEncode(b.syncExport()), contains('note ✓'));
    for (final d in [doc, xfa, word, sheet, t, a, b]) {
      d.dispose();
    }
  }, skip: licensed);
}

Uint8List _pdf(List<String> objs) {
  final sb = StringBuffer('%PDF-1.7\n');
  final offsets = <int>[];
  for (var i = 0; i < objs.length; i++) {
    offsets.add(latin1.encode(sb.toString()).length);
    sb.write('${i + 1} 0 obj\n${objs[i]}\nendobj\n');
  }
  final xref = latin1.encode(sb.toString()).length;
  sb.write('xref\n0 ${objs.length + 1}\n0000000000 65535 f \n');
  for (final o in offsets) {
    sb.write('${o.toString().padLeft(10, '0')} 00000 n \n');
  }
  sb.write('trailer\n<< /Size ${objs.length + 1} /Root 1 0 R >>\nstartxref\n$xref\n%%EOF\n');
  return Uint8List.fromList(latin1.encode(sb.toString()));
}

String _stream(String data) => '<< /Length ${latin1.encode(data).length} >>\nstream\n$data\nendstream';

Uint8List _textPdf(String text) => _pdf([
      '<< /Type /Catalog /Pages 2 0 R >>',
      '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
      '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /Font << /F1 5 0 R >> >> /Contents 4 0 R >>',
      _stream('BT /F1 18 Tf 72 720 Td ($text) Tj ET'),
      '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>',
    ]);

Uint8List _xfaPdf() => _pdf([
      '<< /Type /Catalog /Pages 2 0 R /AcroForm << /Fields [] /XFA 4 0 R >> >>',
      '<< /Type /Pages /Kids [3 0 R] /Count 1 >>',
      '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] >>',
      _stream('<xdp:xdp xmlns:xdp="http://ns.adobe.com/xdp/">'
          '<template xmlns="http://www.xfa.org/schema/xfa-template/3.3/"><subform name="form1" layout="tb">'
          '<pageSet><pageArea name="P1"><contentArea x="0.25in" y="0.25in" w="8in" h="10.5in"/>'
          '<medium stock="letter" short="8.5in" long="11in"/></pageArea></pageSet>'
          '<field name="a" w="2in" h="0.3in"><ui><numericEdit/></ui></field>'
          '<field name="b" w="2in" h="0.3in"><ui><numericEdit/></ui>'
          '<calculate><script contentType="application/x-javascript">a + 1</script></calculate></field>'
          '</subform></template>'
          '<xfa:datasets xmlns:xfa="http://www.xfa.org/schema/xfa-data/1.0/"><xfa:data><form1><a>41</a><b></b></form1></xfa:data></xfa:datasets>'
          '</xdp:xdp>'),
    ]);
