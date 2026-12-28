import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:namaz_vakitleri/data/update_service.dart';
import 'package:namaz_vakitleri/l10n/app_localizations.dart';
import 'package:namaz_vakitleri/ui/widgets/update_card.dart';

/// Her deneme sıradaki sonucu verir; `null` kurulumun başladığı anlamına gelir.
class _Service implements UpdateService {
  _Service(this.results);

  final List<Object?> results;
  int calls = 0;

  @override
  Future<bool> canInstall() async => true;

  @override
  Future<AppRelease?> check() async => null;

  @override
  Future<void> install(AppRelease release, void Function(double) onProgress,
      void Function(String reason) onFailed) async {
    final result = results[calls++];
    if (result is Exception) {
      // Native taraf hem haber verir hem hata fırlatır.
      onFailed('özet uyuşmuyor');
      throw result;
    }
    if (result is String) scheduleMicrotask(() => onFailed(result));
  }
}

void main() {
  Future<_Service> tap(WidgetTester tester, List<Object?> results) async {
    final service = _Service(results);
    await tester.pumpWidget(ProviderScope(
      overrides: [updateServiceProvider.overrideWithValue(service)],
      child: const MaterialApp(
        locale: Locale('tr'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
            body: UpdateCard(release: AppRelease({'versionName': '9.9.9'}))),
      ),
    ));
    await tester.tap(find.text('Güncelle'));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
    return service;
  }

  testWidgets('ilk deneme reddedilirse kendiliğinden yinelenir', (tester) async {
    for (final first in ['1 INSTALL_FAILED', Exception('özet')]) {
      final service = await tap(tester, [first, null]);
      expect(service.calls, 2);
      expect(find.text('Kuruluyor…'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('ikincisi de olmazsa sebep yazılır', (tester) async {
    final service = await tap(tester, ['1 a', '4 INSTALL_FAILED_X']);
    expect(service.calls, 2);
    expect(find.textContaining('4 INSTALL_FAILED_X'), findsOneWidget);
  });

  testWidgets('kullanıcı vazgeçtiyse yinelenmez', (tester) async {
    final service = await tap(tester, [UpdateService.cancelled]);
    expect(service.calls, 1);
    expect(find.text('Güncelle'), findsOneWidget);
  });
}
