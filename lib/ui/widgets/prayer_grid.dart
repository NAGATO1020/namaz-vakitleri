import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../core/prayer.dart';
import '../../core/theme.dart';
import '../../data/models/prayer_day.dart';
import '../../domain/next_prayer.dart';
import '../../l10n/app_localizations.dart';
import '../../state/app_state.dart';

/// Günün vakitleri: tek sütun; çok vakit açıksa iki sütun, yukarıdan aşağıya.
class PrayerGrid extends ConsumerWidget {
  const PrayerGrid({super.key, required this.day, required this.visible});

  final PrayerDay day;
  final Set<Prayer> visible;

  /// Bundan çok vakit tek sütunda ekrana sığmaz.
  static const _singleColumnLimit = 10;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(tickerProvider).valueOrNull ?? DateTime.now();
    final state = ref.watch(homeControllerProvider);
    final info = state.nextPrayer(now);

    // Kaynağın o gün için vermediği vakitler (ör. Fazilet işrak vermiyor)
    // listeye "--:--" olarak girmesin.
    final shown = Prayer.values
        .where((p) => visible.contains(p) && day.timeOf(p) != null)
        .toList();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: LayoutBuilder(
          builder: (context, constraints) {
            // Dar ekranda ya da büyük yazıda "Dahve-i Kübrâ" yarım sütuna sığmaz.
            final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
            final two = shown.length > _singleColumnLimit &&
                constraints.maxWidth >= 330 * scale;
            Widget column(Iterable<Prayer> prayers) => Column(
                  children: [
                    for (final prayer in prayers)
                      _PrayerRow(
                        prayer: prayer,
                        day: day,
                        now: now,
                        zone: state.zone,
                        info: info,
                        compact: two,
                      ),
                  ],
                );
            if (!two) return column(shown);
            final split = (shown.length + 1) ~/ 2;
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: column(shown.take(split))),
                const SizedBox(width: 8),
                Expanded(child: column(shown.skip(split))),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _PrayerRow extends ConsumerWidget {
  const _PrayerRow({
    required this.prayer,
    required this.day,
    required this.now,
    required this.zone,
    required this.info,
    required this.compact,
  });

  final Prayer prayer;
  final PrayerDay day;
  final DateTime now;
  final tz.Location zone;
  final NextPrayerInfo? info;

  /// İki sütunlu, sıkışık düzen.
  final bool compact;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final language = Localizations.localeOf(context).languageCode;
    final time = day.timeOf(prayer);
    final at = day.instantOf(prayer, zone);

    final rowState = switch (prayer) {
      // Yatsıdan sonra sıradaki vakit yarınındır; bugünün geçmiş İmsâk'i
      // "sıradaki" diye işaretlenmesin.
      _ when prayer == info?.next && at == info?.nextAt => PrayerRowState.next,
      _ when prayer == info?.current && at == info?.currentAt =>
        PrayerRowState.current,
      _ when at != null && !at.isAfter(now) => PrayerRowState.past,
      _ => PrayerRowState.upcoming,
    };

    final notify = ref.watch(
      homeControllerProvider.select(
        (s) => s.settings.effectiveNotifyPrayers.contains(prayer),
      ),
    );
    final notificationsOn = ref.watch(
      homeControllerProvider.select((s) => s.settings.notificationsEnabled),
    );

    final foreground = rowState.foreground(theme.colorScheme);
    final background = rowState.background(theme.colorScheme);
    final name = prayer.localizedName(language);
    final style = (compact
            ? theme.textTheme.bodyMedium
            : theme.textTheme.bodyLarge?.copyWith(fontSize: 17))
        ?.copyWith(color: foreground, fontWeight: rowState.weight);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Material(
        color: background ?? Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: notificationsOn && prayer.isInChronologicalChain
              ? () => ref
                    .read(homeControllerProvider.notifier)
                    .toggleNotify(prayer)
              : null,
          child: Padding(
            padding: EdgeInsets.symmetric(
                horizontal: 10, vertical: compact ? 9 : 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    rowState == PrayerRowState.current && !compact
                        ? AppLocalizations.of(context).nowTag(name)
                        : name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: style,
                  ),
                ),
                Text(
                  time ?? '--:--',
                  style: style?.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                if (notificationsOn)
                  SizedBox(
                    width: 24,
                    child: notify
                        ? Align(
                            alignment: Alignment.centerRight,
                            child: Icon(
                              Icons.notifications_active_outlined,
                              size: 16,
                              color: foreground.withValues(alpha: 0.75),
                            ),
                          )
                        : null,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
