import 'package:flutter_test/flutter_test.dart';
import 'package:namaz_vakitleri/core/country_zones.g.dart';
import 'package:namaz_vakitleri/core/prayer.dart';
import 'package:namaz_vakitleri/data/models/prayer_day.dart';
import 'package:namaz_vakitleri/domain/city_zone.dart';
import 'package:namaz_vakitleri/domain/next_prayer.dart';

/// Saat dilimleri ve yaz saati. Sonuçlar bu testlerin çalıştığı makinenin saat
/// diliminden bağımsızdır; hesap yalnızca şehrin dilimiyle yapılır.
void main() {
  const times = [
    '03:59', '04:19', '06:17', '07:11', '12:27', '13:25', '13:48', '17:45',
    '18:49', '20:12', '20:56', '22:00', '22:55', '23:12', '00:28', '01:39',
    '02:50', '11:06',
  ];
  PrayerDay dayOn(DateTime date) =>
      PrayerDay(cityId: 1, date: date, times: times, hijriDate: '');
  final zurich = CityZone.locate('Europe/Zurich')!;

  test('saatlerin geri alındığı gün Öğle 13:48 CET = 12:48 UTC', () {
    final at = dayOn(DateTime(2026, 10, 25)).instantOf(Prayer.ogle, zurich)!;
    expect(at.toUtc().isAtSameMomentAs(DateTime.utc(2026, 10, 25, 12, 48)), isTrue);
    final before = dayOn(DateTime(2026, 10, 24)).instantOf(Prayer.ogle, zurich)!;
    expect(at.difference(before), const Duration(hours: 25));
  });

  test('geçiş gecesi geri sayım gerçek süreyi verir', () {
    // 24 Ekim 23:30 CEST → 25 Ekim 03:59 CET: 4:29 değil 5:29.
    final info = NextPrayerCalculator.compute(
      now: DateTime.utc(2026, 10, 24, 21, 30),
      zone: zurich,
      today: dayOn(DateTime(2026, 10, 24)),
      tomorrow: dayOn(DateTime(2026, 10, 25)),
      candidates: {Prayer.imsak, Prayer.yatsi},
    )!;
    expect(info.nextTime, '03:59');
    expect(info.remaining, const Duration(hours: 5, minutes: 29));
  });

  test('takvim günü eklemek 25 saatlik günde de ertesi güne geçer', () {
    expect(DateTime(2026, 10, 25).addDays(1), DateTime(2026, 10, 26));
    expect(DateTime(2026, 3, 1).daysUntil(DateTime(2026, 4, 1)), 31);
  });

  group('şehrin saat dilimi', () {
    final winter = DateTime.utc(2026, 12, 28, 12);
    String resolve(String country, int hours, double lat, double lon,
            {String region = '', String current = '', DateTime? now}) =>
        CityZone.resolve(
          country: country,
          offset: Duration(hours: hours),
          now: now ?? winter,
          region: region,
          current: current,
          latitude: lat,
          longitude: lon,
        );

    test('tek dilimli ülke', () {
      expect(resolve('İsviçre', 1, 46.8, 7.2), 'Europe/Zurich');
      expect(resolve('Türkiye', 3, 41, 29), 'Europe/Istanbul');
    });

    test('kuralını değiştirmiş ülkede şehrin bildirdiği fark geçerlidir', () {
      expect(resolve('Türkiye', 2, 41, 29), 'UTC+02:00');
      // Tablo güncellenince dilime geri dönülür.
      expect(resolve('Türkiye', 3, 41, 29, current: 'UTC+02:00'),
          'Europe/Istanbul');
    });

    test('geçiş gününde geciken sunucu saati dilimi bozmaz', () {
      expect(
          resolve('İsviçre', 2, 46.8, 7.2,
              current: 'Europe/Zurich', now: DateTime.utc(2026, 10, 25, 9)),
          'Europe/Zurich');
    });

    test('çok dilimli ülkede koordinat ayırır', () {
      expect(resolve('Amerika Birleşik Devletleri', -7, 33.4, -112.1),
          'America/Phoenix');
      expect(resolve('Amerika Birleşik Devletleri', -7, 39.7, -105.0),
          'America/Denver');
      expect(resolve('ABD', -5, 40.7, -74.0), 'America/New_York');
    });

    test('eyalet kışın aynı olan dilimleri ayırır', () {
      const us = 'Amerika Birleşik Devletleri';
      expect(resolve(us, -7, 31.76, -106.5, region: 'Texas'), 'America/Denver');
      expect(resolve(us, -6, 29.76, -95.4, region: 'Texas'), 'America/Chicago');
      expect(resolve(us, -7, 32.2, -110.9, region: 'Arizona'), 'America/Phoenix');
      expect(CityZone.resolve(country: us, region: 'Ohio', offset: null, now: winter),
          'America/New_York');
    });

    test('native tarafa yazılan farklar geçişi saniyesiyle verir', () {
      final parts = CityZone.offsets(zurich, winter).split(',');
      expect(parts.first, endsWith(':3600'));
      final spring = DateTime.utc(2027, 3, 28, 1).millisecondsSinceEpoch ~/ 1000;
      expect(parts, contains('$spring:7200'));
    });

    test('bilinmeyen ülke sâbit farka düşer', () {
      expect(resolve('Atlantis', 5, 0, 0), 'UTC+05:00');
      expect(CityZone.locate('UTC-03:30')!.currentTimeZone.offset,
          const Duration(hours: -3, minutes: -30));
    });

    test('bildirilen saatten fark 15 dakikaya yuvarlanır', () {
      expect(
        CityZone.observedOffset(DateTime(2026, 12, 28, 17, 45, 9), winter),
        const Duration(hours: 5, minutes: 45),
      );
    });

    test('tablodaki bütün dilimler tanınır', () {
      for (final zone in countryZones.values.expand((z) => z).toSet()) {
        expect(CityZone.locate(zone), isNotNull, reason: zone);
      }
    });
  });
}
