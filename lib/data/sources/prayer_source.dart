import '../../core/calendar_source.dart';
import '../models/prayer_day.dart';

/// Bir takvim kaynağından vakit çekmenin ortak arayüzü.
///
/// İki kaynak farklı davranıyor: turktakvim istenen târihin vakitlerini
/// verirken, Fazilet tek istekte dün/bugün/yarını döndürüp târih parametresini
/// yok sayıyor. Bu yüzden [fetch] her zaman **liste** döner — çağıran taraf
/// kaç gün geldiğini bilmek zorunda kalmaz.
abstract class PrayerSource {
  CalendarSource get source;

  /// [date] verilirse o günü (kaynak destekliyorsa) getirir; desteklemiyorsa
  /// elindeki günleri döndürür.
  Future<List<PrayerFetchResult>> fetch({
    required int cityId,
    DateTime? date,
  });

  void close();
}

/// Kaynak bu şehir için vakit üretemiyor.
class CityNotSupportedException implements Exception {
  CityNotSupportedException(this.cityId, [this.reason, this.place]);

  final int cityId;

  /// Sunucu vakit vermese de şehrin (enlem, boylam) bilgisini gönderir.
  final (double, double)? place;
  final String? reason;

  @override
  String toString() =>
      'CityNotSupportedException: $cityId için vakit hesaplanamıyor'
      '${reason == null ? '' : ' ($reason)'}';
}

/// Şehir destekleniyor ama kaynak bu günü henüz yayınlamamış (Türkiye Takvimi
/// yeni yılın vakitlerini yıl sonuna doğru yükler; o güne dek 500 döner).
class CalendarNotPublishedException implements Exception {
  const CalendarNotPublishedException([this.place]);

  final (double, double)? place;

  @override
  String toString() => 'CalendarNotPublishedException: takvim bu güne dek yok';
}

/// Ağ katmanı hatası.
/// Sunucuya ulaşıldı ama vakit vermedi (ör. 403).
class PrayerServerException extends PrayerNetworkException {
  PrayerServerException(super.message);
}

class PrayerNetworkException implements Exception {
  PrayerNetworkException(this.message);
  final String message;

  @override
  String toString() => 'PrayerNetworkException: $message';
}
