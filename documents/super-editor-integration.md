# Super Editor in Fogdrop

Fogdrop uses Super Editor `0.3.0-dev.50` for writing Fogs (the composer and editing, on desktop and in the mobile sheet) and for Drop bodies.

- Fogs and Drops support bold, italic, lists, checkboxes and managed tasks; Drops also have headings, indent and outdent, and undo and redo. Standard selection behaviour is kept. On the mobile Web, open the sheet and tap the body to start typing. There is no toolbar pinned above the on-screen keyboard.
- Bodies edited visually are stored as documents (JSON). See [the document model](fog-document-model.md).
- `#tags` and `[[links]]` are kept as plain text in the body and read by the shared reference rule (`app/lib/editor/fog_references.dart`).

## Checking locally

In `app`:

```
flutter pub get
flutter test test/fogdrop_editor_test.dart test/simple_editor_test.dart test/shell_navigation_test.dart test/d1_fogs_provider_test.dart
flutter build web --release --no-web-resources-cdn --no-wasm-dry-run --pwa-strategy=none --target lib/main_web_d1.dart
```

To try the Web app against an empty local D1, follow [the Worker README](../server/worker/README.md#full-flutter-web-shell-with-local-d1). Chrome's mobile width isn't a real Android phone, so check IME composition (such as Gboard), touch selection and the layout with the keyboard open on a deployed build or an APK.
