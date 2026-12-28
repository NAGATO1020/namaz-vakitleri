package com.tunahan.namaz_vakitleri

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInstaller
import android.net.ConnectivityManager
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import org.json.JSONObject
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.security.MessageDigest

/**
 * Havadan güncelleme: denetle, indir, özetini doğrula, kur.
 *
 * Android 12'den beri bir uygulama **kendini** onay sormadan güncelleyebilir
 * (`UPDATE_PACKAGES_WITHOUT_USER_ACTION`). Tek şart, kullanıcının bir kez
 * "bu kaynaktan yüklemeye izin ver" demiş olmasıdır. Sistem yine de onay
 * isterse (eski Android ya da üretici kısıtı) kurulum ekranı açılır.
 *
 * Bozuk ya da değiştirilmiş dosya kurulmaz: SHA-256 özeti burada, imza ise
 * Android tarafından denetlenir.
 */
object SelfUpdater {

    data class Release(
        val versionName: String,
        val url: String,
        val sha256: String,
        val notes: String
    )

    private const val PREFS = "SelfUpdater"
    private const val KEY_TRYING_SHA = "trying_sha"
    private const val KEY_FAILED_SHA = "failed_sha"
    private const val KEY_FAILED_AT = "failed_at"
    private const val KEY_ANNOUNCED = "announced"
    private const val FAILED_WAIT_MS = 3 * 24 * 60 * 60_000L
    private const val TIMEOUT_MS = 20_000
    private const val BUSY_WAIT_MS = 120_000L

    /** Kartın "vazgeçildi" diye tanıdığı ileti. */
    private const val CANCELLED = "cancelled"

    @Volatile
    private var busy = false

    fun installedVersion(context: Context): String =
        context.packageManager.getPackageInfo(context.packageName, 0).versionName.orEmpty()

    fun canInstall(context: Context): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
            context.packageManager.canRequestPackageInstalls()

    /**
     * Uygulama ekranda değilken denetler. Android 12+ ve kurma izni varsa
     * sessizce kurar; değilse ya da bağlantı ücretliyse bir kez haber verir —
     * yoksa uygulamayı hiç açmayan kullanıcı yeni sürümü öğrenemezdi.
     */
    fun runInBackground(context: Context) {
        if (MainActivity.isVisible) return
        val release = try {
            check(context) ?: return
        } catch (e: Exception) {
            EventLog.add(context, "güncelleme denetlenemedi: ${e.javaClass.simpleName}")
            return
        }
        val silent = Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && canInstall(context)
        if (!silent || isMetered(context) || failedRecently(context, release)) {
            announce(context, release)
            return
        }
        try {
            downloadAndInstall(context, release, background = true) {}
        } catch (e: Exception) {
            EventLog.add(context, "güncelleme kurulamadı: ${e.message}")
        }
    }

    private fun isMetered(context: Context): Boolean =
        context.getSystemService(ConnectivityManager::class.java)?.isActiveNetworkMetered ?: true

    /** Aynı dosya az önce kurulamadıysa her seferinde yeniden indirilmez. */
    private fun failedRecently(context: Context, release: Release): Boolean {
        val prefs = prefs(context)
        val age = System.currentTimeMillis() - prefs.getLong(KEY_FAILED_AT, 0L)
        return prefs.getString(KEY_FAILED_SHA, null) == release.sha256 && age in 0..FAILED_WAIT_MS
    }

    private fun announce(context: Context, release: Release) {
        val prefs = prefs(context)
        if (prefs.getString(KEY_ANNOUNCED, null) == release.versionName) return
        prefs.edit().putString(KEY_ANNOUNCED, release.versionName).apply()
        val english = PrayerStore.read(context).english
        notifyUser(
            context, english,
            if (english) "Version ${release.versionName} is available"
            else "${release.versionName} sürümü hazır",
            if (english) "Tap to open the app and update" else "Güncellemek için uygulamayı açın",
            Notifications.openAppIntent(context)
        )
    }

    fun notifyUser(
        context: Context, english: Boolean, title: String, text: String, tap: PendingIntent
    ) {
        Notifications.ensureChannels(context, english)
        Notifications.post(
            context, Notifications.ID_UPDATE,
            NotificationCompat.Builder(context, Notifications.CHANNEL_ONGOING)
                .setSmallIcon(R.drawable.ic_stat_crescent)
                .setContentTitle(title)
                .setContentText(text)
                .setAutoCancel(true)
                .setGroup(Notifications.GROUP_UPDATE)
                .setContentIntent(tap)
                .build()
        )
    }

    /** Kurulumun sonucu geldiğinde ekrandaki kartı bilgilendirir. */
    @Volatile
    var onFailed: ((String) -> Unit)? = null

    fun reportFailure(context: Context, message: String, cancelled: Boolean = false) {
        val prefs = prefs(context)
        prefs.edit().putString(KEY_FAILED_SHA, prefs.getString(KEY_TRYING_SHA, null))
            .putLong(KEY_FAILED_AT, System.currentTimeMillis()).apply()
        onFailed?.invoke(if (cancelled) CANCELLED else message)
    }

