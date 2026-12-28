// Hesabın ham ânlarını yazar; `tool/check_with_jpl.py` bunları NASA/JPL
// Horizons'ın güneş yüksekliğiyle denetler.
// Çalıştırma: flutter test tool/print_instants.dart
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:namaz_vakitleri/core/prayer.dart';
import 'package:namaz_vakitleri/domain/city_zone.dart';
import 'package:namaz_vakitleri/domain/prayer_calculator.dart';

void main() {
  test('ham ânlar', () {
    final out = StringBuffer();
    for (final (name, lat, lon, zone) in const [
      ('Istanbul', 41.0, 29.0, 'Europe/Istanbul'),
      ('Mekke', 21.4225, 39.8262, 'Asia/Riyadh'),
      ('Fribourg', 46.8, 7.15, 'Europe/Zurich'),
      ('Berlin', 52.5, 13.4, 'Europe/Berlin'),
    ]) {
      final calculator = PrayerCalculator(
          latitude: lat, longitude: lon, zone: CityZone.locate(zone)!, temkin: 0);
      for (final year in name == 'Istanbul' ? [2027, 2040] : [2027]) {
        for (var month = 1; month <= 12; month++) {
          final at = calculator.instants(DateTime(year, month, 11));
          for (final p in Prayer.values) {
            final t = at[p.index];
            if (t != null) {
              out.writeln('$name,$lat,$lon,${p.name},${t.toUtc().millisecondsSinceEpoch}');
            }
          }
        }
      }
    }
    File('build/instants.csv').writeAsStringSync('$out');
  });
}
