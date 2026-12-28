import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:home_widget/home_widget.dart';

import '../core/prayer.dart';
import '../data/models/prayer_day.dart';
import '../data/models/settings.dart';

/// Flutter tarafındaki veriyi native tarafa (widget'lar ve kalıcı bildirim
/// servisi) aktarır.
///
/// Native taraf sıradaki vakti ve geri sayımı **kendisi** hesaplar; böylece
/// bildirim her dakika Flutter'ı uyandırmadan güncellenebilir. Bunun için
/// gereken her şey buradan yazılır.
class WidgetBridge {
  const WidgetBridge._();

  /// Android'de `home_widget`'ın kullandığı SharedPreferences dosyası;
  /// Kotlin tarafı da aynı dosyayı okur.
  static const String androidAppGroup = 'HomeWidgetPreferences';

  /// iOS'ta widget uzantısıyla paylaşılan App Group.
  static const String iosAppGroup = 'group.com.tunahan.namazvakitleri';

  static bool _initialised = false;

  static Future<void> ensureInitialised() async {
    if (_initialised) return;
    await HomeWidget.setAppGroupId(iosAppGroup);
    _initialised = true;
  }

  /// Önbellekten kaç günlük veri native tarafa yazılacağı.
  ///
  /// Yalnızca bugün+yarın yazmak, uygulama iki gün açılmazsa bildirimin
  /// susmasına yol açıyordu. Elde ne varsa (turktakvim'de bir aylık indirme
  /// yapıldıysa bir ay) yazınca bildirim internetsiz de haftalarca doğru
  /// çalışıyor.
  static const int publishedDayCount = 380;

  /// Native tarafın uygulama kapalıyken indirdiği günler.
  ///
  /// Arka plan yenilemesi yalnızca native depoya yazar. Uygulama kendi
  /// önbelleğini yayınlamadan önce bunları almazsa, internetsiz bir açılış
  /// native tarafın güncel günlerini siler ve bildirimi kapatırdı. Başka bir
  /// şehrin ya da takvimin verisiyse boş döner.
  static Future<List<PrayerDay>> readDays(AppSettings settings) async {
    try {
      await ensureInitialised();
      final source = await HomeWidget.getWidgetData<String>('source');
      final city = await HomeWidget.getWidgetData<String>('city_id');
      if (source != settings.source.id || city != '${settings.cityId}') {
        return const [];
      }
      return decodeDays(
        await HomeWidget.getWidgetData<String>('days') ?? '',
        settings.cityId,
      );
    } on MissingPluginException {
      return const [];
    } catch (e) {
      debugPrint('Native günler okunamadı: $e');
      return const [];
    }
  }

  /// [encodeDays] çıktısını geri çözer; bozuk satırlar atlanır.
  static List<PrayerDay> decodeDays(String raw, int cityId) {
    final days = <PrayerDay>[];
    for (final line in raw.split('\n')) {
      final parts = line.split('\t');
      final date = DateTime.tryParse(parts.first);
      if (parts.length < 2 || date == null) continue;
      final times = parts[1].split(',');
      if (times.length != Prayer.values.length) continue;
      days.add(PrayerDay(
        cityId: cityId,
        date: DateTime(date.year, date.month, date.day),
        times: [for (final t in times) t.isEmpty ? null : t],
        hijriDate: parts.length > 2 ? parts[2] : '',
        computed: parts.length > 3 && parts[3] == 'h',
      ));
    }
    return days;
  }

  /// Vakitleri ve ilgili ayarları yayınlar.
  ///
  /// [days] dünden başlayarak elde bulunan günler olmalı; sıralı olması
  /// gerekmez, native taraf târihe göre seçiyor.
  static Future<void> publish({
    required AppSettings settings,
    required List<PrayerDay> days,
    required String zoneOffsets,
    String cityPage = '',
  }) async {
    try {
      await ensureInitialised();
      await Future.wait([
        HomeWidget.saveWidgetData('city_display', settings.cityDisplayName),
        HomeWidget.saveWidgetData('source', settings.source.id),
        HomeWidget.saveWidgetData('city_id', '${settings.cityId}'),
        // Native tarafın arka planda kendi başına veri çekebilmesi için.
        HomeWidget.saveWidgetData('city_page', cityPage),
        HomeWidget.saveWidgetData('days', encodeDays(days)),
        HomeWidget.saveWidgetData('visible_prayers',
            AppSettings.encodePrayers(settings.effectiveVisiblePrayers)),
        HomeWidget.saveWidgetData(
            'notify_prayers', AppSettings.encodePrayers(settings.effectiveNotifyPrayers)),
        // Bütün native hesap bu dilimle yapılır.
        HomeWidget.saveWidgetData(
            'city_zone', settings.cityZone),
        HomeWidget.saveWidgetData('zone_offsets', zoneOffsets),
        // Native taraf cihaz dilini kendisi çözemesin diye **etkin** dili
        // yazıyoruz: ayarda "sistem dili" seçiliyse cihazın dilini gönderiyoruz.
        // Aksi hâlde arayüz İngilizceyken bildirim Türkçe kalıyordu.
        HomeWidget.saveWidgetData('language', effectiveLanguage(settings)),
        HomeWidget.saveWidgetData(
            'persistent_enabled', settings.persistentNotification),
        HomeWidget.saveWidgetData(
            'notifications_enabled', settings.notificationsEnabled),
        HomeWidget.saveWidgetData('prayer_names_tr',
            Prayer.values.map((p) => p.nameTr).join('|')),
        HomeWidget.saveWidgetData('prayer_names_en',
            Prayer.values.map((p) => p.nameEn).join('|')),
      ]);
    } on MissingPluginException {
      // Testlerde native taraf yok.
    } catch (e, s) {
      // Widget güncellemesi uygulamanın açılmasını engellememeli.
      debugPrint('WidgetBridge.publish başarısız: $e\n$s');
    }
  }

  /// 18 vakti "03:59,04:19,…" biçiminde tek satıra çevirir; hesaplanamayan
  /// vakitler boş bırakılır.
  static String encodeTimes(PrayerDay day) =>
      Prayer.values.map((p) => day.timeOf(p) ?? '').join(',');

  /// Günleri native tarafın okuyacağı biçime çevirir; her satır:
  /// `YYYY-MM-DD<TAB>03:59,04:19,…<TAB>28 SAFER 1448`
  ///
  /// Aynı biçimi Kotlin'de `PrayerStore.parseDays` çözüyor.
  static String encodeDays(List<PrayerDay> days) {
    final sorted = [...days]..sort((a, b) => a.date.compareTo(b.date));
    return sorted
        .take(publishedDayCount)
        .map((d) =>
            '${PrayerDay.dateKey(d.date)}\t${encodeTimes(d)}\t${d.hijriDate}'
            '${d.computed ? '\th' : ''}')
        .join('\n');
  }

  /// Arayüzün gerçekte kullandığı dil: ayarda seçili dil, yoksa cihazın dili.
  /// Desteklenmeyen bir cihaz dili Türkçeye düşer (uygulamanın varsayılanı).
  static String effectiveLanguage(AppSettings settings) {
    final chosen = settings.languageCode;
    if (chosen != null) return chosen;
    final device = PlatformDispatcher.instance.locale.languageCode;
    return device == 'en' ? 'en' : 'tr';
  }
}
