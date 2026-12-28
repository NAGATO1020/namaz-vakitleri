package com.tunahan.namaz_vakitleri

import android.app.Notification
import android.app.NotificationManager
import android.content.Context
import android.os.Build
import android.os.Bundle
import android.os.SystemClock
import android.view.View
import android.widget.RemoteViews
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat

/**
 * Bildirim çubuğundaki kalıcı vakit bildirimi.
 *
 * Geri sayımı `Chronometer` yapar: sistem sayacı kendisi işletir, bu yüzden
 * arka planda hiçbir hesap yürütmeye gerek yoktur. Bildirim yalnızca vakit
 * değiştiğinde yeniden kurulur — bunu [AlarmScheduler] zamanlar.
 *
 * `Chronometer` sıfırda **durmaz**, eksiye sayar ve durdurulamaz. Alarm
 * gecikir ya da üretici onu yutarsa ekranda "−05:12" görünürdü; bu yüzden
 * yenileme tek alarma bırakılmaz: [refreshIfPassed] ve [timeoutFor].
 *
 * Bildirim, sistemin uygulamayı durdurduğunda silmemesi için
 * [OngoingService] üzerinden ön plan bildirimi olarak basılır; servis
 * başlatılamazsa sıradan bildirime düşülür.
 *
 * Açık/koyu tema uyumu `?android:attr/textColorPrimary` gibi tema
 * özniteliklerinden gelir; tek düzen iki temada da doğru görünür.
 */
object OngoingNotification {

    /** En son kurulan geri sayımın hedefi; geri sayım yoksa 0. */
    @Volatile
    private var target = 0L

    /** Geri sayım bitmiş ama bildirim değişmemişse yeniler. */
    fun refreshIfPassed(context: Context, now: Long = System.currentTimeMillis()) {
        if (hasPassed(target, now)) PrayerEngine.tick(context, "geri sayım bitti, alarm gelmedi")
    }

    internal fun hasPassed(target: Long, now: Long): Boolean = target in 1..now

    /**
     * Servisin dışında kalan bildirimi sistem bu süre sonunda kaldırır; o da
     * `deleteIntent` ile yenilenmeyi tetikler. Ön plan bildirimine dokunmaz.
     */
    internal fun timeoutFor(target: Long, now: Long): Long =
        maxOf(target - now, 0L) + TIMEOUT_GRACE_MS

    fun refresh(context: Context, snapshot: PrayerStore.Snapshot) {
        val content = OngoingContent.decide(snapshot)
        if (content is OngoingContent.Hidden) {
            cancel(context)
            return
        }
        // Geri sayım monoton saatle (`elapsedRealtime`) işler. İçerik aynıyken
        // yeniden basmak sayacı küçük NTP düzeltmeleri kadar zıplatır; bu
        // yüzden yalnızca içerik ya da **cihazın saati** değişince basılır.
        val signature = signatureOf(snapshot, content)
        val anchor = System.currentTimeMillis() - SystemClock.elapsedRealtime()
        val state = context.getSharedPreferences(PREFS_STATE, Context.MODE_PRIVATE)
        val unchanged = signature == state.getString(KEY_SIGNATURE, "") &&
            kotlin.math.abs(anchor - state.getLong(KEY_ANCHOR, 0L)) < CLOCK_TOLERANCE_MS &&
            isShowing(context, (content as? OngoingContent.Countdown)?.upcoming?.next?.atMillis ?: 0L)
        if (unchanged) {
            // Bildirim duruyor ama servisin dışında kalmış olabilir.
            if (!OngoingService.isRunning) OngoingService.tryStart(context)
            return
        }
        state.edit().putString(KEY_SIGNATURE, signature).putLong(KEY_ANCHOR, anchor).apply()

        if (!NotificationManagerCompat.from(context).areNotificationsEnabled()) {
            OngoingService.stop(context)
            return
        }
        // Servis ayaktaysa aynı kimlikle basmak onun bildirimini günceller;
        // değilse servis başlayınca kendisi basar, başlatılamazsa düz basılır.
        if (OngoingService.isRunning || !OngoingService.tryStart(context)) {
            build(context, snapshot)?.let { Notifications.post(context, Notifications.ID_ONGOING, it) }
        }
    }

