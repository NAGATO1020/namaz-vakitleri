import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../core/calendar_source.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

import 'models/city.dart';

/// turktakvim'in 234 ülke / 122.000+ şehirlik listesi.
///
/// Liste `assets/cities.tsv.gz` olarak uygulamaya gömülüdür; arama tamamen
/// çevrimdışı çalışır. Dosya biçimi:
///
/// ```
/// #Afganistan
/// 127079<TAB>Ab Band-Badakhshan
/// #Almanya
/// 12345<TAB>Berlin-Berlin
/// ```
///
/// Fazilet listesinde üçüncü sütun şehrin sitedeki sayfa yoludur
/// (`tool/link_fazilet_pages.py` ekler).
class CityRepository {
  CityRepository();

  static const int defaultCityId = 64814; // Schönberg - Fribourg / İsviçre

  /// Her takvim kaynağının kendi şehir listesi var; kimlikler birbirine
  /// uymadığı için ayrı ayrı yüklenip ayrı ayrı saklanır.
  final Map<CalendarSource, _CityIndex> _indexes = {};
  final Map<CalendarSource, Future<_CityIndex>> _loading = {};

  /// Aramaların hangi kaynağın listesinde yapılacağı.
  CalendarSource source = CalendarSource.turktakvim;

  CalendarSource get _current => source;

  Future<void> ensureLoaded([CalendarSource? source]) =>
      _load(source ?? _current);

  Future<_CityIndex> _load(CalendarSource source) {
    final existing = _indexes[source];
    if (existing != null) return Future.value(existing);
    return _loading[source] ??= () async {
      try {
        final bytes = await rootBundle.load(source.cityAsset);
        final index =
            await compute(_parseIndex, Uint8List.sublistView(bytes));
        return _indexes[source] = index;
      } finally {
        // Hata olursa sonraki arama yeniden deneyebilsin.
        unawaited(_loading.remove(source));
      }
    }();
  }

  /// Toplam şehir sayısı (liste yüklendikten sonra).
  int get cityCount => _indexes[_current]?.ids.length ?? 0;

  Future<City?> byId(int id) async {
    final index = await _load(_current);
    final i = index.positionOf(id);
    return i == null ? null : index.cityAt(i);
  }

  /// Şehrin fazilettakvimi.com'daki sayfa yolu (`isvicre/fribourg`).
  Future<String?> faziletPageOf(int id) async {
    final index = await _load(CalendarSource.fazilet);
    final i = index.positionOf(id);
    return i == null ? null : index.pages[i];
  }

  /// [query] ile eşleşen şehirleri döndürür.
  ///
  /// Arama Türkçe karakterlere ve büyük/küçük harfe duyarsızdır. Birden çok
  /// sözcük şehir, il ve ülke adında ayrı ayrı aranır ("istanbul turkiye").
  /// Adı tam tutan şehir önce, adı öyle başlayanlar sonra gelir; eşitlikte
  /// Türkiye ve il merkezi öne geçer.
  Future<List<City>> search(String query, {int limit = 60}) async {
    final index = await _load(_current);
    final q = normalizeForSearch(query.trim());
    final words = q.split(RegExp(r'[\s,\-]+')).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return const [];

    final countries = [for (final c in index.countries) normalizeForSearch(c)];
    final turkey = index.countries.indexOf('Türkiye');
    final first = words.first;
    final found = <(int, int)>[];
    for (var i = 0; i < index.normalized.length; i++) {
      final name = index.normalized[i];
      final country = index.countryOf[i];
      if (!words.every((w) => name.contains(w) || countries[country].contains(w))) {
        continue;
      }
      final dash = name.lastIndexOf('-');
      final city = dash <= 0 ? name : name.substring(0, dash);
      final province = dash <= 0 ? '' : name.substring(dash + 1);
      var rank = city == q || city == first
          ? 0
          : name.startsWith(q)
              ? 4
              : name.startsWith(first)
                  ? 8
                  : 12;
      if (country != turkey) rank += 2;
      if (city != province) rank += 1;
      found.add((rank, i));
    }
    found.sort((a, b) =>
        a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2));
    return [for (final (_, i) in found.take(limit)) index.cityAt(i)];
  }
}

/// Bellek dostu ayrıştırılmış liste: nesne başına `City` yaratmak yerine
/// paralel diziler tutulur, `City` yalnızca istendiğinde üretilir.
class _CityIndex {
  _CityIndex({
    required this.ids,
    required this.names,
    required this.pages,
    required this.normalized,
    required this.countryOf,
    required this.countries,
  });

  final Int32List ids;
  final List<String> names;

  /// Yalnızca Fazilet listesinde dolu; ötekinde boş kalır.
  final Map<int, String> pages;
  final List<String> normalized;
  final Uint16List countryOf;
  final List<String> countries;

  int? positionOf(int id) {
    for (var i = 0; i < ids.length; i++) {
      if (ids[i] == id) return i;
    }
    return null;
  }

  City cityAt(int i) => City(
        id: ids[i],
        name: names[i],
        country: countries[countryOf[i]],
      );
}

/// Ayrı bir isolate'te çalışır — 122.000 satırın ayrıştırılması ve
/// normalize edilmesi arayüzü kilitlemesin.
_CityIndex _parseIndex(Uint8List gzipped) {
  final text = utf8.decode(gzip.decode(gzipped));
  final lines = const LineSplitter().convert(text);

  final ids = <int>[];
  final names = <String>[];
  final pages = <int, String>{};
  final normalized = <String>[];
  final countryOf = <int>[];
  final countries = <String>[];

  var current = -1;
  for (final line in lines) {
    if (line.isEmpty) continue;
    if (line.codeUnitAt(0) == 0x23 /* # */) {
      countries.add(line.substring(1));
      current = countries.length - 1;
      continue;
    }
    final tab = line.indexOf('\t');
    if (tab <= 0 || current < 0) continue;
    final id = int.tryParse(line.substring(0, tab));
    if (id == null) continue;
    final second = line.indexOf('\t', tab + 1);
    final name = line.substring(tab + 1, second < 0 ? null : second);
    if (second > 0) pages[ids.length] = line.substring(second + 1);
    ids.add(id);
    names.add(name);
    normalized.add(normalizeForSearch(name));
    countryOf.add(current);
  }

  return _CityIndex(
    ids: Int32List.fromList(ids),
    names: names,
    pages: pages,
    normalized: normalized,
    countryOf: Uint16List.fromList(countryOf),
    countries: countries,
  );
}
