import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:timezone/timezone.dart' as tz;

import '../../core/calendar_source.dart';
import '../../core/prayer.dart';
import '../../domain/city_zone.dart';
import '../models/prayer_day.dart';
import 'prayer_source.dart';

/// Fazilet Takvimi (fazilettakvimi.com) kaynağı.
///
/// Site 2026 sonunda yenilendi; eski `api/cms` uçları artık vakit vermiyor.
/// Vakitler herkese açık şehir sayfalarından okunur:
/// ```
/// GET https://fazilettakvimi.com/tr/namaz-vakitleri/isvicre/fribourg/
/// ```
///
/// Sayfa **dün, bugün ve yarını** verir; belirli bir târih istenemez. Bu yüzden
/// Fazilet'te "bir aylık indirme" yapılamaz; uygulama her açılışta bu üç günü
/// tazeler. Veri, sayfadaki `self.__next_f.push([1,"…"])` parçalarının içinde
/// JSON olarak durur; parçalar herhangi bir yerden bölünebildiği için önce
/// birleştirilir.
///
/// Vakitler **UTC** gelir (`2026-08-11T01:05:00Z`); yanındaki IANA saat
/// dilimiyle şehrin yerel saatine çevrilir. Sayfa yedi vakit verir, işrak
/// yalnızca bâzı günler bulunur.
class FaziletSource implements PrayerSource {
  FaziletSource({
    required this.pageOf,
    http.Client? client,
    this.timeout = const Duration(seconds: 20),
  }) : _client = client ?? http.Client();

  static const String base = 'https://fazilettakvimi.com/tr/namaz-vakitleri';

  static const String userAgent =
      'NamazVakitleri/2.0 (Android; fazilettakvimi.com verisi)';

  /// Şehir kimliği → sayfa yolu (`isvicre/fribourg`).
  final Future<String?> Function(int cityId) pageOf;

  /// JSON anahtarı → uygulamadaki vakit.
  static const Map<String, Prayer> fieldToPrayer = {
    'imsak': Prayer.imsak,
    'sabah': Prayer.sabah,
    'gunes': Prayer.gunes,
    'israk': Prayer.israk,
    'ogle': Prayer.ogle,
    'ikindi': Prayer.ikindi,
    'aksam': Prayer.aksam,
    'yatsi': Prayer.yatsi,
  };

  final http.Client _client;
  final Duration timeout;

  @override
  CalendarSource get source => CalendarSource.fazilet;

  @override
  Future<List<PrayerFetchResult>> fetch({
    required int cityId,
    DateTime? date,
  }) async {
    // `date` bilerek yok sayılıyor: sayfa her hâlükârda üç günü veriyor.
    final page = await pageOf(cityId);
    if (page == null || page.isEmpty) {
      throw CityNotSupportedException(cityId, 'sitede sayfası yok');
    }
    return parse(raw: await _get(Uri.parse('$base/$page/')), cityId: cityId);
  }

  static final _chunk =
      RegExp(r'self\.__next_f\.push\(\[1,("(?:[^"\\]|\\.)*")\]\)');
  static final _start = RegExp(r'\{"timeZone":"[^"]+","days":\[');

  /// Sayfadaki `{"timeZone":…,"days":[…]}` nesnesi; yoksa `null`.
  static Map<String, Object?>? _embedded(String html) {
    final text = _chunk
        .allMatches(html)
        .map((m) => jsonDecode(m.group(1)!) as String)
        .join();
    final start = _start.firstMatch(text)?.start;
    if (start == null) return null;
    var depth = 0;
    var quoted = false;
    for (var i = start; i < text.length; i++) {
      final c = text[i];
      if (quoted) {
        if (c == r'\') {
          i++;
        } else if (c == '"') {
          quoted = false;
        }
      } else if (c == '"') {
        quoted = true;
      } else if (c == '{') {
        depth++;
      } else if (c == '}' && --depth == 0) {
        return jsonDecode(text.substring(start, i + 1)) as Map<String, Object?>;
      }
    }
    return null;
  }

  /// Sayfayı çözer. Test edilebilmesi için ağdan ayrı tutuldu.
  static List<PrayerFetchResult> parse({
    required String raw,
    required int cityId,
  }) {
    final Map<String, Object?>? data;
    try {
      data = _embedded(raw);
    } on FormatException catch (e) {
      throw PrayerServerException('Fazilet sayfası çözülemedi: ${e.message}');
    }
    // Sayfa yapısı değişmiş olabilir; şehri suçlamak yanıltıcı olurdu.
    if (data == null) {
      throw PrayerServerException('Fazilet sayfasında vakit bulunamadı');
    }

    final zoneName = data['timeZone'] as String;
    final location = CityZone.locate(zoneName);
    if (location == null) {
      throw PrayerServerException('Bilinmeyen saat dilimi: $zoneName');
    }

    final results = <PrayerFetchResult>[];
    for (final entry in data['days'] as List) {
      if (entry is! Map) continue;
      final date = DateTime.tryParse('${entry['date']}');
      final list = entry['times'];
      if (date == null || list is! List) continue;

      final times = List<String?>.filled(Prayer.values.length, null);
      var any = false;
      for (final item in list) {
        if (item is! Map) continue;
        final prayer = fieldToPrayer[item['key']];
        final local = _localTimeOf(item['at'], location);
        if (prayer == null || local == null) continue;
        times[prayer.index] = local;
        any = true;
      }
      if (!any) continue;

      results.add(PrayerFetchResult(
        day: PrayerDay(
          cityId: cityId,
          date: DateTime(date.year, date.month, date.day),
          times: times,
          hijriDate: (entry['hijri'] as String? ?? '').trim(),
        ),
        cityName: '',
        region: '',
        latitude: 0,
        longitude: 0,
        cityLocalNow: null,
        zoneName: zoneName,
      ));
    }

    if (results.isEmpty) {
      throw CityNotSupportedException(cityId, 'hiçbir gün çözülemedi');
    }
    return results;
  }

  /// `"2026-08-11T01:05:00Z"` → `"04:05"`
  static String? _localTimeOf(Object? raw, tz.Location location) {
    final utc = raw is String ? DateTime.tryParse(raw) : null;
    if (utc == null) return null;
    final local = tz.TZDateTime.from(utc.toUtc(), location);
    return '${local.hour.toString().padLeft(2, '0')}:'
        '${local.minute.toString().padLeft(2, '0')}';
  }

  Future<String> _get(Uri uri) async {
    try {
      final response = await _client
          .get(uri, headers: const {
            'User-Agent': userAgent,
            'Accept': 'text/html',
          })
          .timeout(timeout);
      if (response.statusCode == 404) {
        throw CityNotSupportedException(0, 'şehir bulunamadı');
      }
      if (response.statusCode != 200) {
        throw PrayerServerException(
            'Fazilet sunucusu ${response.statusCode} döndü');
      }
      return utf8.decode(response.bodyBytes, allowMalformed: true);
    } on TimeoutException {
      throw PrayerNetworkException('Zaman aşımı: $uri');
    } on http.ClientException catch (e) {
      throw PrayerNetworkException('Bağlantı hatası: ${e.message}');
    }
  }

  @override
  void close() => _client.close();
}
