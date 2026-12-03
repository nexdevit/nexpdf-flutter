# NexPDF for Flutter (`nexpdf_flutter`)

> This repository holds the open-source (MIT) bindings and viewer components of **NexPDF**, a commercial PDF SDK.
> The NexPDF engine it calls is proprietary and distributed separately as binaries; viewing works
> without a key, and every other feature needs a NexPDF license key. The engine for each release is
> attached to this repository's [Releases](../../releases). Synced from the NexPDF source tree at
> commit `b61e37f`.


- **`NexPdfReader`** presents the complete native reader, the same screen as in the iOS and Android SDKs, from Dart.
- **`NexPdfViewerWidget`** is a lighter, pure-Flutter viewer that renders pages over `dart:ffi`.
- **Configuration:** both take the shared UI configuration (`NexPdfUIConfig`). See sdks/ui-config.

```dart
import 'package:nexpdf_flutter/nexpdf_flutter.dart';

final config = NexPdfUIConfig.fromJson({
  'modeConfig': {'availableModes': ['viewer', 'annotations']},
  'toolbarConfig': {'customItems': [{'id': 'send', 'title': 'Send', 'icon': 'send', 'location': 'top'}]},
  'globalConfig': {'accentColor': '#0F766E', 'themeMode': 'dark', 'language': 'pt'},
});

NexPdfReader.events.listen((e) {
  if (e.type == 'customItemTapped') print('tapped ${e.data['id']}');
});
await NexPdfReader.open(document: pdfBytes, fileName: 'contract.pdf', config: config);
```

### Getting the edited document back

`NexPdfReader.open` only presents the reader. To keep what the user changed, use `openForResult`: it completes when the reader is closed, with the document saved by the native reader.

```dart
final r = await NexPdfReader.openForResult(document: pdfBytes, fileName: 'contract.pdf', config: config);
if (r.modified) await save(r.fileName, r.bytes!); // r.bytes is null when nothing changed
```

On Android the reader returns the file through `setResult` (it is asked for it with `EXTRA_RETURN_DOCUMENT`); on iOS through the reader's `onFinish`. The plugin reads the temporary file in the caches directory and deletes it. One reader can be open for a result at a time. If Android destroys the host activity while the reader is up, the future fails with `NEXPDF`; the reader keeps its own recovery copy of the edits, and the app does not get them.

## Opening documents (`dart:ffi`)

```dart
final sdk = NexPdfFlutter();
sdk.activateLicense(licenseXml, appId: 'com.acme.app');

final doc = await sdk.openFile(path);            // or sdk.open(bytes, password: '…')
print('${doc.pageCount} pages, first ${doc.pageSize(0)}');
final png = doc.renderPagePng(0, dpi: 144);
final hits = doc.search('invoice');               // [NexPdfSearchHit(page, context, llx…ury)]
final md = doc.toMarkdown();
final context = doc.ask('When does the contract end?'); // offline passages for an LLM
final bytes = doc.save();

// A pure-Flutter viewer: swipe between pages, pinch to zoom, search with highlights, pages grid.
Navigator.push(context, MaterialPageRoute(builder: (_) => NexPdfViewerWidget(document: doc)));

doc.dispose(); // when done
```

### Filling forms and signing on the page

In the Viewer and Annotations modes, `NexPdfViewerWidget` puts a light-blue box over every editable AcroForm field. Text fields open an editor with the field's font size, alignment, password masking, maximum length and line breaks. The value is committed on submit or when the editor loses focus. A tap toggles a check box or radio button. A combo box opens a menu, and a list box opens a dialog, which allows several choices when the field does. Each change goes through `fillFormField`, or through `importFormJson` for multi-select lists. The page then re-renders, and the values are read back. Read-only fields, push buttons and digitally signed signature fields are not editable.

Tapping an unsigned signature field opens **Add signature**. It has a **Draw** tab (black, blue or indigo ink), a **Type** tab (a script font that ships with the platform, or `signatureFontFamily`) and an **Image** tab. The result is trimmed to a transparent RGBA picture and shown in the field with `setSignatureAppearance`. This adds a picture of the signature and does not sign the document digitally. Picking a file needs a plugin, so the Image tab appears only when the app passes `signatureImagePicker`:

