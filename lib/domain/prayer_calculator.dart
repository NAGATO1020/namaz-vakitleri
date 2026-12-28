import 'dart:math' as math;

import 'package:timezone/timezone.dart' as tz;

import '../core/prayer.dart';
import '../data/models/prayer_day.dart';
import 'city_zone.dart';
import 'sun_table.dart';

/// Vakitleri güneşin konumundan hesaplar: 1983 öncesi usûl.
///
/// | Vakit | Kural |
/// |---|---|
/// | İmsâk | güneş ufkun 19° altında, temkin düşülür |
/// | Sabâh | 18° altında |
/// | Güneş | doğuş, temkin düşülür |
/// | İşrak | 5° yüksekte, temkin eklenir |
/// | Öğle | zevâl + temkin; Kerâhet: zevâl − temkin |
/// | İkindi / Asr-ı Sânî | gölge bir / iki cisim boyu uzayınca + temkin |
/// | Akşam | batış + temkin |
/// | Yatsı / İşâ-i Sânî | 17° / 19° altında + temkin |
/// | Gece Yarısı, Teheccüd, Seher | akşam–imsâk arasının 1/2, 2/3, 5/6'sı |
/// | Kıble Sâati | güneş kıble yönündeyken |
///
/// 17°, 19° ve temkin kuralları iki takvimin kendi açıklamalarından alındı;
/// kalanı Türkiye Takvimi'nin 2026 vakitlerinden (6 şehir, 162 gün) ölçüldü.
/// Aynı vakitlerle sınanıyor: `test/prayer_calculator_test.dart`.
///
/// Güneşin konumu NASA/JPL Horizons'tan gelir (`sun_table.dart`, 2026–2049).
///
/// Osmanlı Takvimi aynı açıları [OttomanMargins] ile kullanır; yukarıdaki tek
/// temkin, Türkiye Takvimi'nin yayınlamadığı günleri doldurmak içindir.
///
/// Güneşin yeterince alçalmadığı gecelerde (kuzey şehirlerinde yazın) imsâk ve
/// yatsı **hesaplanmaz**; takvimlerin o geceler verdiği vakitler takdirîdir ve
/// kuralı bilinmiyor.
class PrayerCalculator {
  /// Osmanlı Takvimi: temkin ve sabâh Fazilet Takvimi'nin usûlüyle.
  PrayerCalculator.ottoman({
    required this.latitude,
    required this.longitude,
    required this.zone,
  })  : margins = OttomanMargins.of(zone),
        temkin = OttomanMargins.of(zone).ogle;

  PrayerCalculator({
    required this.latitude,
    required this.longitude,
    required this.zone,
    double? temkin,
  })  : temkin = temkin ?? defaultTemkin(latitude),
        margins = null;

  final double latitude;
  final double longitude;
  final tz.Location zone;

  /// Dakika. Şehrin bütününü kapsayan düzeltme.
  final double temkin;

  /// Vakit başına temkin; yalnızca Osmanlı Takvimi'nde.
  final OttomanMargins? margins;

  /// Resmî vakti hiç görülmemiş şehir için, ölçülen altı şehre göre.
  static double defaultTemkin(double latitude) {
    const known = [(0.0, 8.0), (21.4, 8.7), (40.0, 11.1), (46.8, 11.2), (52.5, 13.3), (60.0, 15.0)];
    final lat = latitude.abs();
    for (var i = 1; i < known.length; i++) {
      final (l0, t0) = known[i - 1];
      final (l1, t1) = known[i];
      if (lat <= l1) return t0 + (t1 - t0) * (lat - l0) / (l1 - l0);
    }
    return known.last.$2;
  }

  /// Temkini şehrin eldeki resmî vakitlerinden bulur; veri yoksa `null`.
  static double? calibrate({
    required double latitude,
    required double longitude,
    required tz.Location zone,
    required Iterable<PrayerDay> official,
  }) {
    final bare = PrayerCalculator(
        latitude: latitude, longitude: longitude, zone: zone, temkin: 0);
    final found = <double>[];
    for (final day in official) {
      for (final p in const [Prayer.ogle, Prayer.ikindi, Prayer.yatsi]) {
        final real = day.instantOf(p, zone);
        final base = bare.instants(day.date)[p.index];
        if (real == null || base == null) continue;
        found.add(real.difference(base).inSeconds / 60);
      }
    }
    if (found.isEmpty) return null;
    found.sort();
    final middle = found[found.length ~/ 2];
    // Akla yakın değilse (yanlış koordinat, takdirî vakit) kullanılmaz.
    return middle >= 4 && middle <= 25 ? middle : null;
  }

