# Yeni sürüm yayınlama

Uygulama depo kökündeki `update.json` dosyasına bakar (adres:
`android/gradle.properties` ▸ `updateManifestUrl`). Android 12 ve sonrasında,
kullanıcı bir kez "bu kaynaktan yüklemeye izin ver" dediyse, uygulama ekranda
değilken ve Wi-Fi varken kendini sessizce günceller. Öbür durumlarda bildirim ve
uygulama içi kartla haber verir.

1. `pubspec.yaml` içinde sürümü artır: `version: 2.0.1+8`. Artıdan sonraki sayı
   da mutlaka artmalı.
2. Testler: `flutter test` ve `cd android && ./gradlew :app:testDebugUnitTest`
3. Derle: `flutter build apk --release --split-per-abi`
   (tek parça APK **olmaz**: yapı numarası ABI ekini almaz ve Android düşük
   numaralı dosyayı reddeder.)
4. Denetle: `python tool/publish.py "Sürüm notu"`
5. `main` dalına işle, sonra yayınla: `python tool/publish.py "Sürüm notu" --publish`

Betik sürümü, yapı numarasını ve imzayı denetler; dosyaları release'e yükler,
geri indirip SHA-256 özetini karşılaştırır ve duyuruyu **en son** gönderir.

## Bilinmesi gerekenler

- **İmza anahtarı değişmemeli.** Anahtar `~/.namaz-vakitleri-upload.jks`, parolası
  `android/key.properties` içinde. İkisini de yedekle; kaybolursa mevcut
  kurulumlar bir daha güncellenemez. İkisi de depoya girmez.
- `key.properties` içinde ters bölü kaçış karakteridir; yolu `C:/Users/...` diye
  yaz. Yoksa APK sessizce hata ayıklama anahtarıyla imzalanır.
- `update.json`'daki `versionCode` ve `apkUrl` alanlarını yalnızca 1.x sürümleri
  okur; 1.x kullanan kaldığı sürece durmalılar.
- Kurulamayan dosya üç gün boyunca arka planda yeniden indirilmez. Neden
  kurulamadığı uygulamada Ayarlar ▸ Tanılama ekranında yazar.
