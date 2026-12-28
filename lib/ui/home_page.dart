import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../core/calendar_source.dart';
import '../core/prayer.dart';
import '../data/models/prayer_day.dart';
import '../data/sources/prayer_source.dart';
import '../l10n/app_localizations.dart';
import '../state/app_state.dart';
import 'city_search_page.dart';
import 'month_page.dart';
import 'settings_page.dart';
import 'widgets/countdown_header.dart';
import 'widgets/holy_day_card.dart';
import 'widgets/permission_cards.dart';
import 'widgets/prayer_grid.dart';
import 'widgets/update_card.dart';

class HomePage extends ConsumerWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(homeControllerProvider);
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 68,
        titleSpacing: 8,
        title: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const CitySearchPage()),
          ),
          child: Semantics(
            button: true,
            hint: l10n.changeCity,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          state.settings.cityName,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleLarge
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                      ),
                      Icon(Icons.expand_more,
                          size: 20, color: theme.colorScheme.onSurfaceVariant),
                    ],
                  ),
                  if (state.today != null)
                    Text(
                      _dateLine(context, state.today!),
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant),
                    ),
                ],
              ),
            ),
          ),
        ),
        actions: [
          IconButton(
            tooltip: l10n.monthlyTitle,
            icon: const Icon(Icons.calendar_month_outlined),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const MonthPage()),
            ),
          ),
          IconButton(
            tooltip: l10n.settings,
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const SettingsPage()),
            ),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () =>
            ref.read(homeControllerProvider.notifier).refresh(),
        child: _Body(state: state),
      ),
    );
  }
}

/// "28 Aralık Pazartesi · 19 Receb 1448"
String _dateLine(BuildContext context, PrayerDay day) {
  final locale = Localizations.localeOf(context);
  final date = DateFormat(
          locale.languageCode == 'tr' ? 'd MMMM EEEE' : 'EEEE, d MMMM',
          locale.toLanguageTag())
      .format(day.date);
  final hijri = day.hijriDate
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .map(_capitalised)
      .join(' ');
  return hijri.isEmpty ? date : '$date · $hijri';
}

/// Kaynak ay adını "RECEB" diye büyük verir. Dart Türkçe I/İ ayrımını bilmez.
String _capitalised(String word) =>
    word.substring(0, 1) +
    word.substring(1).replaceAll('I', 'ı').replaceAll('İ', 'i').toLowerCase();

class _Body extends ConsumerWidget {
  const _Body({required this.state});

  final HomeState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);

    if (state.loading && state.today == null) {
      return const Center(child: CircularProgressIndicator());
    }

    if (state.settings.cityId <= 0) {
      return _FullPageMessage(
        icon: Icons.place_outlined,
        message: l10n.citySearchTitle,
        actionLabel: l10n.changeCity,
        onAction: () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const CitySearchPage()),
        ),
      );
    }
    // Veri varken gelen sunucu hatası ekranı kapatmasın.
    if (state.today == null && state.error is CityNotSupportedException) {
      return _FullPageMessage(
        icon: Icons.wb_twilight_outlined,
        message: l10n.errorCityNotSupported,
        actionLabel: l10n.changeCity,
        onAction: () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const CitySearchPage()),
        ),
      );
    }

    final today = state.today;
    if (today == null) {
      return _FullPageMessage(
        icon: Icons.cloud_off_outlined,
        message: state.error is CalendarNotPublishedException
            ? l10n.errorNotPublished
            : state.error is PrayerServerException
                ? l10n.errorServer(state.settings.source.displayName)
                : l10n.errorNoData,
        actionLabel: l10n.retry,
        onAction: () => ref.read(homeControllerProvider.notifier).refresh(),
      );
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        const UpdateCard(),
        const PermissionCards(margin: EdgeInsets.only(bottom: 10)),
        if (state.onReserve) ...[
          _OfflineBanner(message: l10n.reserveToday, calm: true),
          const SizedBox(height: 12),
        ] else if (state.error != null && state.usingCache) ...[
          _OfflineBanner(
              message: state.error is PrayerServerException
                  ? l10n.errorServer(state.settings.source.displayName)
                  : l10n.errorOffline),
          const SizedBox(height: 12),
        ],
        if (today.computed &&
            state.settings.source == CalendarSource.turktakvim) ...[
          Text(
            l10n.computedToday,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 12),
        ],
        if (state.todayHolyDay != null) ...[
          const HolyDayCard(),
          const SizedBox(height: 12),
        ],
        const CountdownHeader(),
        const SizedBox(height: 12),
        PrayerGrid(
          day: today,
          visible: state.settings.effectiveVisiblePrayers,
        ),
        const SizedBox(height: 12),
        if (state.todayHolyDay == null && state.holyDays.isNotEmpty) ...[
          const HolyDayCard(),
          const SizedBox(height: 12),
        ],
        _QiblaNote(day: today),
        const SizedBox(height: 16),
        const _SourceNote(),
      ],
    );
  }
}

class _QiblaNote extends ConsumerWidget {
  const _QiblaNote({required this.day});

  final PrayerDay day;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final visible = ref.watch(
        homeControllerProvider.select((s) => s.settings.effectiveVisiblePrayers));
    if (!visible.contains(Prayer.kibleSaati)) return const SizedBox.shrink();

    final time = day.timeOf(Prayer.kibleSaati);
    if (time == null) return const SizedBox.shrink();

    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.secondaryContainer.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Icon(Icons.explore_outlined,
              size: 20, color: theme.colorScheme.onSecondaryContainer),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              AppLocalizations.of(context).qiblaHourNote,
              style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSecondaryContainer, height: 1.35),
            ),
          ),
        ],
      ),
    );
  }
}

class _OfflineBanner extends StatelessWidget {
  const _OfflineBanner({required this.message, this.calm = false});

  final String message;

  /// Bilgi; hata değil.
  final bool calm;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final foreground =
        calm ? scheme.onSecondaryContainer : scheme.onErrorContainer;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: calm ? scheme.secondaryContainer : scheme.errorContainer,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(calm ? Icons.swap_horiz : Icons.cloud_off_outlined,
              size: 18, color: foreground),
          const SizedBox(width: 10),
          Expanded(
            child: Text(message,
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: foreground)),
          ),
        ],
      ),
    );
  }
}

class _SourceNote extends ConsumerWidget {
  const _SourceNote();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final settings = ref.watch(homeControllerProvider.select((s) => s.settings));
    final shown = ref.watch(homeControllerProvider.select((s) => s.onReserve))
        ? CalendarSource.hesap
        : settings.source;
    return Text(
      '${settings.cityDisplayName}\n${shown.displayName}',
      textAlign: TextAlign.center,
      style: theme.textTheme.bodySmall
          ?.copyWith(color: theme.colorScheme.onSurfaceVariant, height: 1.5),
    );
  }
}

class _FullPageMessage extends StatelessWidget {
  const _FullPageMessage({
    required this.icon,
    required this.message,
    required this.actionLabel,
    required this.onAction,
  });

  final IconData icon;
  final String message;
  final String actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 64),
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        // Vakit gelmiyorsa çâre belki de yeni sürümdedir; kart burada da dursun.
        const UpdateCard(),
        const SizedBox(height: 48),
        Icon(icon, size: 56, color: theme.colorScheme.onSurfaceVariant),
        const SizedBox(height: 20),
        Text(message,
            textAlign: TextAlign.center, style: theme.textTheme.bodyLarge),
        const SizedBox(height: 24),
        Center(
          child: FilledButton.tonal(
              onPressed: onAction, child: Text(actionLabel)),
        ),
      ],
    );
  }
}
