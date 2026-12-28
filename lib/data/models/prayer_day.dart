import 'package:timezone/timezone.dart' as tz;

import '../../core/prayer.dart';

/// Bir şehrin bir günlük vakit takımı.
///
/// Saatler takvimde yazdığı gibi, şehrin yerel saatiyle tutulur; gerçek âna
/// [instantOf] ile, şehrin saat dilimi kullanılarak çevrilir.
class PrayerDay {
  PrayerDay({
    required this.cityId,
    required this.date,
    required this.times,
    required this.hijriDate,
    this.computed = false,
  });

  final int cityId;

  /// Vakitlerin âit olduğu takvim günü (saat bileşeni yok).
  final DateTime date;

  /// [Prayer.index] ile indislenmiş "HH:mm" dizisi. Hesaplanamayan
  /// vakitler için `null`.
  final List<String?> times;

  /// "28 SAFER 1448" gibi normalize edilmiş hicrî târih.
  final String hijriDate;

  /// Takvimden alınmadı, uygulama hesapladı (bkz. `PrayerCalculator`).
  final bool computed;

  String? timeOf(Prayer p) => times[p.index];

  /// Vaktin [zone] dilimindeki gerçek ânı.
  ///
  /// Öğle her zaman kendi günündedir; ondan önceki vakitler (0..5) aynı güne,
  /// saati Öğle'den büyükse (23:50'de giren İmsâk) bir önceki geceye; sonraki
  /// vakitler saati Öğle'den küçükse ertesi güne düşer. Vakitlerin birbirine
  /// göre sırasına bakılmaz: kışın kuzeyde İşrak, Dahve-i Kübrâ'dan; yazın
  /// Yatsı, Gece Yarısı'ndan sonra girebiliyor.
  tz.TZDateTime? instantOf(Prayer p, tz.Location zone) {
    final slot = _slots[p.index];
    if (slot == null) return null;
    final (dayOffset, minutes) = slot;
    return tz.TZDateTime(zone, date.year, date.month, date.day + dayOffset,
        minutes ~/ 60, minutes % 60);
  }

  /// Her vaktin (gün kayması, dakika) karşılığı.
  late final List<(int, int)?> _slots = _resolve();

  List<(int, int)?> _resolve() {
    final out = List<(int, int)?>.filled(Prayer.values.length, null);
    final noon = _toMinutes(times[Prayer.ogle.index] ?? '') ?? 12 * 60;
    for (final p in Prayer.values) {
      final minutes = _toMinutes(times[p.index] ?? '');
      if (minutes == null) continue;
      final dayOffset = !p.isInChronologicalChain
          ? 0
          : p.index < Prayer.ogle.index
              ? (minutes > noon ? -1 : 0)
              : (minutes < noon ? 1 : 0);
      out[p.index] = (dayOffset, minutes);
    }
    return out;
  }

  static int? _toMinutes(String hhmm) {
    final parts = hhmm.split(':');
    if (parts.length != 2) return null;
    final h = int.tryParse(parts[0]);
    final m = int.tryParse(parts[1]);
    if (h == null || m == null) return null;
    return h * 60 + m;
  }

  /// Hiçbir vakit hesaplanamamışsa (aşırı kuzey enlemler — API `VY` döner).
  bool get isUnavailable => times.every((t) => t == null);

  Map<String, Object?> toDbRow() => <String, Object?>{
        'city_id': cityId,
        'date': _dateKey(date),
        'hijri': hijriDate,
        for (final p in Prayer.values) 't${p.index}': times[p.index],
      };

  static PrayerDay fromDbRow(Map<String, Object?> row) => PrayerDay(
        cityId: row['city_id']! as int,
        date: DateTime.parse(row['date']! as String),
        hijriDate: (row['hijri'] as String?) ?? '',
        times: [
          for (final p in Prayer.values) row['t${p.index}'] as String?,
        ],
      );

  static String _dateKey(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';

  static String dateKey(DateTime d) => _dateKey(d);
}

/// API'den dönen bir günlük yanıtın tamamı — vakitlerin yanında şehir
/// künyesi ve şehrin o andaki yerel saati de gelir.
class PrayerFetchResult {
  const PrayerFetchResult({
    required this.day,
    required this.cityName,
    required this.region,
    required this.latitude,
    required this.longitude,
    required this.cityLocalNow,
    this.zoneName = '',
  });

  final PrayerDay day;
  final String cityName;
  final String region;
  final double latitude;
  final double longitude;

  /// Şehrin yanıt ânındaki yerel saati (duvar saati); yanıtta yoksa `null`.
  final DateTime? cityLocalNow;

  /// Kaynağın verdiği IANA saat dilimi (yalnızca Fazilet).
  final String zoneName;

  String get displayName =>
      region.isEmpty || region == cityName ? cityName : '$cityName - $region';
}
