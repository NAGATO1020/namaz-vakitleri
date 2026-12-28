# Muvakkit

Namaz vakitleri uygulaması (2.2.0'a kadar adı "Namaz Vakitleri" idi; paket adı
ve depo aynı kaldı). Vakitler seçilen takvimden alınır; alınamayan günleri
uygulama hesaplar.

Üç takvim var, ayarlardan seçilir: ikisi internetten gelir, Osmanlı Takvimi
telefonda hesaplanır.

| | Türkiye Takvimi | Fazilet Takvimi |
|---|---|---|
| Kaynak | turktakvim.com | fazilettakvimi.com |
| Vakit sayısı | 18 (İmsâk'ten Seher'e + Kıble Sâati) | 8 |
| İstenen târih | ✔ herhangi bir gün | ✘ yalnızca dün / bugün / yarın |
| Aylık indirme | ✔ | ✘ |
| Mübârek günler | ✔ | ✘ |
| Şehir sayısı | 122.314 | 6.470 |

Türkiye Takvimi ile Fazilet arasında geçilince önceki vakitler silinir ve şehir
yeniden seçilir — iki kaynağın şehir kimlikleri ve hesap usûlleri farklıdır.

## Ne yapıyor

- **18 vakit**: İmsâk, Sabâh, Güneş, İşrak, Dahve-i Kübrâ, Kerâhet, Öğle,
  İkindi, Asr-ı Sânî, İsfirâr-ı Şems, Akşam, İştibâk-i Nücûm, Yatsı,
  İşâ-i Sânî, Gece Yarısı, Teheccüd, Seher, Kıble Sâati.
  Varsayılan olarak 9'u görünür, kalanı ayarlardan açılır.
- **Çevrimdışı**: Türkiye Takvimi'nde bir aylık vakit telefona indirilip
  saklanır; ay bitmesine 10 gün kala gelecek ay kendiliğinden iner. Fazilet
  yalnızca üç gün verdiği için orada uygulama her açılışta bu üç günü tazeler.
  Her iki kaynakta da **bir aydan eski kayıtlar** yer kaplamasın diye silinir.
  Şehir listeleri uygulamanın içinde, arama internetsiz çalışır.
- **Kalıcı bildirim**: bildirim çubuğunda sıradaki vakit ve canlı geri sayım.
  Kilit ekranında da görünür; kaydırılıp atılırsa kendiliğinden geri gelir.
  Sistem uygulamayı durdurduğunda silinmesin diye ön plan servisiyle basılır.
  Elde vakit kalmazsa kaybolmaz, "vakitlerin yenilenmesi gerekiyor" der.
- **Vakit bildirimleri**: seçilen vakitler girdiğinde bildirim.
- **Mübârek günler**: Regâib, Mi'râc, Berât, Kadr, Mevlid, Aşûre, hicrî yılbaşı,
  Ramazân ve bayram günleri — turktakvim'in kendi listesinden.
- **Üç widget**: sıradaki vakit (2×1), günün vakitleri (4×2), kompakt (1×1).
- **Açık/koyu tema**, **Türkçe/İngilizce**.
- **Havadan güncelleme**: yeni sürümü uygulama kendisi bulur; Android 12+ üzerinde
  onay sormadan kurar (bkz. [tool/RELEASE.md](tool/RELEASE.md)).
- **Tanılama**: izinler ve Android'in uygulamayı en son neden kapattığı
  Ayarlar'da görülür; hiçbir yere gönderilmez.

## Veri kaynakları

### Osmanlı Takvimi

Vakitler telefonda, güneşin konumundan hesaplanır: imsâk 19°, yatsı 17°,
temkinli (1983 öncesi usûl). Hiçbir takvimin yayınına bağlı değildir. Temkin
vakit başınadır ve Fazilet Takvimi'nin vakitlerinden ölçüldü (Fribourg'da bütün
mevsimlerden 23 gün, İstanbul 3 gün; 227 vakitten 220'si aynı, 7'si 1 dakika
farklı). İmsâk ve yatsı açısına Fazilet'teki gibi 0,45° pay eklenir. Türkiye'de
İstanbul'un, öbür ülkelerde Fribourg'un değerleri kullanılır.

