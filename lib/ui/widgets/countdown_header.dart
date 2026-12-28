import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../domain/next_prayer.dart';
import '../../l10n/app_localizations.dart';
import '../../state/app_state.dart';

/// Ekranın tek büyük öğesi: sıradaki vakte kalan süre.
///
/// Bildirimle aynı düzendedir; her saat kendi vaktinin adıyla yan yana durur.
class CountdownHeader extends ConsumerWidget {
  const CountdownHeader({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(homeControllerProvider);
    final now = ref.watch(tickerProvider).valueOrNull ?? DateTime.now();
    final info = state.nextPrayer(now);
    if (info == null) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = AppLocalizations.of(context);
    final language = Localizations.localeOf(context).languageCode;
    final next = info.next.localizedName(language);
    final current = info.current;
    final currentAt = info.currentAt;
    final small = theme.textTheme.bodyMedium?.copyWith(
      color: scheme.onPrimaryContainer,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    return Container(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
      decoration: BoxDecoration(
        color: scheme.primaryContainer,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        children: [
          Text(
            // "Gece Yarısı Vakti vaktine" olmasın.
            l10n.remainingUntil(next.replaceFirst(RegExp(r' Vakti$'), '')),
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium
                ?.copyWith(color: scheme.onPrimaryContainer),
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              NextPrayerCalculator.formatCountdown(
                info.remaining,
                withSeconds: state.settings.showSecondsInCountdown,
                english: language == 'en',
              ),
              style: theme.textTheme.displayMedium?.copyWith(
                color: scheme.onPrimaryContainer,
                fontWeight: FontWeight.w600,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              value: info.progress,
              minHeight: 6,
              color: scheme.primary,
              backgroundColor: scheme.surface.withValues(alpha: 0.6),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Text(
                  current == null || currentAt == null
                      ? ''
                      : '${current.localizedName(language)} '
                          '${DateFormat('HH:mm').format(tz.TZDateTime.from(currentAt, state.zone))}',
                  style: small,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  '$next ${info.nextTime}',
                  textAlign: TextAlign.end,
                  style: small?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