    /** Yeni sürüm kuruldu: eski sürümlerin önbellekte bıraktığı dosyalar silinir. */
    fun onInstalled(context: Context) {
        prefs(context).edit().clear().apply()
        clearDownloads(context)
        NotificationManagerCompat.from(context).cancel(Notifications.ID_UPDATE)
    }

    private fun clearDownloads(context: Context) {
        context.cacheDir.listFiles { f -> f.name.endsWith(".apk") }?.forEach { it.delete() }
    }

    private fun prefs(context: Context) =
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    /** Yeni sürüm varsa döner, güncelse `null`; ağ hatasını ve bozuk duyuruyu fırlatır. */
    fun check(context: Context): Release? {
        val address = context.getString(R.string.update_manifest_url)
        check(address.isNotBlank()) { "güncelleme adresi yok" }
        val connection = open(address)
        val body = try {
            check(connection.responseCode == 200) { "HTTP ${connection.responseCode}" }
            connection.inputStream.bufferedReader(Charsets.UTF_8).use { it.readText() }
        } finally {
            connection.disconnect()
        }
        val release = parse(body, Build.SUPPORTED_ABIS.toList())
        if (release == null) {
            // Güncelken eski biçimli duyuru hata değildir; yalnızca yeni sürüm
            // duyurulup dosyası bu telefona uymuyorsa sorun vardır.
            val name = runCatching { JSONObject(body).getString("versionName") }.getOrNull()
            check(name != null && compareVersions(name, installedVersion(context)) <= 0) {
                "geçersiz duyuru"
            }
            return null
        }
        return release.takeIf { compareVersions(it.versionName, installedVersion(context)) > 0 }
    }

    /**
     * Duyuru: `versionName`, `notes` ve işlemciye göre dosyalar:
     * `"apks": {"arm64-v8a": {"url": "…", "sha256": "…"}, …}`. [abis] telefonun
     * desteklediği türler, tercih sırasıyla. Özeti olmayan dosya geçersizdir.
     * (`versionCode` ve `apkUrl` alanlarını yalnızca 1.x sürümleri okur.)
     */
    internal fun parse(body: String, abis: List<String>): Release? {
        val json = runCatching { JSONObject(body) }.getOrNull() ?: return null
        val apks = json.optJSONObject("apks") ?: return null
        val apk = abis.firstNotNullOfOrNull(apks::optJSONObject) ?: return null
        val release = Release(
            versionName = json.optString("versionName"),
            url = apk.optString("url"),
            sha256 = apk.optString("sha256").lowercase(),
            notes = json.optString("notes")
        )
        val valid = release.versionName.isNotBlank() && release.url.startsWith("http") &&
            release.sha256.matches(Regex("[0-9a-f]{64}"))
        return release.takeIf { valid }
    }

    /** "1.10.0" > "1.9.9"; yapı numarası eki de karşılaştırılır. */
    internal fun compareVersions(a: String, b: String): Int {
        fun parts(v: String) = v.split('.', '+', '-').map { it.trim().toIntOrNull() ?: 0 }
        val left = parts(a)
        val right = parts(b)
        for (i in 0 until maxOf(left.size, right.size)) {
            val diff = left.getOrElse(i) { 0 }.compareTo(right.getOrElse(i) { 0 })
            if (diff != 0) return diff
        }
        return 0
    }

    @Synchronized
    private fun claim(): Boolean = !busy.also { busy = true }

    /** Sistem bu kurulum için onay ekranı açtı mı. */
    @Volatile
    var asked = false

    /** Onay ekranında vazgeçmek hata değildir; kendiliğinden yinelenmez. */
    internal fun isCancelled(status: Int, asked: Boolean): Boolean =
        asked && status == PackageInstaller.STATUS_FAILURE_ABORTED

    /** İndirir, doğrular ve kurulumu başlatır. Aynı anda tek iş yürür. */
    fun downloadAndInstall(
        context: Context,
        release: Release,
        background: Boolean = false,
        onProgress: (Double) -> Unit
    ) {
        // Arka plandaki indirme sürerken düğmeye basılmış olabilir: ekrandaki
        // istek reddedilmez, sırasını bekler (arka plan kurulumdan vazgeçer).
        val deadline = System.nanoTime() + BUSY_WAIT_MS * 1_000_000
        while (!claim()) {
            check(!background && System.nanoTime() < deadline) { "güncelleme zaten sürüyor" }
            Thread.sleep(300)
        }
        asked = false
        val file = File(context.cacheDir, "update.apk")
        try {
            clearDownloads(context)
            prefs(context).edit().putString(KEY_TRYING_SHA, release.sha256).apply()
            val actual = download(release.url, file, onProgress)
            if (actual != release.sha256) {
                reportFailure(context, "özet uyuşmuyor")
                error("özet uyuşmuyor")
            }
            // Kullanıcı bu arada uygulamayı açtıysa kurulum onu elinden kapatırdı;
            // sonraki denetimde yeniden denenir.
            if (background && MainActivity.isVisible) return
            if (!isUpgrade(context, file)) {
                reportFailure(context, "dosya bu uygulamanın yenisi değil")
                error("dosya bu uygulamanın yenisi değil")
            }
            EventLog.add(context, "güncelleme kuruluyor: ${release.versionName}")
            install(context, file)
        } finally {
            file.delete()
            busy = false
        }
    }

