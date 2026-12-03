// The background-isolate worker against the desktop engine: cargo build -p nexpdf-ffi (debug or release).
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:nexpdf_flutter/nexpdf_flutter.dart';

void main() {
  final root = Directory.current.parent.parent.path;
  final libName = Platform.isMacOS ? 'libnexpdf_ffi.dylib' : Platform.isWindows ? 'nexpdf_ffi.dll' : 'libnexpdf_ffi.so';
  final libPath = ['release', 'debug'].map((p) => '$root/target/$p/$libName').firstWhere((p) => File(p).existsSync(),
      orElse: () => '$root/target/release/$libName');
  final pdfPath = '$root/sdks/flutter/test/fixtures/contrato.pdf';
  final skip = !File(libPath).existsSync() || !File(pdfPath).existsSync() ? 'engine or sample not built' : null;

  test('renders, edits and saves on a background isolate', () async {
    final sdk = NexPdfFlutter.fromPath(libPath);
    final doc = await sdk.openFile(pdfPath);
    final worker = await NexPdfWorker.spawn(doc);

    expect(await worker.call<int>('pageCount'), 3);
    final png = await worker.call<Uint8List>('render', [0, 36.0]);
    expect(png.sublist(1, 4), 'PNG'.codeUnits);
    final view = await worker.call<Map>('pageView', [0]);
    expect((view['width'] as num).toDouble(), closeTo(595.3, 0.5));

    // Requests queued behind a running one can be cancelled; the running one is not interrupted.
    final first = worker.call<Uint8List>('render', [1, 300.0]);
    final id = worker.newId();
    final stale = worker.call<Uint8List>('render', [2, 300.0], id);
    worker.cancel(id);
    expect((await first).isNotEmpty, isTrue);
    await expectLater(stale, throwsA(isA<NexPdfCancelled>()));

    // Engine errors come back as NexPdfException, and the worker keeps serving.
    await expectLater(worker.call<Uint8List>('render', [99, 72.0]), throwsA(isA<NexPdfException>()));
    // Editing needs a license: without one the engine's error comes back as an exception.
    final licensed = (Platform.environment['NEXPDF_LICENSE'] ?? '').isNotEmpty;
    var pages = 3;
    if (licensed) {
      expect(await worker.call<int>('addBlankPage'), greaterThan(0));
      pages = 4;
    } else {
      await expectLater(worker.call<int>('addBlankPage'), throwsA(isA<NexPdfException>().having((e) => e.message.toLowerCase(), 'message', contains('licen'))));
    }
    expect(await worker.call<int>('pageCount'), pages);
    final saved = await worker.call<Uint8List>('save');
    expect(String.fromCharCodes(saved.sublist(0, 5)), '%PDF-');
    expect((await worker.call<List>('search', ['mensal'])).length, 1);

    // Closing waits for the isolate to exit; the borrowed handle is still valid and owned by `doc`.
    await worker.close();
    expect(doc.pageCount, pages);
    doc.dispose();
  }, skip: skip);
}
