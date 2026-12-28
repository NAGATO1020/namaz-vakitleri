import 'package:package_info_plus/package_info_plus.dart';

import '../platform/service_bridge.dart';

/// Yayınlanmış yeni bir sürüm.
class AppRelease {
  const AppRelease(this._raw);

  final Map<String, String> _raw;

  String get versionName => _raw['versionName'] ?? '';
  String get notes => _raw['notes'] ?? '';
}

/// Havadan güncelleme. Denetim, indirme, özet doğrulama ve kurulum native
/// tarafta (`SelfUpdater.kt`) yapılır; aynı kod uygulama kapalıyken de çalışır.
class UpdateService {
  /// Yeni sürüm varsa döner, güncelse `null`. Ağ hatasını fırlatır.
  Future<AppRelease?> check() async {
    final raw = await ServiceBridge.checkUpdate();
    return raw == null ? null : AppRelease(raw);
  }

  /// [onFailed], indirme bittikten sonra Android kurulumu reddederse çağrılır.
  Future<void> install(
    AppRelease release,
    void Function(double) onProgress,
    void Function() onFailed,
  ) =>
      ServiceBridge.installUpdate(release._raw, onProgress, onFailed);

  static Future<String> currentVersion() async =>
      (await PackageInfo.fromPlatform()).version;
}
