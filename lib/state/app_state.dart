import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/timezone.dart' as tz;

import '../core/calendar_source.dart';
import '../core/prayer.dart';
import '../data/city_repository.dart';
import '../data/holy_days_repository.dart';
import '../data/models/city.dart';
import '../data/models/holy_day.dart';
import '../data/models/prayer_day.dart';
import '../data/models/settings.dart';
import '../data/prayer_repository.dart';
import '../data/sources/prayer_source.dart';
import '../domain/city_zone.dart';
import '../domain/next_prayer.dart';
import '../domain/prayer_calculator.dart';
import '../platform/service_bridge.dart';
import '../platform/widget_bridge.dart';

final cityRepositoryProvider =
    Provider<CityRepository>((ref) => CityRepository());

final prayerRepositoryProvider = Provider<PrayerRepository>((ref) {
  final repo = PrayerRepository(
    faziletPageOf: ref.read(cityRepositoryProvider).faziletPageOf,
  );
  ref.onDispose(repo.close);
  return repo;
});

/// Geri sayımı canlı tutan sayaç.
///
/// Saniyede **iki kez** örnekleniyor. Saniyede bir örneklemek yetmiyordu:
/// `Stream.periodic` tam 1 sn'de bir tetiklenmediği için kalan süre bazen aynı
/// saniyede iki kez, bazen hiç örneklenmiyor; ekranda bir saniye donup sonra
/// iki saniye atlıyordu. İki kat sık örnekleme + yukarı yuvarlama (bkz.
/// `NextPrayerCalculator.formatCountdown`) sayacı düzgün akıtıyor.
final tickerProvider = StreamProvider<DateTime>((ref) async* {
  yield DateTime.now();
  yield* Stream.periodic(
    const Duration(milliseconds: 500),
    (_) => DateTime.now(),
  );
});

final holyDaysRepositoryProvider = Provider<HolyDaysRepository>((ref) {
  final repo = HolyDaysRepository();
  ref.onDispose(repo.close);
  return repo;
});

final homeControllerProvider =
    StateNotifierProvider<HomeController, HomeState>((ref) {
  final controller = HomeController(
    ref.watch(prayerRepositoryProvider),
    ref.watch(holyDaysRepositoryProvider),
    ref.watch(cityRepositoryProvider),
  );
  controller.load();
  return controller;
});

/// Ekranın o anki durumu — hangi vakitler yüklü, hata var mı.
@immutable
class HomeState {
  const HomeState({
    required this.settings,
    this.deviceZone = '',
    this.yesterday,
    this.today,
    this.tomorrow,
    this.loading = true,
    this.error,
    this.usingCache = false,
    this.holyDays = const [],
  });

  final AppSettings settings;

  /// Telefonun saat dilimi; şehrinki henüz bilinmiyorsa kullanılır.
  final String deviceZone;

  final PrayerDay? yesterday;
  final PrayerDay? today;
  final PrayerDay? tomorrow;
  final bool loading;

  /// İçinde bulunulan yılın mübârek günleri (turktakvim'den).
  final List<HolyDay> holyDays;

  /// Kullanıcıya gösterilecek hata; veri varken de dolabilir (o zaman
  /// önbellekteki vakitler gösterilip hata bir şerit olarak belirir).
  final Object? error;

  /// Bugünün verisi ağdan değil, önbellekten geliyor.
  final bool usingCache;

  /// Şehrin saat dilimi. Hesapların tamamı bununla yapılır.
  tz.Location get zone =>
      CityZone.locate(settings.cityZone) ??
      CityZone.locate(deviceZone) ??
      CityZone.locate(CityZone.fixedId(DateTime.now().timeZoneOffset))!;

  /// Şehrin vakitlerini hesaplar; koordinat henüz bilinmiyorsa `null`.
  /// Fazilet'in vermediği günlerde yedek, Osmanlı Takvimi'dir.
  PrayerCalculator? get calculator {
    final latitude = settings.cityLatitude, longitude = settings.cityLongitude;
    if (latitude == null || longitude == null) return null;
    if (settings.source != CalendarSource.turktakvim) {
      return PrayerCalculator.ottoman(
          latitude: latitude, longitude: longitude, zone: zone);
    }
    return PrayerCalculator(
      latitude: latitude,
      longitude: longitude,
      zone: zone,
      temkin: settings.cityTemkin,
    );
  }

