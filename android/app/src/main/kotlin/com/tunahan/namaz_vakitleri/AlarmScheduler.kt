package com.tunahan.namaz_vakitleri

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.SystemClock
import java.time.Instant
import java.time.LocalTime
import java.time.ZoneId

/**
 * Üç uyanış kurar, hepsi [PrayerEngine.tick] çağırır:
 *  - **sıradaki olay:** bir sonraki vaktin girdiği an (tam zamanlı),
 *  - **emniyet ağı:** 15 dakikada bir; sistem uygulamayı öldürdüyse kalıcı
 *    bildirimi geri getirir. Tam zamanlı olmak zorunda: Android 12'den beri ön
 *    plan servisi arka planda ancak böyle bir alarmdan başlatılabiliyor,
 *  - **günlük yenileme:** gece 03:00 civarı veri ve güncelleme denetimi.
 */
object AlarmScheduler {

    const val ACTION_EVENT = "com.tunahan.namaz_vakitleri.EVENT"
    const val ACTION_HEARTBEAT = "com.tunahan.namaz_vakitleri.HEARTBEAT"
    const val ACTION_DAILY_REFRESH = "com.tunahan.namaz_vakitleri.DAILY_REFRESH"

    /** Kullanıcı kalıcı bildirimi kaydırıp attığında sistem bunu gönderir. */
    const val ACTION_ONGOING_DISMISSED = "com.tunahan.namaz_vakitleri.ONGOING_DISMISSED"

    /** Ön plana geçemeyen servisi yeniden dener. */
    private const val ACTION_RESTORE = "com.tunahan.namaz_vakitleri.RESTORE"
    private const val RESTORE_DELAY_MS = 5_000L
    private const val RESTORE_GAP_MS = 10 * 60_000L

    @Volatile
    private var lastRestore = 0L

    private const val HEARTBEAT_MS = 15 * 60_000L
    private const val BACKUP_MS = 60_000L
    private const val DOZE_GAP_MS = 10 * 60_000L

    fun schedule(context: Context, snapshot: PrayerStore.Snapshot, now: Long) {
        val manager = context.getSystemService(AlarmManager::class.java) ?: return

        val event = intentFor(context, ACTION_EVENT)
        val next = nextWake(PrayerSchedule(snapshot).nextEventAt(now), snapshot.dateAt(now)
            .plusDays(1).atStartOfDay(snapshot.zone).toInstant().toEpochMilli())
        if (next == null) manager.cancel(event) else setExact(manager, next, event)

        val heartbeat = intentFor(context, ACTION_HEARTBEAT)
        // Veri yokken de uyanılır: internet gelince vakitler kendiliğinden insin.
        val wanted = snapshot.cityId > 0 && (snapshot.persistentEnabled || !snapshot.hasData)
        if (wanted) {
            setExact(manager, heartbeatAt(next, now), heartbeat)
        } else {
            manager.cancel(heartbeat)
        }

        manager.setAndAllowWhileIdle(
            AlarmManager.RTC_WAKEUP, nextDailyRun(now), intentFor(context, ACTION_DAILY_REFRESH)
        )
    }

    /**
     * Sıradaki olay ya da şehirde gece yarısı: günün tablosu ve hicrî târih o
     * an değişir. Gece yarısından hemen sonra vakit varsa yalnızca vakitte
     * uyanılır; Doze'da art arda iki alarm ikincisini geciktirirdi.
     */
    internal fun nextWake(event: Long?, midnight: Long): Long? =
        if (event == null || event <= midnight + DOZE_GAP_MS) event else midnight

    /**
     * Doze'da alarmlar arası en az 9 dakika bırakılıyor; vaktin hemen
     * öncesindeki bir uyanış vakit bildirimini geciktirirdi. O zaman emniyet
     * ağı vaktin hemen ardına kurulur: vaktin kendi alarmı gelmezse zincir
     * kopmasın.
     */
    internal fun heartbeatAt(event: Long?, now: Long): Long =
        if (event != null && event <= now + HEARTBEAT_MS + DOZE_GAP_MS) event + BACKUP_MS
        else now + HEARTBEAT_MS

    /** Servis yine geçemezse döngüye girmesin diye en çok 10 dakikada bir. */
    fun scheduleRestore(context: Context) {
        val now = SystemClock.elapsedRealtime()
        if (lastRestore != 0L && now - lastRestore < RESTORE_GAP_MS) return
        lastRestore = now
        val manager = context.getSystemService(AlarmManager::class.java) ?: return
        setExact(manager, System.currentTimeMillis() + RESTORE_DELAY_MS, intentFor(context, ACTION_RESTORE))
    }

    /** 1.x sürümünün kurduğu alarmlar; güncellemeden sonra boşa uyandırmasın. */
    fun cancelLegacy(context: Context) {
        val manager = context.getSystemService(AlarmManager::class.java) ?: return
        fun cancel(code: Int, action: String) {
            PendingIntent.getBroadcast(
                context, code,
                Intent(context, PrayerAlarmReceiver::class.java).setAction(action),
                PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE
            )?.let { manager.cancel(it); it.cancel() }
        }
        for (index in 0 until PrayerStore.PRAYER_COUNT) {
            cancel(910_000 + index, "com.tunahan.namaz_vakitleri.PRAYER_ALERT")
        }
        for (code in listOf(900_000, 940_000)) {
            cancel(code, "com.tunahan.namaz_vakitleri.REFRESH_ONGOING")
        }
        cancel(930_000, ACTION_DAILY_REFRESH)
    }

    /** Bir sonraki 03:00 (cihaz saatiyle). */
    internal fun nextDailyRun(now: Long, zone: ZoneId = ZoneId.systemDefault()): Long {
        val local = Instant.ofEpochMilli(now).atZone(zone)
        val today = local.with(LocalTime.of(3, 0))
        val next = if (today.isAfter(local)) today else today.plusDays(1)
        return next.toInstant().toEpochMilli()
    }

    fun canScheduleExact(context: Context): Boolean =
        context.getSystemService(AlarmManager::class.java)?.let(::canScheduleExact) ?: false

    private fun canScheduleExact(manager: AlarmManager): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.S || manager.canScheduleExactAlarms()

    private fun setExact(manager: AlarmManager, at: Long, intent: PendingIntent) {
        try {
            if (canScheduleExact(manager)) {
                manager.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, intent)
                return
            }
        } catch (_: SecurityException) {
            // İzin tam bu arada geri alınmış; yaklaşık alarma düşülür.
        }
        manager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, intent)
    }

    fun intentFor(context: Context, action: String): PendingIntent =
        PendingIntent.getBroadcast(
            context, 0,
            Intent(context, PrayerAlarmReceiver::class.java).setAction(action),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
}
