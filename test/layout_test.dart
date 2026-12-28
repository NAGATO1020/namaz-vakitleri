import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:namaz_vakitleri/core/prayer.dart';
import 'package:namaz_vakitleri/core/theme.dart';
import 'package:namaz_vakitleri/data/models/prayer_day.dart';
import 'package:namaz_vakitleri/data/models/settings.dart';
import 'package:namaz_vakitleri/l10n/app_localizations.dart';
import 'package:namaz_vakitleri/state/app_state.dart';
import 'package:namaz_vakitleri/ui/home_page.dart';
import 'package:namaz_vakitleri/ui/settings_page.dart';

class _Controller extends StateNotifier<HomeState> implements HomeController {
  _Controller(super.state);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Dar ekranda ve büyük yazıda hiçbir şey taşmamalı (taşma testi düşürür).
void main() {
  const times = [
    '06:08', '06:26', '08:10', '09:10', '11:32', '12:22', '12:44', '14:44', //
    '15:17', '16:06', '16:57', '18:01', '18:46', '18:58', '23:32', '01:44',
    '03:56', '11:06',
  ];
  PrayerDay day(int d) => PrayerDay(
      cityId: 1,
      date: DateTime(2026, 12, d),
      times: times,
      hijriDate: '${d - 9}  RECEB  1448');

  Future<void> show(WidgetTester tester, Widget page,
      {Set<Prayer>? visible, String language = 'tr', double scale = 1}) async {
    await initializeDateFormatting();
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(330, 1400);
    addTearDown(tester.view.reset);
    final state = HomeState(
      settings: AppSettings(
        cityZone: 'Europe/Zurich',
        visiblePrayers: visible ??
            {for (final p in Prayer.values) if (p.visibleByDefault) p},
      ),
      yesterday: day(27),
      today: day(28),
      tomorrow: day(29),
      loading: false,
    );
    await tester.pumpWidget(ProviderScope(
      overrides: [
        homeControllerProvider.overrideWith((ref) => _Controller(state)),
        // 28 Aralık 15:55, Zürih
        tickerProvider.overrideWith(
            (ref) => Stream.value(DateTime.utc(2026, 12, 28, 14, 55))),
      ],
      child: MaterialApp(
        theme: AppTheme.dark(),
        locale: Locale(language),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: page,
      ),
    ));
    await tester.pump();
  }

  testWidgets('her saat kendi vaktinin yanında', (tester) async {
    await show(tester, const HomePage());
    expect(find.text('Akşam vaktine kalan'), findsOneWidget);
    expect(find.text('1:02:00'), findsOneWidget);
    expect(find.text('İkindi 14:44'), findsOneWidget);
    expect(find.text('Akşam 16:57'), findsOneWidget);
    expect(find.text('İkindi (şu an)'), findsOneWidget);
    expect(find.text('28 Aralık Pazartesi · 19 Receb 1448'), findsOneWidget);
  });

  for (final scale in [1.0, 1.5]) {
    for (final language in ['tr', 'en']) {
      testWidgets('taşma yok: $language ×$scale', (tester) async {
        await show(tester, const HomePage(),
            visible: Prayer.values.toSet(), language: language, scale: scale);
        await show(tester, const SettingsPage(),
            language: language, scale: scale);
      });
    }
  }
}
