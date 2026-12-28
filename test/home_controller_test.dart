import 'package:flutter_test/flutter_test.dart';
import 'package:namaz_vakitleri/core/calendar_source.dart';
import 'package:namaz_vakitleri/core/prayer.dart';
import 'package:namaz_vakitleri/data/city_repository.dart';
import 'package:namaz_vakitleri/data/holy_days_repository.dart';
import 'package:namaz_vakitleri/data/models/city.dart';
import 'package:namaz_vakitleri/data/models/holy_day.dart';
import 'package:namaz_vakitleri/data/models/prayer_day.dart';
import 'package:namaz_vakitleri/data/prayer_repository.dart';
import 'package:namaz_vakitleri/data/sources/prayer_source.dart';
import 'package:namaz_vakitleri/domain/city_zone.dart';
import 'package:namaz_vakitleri/state/app_state.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Veritabanı ve ağ yerine geçer; [failure] doluysa sunucu onu verir.
class FakeRepository implements PrayerRepository {
  final stored = <String, PrayerDay>{};
  Object? failure;
  PrayerFetchResult? answer;

  @override
  Future<PrayerDay?> cached(int cityId, DateTime date) async =>
      stored['$cityId ${PrayerDay.dateKey(date)}'];

  @override
  Future<({PrayerDay? today, PrayerDay? tomorrow, PrayerDay? yesterday})>
      window(int cityId, DateTime date) async => (
            yesterday: await cached(cityId, date.addDays(-1)),
            today: await cached(cityId, date),
            tomorrow: await cached(cityId, date.addDays(1)),
          );

  @override
  Future<List<PrayerFetchResult>> refresh(
      CalendarSource source, int cityId, DateTime date) async {
    if (failure != null) throw failure!;
    return [answer!];
  }

  @override
  Future<PrayerDay?> day(
          CalendarSource source, int cityId, DateTime date) async =>
      failure == null ? null : throw failure!;

  @override
  Future<List<PrayerDay>> upcomingFromCache(int cityId, DateTime from,
          {int limit = 40}) async =>
      [
        for (var i = 0; i < limit; i++) ?await cached(cityId, from.addDays(i)),
      ];

  @override
  Future<void> storeMissing(List<PrayerDay> days) async {}
  @override
  Future<int> pruneOldDays({DateTime? now}) async => 0;
  @override
  Future<bool> ensureNextMonth(CalendarSource source, int cityId,
          {DateTime? now, int thresholdDays = 10}) async =>
      true;
  @override
  Future<void> clearAllDays() async => stored.clear();
  @override
  Future<List<HolyDay>> holyDays(int year) async => const [];
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const schoenberg =
      City(id: 64814, name: 'Schönberg-Fribourg', country: 'İsviçre');
  const place = (46.8, 7.1833);
  late FakeRepository repository;
  late HomeController controller;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    repository = FakeRepository();
    controller =
        HomeController(repository, HolyDaysRepository(), CityRepository());
  });
  tearDown(() async {
    await Future<void>.delayed(const Duration(milliseconds: 50));
    controller.dispose();
  });

  test('yeni yılın takvimi yayınlanmadıysa vakitler hesaplanarak sürer',
      () async {
    repository.failure = const CalendarNotPublishedException(place);
    await controller.setCity(schoenberg);
    final state = controller.state;
    expect(state.error, isNull);
    expect(state.loading, isFalse);
    expect(state.today!.computed, isTrue);
    expect(state.settings.cityZone, 'Europe/Zurich');
    expect(state.nextPrayer(), isNotNull);
  });

  test('internet yokken konumu bilinen şehirde vakit kesilmez', () async {
    repository.failure = const CalendarNotPublishedException(place);
    await controller.setCity(schoenberg);
    repository.failure = PrayerNetworkException('ağ yok');
    await controller.refresh();
    expect(controller.state.today, isNotNull);
    expect(controller.state.error, isA<PrayerNetworkException>());
    // Kendi takvimimiz internete muhtaç değildir: uyarı da çıkmaz.
    await controller.setSource(CalendarSource.hesap);
    expect(controller.state.error, isNull);
    expect(controller.state.today, isNotNull);
  });

  test('kendi takvimimize geçince şehir ve resmî günler korunur', () async {
    repository.failure = const CalendarNotPublishedException(place);
    await controller.setCity(schoenberg);
    final today = controller.state.cityDate();
    final official = PrayerDay(
      cityId: schoenberg.id,
      date: today,
      times: List.filled(Prayer.values.length, '12:34'),
      hijriDate: '19 RECEB 1448',
    );
    repository.stored['64814 ${PrayerDay.dateKey(today)}'] = official;
    await controller.refresh();
    expect(identical(controller.state.today, official), isTrue);

    await controller.setSource(CalendarSource.hesap);
    expect(controller.state.settings.cityId, schoenberg.id);
    expect(controller.state.today!.computed, isTrue);
    expect(controller.state.today!.hijriDate, '19 RECEB 1448');
    expect(controller.state.today!.timeOf(Prayer.imsak), isNot('12:34'));

    await controller.setSource(CalendarSource.turktakvim);
    expect(identical(controller.state.today, official), isTrue);
  });

  test('ilk seçimde konum da internet de yoksa hata gösterilir', () async {
    repository.failure = PrayerNetworkException('ağ yok');
    await controller.setCity(schoenberg);
    expect(controller.state.today, isNull);
    expect(controller.state.error, isNotNull);
    // Dilim yine de bilinir; başka ülkedeki telefon yanlış gün göstermez.
    await controller.setCity(const City(
        id: 1, name: 'New York-New York', country: 'Amerika Birleşik Devletleri'));
    expect(controller.state.zone.name, 'America/New_York');
  });
}
