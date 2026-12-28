import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:namaz_vakitleri/core/calendar_source.dart';
import 'package:namaz_vakitleri/core/prayer.dart';
import 'package:namaz_vakitleri/data/models/prayer_day.dart';
import 'package:namaz_vakitleri/data/models/settings.dart';
import 'package:namaz_vakitleri/data/turktakvim_parser.dart';
import 'package:namaz_vakitleri/domain/city_zone.dart';
import 'package:namaz_vakitleri/domain/prayer_calculator.dart';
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

    test('Fazilet hesapla doldurulmaz', () {
      expect(home(CalendarSource.fazilet).complete([], official.date, 3), isEmpty);
    });
  });
}