  /// [official] içindeki günleri seçili takvime göre tamamlar.
  ///
  /// Türkiye ve Fazilet takvimlerinde yalnızca eksik günler hesaplanır. Kendi takvimimizde
  /// bütün günler hesaplanır; hesaplanamayan vakit (kuzeyde güneşin yeterince
  /// alçalmadığı geceler) varsa resmî takvimden alınır.
  List<PrayerDay> complete(
      List<PrayerDay> official, DateTime from, int count) {
    final calculator = this.calculator;
    if (calculator == null) return official;
    final known = {for (final d in official) PrayerDay.dateKey(d.date): d};
    return [
      for (var i = 0; i < count; i++)
        _completed(calculator, known[PrayerDay.dateKey(from.addDays(i))],
            from.addDays(i)),
    ];
  }

  PrayerDay _completed(
      PrayerCalculator calculator, PrayerDay? official, DateTime date) {
    if (official != null && settings.source != CalendarSource.hesap) {
      return official;
    }
    final day = calculator.day(settings.cityId, date);
    if (official == null) return day;
    return PrayerDay(
      cityId: day.cityId,
      date: day.date,
      times: [
        for (final p in Prayer.values) day.timeOf(p) ?? official.timeOf(p),
      ],
      hijriDate: official.hijriDate,
      computed: true,
    );
  }

  /// Fazilet bugünü vermedi; yerine Osmanlı Takvimi gösteriliyor.
  bool get onReserve =>
      settings.source == CalendarSource.fazilet && (today?.computed ?? false);

  /// Şehirde bugün hangi gün.
  DateTime cityDate([DateTime? now]) =>
      CityZone.dateIn(zone, now ?? DateTime.now());

  NextPrayerInfo? nextPrayer([DateTime? now]) => NextPrayerCalculator.compute(
        now: now ?? DateTime.now(),
        zone: zone,
        today: today,
        yesterday: yesterday,
        tomorrow: tomorrow,
        // Bütün vakitler gizliyse geri sayım, bildirimdeki gibi, farzlarla sürer.
        candidates: settings.effectiveVisiblePrayers.any((p) => p.isInChronologicalChain)
            ? settings.effectiveVisiblePrayers
            : {for (final p in Prayer.values) if (p.isFard) p},
      );

  HomeState copyWith({
    AppSettings? settings,
    String? deviceZone,
    bool? loading,
    Object? error,
    bool clearError = false,
    bool? usingCache,
    List<HolyDay>? holyDays,
  }) =>
      HomeState(
        settings: settings ?? this.settings,
        deviceZone: deviceZone ?? this.deviceZone,
        yesterday: yesterday,
        today: today,
        tomorrow: tomorrow,
        loading: loading ?? this.loading,
        error: clearError ? null : (error ?? this.error),
        usingCache: usingCache ?? this.usingCache,
        holyDays: holyDays ?? this.holyDays,
      );

  /// Üç günü **birlikte** değiştirir; elde olmayan gün boşalır, eskisi kalmaz.
  HomeState withDays({
    required PrayerDay? yesterday,
    required PrayerDay? today,
    required PrayerDay? tomorrow,
  }) =>
      HomeState(
        settings: settings,
        deviceZone: deviceZone,
        yesterday: yesterday,
        today: today,
        tomorrow: tomorrow,
        loading: loading && today == null,
        error: error,
        usingCache: usingCache,
        holyDays: holyDays,
      );

  /// Bugüne düşen mübârek gün (yoksa null).
  HolyDay? get todayHolyDay => holyDays.on(cityDate());

  /// Bugünden sonraki mübârek günler.
  List<HolyDay> upcomingHolyDays({int count = 4}) =>
      holyDays.upcoming(cityDate(), count: count);
}

class HomeController extends StateNotifier<HomeState> {
  HomeController(this._repository, this._holyDays, this._cities)
      : super(HomeState(settings: AppSettings.initial()));

  final PrayerRepository _repository;
  final HolyDaysRepository _holyDays;
  final CityRepository _cities;

  /// İnternetsiz geçen günler için önden indirilen gün sayısı.
  static const int _aheadDays = 10;

