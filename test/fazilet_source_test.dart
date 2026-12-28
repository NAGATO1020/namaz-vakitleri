import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:namaz_vakitleri/core/calendar_source.dart';
import 'package:namaz_vakitleri/core/prayer.dart';
import 'package:namaz_vakitleri/domain/city_zone.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:namaz_vakitleri/data/city_repository.dart';
import 'package:namaz_vakitleri/data/sources/fazilet_source.dart';
import 'package:namaz_vakitleri/data/sources/prayer_source.dart';

final zone = CityZone.locate('Europe/Zurich')!;

void main() {
  group('FaziletSource.parse', () {
    // Fribourg sayfasının veri kısmı; native test de aynı dosyayı okur.
    final page = File('test/fixtures/fazilet_page.html').readAsStringSync();
    final days = FaziletSource.parse(raw: page, cityId: 31);

    test('dün, bugün ve yarın birden döner', () {
      expect(days.map((d) => d.day.date), [
        DateTime(2026, 12, 27),
        DateTime(2026, 12, 28),
        DateTime(2026, 12, 29),
      ]);
      expect(days[1].zoneName, 'Europe/Zurich');
      expect(days[1].day.hijriDate, '19 Receb 1448');
    });

    test('UTC saatler şehrin yerel saatine çevrilir', () {
      final today = days[1].day;
      expect({
        for (final p in Prayer.values)
          if (today.timeOf(p) != null) p: today.timeOf(p),
      }, {
        Prayer.imsak: '06:14',
        Prayer.sabah: '06:34',
        Prayer.gunes: '08:12',
        Prayer.ogle: '12:40',
        Prayer.ikindi: '14:38',
        Prayer.aksam: '16:58',
        Prayer.yatsi: '18:40',
      });
      expect(today.instantOf(Prayer.imsak, zone),
          tz.TZDateTime(zone, 2026, 12, 28, 6, 14));
    });

    test('vakitsiz sayfa sunucu hatasıdır', () {
      expect(() => FaziletSource.parse(raw: '<html>bakım</html>', cityId: 31),
          throwsA(isA<PrayerServerException>()));
    });
  });

  test('listedeki her şehrin sayfası var', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final cities = CityRepository()..source = CalendarSource.fazilet;
    final found = await cities.search('fribourg isvicre');
    expect(found.first.name, 'Fribourg');
    expect(await cities.faziletPageOf(found.first.id), 'isvicre/fribourg');
    expect(await cities.faziletPageOf(31), 'istanbul');
    expect(await cities.faziletPageOf(-1), isNull);
  });

  group('CalendarSource yetenekleri', () {
    test('Fazilet 7 vakit verir, turktakvim 18', () {
      expect(CalendarSource.fazilet.supportedPrayers.length, 7);
      expect(CalendarSource.turktakvim.supportedPrayers.length, 18);
    });

    test('yalnızca turktakvim istenen târihi verebilir', () {
      expect(CalendarSource.turktakvim.supportsArbitraryDate, isTrue);
      expect(CalendarSource.fazilet.supportsArbitraryDate, isFalse);
    });

    test('Kıble Sâati Fazilet\'te yok', () {
      expect(CalendarSource.fazilet.supportedPrayers.contains(Prayer.kibleSaati),
          isFalse);
    });

    test('bilinmeyen kimlik turktakvim\'e düşer', () {
      expect(CalendarSource.fromId('bilinmeyen'), CalendarSource.turktakvim);
      expect(CalendarSource.fromId(null), CalendarSource.turktakvim);
      expect(CalendarSource.fromId('fazilet'), CalendarSource.fazilet);
    });
  });
}
