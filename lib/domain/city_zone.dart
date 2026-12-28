import 'dart:math' as math;

import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../core/country_zones.g.dart';
import '../core/region_zones.dart';

/// Şehrin saat dilimi.
///
/// Uygulama şehir ile telefon arasındaki **farkı** değil, şehrin IANA saat
/// dilimini (`Europe/Zurich`) saklar. Yaz saatinin ne zaman başlayıp bittiği
/// ülkeye göre değişir; bunu yalnızca dilimin kendisi bilir. Sayı olarak
/// saklanan fark her geçişte bir saat yanlışa düşüyordu.
class CityZone {
  const CityZone._();

  static bool _ready = false;

  static void ensureReady() {
    if (_ready) return;
    tzdata.initializeTimeZones();
    _ready = true;
  }

  /// `Europe/Zurich` ya da `UTC+03:00` → konum; tanınmıyorsa `null`.
  static tz.Location? locate(String id) {
    ensureReady();
    if (id.isEmpty) return null;
    if (id == 'UTC') return tz.UTC;
    final fixed = RegExp(r'^UTC([+-])(\d{2}):(\d{2})$').firstMatch(id);
    if (fixed != null) {
      final minutes =
          int.parse(fixed.group(2)!) * 60 + int.parse(fixed.group(3)!);
      return _fixed(id, Duration(minutes: fixed.group(1) == '-' ? -minutes : minutes));
    }
    try {
      return tz.getLocation(id);
    } catch (_) {
      return null;
    }
  }

  static tz.Location _fixed(String name, Duration offset) => tz.Location(
        name,
        const [],
        const [],
        [tz.TimeZone(offset, isDst: false, abbreviation: name)],
      );

  /// Sâbit farklı dilim — ülke hiç tanınmıyorsa son çâre.
  static String fixedId(Duration offset) {
    final minutes = offset.inMinutes.abs();
    String two(int n) => n.toString().padLeft(2, '0');
    return 'UTC${offset.isNegative ? '-' : '+'}${two(minutes ~/ 60)}:${two(minutes % 60)}';
  }

  /// Kaynağın bildirdiği şehir saatinden UTC farkı (en yakın 15 dakika).
  static Duration observedOffset(DateTime cityLocalNow, DateTime now) {
    final wall = DateTime.utc(cityLocalNow.year, cityLocalNow.month,
        cityLocalNow.day, cityLocalNow.hour, cityLocalNow.minute, cityLocalNow.second);
    final seconds = wall.difference(now.toUtc()).inSeconds;
    return Duration(minutes: (seconds / 900).round() * 15);
  }

  /// Şehrin saat dilimini bulur.
  ///
  /// Önce [current] (kayıtlı dilim), sonra eyaletin dilimi, sonra ülkenin
  /// dilimleri denenir; şehrin bildirdiği farkla ([offset]) uyuşan ilki
  /// alınır. Hiçbiri uyuşmuyorsa ülke kuralını yeni değiştirmiş ama eldeki
  /// dilim tablosu bunu bilmiyordur: sâbit farka düşülür. Sâbit fark bir
  /// sonraki yenilemede yeniden denetlenir.
  ///
  /// Yaz saati geçişinin iki gün çevresinde [current] korunur; sunucu o
  /// saatlerde geç güncellenmiş olabilir. [offset] bilinmiyorsa (internet yok)
  /// en olası dilim, o da yoksa boş metin döner.
  static String resolve({
    required String country,
    required Duration? offset,
    required DateTime now,
    String region = '',
    String current = '',
    double latitude = 0,
    double longitude = 0,
  }) {
    ensureReady();
    final zones = countryZones[country] ?? const <String>[];
    final likely = [
      if (current.contains('/')) current,
      ?regionZone(country, region, latitude, longitude),
      if (zones.length == 1) zones.single,
    ];
    if (offset == null) return likely.isEmpty ? '' : likely.first;

    Duration? offsetOf(String id, DateTime at) {
      final location = locate(id);
      return location == null
          ? null
          : tz.TZDateTime.from(at, location).timeZoneOffset;
    }

    for (final id in likely) {
      if (offsetOf(id, now) == offset) return id;
    }
    if (current.contains('/')) {
      final before = offsetOf(current, now.subtract(const Duration(days: 2)));
      final after = offsetOf(current, now.add(const Duration(days: 2)));
      if (before != after) return current;
    }
    final fitting = [
      for (final id in zones)
        if (offsetOf(id, now) == offset) id,
    ]..sort((a, b) => _distance(a, latitude, longitude)
        .compareTo(_distance(b, latitude, longitude)));
    return fitting.isEmpty ? fixedId(offset) : fitting.first;
  }

  /// Önümüzdeki günlerin saat farkları: `başlangıç:fark,…` (saniye).
  ///
  /// Native taraf telefonun kendi dilim tablosunu kullanır; eski telefonlarda
  /// bu tablo güncel değildir. Uyuşmazlıkta buradaki geçerlidir, yoksa ekran
  /// ile bildirim bir saat ayrışırdı.
  static String offsets(tz.Location zone, DateTime now, {int days = 400}) {
    int offsetAt(int second) => tz.TZDateTime.fromMillisecondsSinceEpoch(
            zone, second * 1000)
        .timeZoneOffset
        .inSeconds;
    final start = now.millisecondsSinceEpoch ~/ 1000 - 2 * 86400;
    final parts = ['$start:${offsetAt(start)}'];
    for (var day = 0; day < days; day++) {
      var low = start + day * 86400;
      var high = low + 86400;
      if (offsetAt(low) == offsetAt(high)) continue;
      while (high - low > 1) {
        final middle = (low + high) ~/ 2;
        offsetAt(middle) == offsetAt(low) ? low = middle : high = middle;
      }
      parts.add('$high:${offsetAt(high)}');
    }
    return parts.join(',');
  }

  static double _distance(String zone, double lat, double lon) {
    final (zLat, zLon) = zoneCoordinates[zone] ?? (0.0, 0.0);
    final dLon = ((zLon - lon + 540) % 360 - 180) * math.cos(lat * math.pi / 180);
    final dLat = zLat - lat;
    return dLat * dLat + dLon * dLon;
  }

  /// Verilen ânda şehirdeki takvim günü (saatsiz).
  static DateTime dateIn(tz.Location zone, DateTime now) {
    final local = tz.TZDateTime.from(now, zone);
    return DateTime(local.year, local.month, local.day);
  }
}

/// Takvim günü ekler. `Duration(days: 1)` **kullanılmamalı**: saatlerin geri
/// alındığı gün 25 saat sürer, 24 saat eklemek aynı günde kalır.
extension CalendarDays on DateTime {
  DateTime addDays(int days) => DateTime(year, month, day + days);

  bool isSameDay(DateTime other) =>
      year == other.year && month == other.month && day == other.day;

  int daysUntil(DateTime other) => DateTime.utc(other.year, other.month, other.day)
      .difference(DateTime.utc(year, month, day))
      .inDays;
}
