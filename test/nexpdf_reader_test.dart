// NexPdfReader.openForResult against a mocked platform channel: the saved bytes come back from the
// temporary file the native side wrote, and the file is deleted.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexpdf_flutter/nexpdf_flutter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('nexpdf/reader');
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('a modified document comes back as bytes and its temporary file is deleted', () async {
    final dir = Directory.systemTemp.createTempSync('nexpdf-reader-test');
    addTearDown(() => dir.deleteSync(recursive: true));
    final f = File('${dir.path}/out.pdf')..writeAsBytesSync([0x25, 0x50, 0x44, 0x46]);
    MethodCall? seen;
    messenger.setMockMethodCallHandler(channel, (call) async {
      seen = call;
      return {'modified': true, 'path': f.path, 'fileName': 'edited.pdf'};
    });
    final r = await NexPdfReader.openForResult(document: Uint8List.fromList([1, 2, 3]), fileName: 'a.pdf');
    expect(seen!.method, 'openForResult');
    expect(r.modified, isTrue);
    expect(r.fileName, 'edited.pdf');
    expect(r.bytes, [0x25, 0x50, 0x44, 0x46]);
    expect(f.existsSync(), isFalse);
  });

  test('an untouched document reports modified false and no bytes', () async {
    messenger.setMockMethodCallHandler(channel, (call) async => {'modified': false, 'fileName': 'a.pdf'});
    final r = await NexPdfReader.openForResult(fileName: 'a.pdf');
    expect(r.modified, isFalse);
    expect(r.bytes, isNull);
  });
}
