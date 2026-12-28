import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Native taraftaki alarm, bildirim ve izin işlemlerine erişim.
///
/// Sıradaki vaktin hesabı ve bildirimin çizilmesi Android tarafında yapılır;
/// Flutter yalnızca "veriler değişti, yeniden kur" der.
class ServiceBridge {
  const ServiceBridge._();

  static const MethodChannel _channel =
      MethodChannel('com.tunahan.namaz_vakitleri/platform');

  static bool get _supported => !kIsWeb && Platform.isAndroid;

  /// Vakitler veya ayarlar değiştikten sonra çağrılır: alarmlar yeniden
  /// kurulur, kalıcı bildirim ve widget'lar tazelenir.
  static Future<void> syncSchedule() => _invoke<void>('syncSchedule');

  static Future<bool> notificationsAllowed() async =>
      await _invoke<bool>('notificationsAllowed') ?? false;

  /// Android 13+ bildirim iznini ister. Kullanıcı reddederse `false`.
  static Future<bool> requestNotificationPermission() async =>
      await _invoke<bool>('requestNotificationPermission') ?? false;

  /// Tam zamanlı alarm kurulabiliyor mu (Android 12+ izni).
  static Future<bool> canScheduleExactAlarms() async =>
      await _invoke<bool>('canScheduleExactAlarms') ?? true;

  static Future<void> openExactAlarmSettings() =>
      _invoke<void>('openExactAlarmSettings');

  /// Uygulama pil optimizasyonundan muaf mı — değilse bildirimler gecikebilir.
  static Future<bool> isIgnoringBatteryOptimizations() async =>
      await _invoke<bool>('isIgnoringBatteryOptimizations') ?? true;

  static Future<void> openBatterySettings() =>
      _invoke<void>('openBatterySettings');

  static Future<void> openNotificationSettings() =>
      _invoke<void>('openNotificationSettings');

  // --- havadan güncelleme ---

  /// Uygulama "bilinmeyen kaynaklardan kurulum" iznine sâhip mi.
  static Future<bool> canInstallPackages() async =>
      await _invoke<bool>('canInstallPackages') ?? false;

  /// İzin ekranını açar (Android bu izni ancak kullanıcı verebilir).
  static Future<void> openInstallPermissionSettings() =>
      _invoke<void>('openInstallPermissionSettings');

  /// Telefonun IANA saat dilimi (`Europe/Zurich`); öğrenilemezse boş.
  static Future<String> deviceTimeZone() async =>
      await _invoke<String>('deviceTimeZone') ?? '';

  /// Tanılama dökümü — yalnızca ekranda gösterilir, bir yere gönderilmez.
  static Future<String> diagnostics() async =>
      await _invoke<String>('diagnostics') ?? '';

  /// Üreticinin "otomatik başlatma" ekranı; yoksa uygulama ayarları.
  static Future<void> openAutostartSettings() =>
      _invoke<void>('openAutostartSettings');

  /// Yeni sürüm bilgisi ya da `null`. Ağ hatasını fırlatır.
  static Future<Map<String, String>?> checkUpdate() async {
    if (!_supported) return null;
    return _channel.invokeMapMethod<String, String>('checkUpdate');
  }

  /// Sürümü indirir, doğrular ve kurar; ilerlemeyi [onProgress] ile bildirir.
  static Future<void> installUpdate(
    Map<String, String> release,
    void Function(double fraction) onProgress,
    void Function(String reason) onFailed,
  ) async {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'updateProgress') onProgress(call.arguments as double);
      if (call.method == 'updateFailed') onFailed('${call.arguments}');
    });
    await _channel.invokeMethod<void>('installUpdate', release);
  }

  static Future<T?> _invoke<T>(String method) async {
    if (!_supported) return null;
    try {
      return await _channel.invokeMethod<T>(method);
    } on PlatformException catch (e) {
      debugPrint('ServiceBridge.$method başarısız: ${e.message}');
      return null;
    } on MissingPluginException {
      // Native taraf henüz hazır değil (ör. testlerde).
      return null;
    }
  }
}