    /** O anki içerikle bildirimi kurar; gösterilecek bir şey yoksa `null`. */
    fun build(
        context: Context,
        snapshot: PrayerStore.Snapshot = PrayerStore.read(context)
    ): Notification? = when (val content = OngoingContent.decide(snapshot)) {
        OngoingContent.Hidden -> null
        OngoingContent.Stale -> buildStale(context, snapshot)
        is OngoingContent.Countdown ->
            buildCountdown(context, snapshot, content.schedule, content.upcoming)
    }

    /** Servis kapanırken bile `startForeground` için gereken boş bildirim. */
    fun placeholder(context: Context): Notification =
        baseBuilder(context, english = false)
            .setContentTitle(context.getString(R.string.app_name))
            .build()

    fun cancel(context: Context) {
        target = 0L
        OngoingService.stop(context)
        context.getSystemService(NotificationManager::class.java)?.cancel(Notifications.ID_ONGOING)
        context.getSharedPreferences(PREFS_STATE, Context.MODE_PRIVATE).edit().clear().apply()
    }

    /** Kalıcı bildirimin her türünde ortak ayarlar. */
    private fun baseBuilder(context: Context, english: Boolean): NotificationCompat.Builder {
        Notifications.ensureChannels(context, english)
        return NotificationCompat.Builder(context, Notifications.CHANNEL_ONGOING)
            .setSmallIcon(R.drawable.ic_stat_crescent)
            .setContentIntent(Notifications.openAppIntent(context))
            .setOngoing(true)
            .setGroup(Notifications.GROUP_ONGOING)
            .setShowWhen(false)
            // Her yeniden basılışta ses/titreşim tetiklenmesin.
            //
            // `setSilent(true)` **kullanılmıyor**: o çağrı bildirimi
            // GROUP_KEY_SILENT'e koyup "Sessiz" bölümüne düşürüyor, orası da
            // kilit ekranında gizleniyor. Sessizliği zaten kanal sağlıyor
            // (sesi ve titreşimi kapalı IMPORTANCE_DEFAULT).
            .setOnlyAlertOnce(true)
            .setPriority(NotificationCompat.PRIORITY_DEFAULT)
            .setCategory(NotificationCompat.CATEGORY_STATUS)
            // Ekran kilitliyken de içeriğiyle görünsün.
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            // Android 12+ ön plan bildirimlerini 10 saniyeye kadar geciktiriyor.
            .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
            // Android 13'ten beri kalıcı ve ön plan bildirimleri de kaydırılıp
            // atılabiliyor. Atılırsa bunu yakalayıp hemen geri koyuyoruz.
            .setDeleteIntent(
                AlarmScheduler.intentFor(context, AlarmScheduler.ACTION_ONGOING_DISMISSED)
            )
    }

    private fun buildCountdown(
        context: Context,
        snapshot: PrayerStore.Snapshot,
        schedule: PrayerSchedule,
        upcoming: PrayerSchedule.Upcoming
    ): Notification {
        val next = upcoming.next
        val current = upcoming.current
        target = next.atMillis
        return baseBuilder(context, snapshot.english)
            .addExtras(Bundle().apply { putLong(EXTRA_TARGET, next.atMillis) })
            .setTimeoutAfter(timeoutFor(next.atMillis, System.currentTimeMillis()))
            .setStyle(NotificationCompat.DecoratedCustomViewStyle())
            .setCustomContentView(
                buildViews(context, snapshot, schedule, next, current, expanded = false)
            )
            .setCustomBigContentView(
                buildViews(context, snapshot, schedule, next, current, expanded = true)
            )
            .build()
    }

    /** Elde gelecek vakit kalmadığında gösterilen bildirim. */
    private fun buildStale(context: Context, snapshot: PrayerStore.Snapshot): Notification {
        val english = snapshot.language == "en"
        target = 0L
        return baseBuilder(context, snapshot.english)
            .setContentTitle(
                if (english) "Prayer times need refreshing" else "Vakitlerin yenilenmesi gerekiyor"
            )
            .setContentText(
                if (english) "Open the app to download current times"
                else "Güncel vakitleri indirmek için uygulamayı açın"
            )
            .build()
    }