  /// Uygulama öne geldiğinde bundan eski veri yeniden istenir.
  static const Duration _staleAfter = Duration(hours: 1);

  SharedPreferences? _prefs;
  Timer? _dayTimer;
  DateTime? _lastRefresh;

  /// Yazma işleri sırayla yürür; eski ayar yenisinin üstüne yazılmaz.
  Future<void> _writes = Future.value();

  /// Şehir ya da kaynak değişince artar; önceki seçimin geç gelen yanıtları
  /// bununla ayıklanır.
  int _selection = 0;

  /// Ekrandaki günlerin yüklendiği târih.
  DateTime? _loadedDate;

  @override
  void dispose() {
    _dayTimer?.cancel();
    super.dispose();
  }

  /// Açılışta: ayarları oku, önbellekteki vakitleri göster, sonra ağdan tazele.
  Future<void> load() async {
    final prefs = _prefs = await SharedPreferences.getInstance();
    final deviceZone = await ServiceBridge.deviceTimeZone();
    if (!mounted) return;
    final settings = AppSettings.fromPrefs({
      for (final key in prefs.getKeys()) key: prefs.get(key),
    });
    state = state.copyWith(settings: settings, deviceZone: deviceZone);
    _cities.source = settings.source;
    // Gece yarısı geçince (uygulama açıkken bile) gün değişsin.
    _dayTimer = Timer.periodic(const Duration(seconds: 20), (_) {
      unawaited(checkDay());
      _retryAfterError();
    });

    await _repository.storeMissing(await WidgetBridge.readDays(settings));
    if (!mounted) return;
    await _loadDays();
    if (settings.source.hasHolyDays) unawaited(_loadHolyDays());
    await refresh();
  }

  /// Şehirde gün değiştiyse vakitleri yeni güne taşır.
  Future<void> checkDay() async {
    final loaded = _loadedDate;
    if (!mounted || loaded == null || loaded.isSameDay(state.cityDate())) {
      return;
    }
    final yearChanged = loaded.year != state.cityDate().year;
    await _loadDays();
    if (yearChanged && state.settings.source.hasHolyDays) {
      unawaited(_loadHolyDays());
    }
    await refresh();
  }

  /// Uygulama öne geldi: telefonun saat dilimi ya da gün değişmiş olabilir.
  Future<void> onResumed() async {
    if (_prefs == null) return; // ilk yükleme sürüyor
    final deviceZone = await ServiceBridge.deviceTimeZone();
    if (!mounted) return;
    if (deviceZone != state.deviceZone) {
      state = state.copyWith(deviceZone: deviceZone);
    }
    await checkDay();
    final last = _lastRefresh;
    final now = DateTime.now();
    if (state.today == null ||
        state.error != null ||
        last == null ||
        now.isBefore(last) || now.difference(last) > _staleAfter) {
      await refresh();
    } else {
      await ServiceBridge.syncSchedule();
    }
  }

  int _failures = 0;
  DateTime _nextRetry = DateTime(0);

  /// Uygulama açıkken bağlantı gelince ekran kendiliğinden düzelsin. Aralık
  /// her başarısızlıkta uzar (20 sn … 10 dk).
  void _retryAfterError() {
    final error = state.error;
    if (!mounted || state.loading || error is! PrayerNetworkException) {
      _failures = 0;
      return;
    }
    final now = DateTime.now();
    if (now.isBefore(_nextRetry)) return;
    _failures++;
    _nextRetry =
        now.add(Duration(seconds: (20 << _failures.clamp(0, 5)).clamp(20, 600)));
    unawaited(refresh());
  }

  Future<void> _loadDays() async {
    final selection = _selection;
    final date = state.cityDate();
    final window = await _repository.window(state.settings.cityId, date);
    if (!mounted || selection != _selection) return;
    final days = {
      for (final day in state.complete(
        [?window.yesterday, ?window.today, ?window.tomorrow],
        date.addDays(-1),
        3,
      ))
        PrayerDay.dateKey(day.date): day,
    };
    PrayerDay? on(int offset) => days[PrayerDay.dateKey(date.addDays(offset))];
    _loadedDate = date;
    state = state
        .withDays(yesterday: on(-1), today: on(0), tomorrow: on(1))
        .copyWith(usingCache: on(0) != null);
  }