Türkiye Takvimi'nin vermediği günler de aynı açılarla, ama şehrin Türkiye
Takvimi vakitlerinden ölçülen temkiniyle doldurulur.

Kurallar `lib/domain/prayer_calculator.dart` içinde. Denetim:
`test/prayer_calculator_test.dart` ve `tool/check_with_jpl.py`.

Güneşin konumu NASA/JPL Horizons'ın günlük tablosudur (2026–2049,
`tool/make_sun_table.py` ile üretilir); dört şehirde bir yıl boyunca JPL'nin
kendi hesabından en çok 0,1 saniye ayrılır. 2050'den sonra formül kullanılır.

### Fazilet Takvimi

**Yedek:** Fazilet'in vermediği günler Osmanlı Takvimi'yle dolar ve bir yıllığı
bildirime de yazılır. Fazilet koordinat vermediği için şehrin yeri, inen
vakitlerden bulunur (`PrayerCalculator.locate`); bunun için bir kez bağlanmış
olmak gerekir. Aynı yer sayesinde Osmanlı Takvimi'ne geçince şehir korunur.

Site 2026 sonunda yenilendi; eski `api/cms` uçları vakit vermiyor. Vakitler
herkese açık şehir sayfalarından okunur:
`fazilettakvimi.com/tr/namaz-vakitleri/isvicre/fribourg/` (Türkiye'de yalnızca
il: `…/istanbul/`). Sayfa dün, bugün ve yarını verir: yedi vakit **UTC** olarak,
yanında IANA saat dilimi ve hicrî târih. Târih seçilemez.

Sayfa yolları `assets/fazilet_cities.tsv.gz` içindedir;
`tool/link_fazilet_pages.py` sitenin haritasından yeniler.

### Türkiye Takvimi

Sitede belgelenmemiş ama `gadget.turktakvim.com`'un JavaScript'inden çıkarılan
uç noktalar:

| İstek | Döndürdüğü |
|---|---|
| `gadget.php?pg=1&sid={id}&cityID={id}&tarih=YYYY-MM-DD` | Tek satır, `;` ayraçlı: 18 vakit + koordinat + hicrî târih + şehrin yerel saati |
| `gadget.php?pg=2` | Bütün şehir listesi (`q` parametresi yok sayılır) |
| `turktakvim.com/yillikhicri.php` | Bütün yılın milâdî↔hicrî eşlemesi ve mübârek günler |

Mübârek günler de hesaplanmaz, bu sayfadan alınır — kandil gecelerinin bir
önceki akşam başlaması dâhil, sitede nasıl yazıyorsa öyle gösterilir.

Alan sıraları ve ayrıştırma kuralları [`lib/data/turktakvim_parser.dart`](lib/data/turktakvim_parser.dart)
içinde belgelendi.

**Kaynağa saygı:** indirilen her gün kalıcı olarak saklanır ve bir daha
istenmez; bir aylık indirme 31 istektir ve istekler arasında bekleme vardır.

### Bilinen sınırlar

- Kutup bölgesindeki şehirlerde (ör. Longyearbyen) güneş ufkun altına inmediği
  için vakitler tanımsızdır; servis **HTTP 500** döner. Uygulama bunu ayrı bir
  hata olarak ele alıp "yakın bir şehir seçin" der.
- Vakitler **şehrin yerel saatiyle** gelir. Uygulama şehrin **IANA saat dilimini**
  (`Europe/Zurich`) saklar ve bütün hesabı gerçek anlarla yapar; yaz saatinin ne
  zaman başlayıp bittiğini dilimin kendisi bilir. Fazilet dilimi verir;
  turktakvim için ülke, koordinat ve şehrin bildirdiği saatten bulunur
  (`lib/domain/city_zone.dart`). 1.x sürümleri şehirle telefon arasındaki farkı
  sayı olarak saklıyordu; bu sayı her yaz saati geçişinde bir saat yanlışa
  düşüyor, vakitler doğru görünürken bildirim erken geliyordu.
- Türkiye Takvimi yeni yılın vakitlerini yıl sonuna doğru yükler; o güne dek
  servis 500 döner. Uygulama bunu "şehir desteklenmiyor"dan ayırır.
