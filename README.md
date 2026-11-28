# NexPDF for Flutter (`nexpdf_flutter`)

> This repository holds the open-source (MIT) bindings and viewer components of **NexPDF**, a commercial PDF SDK.
> The NexPDF engine it calls is proprietary and distributed separately as binaries; viewing works
> without a key, and every other feature needs a NexPDF license key. The engine for each release is
> attached to this repository's [Releases](../../releases). Synced from the NexPDF source tree at
> commit `6b89202`.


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

If a file cannot be opened, `open` throws `NexPdfException` with the engine's reason, for example `password required` or `incorrect password`.

## Setup

- **Android:** the plugin depends on the NexPDF Android SDK. Use either the `:nexpdf-android` project or the `com.nexdevit:nexpdf-android` AAR.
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
