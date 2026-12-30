import 'package:flutter_riverpod/flutter_riverpod.dart';

/// A newer APK that the update source offers (#111).
class AvailableUpdate {
  const AvailableUpdate({
    required this.versionCode,
    required this.versionName,
    required this.sha256,
    required this.size,
    required this.download,
    required this.viaWorker,
  });

  final int versionCode;
  final String versionName;

  /// Lowercase hex SHA-256 of the APK. The file is checked against it before
  /// the system installer opens.
  final String sha256;
  final int size;
  final Uri download;

  /// True when the APK comes from the paired Worker (sent with the device
  /// token); false for a public GitHub release.
  final bool viaWorker;
}

/// The result of asking the update source.
sealed class UpdateCheck {
  const UpdateCheck();
}

class UpdateFound extends UpdateCheck {
  const UpdateFound(this.update);
  final AvailableUpdate update;
}

class UpToDate extends UpdateCheck {
  const UpToDate();
}

/// The Worker or the build turned update checks off.
class UpdatesOff extends UpdateCheck {
  const UpdatesOff();
}

/// Neither the Worker nor the build names an update source.
class UpdatesNotConfigured extends UpdateCheck {
  const UpdatesNotConfigured();
}

/// Checks for and installs a newer APK. Only the paired Android app has one.
abstract class AppUpdater {
  /// The installed version code.
  Future<int> installedVersion();

  Future<UpdateCheck> check();

  /// Whether Android lets Fogdrop open the system installer ("install
  /// unknown apps").
  Future<bool> canInstall();

  /// Opens the system screen where the person allows Fogdrop to install apps.
  Future<void> openInstallPermission();

  /// Downloads [update], checks its size and SHA-256 and opens the system
  /// installer. [onProgress] gets values from 0 to 1.
  Future<void> install(
    AvailableUpdate update, {
    void Function(double progress)? onProgress,
  });
}

final appUpdaterProvider = Provider<AppUpdater?>((_) => null);