  /// Bugünü ağdan tazeler; şehrin künyesini ve saat dilimini de günceller.
  Future<void> refresh() async {
    final selection = _selection;
    final source = state.settings.source;
    final cityId = state.settings.cityId;
    if (cityId <= 0) {
      // Kaynak yeni değişti, şehir henüz seçilmedi.
      state = state.copyWith(loading: false, clearError: true);
      return;
    }
    if (source == CalendarSource.hesap && state.settings.faziletCity) {
      // Fazilet'ten gelen şehir: yeri belli, kimliğini öteki sunucu tanımaz.
      state = state.copyWith(
          loading: false, clearError: true, usingCache: false);
      _lastRefresh = DateTime.now();
      await publish();
      return;
    }
    if (state.today == null) state = state.copyWith(loading: true);
    bool stale() => !mounted || selection != _selection;

    try {
      final results = await _repository.refresh(source, cityId, state.cityDate());
      if (stale()) return;
      final first = results.first;
      await _learnCity(
        place: (first.latitude, first.longitude),
        cityLocalNow: first.cityLocalNow,
        zoneName: first.zoneName,
        // Fazilet sayfası adı vermez; seçilen şehrin adı kalır.
        cityName: first.cityName.isEmpty ? null : first.cityName,
        cityRegion: first.region,
      );
      if (stale()) return;
      _lastRefresh = DateTime.now();
      state = state.copyWith(clearError: true);
      await _loadDays();
      if (stale()) return;
      if (state.today == null) {
        // Dilim yeni öğrenildi ve şehirde gün farklıymış: o günü de iste.
        await _repository.refresh(source, cityId, state.cityDate());
        if (stale()) return;
        await _loadDays();
        if (stale()) return;
      }
      state = state.copyWith(loading: false, usingCache: false);
    } catch (e) {
      if (stale()) return;
      debugPrint('Yenileme başarısız: $e');
      // Sunucu vakti yayınlamamış olsa da şehrin yerini bildirir; vakit
      // buradan hesaplanır.
      final place = switch (e) {
        CalendarNotPublishedException(:final place) => place,
        CityNotSupportedException(:final place) => place,
        _ => null,
      };
      if (place != null) await _learnCity(place: place);
      if (stale()) return;
      await _loadDays();
      if (stale()) return;
      final covered = state.today != null &&
          (place != null || state.settings.source == CalendarSource.hesap);
      // Veri varsa hata yalnızca bir şerit olarak görünür.
      state = covered
          ? state.copyWith(loading: false, clearError: true, usingCache: false)
          : state.copyWith(
              loading: false, error: e, usingCache: state.today != null);
    }
    await publish();
    if (state.error == null) unawaited(_fillAhead(selection, source, cityId));
  }

  /// Sunucunun şehir hakkında bildirdiklerini ayarlara işler.
  Future<void> _learnCity({
    required (double, double) place,
    DateTime? cityLocalNow,
    String zoneName = '',
    String? cityName,
    String? cityRegion,
  }) async {
    final cityId = state.settings.cityId;
    final hasPlace = state.settings.source != CalendarSource.fazilet;
    var zone = zoneName;
    var country = state.settings.cityCountry;
    if (zone.isEmpty) {
      final city = await _cities.byId(cityId);
      if (!mounted || cityId != state.settings.cityId) return;
      // 1.x sürümünden gelen kurulumda ülke kayıtlı değil.
      country = city?.country ?? country;
      final now = DateTime.now();
      zone = CityZone.resolve(
        country: country,
        region: city?.province ?? '',
        offset: cityLocalNow == null
            ? null
            : CityZone.observedOffset(cityLocalNow, now),
        now: now,
        current: state.settings.cityZone,
        latitude: place.$1,
        longitude: place.$2,
      );
    }
    // Ayarlar beklerken değişmiş olabilir: güncel hâlin üstüne yazılır.
    await _persist(state.settings.copyWith(
      cityName: cityName,
      cityRegion: cityRegion,
      cityCountry: country,
      cityZone: zone.isEmpty ? null : zone,
      cityLatitude: hasPlace ? place.$1 : null,
      cityLongitude: hasPlace ? place.$2 : null,
    ));
    await _calibrate();
  }