  /// Şehrin yerini Fazilet Takvimi'nin vakitlerinden bulur; uymuyorsa `null`.
  ///
  /// Fazilet koordinat vermez. Öğle boylamı, gün uzunluğu ve gölge enlemi
  /// belirler. Üç günlük veriyle Fribourg 0,1° içinde bulunuyor.
  static (double, double)? locate({
    required tz.Location zone,
    required List<PrayerDay> official,
  }) {
    // Yılın değişik günleri yeri daha iyi belirler; altısı yeter.
    const most = 6;
    final days = official.length <= most
        ? official
        : [
            for (var i = 0; i < most; i++)
              official[i * (official.length - 1) ~/ (most - 1)],
          ];
    const solar = [Prayer.gunes, Prayer.ogle, Prayer.ikindi, Prayer.aksam];
    const twilight = [Prayer.imsak, Prayer.sabah, Prayer.yatsi];

    /// Vakit başına fark (dakika); hesaplanamayan vakit `null`.
    List<double?> errors(double lat, double lon, List<Prayer> prayers) {
      final calculator = PrayerCalculator.ottoman(
          latitude: lat, longitude: lon, zone: zone);
      return [
        for (final day in days)
          if (calculator.instants(day.date) case final at)
            for (final p in prayers)
              if ((day.instantOf(p, zone), at[p.index])
                  case (final real?, final t?))
                t.difference(real).inSeconds / 60
              else
                null,
      ];
    }

    double solarCost(double lat, double lon) => errors(lat, lon, solar)
        .fold(0, (sum, e) => sum + (e == null ? 10000 : e * e));

    // Yazın kuzeyde imsâk ve yatsı takdirîdir; tutmayan vakit sınırlı sayılır.
    double fullCost(double lat, double lon) {
      final all = errors(lat, lon, const [...solar, ...twilight]);
      var sum = 0.0;
      for (final (i, e) in all.indexed) {
        final isSolar = i % (solar.length + twilight.length) < solar.length;
        sum += isSolar
            ? (e == null ? 10000 : e * e)
            : (e == null ? 64 : math.min(e * e, 64));
      }
      return sum;
    }

    // Öğle, boylamın her derecesinde dört dakika kayar. Gün değiştirme
    // çizgisinin yanında bir gün kayabilir; ortalama alınmaz (Yeni Zelanda).
    final noon = errors(0, 0, const [Prayer.ogle]).nonNulls.firstOrNull;
    if (noon == null) return null;
    final startLon = (noon / 4 + 180) % 360 - 180;

    (double, double, double) descend(double lat, double lon) {
      var best = fullCost(lat, lon);
      for (var step = 2.0; step > 0.01; step /= 2) {
        for (var moved = true; moved;) {
          moved = false;
          for (final (a, o) in [(step, 0.0), (-step, 0.0), (0.0, step), (0.0, -step)]) {
            if ((lat + a).abs() > 75 || (lon + o).abs() > 180) continue;
            final c = fullCost(lat + a, lon + o);
            if (c < best) {
              best = c;
              lat += a;
              lon += o;
              moved = true;
            }
          }
        }
      }
      return (lat, lon, best);
    }

    // Ekinoksta uzak enlemler aynı gündüz vakitlerini verebilir (−25° ile −37°);
    // ayıran imsâk ve yatsıdır. En iyi birkaç başlangıç bütün vakitlerle denenir.
    final starts = [
      for (var lat = -64.0; lat <= 64; lat += 8) (lat, solarCost(lat, startLon)),
    ]..sort((a, b) => a.$2.compareTo(b.$2));
    final (lat, lon, _) = [
      for (final (start, _) in starts.take(4)) descend(start, startLon),
    ].reduce((a, b) => a.$3 <= b.$3 ? a : b);

    final fits = errors(lat, lon, solar).every((e) => e != null && e.abs() <= 3);
    return fits ? (lat, lon) : null;
  }

