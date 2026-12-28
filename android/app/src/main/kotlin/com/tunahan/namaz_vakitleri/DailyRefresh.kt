package com.tunahan.namaz_vakitleri

import android.content.Context
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import java.time.LocalDate
import java.util.concurrent.Executors

/**
 * Vakitleri uygulama açılmadan, Flutter uyandırılmadan tazeler.
 */
object DailyRefresh {

    private const val PREFS = "DailyRefreshState"
    private const val KEY_LAST_ATTEMPT = "last_attempt"
    private const val KEY_LAST_SUCCESS = "last_success"

    /** Başarısız denemeden sonra bekleme. */
    private const val RETRY_MS = 30 * 60_000L

    /** Bugünün vakti elde varken (hesaplanmış da olsa) sunucu sıkıştırılmaz. */
    private const val RETRY_HAVE_MS = 3 * 60 * 60_000L

    /** Başarılı yenilemeden sonra bekleme (Fazilet hep aynı üç günü verir). */
    private const val SUCCESS_MS = 6 * 60 * 60_000L

    /** Türkiye Takvimi'nde elde tutulmak istenen gün sayısı. */
    private const val TARGET_DAYS = 10
    private const val LOW_DAYS = 5

    private val executor = Executors.newSingleThreadExecutor()

    @Volatile
    private var running = false

    /**
     * Elde veri azaldıysa (ya da [force]) yeniler. [onFinished] her hâlükârda
     * bir kez çağrılır — yayın alıcısının `goAsync` kilidini bırakması için.
     */
    fun runIfNeeded(context: Context, force: Boolean = false, onFinished: () -> Unit = {}) {
        val app = context.applicationContext
        val snapshot = PrayerStore.read(app)
        val now = System.currentTimeMillis()
        val today = snapshot.dateAt(now)
        val due = force || isRunningLow(snapshot, today) &&
            mayRetry(app, now, haveToday = snapshot.days.any { it.date == today.toString() })
        // Ağ yokken deneme sayılmaz; yoksa bağlantı gelince de beklenirdi.
        if (!due || running || snapshot.cityId <= 0 ||
            snapshot.sourceId == PrayerStore.SOURCE_OWN || !isOnline(app)) {
            onFinished()
            return
        }
        running = true
        state(app).edit().putLong(KEY_LAST_ATTEMPT, now).apply()
        executor.execute {
            try {
                refresh(app, snapshot, today)
            } catch (e: Exception) {
                EventLog.add(app, "yenileme hatası: ${e.javaClass.simpleName}")
            } finally {
                running = false
                onFinished()
            }
        }
    }

    private fun refresh(context: Context, snapshot: PrayerStore.Snapshot, today: LocalDate) {
        val fetched = SourceFetcher.fetch(snapshot, missingDates(snapshot, today))
        // Kullanıcı bu arada şehri değiştirdiyse gelen veri başka şehrindir.
        val current = PrayerStore.read(context)
        if (current.cityId != snapshot.cityId || current.sourceId != snapshot.sourceId) return

        if (!current.zoneKnown) fetched.zone?.let { PrayerStore.storeZone(context, it) }
        PrayerStore.mergeDays(context, fetched.days)
        if (fetched.days.isNotEmpty()) {
            state(context).edit().putLong(KEY_LAST_SUCCESS, System.currentTimeMillis()).apply()
        }
        PrayerEngine.tick(context, "yenileme: ${fetched.days.size} gün")
    }

    /** Dilim bilinmiyorsa bugün yeniden istenir; yanıt şehrin saatini taşır. */
    internal fun missingDates(snapshot: PrayerStore.Snapshot, today: LocalDate): List<LocalDate> {
        val have = snapshot.days.filterNot { it.computed }.mapTo(HashSet()) { it.date }
        return (0L until TARGET_DAYS).map(today::plusDays)
            .filter { it.toString() !in have || (it == today && !snapshot.zoneKnown) }
    }

    internal fun isRunningLow(snapshot: PrayerStore.Snapshot, today: LocalDate): Boolean {
        // Kendi takvimimiz bir yıl ilerisine dek uygulama tarafından yazılır.
        if (snapshot.sourceId == PrayerStore.SOURCE_OWN) return false
        if (!snapshot.zoneKnown) return true
        val key = today.toString()
        val ahead = snapshot.days.count { it.date > key && !it.computed }
        val enough = if (snapshot.sourceId == "fazilet") 1 else LOW_DAYS
        return ahead < enough || snapshot.days.none { it.date == key && !it.computed }
    }

    /** Bugünün verisi yoksa (şehir yeni değişti) son başarı beklenmez. */
    private fun mayRetry(context: Context, now: Long, haveToday: Boolean): Boolean {
        val prefs = state(context)
        fun passed(key: String, wait: Long): Boolean {
            val last = prefs.getLong(key, 0L)
            return last > now || now - last >= wait
        }
        return passed(KEY_LAST_ATTEMPT, if (haveToday) RETRY_HAVE_MS else RETRY_MS) &&
            (!haveToday || passed(KEY_LAST_SUCCESS, SUCCESS_MS))
    }

    private fun state(context: Context) =
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun isOnline(context: Context): Boolean {
        val manager = context.getSystemService(ConnectivityManager::class.java) ?: return true
        val capabilities = manager.getNetworkCapabilities(manager.activeNetwork ?: return false)
        return capabilities?.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) == true
    }
}