  /// Fazilet şehrinin yerini eldeki günlerden bulur ki Fazilet vakit
  /// vermediğinde Osmanlı Takvimi, internetsiz de, devralabilsin.
  Future<void> _locate() async {
    final cityId = state.settings.cityId;
    final days = await _repository.upcomingFromCache(
        cityId, state.cityDate().addDays(-365),
        limit: 380);
    if (!mounted || days.isEmpty || cityId != state.settings.cityId) return;
    final key = '$cityId ${days.length} ${PrayerDay.dateKey(days.last.date)}';
    if (key == _located) return;
    _located = key;
    final place = PrayerCalculator.locate(zone: state.zone, official: days);
    if (place == null) return;
    await _persist(state.settings
        .copyWith(cityLatitude: place.$1, cityLongitude: place.$2));
  }

  /// Yerin en son hangi günlerden bulunduğu; aynı günlerle yinelenmez.
  String? _located;

  /// Temkini eldeki resmî günlerden ölçer.
  Future<void> _calibrate() async {
    final settings = state.settings;
    if (settings.source == CalendarSource.fazilet) return _locate();
    final latitude = settings.cityLatitude, longitude = settings.cityLongitude;
    if (latitude == null || longitude == null) return;
    final days = await _repository.upcomingFromCache(
        settings.cityId, state.cityDate().addDays(-10),
        limit: 21);
    if (!mounted || settings.cityId != state.settings.cityId) return;
    final temkin = PrayerCalculator.calibrate(
      latitude: latitude,
      longitude: longitude,
      zone: state.zone,
      official: days,
    );
    if (temkin == null || temkin == state.settings.cityTemkin) return;
    await _persist(state.settings.copyWith(cityTemkin: temkin));
  }

  /// Önümüzdeki günleri sessizce indirir ki internet kesilince de bildirimler
  /// sürsün; ay sonuna yaklaşıldıysa gelecek ayı da tamamlar.
  Future<void> _fillAhead(int selection, CalendarSource source, int cityId) async {
    bool stale() => !mounted || selection != _selection;
    try {
      await _repository.pruneOldDays(now: state.cityDate());
      if (source.supportsArbitraryDate) {
        for (var i = 1; i <= _aheadDays; i++) {
          if (stale()) return;
          await _repository.day(source, cityId, state.cityDate().addDays(i));
        }
        if (stale()) return;
        if (source != CalendarSource.hesap) {
          await _repository.ensureNextMonth(source, cityId,
              now: state.cityDate());
        }
      }
    } catch (e) {
      debugPrint('Önden indirme yarım kaldı: $e');
    }
    if (stale()) return;
    await _calibrate();
    if (stale()) return;
    await _loadDays();
    if (stale()) return;
    if (state.error == null) state = state.copyWith(usingCache: false);
    await publish();
  }

  /// Mübârek günleri yükler: önce veritabanından, yoksa turktakvim'den.
  Future<void> _loadHolyDays() async {
    final year = state.cityDate().year;
    final stored = await _repository.holyDays(year);
    if (!mounted) return;
    if (stored.isNotEmpty) state = state.copyWith(holyDays: stored);
    final fetched = await _holyDays.forYear(year, stored: stored);
    if (fetched.isEmpty || identical(fetched, stored)) return;
    await _repository.storeHolyDays(fetched);
    if (mounted && state.settings.source.hasHolyDays) {
      state = state.copyWith(holyDays: fetched);
    }
  }

  // --- ayar değiştiricileri ---

  Future<void> setCity(City city) async {
    _selection++;
    state = HomeState(
      settings: state.settings.copyWith(
        cityId: city.id,
        cityName: city.shortName,
        cityRegion: city.province,
        cityCountry: city.country,
        // Çoğu şehirde dilim ağ beklenmeden bilinir.
        cityZone: CityZone.resolve(
          country: city.country,
          region: city.province,
          offset: null,
          now: DateTime.now(),
        ),
        faziletCity: state.settings.source == CalendarSource.fazilet,
        clearPlace: true,
      ),
      deviceZone: state.deviceZone,
      holyDays: state.holyDays,
    );
    await _loadDays();
    await _persist(state.settings);
    await refresh();
  }

