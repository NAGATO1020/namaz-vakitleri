import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:namaz_vakitleri/core/calendar_source.dart';
import 'package:namaz_vakitleri/core/prayer.dart';
import 'package:namaz_vakitleri/data/models/prayer_day.dart';
import 'package:namaz_vakitleri/data/models/settings.dart';
import 'package:namaz_vakitleri/data/turktakvim_parser.dart';
import 'package:namaz_vakitleri/domain/city_zone.dart';
import 'package:namaz_vakitleri/domain/prayer_calculator.dart';
import 'package:namaz_vakitleri/domain/sun_table.dart';
import 'package:namaz_vakitleri/state/app_state.dart';

/// Hesap, Türkiye Takvimi'nin 2026'da altı şehir için yayınladığı vakitlerle
/// sınanır (`test/fixtures/turktakvim_2026.txt`).
void main() {
  const zones = {
    'Berlin': 'Europe/Berlin', 'Mekke': 'Asia/Riyadh',
    'Ankara': 'Europe/Istanbul', 'Erzurum': 'Europe/Istanbul',
    'İstanbul': 'Europe/Istanbul', 'Schönberg': 'Europe/Zurich',
  };
  final cities = <String, List<PrayerFetchResult>>{};
  final estimated = <PrayerDay>{};
  for (final line
      in File('test/fixtures/turktakvim_2026.txt').readAsLinesSync()) {
    final [name, date, reply] = line.split('|');
    final result = TurktakvimParser.parse(raw: reply,
        cityId: 1, date: DateTime.parse(date));
    cities.putIfAbsent(name, () => []).add(result);
    if (reply.contains('*')) estimated.add(result.day);
  }

  test('hesap yayınlanan vakitlerle iki dakika içinde uyuşur', () {
    final report = <String>[];
    var compared = 0;
    var total = 0.0;
    cities.forEach((name, rows) {
      final zone = CityZone.locate(zones[name]!)!;
      final place = rows.first;
      final calculator = PrayerCalculator(
        latitude: place.latitude,
        longitude: place.longitude,
        zone: zone,
        temkin: PrayerCalculator.calibrate(
          latitude: place.latitude,
          longitude: place.longitude,
          zone: zone,
          official: rows.map((r) => r.day),
        ),
      );
      for (final row in rows) {
        if (estimated.contains(row.day)) continue;
        final mine = calculator.day(1, row.day.date);
        for (final p in Prayer.values) {
          final a = mine.instantOf(p, zone), b = row.day.instantOf(p, zone);
          if (a == null || b == null) continue;
          final difference = a.difference(b).inMinutes;
          compared++;
          total += difference.abs();
          if (difference.abs() > 2) {
            report.add('$name ${row.day.date} ${p.name}: '
                '${mine.timeOf(p)} / ${row.day.timeOf(p)}');
          }
        }
      }
    });
    printOnFailure(report.take(40).join('\n'));
    expect(compared, greaterThan(2000));
    expect(total / compared, lessThan(0.6));
    expect(report, isEmpty);
  });

  test('imsâk hiçbir zaman resmî vakitten geç hesaplanmaz', () {
    // Bir dakikalık yuvarlama farkı dışında.
    for (final MapEntry(key: name, value: rows) in cities.entries) {
      final zone = CityZone.locate(zones[name]!)!;
      final calculator = PrayerCalculator(
        latitude: rows.first.latitude,
        longitude: rows.first.longitude,
        zone: zone,
        temkin: PrayerCalculator.calibrate(
            latitude: rows.first.latitude,
            longitude: rows.first.longitude,
            zone: zone,
            official: rows.map((r) => r.day)),
      );
      for (final row in rows.where((r) => !estimated.contains(r.day))) {
        final a = calculator.day(1, row.day.date).instantOf(Prayer.imsak, zone);
        final b = row.day.instantOf(Prayer.imsak, zone);
        if (a == null || b == null) continue;
        expect(a.difference(b).inMinutes, lessThanOrEqualTo(1),
            reason: '$name ${row.day.date}');
      }
    }
  });

  test('Osmanlı Takvimi Fazilet vakitleriyle uyuşur', () {
    const order = [
      Prayer.imsak, Prayer.sabah, Prayer.gunes, Prayer.israk, Prayer.ogle,
      Prayer.ikindi, Prayer.asriSani, Prayer.aksam, Prayer.yatsi,
    ];
    final different = <String>[];
    var compared = 0;
    void check(String zone, double lat, double lon, Iterable<String> lines) {
      final own = PrayerCalculator.ottoman(
          latitude: lat, longitude: lon, zone: CityZone.locate(zone)!);
      for (final line in lines) {
        final parts = line.split(' ');
        final day = own.day(1, DateTime.parse(parts.first));
        for (var i = 0; i < order.length; i++) {
          if (parts[i + 1] == '-') continue;
          compared++;
          final mine = day.timeOf(order[i]);
          if (mine != parts[i + 1]) {
            different.add('$zone ${parts.first} ${order[i].name} '
                '${parts[i + 1]} -> $mine');
          }
        }
      }
    }

    // Koordinatlar, uygulamanın şehir için aldığı değerler.
    check('Europe/Zurich', 46.8, 7.15,
        File('test/fixtures/fazilet_fribourg.txt')
            .readAsLinesSync()
            .where((l) => l.isNotEmpty && !l.startsWith('#')));
    check('Europe/Istanbul', 41, 29, const [
      '2026-08-10 04:04 04:24 06:00 - 13:20 17:12 - 20:18 22:00',
      '2026-08-11 04:05 04:25 06:01 - 13:19 17:11 - 20:17 21:58',
      '2026-08-12 04:07 04:27 06:02 06:52 13:19 17:10 - 20:16 21:56',
    ]);
    // Bilinen farklar: hepsi bir dakika, imsâk hiçbirinde geç değil.
    expect(different, [
      'Europe/Zurich 2026-06-15 gunes 05:32 -> 05:33',
      'Europe/Zurich 2026-06-30 gunes 05:36 -> 05:37',
      'Europe/Zurich 2026-07-31 israk 06:57 -> 06:58',
      'Europe/Zurich 2026-07-31 yatsi 23:17 -> 23:16',
      'Europe/Zurich 2027-01-31 imsak 06:02 -> 06:01',
      'Europe/Zurich 2027-01-31 sabah 06:22 -> 06:21',
      'Europe/Zurich 2027-03-15 ikindi 16:01 -> 16:02',
    ]);
    expect(compared, 227);
  });

  test('şehrin yeri üç günlük Fazilet vaktinden bulunur', () {
    int minutes(String t) =>
        int.parse(t.substring(0, 2)) * 60 + int.parse(t.substring(3));
    for (final (zone, lat, lon) in const [
      ('Europe/Zurich', 46.8, 7.15),
      ('Europe/Istanbul', 41.0, 29.0),
      ('Asia/Riyadh', 21.4, 39.8),
      ('America/New_York', 40.7, -74.0),
      ('America/Bogota', 4.6, -74.1),
      ('Australia/Sydney', -33.9, 151.2),
      ('Pacific/Auckland', -36.8, 174.8),
      ('Europe/Berlin', 52.5, 13.4),
      ('Europe/Oslo', 59.9, 10.7),
    ]) {
      final at = CityZone.locate(zone)!;
      final real = PrayerCalculator.ottoman(
          latitude: lat, longitude: lon, zone: at);
      for (var month = 1; month <= 12; month++) {
        final place = PrayerCalculator.locate(zone: at, official: [
          for (var d = 20; d < 23; d++) real.day(1, DateTime(2026, month, d)),
        ]);
        expect(place, isNotNull, reason: '$zone $month');
        final found = PrayerCalculator.ottoman(
            latitude: place!.$1, longitude: place.$2, zone: at);
        // Yedek önce gelecek iki ayda gerekir.
        for (var d = 0; d < 60; d += 5) {
          final a = real.day(1, DateTime(2026, month, 22 + d));
          final b = found.day(1, DateTime(2026, month, 22 + d));
          for (final p in const [Prayer.gunes, Prayer.ogle, Prayer.ikindi, Prayer.aksam]) {
            expect((minutes(a.timeOf(p)!) - minutes(b.timeOf(p)!)).abs(),
                lessThanOrEqualTo(2),
                reason: '$zone ay $month +$d ${p.name} $place');
          }
        }
      }
    }
  });

  test('gerçek Fazilet günlerinden Fribourg bulunur', () {
    final zone = CityZone.locate('Europe/Zurich')!;
    const order = [
      Prayer.imsak, Prayer.sabah, Prayer.gunes, Prayer.israk, Prayer.ogle,
      Prayer.ikindi, Prayer.asriSani, Prayer.aksam, Prayer.yatsi,
    ];
    final days = [
      for (final line in File('test/fixtures/fazilet_fribourg.txt').readAsLinesSync())
        if (line.isNotEmpty && !line.startsWith('#'))
          if (line.split(' ') case final parts)
            PrayerDay(
              cityId: 1,
              date: DateTime.parse(parts.first),
              hijriDate: '',
              times: [
                for (final p in Prayer.values)
                  if (order.indexOf(p) case final i when i >= 0 && parts[i + 1] != '-')
                    parts[i + 1]
                  else
                    null,
              ],
            ),
    ];
    for (final sample in [days, for (final d in days) [d]]) {
      final (lat, lon) =
          PrayerCalculator.locate(zone: zone, official: sample)!;
      expect(lat, closeTo(46.8, 0.35), reason: '${sample.first.date}');
      expect(lon, closeTo(7.15, 0.2), reason: '${sample.first.date}');
    }
    // Başka dilimin vakitleri uydurma bir yer vermez.
    expect(PrayerCalculator.locate(zone: zone, official: const []), isNull);
  });

  test('NASA tablosunun her satırı bağımsız formülle uyuşur', () {
    expect(sunEquation, hasLength(sunDeclination.length));
    for (var i = 0; i < sunDeclination.length; i++) {
      final at = DateTime.fromMillisecondsSinceEpoch(
          (sunTableStart + i) * 86400000, isUtc: true);
      final (declination, equation) = PrayerCalculator.sunByFormula(at);
      expect(sunDeclination[i] / 36000,
          closeTo(declination * 180 / math.pi, 0.01), reason: '$at');
      expect(sunEquation[i] / 6000, closeTo(equation, 0.1), reason: '$at');
    }
  });

  test('tablo bitince hesap sıçramadan sürer', () {
    final own = PrayerCalculator.ottoman(
        latitude: 46.8, longitude: 7.15, zone: CityZone.locate('Europe/Zurich')!);
    for (var i = 0; i < 12; i++) {
      final a = own.instants(DateTime(2049, 12, 28 + i))[Prayer.ogle.index]!;
      final b = own.instants(DateTime(2049, 12, 29 + i))[Prayer.ogle.index]!;
      expect(b.difference(a).inSeconds, inInclusiveRange(86400, 86445));
    }
  });

  test('yaz ve kış saati ülkenin kuralıyla uygulanır', () {
    final zurich = CityZone.locate('Europe/Zurich')!;
    final calculator =
        PrayerCalculator(latitude: 46.8, longitude: 7.2, zone: zurich);
    final before = calculator.day(1, DateTime(2027, 3, 27));
    final after = calculator.day(1, DateTime(2027, 3, 28));
    final gap = after.instantOf(Prayer.ogle, zurich)!
        .difference(before.instantOf(Prayer.ogle, zurich)!);
    expect(gap.inMinutes, inInclusiveRange(1438, 1441));
    expect(before.timeOf(Prayer.ogle)!.startsWith('12:'), isTrue);
    expect(after.timeOf(Prayer.ogle)!.startsWith('13:'), isTrue);
  });

  test('güneş yeterince alçalmıyorsa imsâk ve yatsı uydurulmaz', () {
    final berlin = CityZone.locate('Europe/Berlin')!;
    final day =
        PrayerCalculator(latitude: 52.5, longitude: 13.4, zone: berlin)
            .day(1, DateTime(2027, 6, 21));
    expect(day.timeOf(Prayer.imsak), isNull);
    expect(day.timeOf(Prayer.yatsi), isNull);
    expect(day.timeOf(Prayer.aksam), isNotNull);
  });

  test('târih değiştirme çizgisinde öğle kendi gününe düşer', () {
    final kiritimati = CityZone.locate('Pacific/Kiritimati')!;
    final day =
        PrayerCalculator(latitude: 1.9, longitude: -157.4, zone: kiritimati)
            .day(1, DateTime(2027, 1, 5));
    final noon = day.instantOf(Prayer.ogle, kiritimati)!;
    expect(noon.day, 5);
    expect(noon.hour, inInclusiveRange(12, 13));
  });

  group('günlerin tamamlanması', () {
    final rows = cities['Schönberg']!;
    HomeState home(CalendarSource source) => HomeState(
          settings: AppSettings(
            source: source,
            cityId: 1,
            cityZone: 'Europe/Zurich',
            cityLatitude: rows.first.latitude,
            cityLongitude: rows.first.longitude,
          ),
        );
    final official = rows.first.day;

    test('Türkiye Takvimi: resmî gün korunur, eksik gün hesaplanır', () {
      final days = home(CalendarSource.turktakvim)
          .complete([official], official.date, 380);
      expect(days, hasLength(380));
      expect(identical(days.first, official), isTrue);
      expect(days[1].computed, isTrue);
      expect(days.last.timeOf(Prayer.ogle), isNotNull);
    });

    test('kendi takvimimiz: hepsi hesaplanır, hicrî târih resmîden gelir', () {
      final day =
          home(CalendarSource.hesap).complete([official], official.date, 1).single;
      expect(day.computed, isTrue);
      expect(day.hijriDate, official.hijriDate);
    });

    test('Fazilet: verdiği gün aynen kalır, eksiği Osmanlı Takvimi doldurur', () {
      final days =
          home(CalendarSource.fazilet).complete([official], official.date, 3);
      expect(identical(days.first, official), isTrue);
      expect(days[1].times,
          home(CalendarSource.hesap).complete([], days[1].date, 1).single.times);
    });
  });
}