  PrayerDay day(int cityId, DateTime date) {
    final raw = instants(date);
    return PrayerDay(
      cityId: cityId,
      date: DateTime(date.year, date.month, date.day),
      times: [
        for (final p in Prayer.values) _format(p, raw[p.index]),
      ],
      hijriDate: '',
      computed: true,
    );
  }

  String? _format(Prayer p, DateTime? at) {
    if (at == null) return null;
    // Oruç imsâkta başlar: küsurat hep erkene. Ötekiler en yakın dakikaya.
    // Osmanlı Takvimi'nin temkini zaten yuvarlanmış vakitlerden ölçüldü.
    final shifted = p == Prayer.imsak && margins == null ? at : at.add(const Duration(seconds: 30));
    final local = tz.TZDateTime.from(shifted, zone);
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(local.hour)}:${two(local.minute)}';
  }

  /// [Prayer.index] sırasıyla yuvarlanmamış ânlar (UTC).
  List<DateTime?> instants(DateTime date) {
    final out = List<DateTime?>.filled(Prayer.values.length, null);
    DateTime? shift(DateTime? at, double minutes) =>
        at?.add(Duration(milliseconds: (minutes * 60000).round()));
    DateTime? between(DateTime? a, DateTime? b, double part) =>
        a == null || b == null
            ? null
            : a.add(Duration(
                milliseconds: (b.difference(a).inMilliseconds * part).round()));

    final transit = _transit(date);
    final dawn = _atAltitude(date, -19, -1);
    final sunset = _atAltitude(date, 0, 1);
    out[Prayer.imsak.index] = shift(dawn, -temkin);
    out[Prayer.sabah.index] = shift(_atAltitude(date, -18, -1), 0.5);
    out[Prayer.gunes.index] = shift(_atAltitude(date, 0, -1), -temkin - 1.1);
    out[Prayer.israk.index] = shift(_atAltitude(date, 5, -1), temkin - 0.6);
    out[Prayer.dahveiKubra.index] = shift(between(dawn, sunset, 0.5), 0.6);
    out[Prayer.kerahet.index] = shift(transit, -temkin);
    out[Prayer.ogle.index] = shift(transit, temkin);
    out[Prayer.ikindi.index] = shift(_atShadow(date, 1), temkin);
    out[Prayer.asriSani.index] = shift(_atShadow(date, 2), temkin);
    out[Prayer.isfirariSems.index] = shift(_atAltitude(date, 5, 1), -0.5);
    out[Prayer.aksam.index] = shift(sunset, temkin + 2.1);
    out[Prayer.istibakiNucum.index] = shift(_atAltitude(date, -10, 1), temkin - 1);
    out[Prayer.yatsi.index] = shift(_atAltitude(date, -17, 1), temkin);
    out[Prayer.isaiSani.index] = shift(_atAltitude(date, -19, 1), temkin);
    final m = margins;
    if (m != null) {
      const extra = OttomanMargins.twilight;
      final imsak = out[Prayer.imsak.index] =
          shift(_atAltitude(date, -19 - extra, -1), m.imsak);
      out[Prayer.sabah.index] = shift(imsak, 20);
      out[Prayer.gunes.index] = shift(_atAltitude(date, -1.4, -1), m.gunes);
      out[Prayer.israk.index] = shift(_atAltitude(date, 5, -1), m.israk);
      out[Prayer.ikindi.index] = shift(_atShadow(date, 1), m.ikindi);
      out[Prayer.asriSani.index] = shift(_atShadow(date, 2), m.ikindi);
      out[Prayer.aksam.index] = shift(_atAltitude(date, -1.3, 1), m.aksam);
      out[Prayer.yatsi.index] =
          shift(_atAltitude(date, -17 - extra, 1), m.yatsi);
      out[Prayer.isaiSani.index] =
          shift(_atAltitude(date, -19 - extra, 1), m.yatsi);
      out[Prayer.istibakiNucum.index] =
          shift(_atAltitude(date, -10 - extra, 1), m.yatsi - 1);
    }
    final evening = out[Prayer.aksam.index];
    final nextDawn = shift(
        _atAltitude(date.addDays(1),
            m == null ? -19 : -19 - OttomanMargins.twilight, -1),
        m?.imsak ?? -temkin);
    out[Prayer.geceYarisi.index] = shift(between(evening, nextDawn, 1 / 2), -0.3);
    out[Prayer.teheccud.index] = shift(between(evening, nextDawn, 2 / 3), -0.4);
    out[Prayer.seher.index] = shift(between(evening, nextDawn, 5 / 6), -0.4);
    out[Prayer.kibleSaati.index] = _qibla(date);
    return out;
  }

  // --- güneş ---

  static double _rad(double degrees) => degrees * math.pi / 180;
  static double _deg(double radians) => radians * 180 / math.pi;

  /// Güneşin meyli (radyan) ve zaman denklemi (dakika): NASA/JPL tablosundan,
  /// tablonun dışındaki yıllarda formülle.
  static (double, double) _sun(DateTime at) {
    final days = at.millisecondsSinceEpoch / 86400000 - sunTableStart;
    final i = days.floor();
    if (i < 1 || i + 2 >= sunDeclination.length) return sunByFormula(at);
    final x = days - i;
    // Dört komşu günden üçüncü derece ara değer.
    double at4(List<int> v) =>
        -x * (x - 1) * (x - 2) / 6 * v[i - 1] +
        (x + 1) * (x - 1) * (x - 2) / 2 * v[i] -
        (x + 1) * x * (x - 2) / 2 * v[i + 1] +
        (x + 1) * x * (x - 1) / 6 * v[i + 2];
    return (_rad(at4(sunDeclination) / 36000), at4(sunEquation) / 6000);
  }

  /// NOAA formülleri; JPL'den en çok birkaç sâniye ayrılır.
  static (double, double) sunByFormula(DateTime at) {
    final julian = at.millisecondsSinceEpoch / 86400000 + 2440587.5;
    final t = (julian - 2451545) / 36525;
    final l = _rad((280.46646 + 36000.76983 * t + 0.0003032 * t * t) % 360);
    final m = _rad(357.52911 + 35999.05029 * t - 0.0001537 * t * t);
    final e = 0.016708634 - 0.000042037 * t;
    final c = (1.914602 - 0.004817 * t) * math.sin(m) +
        (0.019993 - 0.000101 * t) * math.sin(2 * m) +
        0.000289 * math.sin(3 * m);
    final omega = _rad(125.04 - 1934.136 * t);
    final lambda = l + _rad(c - 0.00569 - 0.00478 * math.sin(omega));
    final tilt = _rad(23.4392911 - 0.0130042 * t + 0.00256 * math.cos(omega));
    final declination = math.asin(math.sin(tilt) * math.sin(lambda));
    final y = math.pow(math.tan(tilt / 2), 2).toDouble();
    final equation = 4 *
        _deg(y * math.sin(2 * l) -
            2 * e * math.sin(m) +
            4 * e * y * math.sin(m) * math.cos(2 * l) -
            0.5 * y * y * math.sin(4 * l) -
            1.25 * e * e * math.sin(2 * m));
    return (declination, equation);
  }

  DateTime _transitNear(DateTime date, DateTime at) {
    final (_, equation) = _sun(at);
    // Târih değiştirme çizgisi yakınında (ör. Kiribati) güneş saati ile takvim
    // günü ayrışır; zevâl şehrin o takvim gününe düşmeli.
    final guess = DateTime.utc(date.year, date.month, date.day, 12)
        .subtract(Duration(milliseconds: ((4 * longitude + equation) * 60000).round()));
    final wanted = tz.TZDateTime(zone, date.year, date.month, date.day, 12);
    final days = (wanted.difference(guess).inMinutes / 1440).round();
    return guess.add(Duration(days: days));
  }

  DateTime _transit(DateTime date) {
    final first = _transitNear(date, DateTime.utc(date.year, date.month, date.day, 12));
    return _transitNear(date, first);
  }

  DateTime? _solve(DateTime date, int side, double Function(double declination) altitude) {
    var at = _transit(date);
    for (var i = 0; i < 4; i++) {
      final (declination, _) = _sun(at);
      final lat = _rad(latitude);
      // Tablo yerin merkezinden; yer yüzünden güneş 8,8" kadar alçak görünür.
      final seen = altitude(declination);
      final height = seen + _rad(8.794 / 3600) * math.cos(seen);
      final cosine = (math.sin(height) -
              math.sin(lat) * math.sin(declination)) /
          (math.cos(lat) * math.cos(declination));
      if (cosine.abs() > 1) return null;
      at = _transitNear(date, at).add(Duration(
          milliseconds: (side * 4 * _deg(math.acos(cosine)) * 60000).round()));
    }
    return at;
  }

  DateTime? _atAltitude(DateTime date, double degrees, int side) =>
      _solve(date, side, (_) => _rad(degrees));

  /// Gölge, zevâldeki boyundan [heights] cisim boyu uzadığında.
  DateTime? _atShadow(DateTime date, int heights) => _solve(
      date,
      1,
      (declination) => math.atan(
          1 / (heights + math.tan((_rad(latitude) - declination).abs()))));

  /// Güneşin yönü kıbleyle örtüştüğü an; gündüze düşmüyorsa `null`.
  DateTime? _qibla(DateTime date) {
    const kaabaLat = 21.4225, kaabaLon = 39.8262;
    final lat = _rad(latitude);
    final dLon = _rad(kaabaLon - longitude);
    // Mekke'nin içinde yön birkaç kilometrede değişir; anlamlı değildir.
    if ((latitude - kaabaLat).abs() < 0.5 && (longitude - kaabaLon).abs() < 0.5) {
      return null;
    }
    final bearing = _deg(math.atan2(
        math.sin(dLon),
        math.cos(lat) * math.tan(_rad(kaabaLat)) -
            math.sin(lat) * math.cos(dLon)));
    final noon = _transit(date);

    double difference(double minutes) {
      final at = noon.add(Duration(milliseconds: (minutes * 60000).round()));
      final (declination, _) = _sun(at);
      final hour = _rad(minutes / 4);
      final azimuth = 180 +
          _deg(math.atan2(
              math.sin(hour),
              math.cos(hour) * math.sin(lat) -
                  math.tan(declination) * math.cos(lat)));
      return (azimuth - bearing + 540) % 360 - 180;
    }

    final rise = _atAltitude(date, 0, -1);
    final set = _atAltitude(date, 0, 1);
    if (rise == null || set == null) return null;
    final from = rise.difference(noon).inMinutes.toDouble();
    final to = set.difference(noon).inMinutes.toDouble();
    for (var a = from; a < to; a += 10) {
      final b = math.min(a + 10, to);
      final x = difference(a), y = difference(b);
      // İşaret değişti ve ±180 sıçraması değil.
      if (x * y > 0 || (x - y).abs() > 180) continue;
      final at = a + (b - a) * (x == y ? 0 : x / (x - y));
      return noon.add(Duration(milliseconds: (at * 60000).round()));
    }
    return null;
  }
}