```dart
NexPdfViewerWidget(
  document: doc,
  formEditing: true, // false (or a read-only config) turns in-place editing off
  signatureImagePicker: (context) async =>
      (await ImagePicker().pickImage(source: ImageSource.gallery))?.readAsBytes(), // image_picker
  onEvent: (type, data) {}, // formFieldChanged {name, value, page}, signatureAdded {name, page, width, height}
);
```

`NexPdfFormOverlay` and `showNexPdfSignatureDialog` are public, so they can be used in your own page view.

If a file cannot be opened, `open` throws `NexPdfException` with the engine's reason, for example `password required` or `incorrect password`.

### Collaboration (sync)

`NexPdfSync` keeps a document in sync with a NexPDF WebViewer server over a WebSocket, or SSE plus POST when the socket cannot be opened. It does not trust a quiet connection: when nothing arrives for `idleTimeout` (default 45 s; the server pings every 15 s) it reopens the connection from the last `seq`, and a push, presence or document request that gets no answer within `requestTimeout` (default 30 s) fails and is sent again by the next `flush()`. A batch from the server that the engine fails to apply is never skipped: `seq` does not move past it, later batches wait, and the connection is reopened so the server sends it again. Both limits are `NexPdfSyncOptions`; `Duration.zero` turns one off.

### Templates, extraction, XFA, barcodes, comparison, conformance and sync

These typed methods cover the 1.1 functions. JSON results come back decoded, and failures throw `NexPdfException`. A module that the license lacks is one such failure.

```dart
final invoice = sdk.templateHtmlToPdf('<h1>Invoice {{number}}</h1>', {'number': 'A-7'}); // also templateDocxToPdf / templateDocxFill
final xlsx = sdk.xlsxEdit(workbookBytes, {'edits': [{'cell': 'B2', 'value': 42}]}); // recalculated; also docxEdit
doc.fillTemplate({'customer': {'name': 'Ana'}});
final tables = doc.extractTables();               // also extractKeyValues, extractionPrompt, validateExtraction, classify
final diff = oldDoc.compareText(newDoc);           // compareAnnotate -> highlighted PDF bytes
doc.addBarcode(0, (72, 72, 172, 172), format: 'qr_code', text: 'A-7');
final codes = doc.readBarcodes(pageIndex: 0);       // sdk.readBarcodesImage(pngBytes)
final report = doc.validatePdfa(level: '2b');       // validatePdfua, convertPdfaLevel
doc.xfaInfo();                                      // xfaExportData / xfaImportData / xfaToAcroform / xfaFlatten / xfaRemove
doc.replyToAnnotation(0, num, 0, author: 'Rui', text: 'OK'); // annotationReplies, setAnnotationState
final stamped = doc.addDocumentTimestamp({'tsa_url': 'https://tsa.example/'}); // prepare/request/complete for your own TSA
doc.syncSetClientId('tablet-1'); final changes = doc.syncExportLocal(); // syncExport, syncApply, syncSnapshot
sdk.ocrLoadModel({'kind': 'detection'}, onnxBytes);  // ocrModels, ocrUnloadModels
```

`sdk.invoke(name, args)` reaches every C function by name through `nexpdf_invoke`. For example, `sdk.invoke('to_xlsx', [h])` takes the arguments of the C signature without the length parameters. Bytes go in as `Uint8List` and come back as base64 strings. C strings come back as Dart strings, so JSON results need `jsonDecode`. Documents here are integer invoke handles from calls such as `invoke('open_bytes', [bytes])`, not `NexPdfDocument` objects. Free them with `invoke('close', [h])`.

## Setup

- **Android:** the plugin depends on the NexPDF Android SDK. Use either the `:nexpdf-android` project or the `dev.nexpdf:nexpdf-android` AAR.
- **iOS:** run `scripts/build-ios-xcframework.sh`. Then add the core and reader pods to `ios/Podfile`:

  ```ruby
  pod 'NexPdf',   :path => '<NexPDF SDK>/sdks/swift'
  pod 'NexPdfUI', :path => '<NexPDF SDK>/sdks/swift'
  ```

- **Desktop:** put `libnexpdf_ffi` next to the app, or pass `DynamicLibrary.open(path)` to `NexPdfFlutter`. Build it with `cargo build --release -p nexpdf-ffi`. On iOS the engine is linked statically, so the SDK uses `DynamicLibrary.process()`.

## Tests

```bash
cargo build --release -p nexpdf-ffi && flutter test
```
