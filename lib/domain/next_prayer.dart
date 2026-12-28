import 'package:timezone/timezone.dart' as tz;

import '../core/prayer.dart';
import '../data/models/prayer_day.dart';

/// İçinde bulunulan ve sıradaki vakit.
class NextPrayerInfo {
  const NextPrayerInfo({
    required this.next,
    required this.nextAt,
    required this.nextTime,
    required this.remaining,
    this.current,
    this.currentAt,
  });

  /// Sıradaki vakit.
  final Prayer next;

  /// Sıradaki vaktin gerçek ânı.
  final DateTime nextAt;

  /// Takvimde yazan saat ("13:48").
  final String nextTime;

  /// Sıradaki vakte kalan süre.
  final Duration remaining;

  /// Hâlen içinde bulunulan vakit (varsa).
  final Prayer? current;

  /// İçinde bulunulan vaktin başlangıcı.
  final DateTime? currentAt;

  /// İki vakit arasında ne kadar ilerlendiği (0..1) — halka göstergesi için.
  double get progress {
    if (currentAt == null) return 0;
    final total = nextAt.difference(currentAt!).inSeconds;
    if (total <= 0) return 0;
    final done = total - remaining.inSeconds;
    return (done / total).clamp(0.0, 1.0);
  }
}

class NextPrayerCalculator {
  /// [candidates] arasından sıradaki vakti bulur.
  ///
  /// [yesterday] ve [tomorrow] verildiğinde gece yarısı çevresindeki geçişler
  /// de doğru çalışır: bir günün Gece Yarısı / Teheccüd / Seher vakitleri
  /// takvim olarak ertesi güne düşer, sabahın erken saatlerinde "içinde
  /// bulunulan vakit" bir önceki günün satırından gelir.
  ///
  /// Hiçbir aday bulunamazsa `null` döner (veri yok ya da hepsi geçmişte).
  static NextPrayerInfo? compute({
    required DateTime now,
    required tz.Location zone,
    PrayerDay? today,
    PrayerDay? yesterday,
    PrayerDay? tomorrow,
    Set<Prayer>? candidates,
  }) {
    final wanted = (candidates ?? Prayer.values.toSet())
        .where((p) => p.isInChronologicalChain)
        .toSet();
    if (wanted.isEmpty) return null;

    final entries = <(Prayer, DateTime, String)>[];
    final seen = <String>{};
    for (final day in [yesterday, today, tomorrow]) {
      if (day == null) continue;
      for (final p in wanted) {
        final at = day.instantOf(p, zone);
        if (at == null) continue;
        if (seen.add('${p.index}@${at.millisecondsSinceEpoch}')) {
          entries.add((p, at, day.timeOf(p)!));
        }
      }
    }
    if (entries.isEmpty) return null;

    entries.sort((a, b) => a.$2.compareTo(b.$2));

    (Prayer, DateTime, String)? current;
    (Prayer, DateTime, String)? next;
    for (final e in entries) {
      if (e.$2.isAfter(now)) {
        next = e;
        break;
      }
      current = e;
    }
    if (next == null) return null;

    return NextPrayerInfo(
      next: next.$1,
      nextAt: next.$2,
      nextTime: next.$3,
      remaining: next.$2.difference(now),
      current: current?.$1,
      currentAt: current?.$2,
    );
  }

  /// "05:23:11" / "23:11" biçiminde geri sayım metni.
  ///
  /// Kalan süre **yukarı** yuvarlanır: 9,4 sn kaldıysa ekranda 10 yazar.
  /// Aşağı yuvarlansaydı örnekleme ânına göre aynı sayı iki kez görünüp sonra
  /// bir sayı atlanırdı.
  static String formatCountdown(Duration d,
      {bool withSeconds = true, bool english = false}) {
    final total = d.isNegative
        ? Duration.zero
        : Duration(milliseconds: (d.inMilliseconds / 1000).ceil() * 1000);
    final h = total.inHours;
    final m = total.inMinutes.remainder(60);
    final s = total.inSeconds.remainder(60);
    final mm = m.toString().padLeft(2, '0');
    if (!withSeconds) {
      return h > 0 ? '$h:$mm' : '$mm ${english ? 'min' : 'dk'}';
    }
    final ss = s.toString().padLeft(2, '0');
    return h > 0 ? '$h:$mm:$ss' : '$mm:$ss';
  }
}
