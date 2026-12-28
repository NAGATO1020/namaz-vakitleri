import 'package:flutter_test/flutter_test.dart';
import 'package:namaz_vakitleri/core/prayer.dart';
import 'package:namaz_vakitleri/data/models/prayer_day.dart';
import 'package:namaz_vakitleri/platform/widget_bridge.dart';

void main() {
  test('native tarafa yazılan günler aynen geri okunur', () {
    final day = PrayerDay(
      cityId: 7,
      date: DateTime(2026, 12, 28),
      times: [
        for (final p in Prayer.values) p == Prayer.ogle ? '12:44' : null,
      ],
      hijriDate: '19 RECEB 1448',
    );
    final decoded = WidgetBridge.decodeDays(WidgetBridge.encodeDays([day]), 7);
    expect(decoded.single.date, day.date);
    expect(decoded.single.times, day.times);
    expect(decoded.single.hijriDate, day.hijriDate);
  });

  test('bozuk satırlar atlanır', () {
    expect(WidgetBridge.decodeDays('', 7), isEmpty);
    expect(WidgetBridge.decodeDays('x\ty\n2026-12-28\t1,2\tz', 7), isEmpty);
  });
}
