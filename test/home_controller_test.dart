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
import 'package:namaz_vakitleri/domain/prayer_calculator.dart';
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

  group('Fazilet yedeği', () {
    const fribourg = City(id: 223, name: 'Fribourg', country: 'İsviçre');
    final zone = CityZone.locate('Europe/Zurich')!;

    Future<PrayerDay> connectOnce() async {
      await controller.setSource(CalendarSource.fazilet);
      final date = CityZone.dateIn(zone, DateTime.now());
      final own = PrayerCalculator.ottoman(
              latitude: 46.8, longitude: 7.15, zone: zone)
          .day(fribourg.id, date);
      final day = PrayerDay(
        cityId: fribourg.id,
        date: date,
        times: [
          for (final p in Prayer.values)
            CalendarSource.fazilet.supportedPrayers.contains(p)
                ? own.timeOf(p)
                : null,
        ],
        hijriDate: '19 RECEB 1448',
      );
      repository.stored['${fribourg.id} ${PrayerDay.dateKey(date)}'] = day;
      repository.answer = PrayerFetchResult(
        day: day,
        cityName: '',
        region: '',
        latitude: 0,
        longitude: 0,
        cityLocalNow: null,
        zoneName: 'Europe/Zurich',
      );
      await controller.setCity(fribourg);
      return day;
    }

    test('bir kez bağlanınca Fazilet kesilse de vakit sürer', () async {
      final official = await connectOnce();
      expect(identical(controller.state.today, official), isTrue);
      expect(controller.state.onReserve, isFalse);
      expect(controller.state.settings.cityLatitude, closeTo(46.8, 0.35));
      // Yarın Fazilet'ten gelmedi; şimdiden yedekten dolu.
      expect(controller.state.tomorrow!.computed, isTrue);

      repository.stored.clear();
      repository.failure = PrayerServerException('vakit yok');
      await controller.refresh();
      expect(controller.state.onReserve, isTrue);
      expect(controller.state.nextPrayer(), isNotNull);

      // Fazilet düzelince kendiliğinden ona döner.
      repository.failure = null;
      repository.stored['223 ${PrayerDay.dateKey(official.date)}'] = official;
      await controller.refresh();
      expect(controller.state.onReserve, isFalse);
      expect(identical(controller.state.today, official), isTrue);
    });

    test('internetsiz Osmanlı Takvimi\'ne geçilir, şehir korunur', () async {
      final official = await connectOnce();
      repository.failure = PrayerNetworkException('ağ yok');
      await controller.setSource(CalendarSource.hesap);
      final state = controller.state;
      expect(state.error, isNull);
      expect(state.settings.cityId, fribourg.id);
      expect(state.settings.cityName, 'Fribourg');
      expect(state.today!.timeOf(Prayer.gunes), isNotNull);
      expect(state.today!.computed, isTrue);

      await controller.setSource(CalendarSource.fazilet);
      expect(controller.state.settings.cityId, fribourg.id);
      expect(identical(controller.state.today, official), isTrue);

      // Türkiye Takvimi'nin kimlikleri başka: şehir yeniden seçilir.
      await controller.setSource(CalendarSource.hesap);
      await controller.setSource(CalendarSource.turktakvim);
      expect(controller.state.settings.cityId, 0);
      expect(controller.state.settings.faziletCity, isFalse);
    });
  });
}