  /// Takvim kaynağını değiştirir.
  ///
  /// Şehir listeleri uyuşmuyorsa indirilen vakitler silinir, şehir yeniden
  /// seçilir (bkz. [AppSettings.keepsCity]).
  Future<void> setSource(CalendarSource source) async {
    if (source == state.settings.source) return;
    _selection++;
    _cities.source = source;
    if (state.settings.keepsCity(source)) {
      // Aynı şehirler, aynı resmî günler; yalnızca gösterilen vakit değişir.
      state = state.copyWith(
          holyDays: source.hasHolyDays ? null : const [], clearError: true);
      await _persist(state.settings.copyWith(source: source));
      if (source.hasHolyDays && state.holyDays.isEmpty) {
        unawaited(_loadHolyDays());
      }
      await _loadDays();
      await refresh();
      return;
    }
    state = HomeState(
      settings: state.settings.copyWith(
        source: source,
        cityId: 0,
        cityName: '',
        cityRegion: '',
        cityCountry: '',
        cityZone: '',
        faziletCity: source == CalendarSource.fazilet,
        clearPlace: true,
      ),
      deviceZone: state.deviceZone,
      loading: false,
    );
    await _repository.clearAllDays();
    await _persist(state.settings);
    if (source.hasHolyDays) unawaited(_loadHolyDays());
  }

  Future<void> setThemeMode(ThemeMode mode) =>
      _persist(state.settings.copyWith(themeMode: mode));

  Future<void> setLanguage(String? code) => _persist(
      state.settings.copyWith(languageCode: code, clearLanguage: code == null));

  Future<void> toggleVisible(Prayer prayer) => _persist(state.settings
      .copyWith(visiblePrayers: _toggled(state.settings.visiblePrayers, prayer)));

  Future<void> setVisible(Set<Prayer> prayers) =>
      _persist(state.settings.copyWith(visiblePrayers: prayers));

  Future<void> toggleNotify(Prayer prayer) => _persist(state.settings
      .copyWith(notifyPrayers: _toggled(state.settings.notifyPrayers, prayer)));

  static Set<Prayer> _toggled(Set<Prayer> current, Prayer prayer) =>
      current.contains(prayer)
          ? current.difference({prayer})
          : {...current, prayer};

  Future<void> setNotificationsEnabled(bool value) =>
      _persist(state.settings.copyWith(notificationsEnabled: value));

  Future<void> setPersistentNotification(bool value) =>
      _persist(state.settings.copyWith(persistentNotification: value));

  Future<void> setShowSeconds(bool value) =>
      _persist(state.settings.copyWith(showSecondsInCountdown: value));

  Future<void> _persist(AppSettings settings) {
    state = state.copyWith(settings: settings);
    return _writes = _writes.then((_) async {
      final prefs = _prefs ??= await SharedPreferences.getInstance();
      if (!mounted) return;
      for (final entry in state.settings.toPrefs().entries) {
        final value = entry.value;
        if (value is int) await prefs.setInt(entry.key, value);
        if (value is bool) await prefs.setBool(entry.key, value);
        if (value is String) await prefs.setString(entry.key, value);
      }
      await _publishNow();
    }).catchError((Object e) {
      debugPrint('Ayarlar yazılamadı: $e');
    });
  }

  /// Eldeki günleri ve ayarları native tarafa verir; bildirim, alarmlar ve
  /// widget'lar oradan çalışır.
  Future<void> publish() =>
      _writes = _writes.then((_) => _publishNow()).catchError((Object e) {
        debugPrint('Yayınlanamadı: $e');
      });

  Future<void> _publishNow() async {
    if (!mounted) return;
    await _repository.storeMissing(await WidgetBridge.readDays(state.settings));
    if (!mounted) return;
    final from = state.cityDate().addDays(-1);
    final official = await _repository.upcomingFromCache(
      state.settings.cityId,
      from,
      limit: WidgetBridge.publishedDayCount,
    );
    final cityPage = state.settings.source == CalendarSource.fazilet
        ? await _cities.faziletPageOf(state.settings.cityId) ?? ''
        : '';
    if (!mounted) return;
    await WidgetBridge.publish(
      settings: state.settings,
      days: state.complete(official, from, WidgetBridge.publishedDayCount),
      zoneOffsets: state.settings.cityZone.isEmpty
          ? ''
          : CityZone.offsets(state.zone, DateTime.now()),
      cityPage: cityPage,
    );
    await ServiceBridge.syncSchedule();
  }
}