/// Osmanlı Takvimi'nin vakit başına temkini (dakika).
///
/// Fazilet Takvimi'nin yayınladığı vakitlerden ölçüldü: Fribourg 23 gün
/// (Haziran 2026 – Mart 2027), İstanbul 3 gün (Ağustos 2026). Fazilet Türkiye
/// dışında daha küçük temkin kullanıyor; ölçülen tek yurt dışı şehri
/// Fribourg olduğundan öbür ülkelerde de onun değerleri geçerli sayılır.
///
/// Güneş −1,4°, akşam −1,3° yüksekliğe göredir; imsâk ve yatsının açısına
/// [twilight] eklenir. Kışın açı ile temkin birbirinin yerine geçebilir, ikisini
/// kısa haziran geceleri ayırır: yılın bütününe sabit temkinle uyanlar bunlar.
class OttomanMargins {
  const OttomanMargins({
    required this.imsak,
    required this.gunes,
    required this.israk,
    required this.ogle,
    required this.ikindi,
    required this.aksam,
    required this.yatsi,
  });

  final double imsak, gunes, israk, ogle, ikindi, aksam, yatsi;

  /// 19° ve 17°'nin üstüne eklenen pay (derece). İkisi ayrı ayrı arandığında da
  /// aynı değer çıkıyor.
  static const twilight = 0.45;

  static const turkiye = OttomanMargins(
      imsak: -7.8, gunes: -5.4, israk: 8.8, ogle: 10.2,
      ikindi: 10.2, aksam: 6.15, yatsi: 7.9);

  static const abroad = OttomanMargins(
      imsak: -2.88, gunes: 0.1, israk: 10.1, ogle: 6.95,
      ikindi: 5.2, aksam: 4.6, yatsi: 2.8);

  static OttomanMargins of(tz.Location zone) =>
      const {'Europe/Istanbul', 'Turkey', 'Asia/Istanbul'}.contains(zone.name)
          ? turkiye
          : abroad;
}
