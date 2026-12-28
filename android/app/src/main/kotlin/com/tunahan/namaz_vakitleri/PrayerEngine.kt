package com.tunahan.namaz_vakitleri

import android.content.Context
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat

/**
 * Uygulamanın native kalbi: her uyanışta **aynı** tek adımı çalıştırır.
 *
 * Alarm, yeniden başlatma, saat değişimi, uygulamanın açılması… hangisi olursa
 * olsun [tick] o andaki doğru durumu baştan hesaplar: kaçırılmış vakit
 * bildirimlerini verir, kalıcı bildirimi ve widget'ları tazeler, sıradaki
 * uyanışı kurar.
 *
 * Bildirim kararı alarmın taşıdığı bilgiye değil **o anki saate** bakar: son
 * uyanıştan bu yana gerçekten giren vakit varsa verilir. Yanlış zamanda çalan
 * bir alarm bu yüzden hiçbir şey yapamaz, geciken alarm da vakti yutamaz.
 */
object PrayerEngine {

    private const val PREFS = "PrayerEngine"
    private const val KEY_LAST_TICK = "last_tick"
    private const val KEY_ANNOUNCED = "announced"
    private const val KEY_CONFIG = "config"

    /** Bundan daha eski bir vakit için artık "girdi" denmez. */
    private const val MAX_LATENESS_MS = 30 * 60_000L

    /** "Vakit girdi" bildirimi bu kadar sonra kendiliğinden kalkar. */
    private const val ALERT_LIFETIME_MS = 60 * 60_000L

    @Synchronized
    fun tick(context: Context, reason: String) {
        val now = System.currentTimeMillis()
        val snapshot = PrayerStore.read(context)
        // Günde 96 kez gelen olağan uyanış günlüğü doldurup asıl izi silerdi.
        if (!reason.endsWith("HEARTBEAT")) EventLog.add(context, reason)

        announceDue(context, snapshot, now)
        OngoingNotification.refresh(context, snapshot)
        PrayerWidgetUpdater.updateAll(context, snapshot)
        AlarmScheduler.schedule(context, snapshot, now)
        UpdateJob.ensureScheduled(context)
    }

    private fun announceDue(context: Context, snapshot: PrayerStore.Snapshot, now: Long) {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val config = "${snapshot.sourceId}|${snapshot.cityId}|${snapshot.notify.sorted()}|" +
            "${snapshot.notificationsEnabled}|${snapshot.zone.id}"
        val since = announceSince(
            lastTick = prefs.getLong(KEY_LAST_TICK, 0L),
            now = now,
            configChanged = prefs.getString(KEY_CONFIG, null) != config
        )
        prefs.edit().putLong(KEY_LAST_TICK, now).putString(KEY_CONFIG, config).apply()

        // Saat vakitten hemen sonra birkaç saniye geri düzeltilirse aynı vakit
        // yeniden "girer"; bildirilmiş olanlar ayıklanır.
        val announced = prefs.getString(KEY_ANNOUNCED, "").orEmpty().split(",")
        val due = PrayerSchedule(snapshot).alertsBetween(since, now)
            .filter { it.atMillis.toString() !in announced }
        if (due.isEmpty()) return
        prefs.edit().putString(
            KEY_ANNOUNCED, (announced + due.map { it.atMillis.toString() }).takeLast(12).joinToString(",")
        ).apply()
        due.forEach { entry ->
            EventLog.add(context, "vakit bildirimi: ${entry.index} (${entry.time})")
            notifyPrayer(context, snapshot, entry)
        }
    }

    /**
     * Hangi andan beri giren vakitler bildirilsin.
     *
     * Şehir ya da seçim yeni değiştiyse geçmişe bakılmaz; aksi hâlde yeni
     * şehirde az önce girmiş bir vakit hemen bildirilirdi. Saat geri alınmışsa
     * da (son uyanış "gelecekte") şimdiden başlanır.
     */
    internal fun announceSince(lastTick: Long, now: Long, configChanged: Boolean): Long =
        if (configChanged || lastTick <= 0L || lastTick > now) now
        else maxOf(lastTick, now - MAX_LATENESS_MS)

    private fun notifyPrayer(
        context: Context,
        snapshot: PrayerStore.Snapshot,
        entry: PrayerSchedule.Entry
    ) {
        Notifications.ensureChannels(context, snapshot.english)
        val name = snapshot.nameOf(entry.index)
        val notification = NotificationCompat.Builder(context, Notifications.CHANNEL_PRAYER)
            .setSmallIcon(R.drawable.ic_stat_crescent)
            .setContentTitle(if (snapshot.english) "$name has begun" else "$name vakti girdi")
            .setContentText("${entry.time} · ${snapshot.cityDisplay}")
            .setWhen(entry.atMillis)
            .setShowWhen(true)
            .setContentIntent(Notifications.openAppIntent(context))
            .setAutoCancel(true)
            .setGroup(Notifications.GROUP_PRAYER)
            .setTimeoutAfter(ALERT_LIFETIME_MS)
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setCategory(NotificationCompat.CATEGORY_ALARM)
            .setDefaults(NotificationCompat.DEFAULT_ALL)
            .build()
        Notifications.post(context, Notifications.ID_PRAYER, notification)
    }
}
