# Fogdrop architecture

This page is the map of the repository as it is now. Each part links to the page that describes it in detail.

## Parts

- **`app/`: the Flutter app.** It runs on Android ([`main_android.dart`](../app/lib/main_android.dart)) and on the Web ([`main_web_d1.dart`](../app/lib/main_web_d1.dart)). Both talk to the Worker below for Fogs, Drops, images and settings.
- **`server/worker/`: the Worker.** A Rust Cloudflare Worker ([workers-rs](https://developers.cloudflare.com/workers/languages/rust/)) that serves the API and the Flutter Web files. Data lives in Cloudflare D1 and images in R2. See the [Worker README](../server/worker/README.md).
- **`tools/fogdrop_cli/`: an optional importer** for developers. See its [README](../tools/fogdrop_cli/README.md).
- **Windows: not supported yet.** The Windows runner files (`app/windows/`) are kept; Windows will use the Worker like the other platforms after the public release.
- **`app/lib/main.dart`: the default entry.** A plain `flutter run` starts the Web app on the Web and the Android app elsewhere.

## Details

- [Concept](concept.md): what Fogs and Drops are, and how they relate.
- [Document model](fog-document-model.md): how Fog and Drop bodies are stored.
- [Super Editor](super-editor-integration.md): the editor the app uses.
- [Drop sync](drop-sync.md): how Drops are shared between devices through the Worker.
- [Design tokens](design-tokens.md): spacing, corner, type and colour rules for the UI.
- [Self-hosting](self-hosting.md): running Fogdrop on your own Cloudflare account.
