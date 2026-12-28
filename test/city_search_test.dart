import 'package:flutter_test/flutter_test.dart';
import 'package:namaz_vakitleri/data/city_repository.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final repository = CityRepository();

  test('adı tam tutan Türkiye şehri ilk sırada gelir', () async {
    for (final (query, name) in const [
      ('ankara', 'Ankara'), ('van', 'Van'), ('mus', 'Muş'), ('MUŞ', 'Muş'),
      ('osmaniye', 'Osmaniye'), ('karaman', 'Karaman'), ('kars', 'Kars'),
      ('istanbul turkiye', 'İstanbul'),
    ]) {
      final found = await repository.search(query);
      expect(found.first.shortName, name, reason: query);
      expect(found.first.country, 'Türkiye', reason: query);
    }
  });

  test('il ve ülke de aranabilir', () async {
    final phoenix = await repository.search('phoenix arizona');
    expect(phoenix.first.name, 'Phoenix-Arizona');
    expect((await repository.search('schönberg')).map((c) => c.id), contains(64814));
    expect(await repository.search('  '), isEmpty);
    expect(await repository.search('zzqqxx'), isEmpty);
  });
}