- Gece Yarısı, Teheccüd ve Seher takvim olarak **ertesi güne** düşer. Vakitler
  kronolojik bir zincir olarak çözülür: bir vakit kendinden öncekinden küçükse
  gün bir artar. Kıble Sâati bu zincire girmez.

## Mimari

```
lib/
  core/prayer.dart          18 vakti tanımlayan enum (API indisleri burada)
  core/theme.dart           Açık/koyu tema
  data/turktakvim_*.dart    API ve ayrıştırıcı
  data/city_repository.dart Çevrimdışı şehir listesi (assets/cities.tsv.gz)
  data/prayer_repository.dart  sqflite önbelleği + aylık indirme
  domain/next_prayer.dart   Sıradaki vakit ve geri sayım
  domain/city_zone.dart     Şehrin saat dilimi
  platform/                 Native tarafa köprüler
  state/app_state.dart      Riverpod durumu
  ui/                       Ekranlar
android/app/src/main/kotlin/com/tunahan/namaz_vakitleri/
  PrayerEngine.kt           Her uyanışta çalışan tek adım (tick)
  PrayerStore.kt            Flutter ile paylaşılan veri
  PrayerSchedule.kt         Vakitlerin gerçek anları, sıradaki vakit
  AlarmScheduler.kt         Uyanışlar: sıradaki vakit, 15 dakikalık ağ, 03:00
  DailyRefresh.kt           Vakitleri uygulama açılmadan tazeler
  OngoingContent.kt         Kalıcı bildirim ne göstersin (saf karar, testli)
  OngoingNotification.kt    Kalıcı bildirim
  OngoingService.kt         Bildirimi taşıyan ön plan servisi
  SelfUpdater.kt, UpdateJob.kt  Havadan güncelleme
  Diagnostics.kt, EventLog.kt   Tanılama ekranı
  widget/                   Üç widget
```

Her uyanış (alarm, yeniden başlatma, saat değişimi, uygulamanın açılması) aynı
`PrayerEngine.tick` adımını çalıştırır: son uyanıştan beri **gerçekten giren**
vakitleri bildirir, kalıcı bildirimi ve widget'ları tazeler, sıradaki uyanışı
kurar. Karar alarmın taşıdığı bilgiye değil o anki saate bakar. Geri sayımı
`Chronometer` ile sistem işletir.

Kalıcı bildirim `OngoingService` adlı bir ön plan servisine (`specialUse`)
bağlıdır. Servis iş yapmaz; sıradan bir bildirim, üretici pil yönetimi
uygulamayı durdurunca silindiği (ve alarmlar da gittiği için geri
gelemediği) için gerekli. Android 12+ arka plandan servis başlatmaya her
zaman izin vermez; o anlarda bildirim sıradan bildirim olarak basılır ve ilk
fırsatta (vakit alarmı, uygulama açılışı) servise alınır.

15 dakikada bir dönen emniyet alarmı **tam zamanlı** kurulur. Sebebi pil değil
izin: Android 12'den beri arka plandan ön plan servisi başlatmak yasak, ama tam
zamanlı bir alarmın yayınını işlerken serbest. Yaklaşık alarmla uyanan emniyet
ağı bildirimi servise alamıyor, yalnızca sıradan bildirim basabiliyordu — sistem
de onu silmeye devam ediyordu. Vakte 25 dakikadan az kaldıysa bu alarm kurulmaz;
Doze'da araya giren uyanış vakit alarmını geciktirebilir.

## Geliştirme

```bash
flutter test
```

```bash
flutter analyze
```

```bash
flutter build apk --release --split-per-abi
```

Android tarafındaki zamanlama mantığının testleri:

```bash
cd android && ./gradlew :app:testDebugUnitTest
```

Yeni sürüm yayınlamak için [tool/RELEASE.md](tool/RELEASE.md).

Yardımcı araçlar:

```bash
python tool/build_city_db.py
```

```bash
python tool/make_icon.py
```

## Teşekkür

Vakitler [turktakvim.com](https://turktakvim.com) (Türkiye Takvimi) tarafından
hesaplanmaktadır.