    /** Paket adı aynı ve yapı numarası büyük olmalı; Android zaten başkasını kurmaz. */
    @Suppress("DEPRECATION")
    private fun isUpgrade(context: Context, file: File): Boolean {
        val manager = context.packageManager
        val new = manager.getPackageArchiveInfo(file.path, 0) ?: return false
        val current = manager.getPackageInfo(context.packageName, 0)
        return new.packageName == context.packageName && new.versionCode > current.versionCode
    }

    private fun download(url: String, target: File, onProgress: (Double) -> Unit): String {
        val connection = open(url)
        try {
            check(connection.responseCode == 200) { "HTTP ${connection.responseCode}" }
            val total = connection.contentLength.toLong()
            val digest = MessageDigest.getInstance("SHA-256")
            var received = 0L
            var reported = 0L
            connection.inputStream.use { input ->
                target.outputStream().use { output ->
                    val buffer = ByteArray(64 * 1024)
                    while (true) {
                        val count = input.read(buffer)
                        if (count < 0) break
                        output.write(buffer, 0, count)
                        digest.update(buffer, 0, count)
                        received += count
                        if (total > 0 && received - reported > total / 100) {
                            reported = received
                            onProgress(received.toDouble() / total)
                        }
                    }
                }
            }
            return digest.digest().joinToString("") { "%02x".format(it) }
        } finally {
            connection.disconnect()
        }
    }

    private fun install(context: Context, file: File) {
        val installer = context.packageManager.packageInstaller
        val params = PackageInstaller.SessionParams(
            PackageInstaller.SessionParams.MODE_FULL_INSTALL
        ).apply {
            setAppPackageName(context.packageName)
            setSize(file.length())
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED)
            }
        }
        val id = installer.createSession(params)
        try {
            installer.openSession(id).use { session -> commit(context, session, id, file) }
        } catch (e: Exception) {
            // Yarım kalan oturum yer kaplamayı sürdürür.
            runCatching { installer.abandonSession(id) }
            throw e
        }
    }

    private fun commit(context: Context, session: PackageInstaller.Session, id: Int, file: File) {
        session.openWrite("base.apk", 0, file.length()).use { output ->
            file.inputStream().use { it.copyTo(output) }
            session.fsync(output)
        }
        // Sistem sonucu bu amaca ek alanlarla yazar; bu yüzden değiştirilebilir.
        val mutable =
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) PendingIntent.FLAG_MUTABLE else 0
        val result = PendingIntent.getBroadcast(
            context, id, Intent(context, InstallResultReceiver::class.java),
            PendingIntent.FLAG_UPDATE_CURRENT or mutable
        )
        session.commit(result.intentSender)
    }

    private fun open(url: String): HttpURLConnection =
        (URL(url).openConnection() as HttpURLConnection).apply {
            connectTimeout = TIMEOUT_MS
            readTimeout = TIMEOUT_MS
            useCaches = false
            setRequestProperty("User-Agent", "NamazVakitleri-Updater")
            setRequestProperty("Cache-Control", "no-cache")
        }
}

/** Kurulum sonucunu alır; sistem onay istiyorsa kurulum ekranını açar. */
class InstallResultReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val status = intent.getIntExtra(PackageInstaller.EXTRA_STATUS, Int.MIN_VALUE)
        if (status != PackageInstaller.STATUS_PENDING_USER_ACTION) {
            val message = intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE).orEmpty()
            EventLog.add(context, "kurulum sonucu: $status $message")
            if (status != PackageInstaller.STATUS_SUCCESS) {
                SelfUpdater.reportFailure(
                    context, "$status $message".trim(),
                    cancelled = SelfUpdater.isCancelled(status, SelfUpdater.asked)
                )
            }
            return
        }
        @Suppress("DEPRECATION")
        val confirm = intent.getParcelableExtra<Intent>(Intent.EXTRA_INTENT) ?: return
        SelfUpdater.asked = true
        EventLog.add(context, "kurulum onayı istendi")
        confirm.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        if (MainActivity.isVisible) {
            context.startActivity(confirm)
            return
        }
        val english = PrayerStore.read(context).english
        SelfUpdater.notifyUser(
            context, english,
            if (english) "Update ready" else "Güncelleme hazır",
            if (english) "Tap to install" else "Kurmak için dokunun",
            PendingIntent.getActivity(
                context, 0, confirm,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
        )
    }
}