    private const val PREFS_STATE = "OngoingNotificationState"
    private const val KEY_SIGNATURE = "signature"
    private const val KEY_ANCHOR = "clock_anchor"
    private const val CLOCK_TOLERANCE_MS = 5_000L
    private const val EXTRA_TARGET = "countdown_target"
    private const val TIMEOUT_GRACE_MS = 5_000L

    /** Bildirimin görünen içeriğinin özeti. */
    private fun signatureOf(snapshot: PrayerStore.Snapshot, content: OngoingContent): String {
        val upcoming = (content as? OngoingContent.Countdown)?.upcoming
        return listOf(
            upcoming?.next, upcoming?.current, snapshot.language, snapshot.cityDisplay,
            snapshot.visible.sorted(), content.today(snapshot)
        ).joinToString("|")
    }

    private fun OngoingContent.today(snapshot: PrayerStore.Snapshot): String =
        if (this is OngoingContent.Countdown) schedule.today()?.date.orEmpty()
        else snapshot.sourceId

    /**
     * Bildirim şu an gerçekten, **bu hedefle** duruyor mu. Kayıtlı imzaya
     * güvenmek yetmez: basma yarıda kaldıysa ekranda eski sayaç durur.
     *
     * Sistem ya da üretici pil yönetimi uygulamayı öldürdüğünde bildirim
     * siliniyor ama `deleteIntent` tetiklenmiyor; imza aynı kalsa bile
     * bildirim yoksa yeniden basmamız gerekiyor.
     */
    private fun isShowing(context: Context, target: Long): Boolean {
        val manager = context.getSystemService(NotificationManager::class.java)
            ?: return false
        return runCatching {
            manager.activeNotifications.any {
                it.id == Notifications.ID_ONGOING &&
                    it.notification.extras.getLong(EXTRA_TARGET, 0L) == target
            }
        }.getOrDefault(false)
    }

    private fun buildViews(
        context: Context,
        snapshot: PrayerStore.Snapshot,
        schedule: PrayerSchedule,
        next: PrayerSchedule.Entry,
        current: PrayerSchedule.Entry?,
        expanded: Boolean
    ): RemoteViews {
        val layout = if (expanded) {
            R.layout.notification_ongoing_expanded
        } else {
            R.layout.notification_ongoing
        }
        val views = RemoteViews(context.packageName, layout)

        views.setTextViewText(R.id.next_name, snapshot.nameOf(next.index))
        views.setTextViewText(R.id.next_time, next.time)
        views.setTextViewText(R.id.city, snapshot.cityDisplay)

        // Chronometer: hedefe kadar geri sayar, sistem kendi günceller.
        val remaining = next.atMillis - System.currentTimeMillis()
        views.setChronometer(
            R.id.countdown,
            SystemClock.elapsedRealtime() + remaining,
            null,
            true
        )
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            views.setChronometerCountDown(R.id.countdown, true)
        }

        if (expanded) {
            views.setTextViewText(R.id.hijri, schedule.today()?.hijri.orEmpty())
            views.setTextViewText(
                R.id.current_name,
                current?.let { snapshot.nameOf(it.index) } ?: ""
            )
            fillTimesTable(context, views, snapshot, schedule, next)
        }

        return views
    }

    /** Genişletilmiş görünümde günün seçili vakitlerini alt alta dizer. */
    private fun fillTimesTable(
        context: Context,
        views: RemoteViews,
        snapshot: PrayerStore.Snapshot,
        schedule: PrayerSchedule,
        next: PrayerSchedule.Entry
    ) {
        views.removeAllViews(R.id.times_container)
        val now = System.currentTimeMillis()
        val todayEntries = schedule.todayEntries(now)

        for (entry in todayEntries) {
            val isNext = entry.index == next.index && entry.atMillis == next.atMillis
            val past = !isNext && entry.atMillis <= now
            // Geçmiş vakitler için ayrı düzen: rengi düzenden (tema
            // özniteliğinden) almak açık/koyu temada da doğru sonuç veriyor.
            val row = RemoteViews(
                context.packageName,
                if (past) R.layout.notification_time_row_past
                else R.layout.notification_time_row
            )
            row.setTextViewText(R.id.row_name, snapshot.nameOf(entry.index))
            row.setTextViewText(R.id.row_time, entry.time)
            row.setViewVisibility(R.id.row_marker, if (isNext) View.VISIBLE else View.INVISIBLE)
            views.addView(R.id.times_container, row)
        }
    }
}
