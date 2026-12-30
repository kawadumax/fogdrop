/// The default entry point, so a plain `flutter run` works. The Web build
/// starts the Worker + D1 app; other platforms start the Android app, which
/// pairs with a Worker. Windows is not supported yet.
library;

export 'app.dart' show MyApp;
export 'main_android.dart'
    if (dart.library.js_interop) 'main_web_d1.dart'
    show main;
