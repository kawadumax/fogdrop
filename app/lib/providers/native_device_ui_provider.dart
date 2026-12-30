import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Device capabilities of the paired APK. Null on Web and local databases.
class NativeDeviceUi {
  const NativeDeviceUi({
    required this.origin,
    required this.disconnect,
    required this.loadImage,
    this.changeServer,
  });
  final Uri origin;
  final Future<void> Function() disconnect;
  final Future<Uint8List> Function(String) loadImage;

  /// Signs out and asks for another server (#146). Null where the app cannot
  /// choose its server.
  final Future<void> Function()? changeServer;
}

final nativeDeviceUiProvider = Provider<NativeDeviceUi?>((ref) => null);
