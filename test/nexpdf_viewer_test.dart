// The viewer widget over a real document: pages render on the worker isolate, and the tool row only
// offers what the document API can do.
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexpdf_flutter/nexpdf_flutter.dart';

void main() {
  final root = Directory.current.parent.parent.path;
  final libName = Platform.isMacOS ? 'libnexpdf_ffi.dylib' : Platform.isWindows ? 'nexpdf_ffi.dll' : 'libnexpdf_ffi.so';
  final libPath = ['release', 'debug'].map((p) => '$root/target/$p/$libName').firstWhere((p) => File(p).existsSync(),
      orElse: () => '$root/target/release/$libName');
  final pdfPath = '$root/sdks/flutter/test/fixtures/contrato.pdf';
  final skip = !File(libPath).existsSync() || !File(pdfPath).existsSync() ? 'engine or sample not built' : null;

  testWidgets('renders off the UI isolate, offers only backed tools and releases the worker', (tester) async {
    final doc = NexPdfFlutter.fromPath(libPath).open(File(pdfPath).readAsBytesSync());
    final controller = NexPdfViewerController();
    final events = <String>[];
    await tester.runAsync(() async {
      await tester.pumpWidget(MaterialApp(
        home: NexPdfViewerWidget(
          document: doc,
          controller: controller,
          onEvent: (t, d) => events.add(t),
          config: NexPdfUIConfig.fromJson({'modeConfig': {'initialMode': 'annotations'}}),
        ),
      ));
      // Wait for the worker to answer (geometry, then the image).
      for (var i = 0; i < 100 && find.byType(Image).evaluate().isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await tester.pump();
      }
    });
    expect(find.byType(Image), findsWidgets);
    expect(events, contains('documentLoaded'));
    // Tools the API backs are there; arc, polyline and link are not.
    expect(find.byKey(const ValueKey('tool.highlight')), findsOneWidget);
    expect(find.byKey(const ValueKey('tool.eraser')), findsOneWidget);
    expect(find.byKey(const ValueKey('tool.arc')), findsNothing);
    expect(find.byKey(const ValueKey('tool.polyline')), findsNothing);
    expect(find.byKey(const ValueKey('tool.link')), findsNothing);
    expect(find.byKey(const ValueKey('tool.image')), findsNothing); // needs signatureImagePicker

    await tester.runAsync(() async {
      await tester.pumpWidget(const SizedBox());
      // The release is a chain of futures started inside the widget tester's fake-async zone;
      // it only advances when the tester pumps, so pump while waiting (bounded: 10 s).
      var released = false;
      unawaited(controller.released.then((_) => released = true));
      for (var i = 0; i < 200 && !released; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await tester.pump();
      }
      expect(released, isTrue, reason: 'the worker was not released within 10 s');
    });
    doc.dispose();
  }, skip: skip != null);
}
