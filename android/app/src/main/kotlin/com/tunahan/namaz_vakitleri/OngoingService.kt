package com.tunahan.namaz_vakitleri

import android.app.Notification
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat

/**
 * Kalıcı bildirimi taşıyan ön plan servisi.
 *
 * Neden gerekli: sıradan bir bildirim, sistem ya da üretici pil yönetimi
 * (Samsung "uyuyan uygulamalar", Xiaomi, Huawei…) uygulamayı durdurduğunda
 * siliniyor. Uygulama zorla durdurulunca alarmlar da silindiği için hiçbir
 * emniyet ağı onu geri getiremiyordu. Ön plan servisinin bildirimi sistemce
 * korunur ve süreci öldürülmeye karşı en yüksek önceliğe taşır.
 *
 * Geri sayımı yine sistem (`Chronometer`) işletir, vakit geçişlerini yine
 * [AlarmScheduler] zamanlar. Servis bildirimi ön planda tutar ve alarm
 * gelmezse sayacın eksiye düşmesini önler: ekran açılınca ve ekran açıkken her
 * dakika başında (vakitler de dakika başında girer) süreyi denetler. Ekran
 * kapalıyken bu yayınlar gelmez, pil harcanmaz.
 */
class OngoingService : Service() {

    private val watcher = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) =
            OngoingNotification.refreshIfPassed(applicationContext)
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        ContextCompat.registerReceiver(
            this, watcher,
            IntentFilter().apply {
                addAction(Intent.ACTION_TIME_TICK)
                addAction(Intent.ACTION_SCREEN_ON)
                addAction(Intent.ACTION_USER_PRESENT)
            },
            ContextCompat.RECEIVER_NOT_EXPORTED
        )
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val notification = OngoingNotification.build(this)

        // `startForegroundService` ile başlatılan servis birkaç saniye içinde
        // `startForeground` çağırmak **zorunda**; çağırmazsa sistem uygulamayı
        // çökertir. Gösterecek bir şey kalmadıysa da önce çağırıp sonra kapanıyoruz.
        val promoted = promote(notification ?: OngoingNotification.placeholder(this))

        if (notification == null) {
            if (promoted) {
                ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE)
            }
            stopSelf()
            return START_NOT_STICKY
        }

        if (!promoted) {
            // Android 12+ bazı durumlarda (ör. sistemin servisi kendiliğinden
            // yeniden başlatması) ön plana geçişe izin vermiyor. Bildirim yine
            // de görünsün; servis olmadan eskisi gibi çalışır.
            //
            // Sistem, kapanan servisin kimliğini taşıyan bildirimi de siliyor;
            // bu yüzden servis kapandıktan sonra basılır. Birkaç saniye sonraki
            // tam zamanlı alarm da servisi izinli bir yoldan geri getirir.
            stopSelf()
            val app = applicationContext
            Handler(Looper.getMainLooper()).postDelayed({
                if (!isRunning) OngoingNotification.build(app)?.let {
                    Notifications.post(app, Notifications.ID_ONGOING, it)
                }
            }, REPOST_DELAY_MS)
            AlarmScheduler.scheduleRestore(app)
            return START_NOT_STICKY
        }

        isRunning = true
        // Süreç öldürülürse sistem servisi yeniden başlatsın, bildirim geri gelsin.
        return START_STICKY
    }

    /**
     * Kullanıcı uygulamayı son uygulamalar listesinden kaydırıp attı.
     *
     * Bazı üreticiler bu anda servisi de öldürüyor. Alarmları ve bildirimi
     * yeniden kuruyoruz ki bildirim geri gelsin — kullanıcı uygulamayı
     * kapattı, kalıcı bildirimi kapatmadı.
     */
    override fun onTaskRemoved(rootIntent: Intent?) {
        PrayerEngine.tick(this, "son uygulamalardan atıldı")
        super.onTaskRemoved(rootIntent)
    }

    override fun onDestroy() {
        isRunning = false
        runCatching { unregisterReceiver(watcher) }
        super.onDestroy()
    }

    private fun promote(notification: Notification): Boolean = try {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startForeground(
                Notifications.ID_ONGOING,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE
            )
        } else {
            startForeground(Notifications.ID_ONGOING, notification)
        }
        true
    } catch (e: Exception) {
        EventLog.add(this, "ön plana geçilemedi: ${e.javaClass.simpleName}")
        false
    }

    companion object {
        private const val REPOST_DELAY_MS = 1_500L

        /** Servis ön planda ve bildirimi taşıyor. Süreç ölünce kendiliğinden sıfırlanır. */
        @Volatile
        var isRunning = false
            private set

        /**
         * Servisi başlatmayı dener. Android 12'den beri arka plandan ön plan
         * servisi başlatmak yalnızca belirli durumlarda serbest (uygulama
         * önde, tam zamanlı alarm, yeniden başlatma, uygulama güncellemesi);
         * izin yoksa `false` döner ve çağıran bildirimi kendisi basar.
         */
        fun tryStart(context: Context): Boolean = try {
            ContextCompat.startForegroundService(
                context, Intent(context, OngoingService::class.java)
            )
            true
        } catch (e: Exception) {
            EventLog.add(context, "servis başlatılamadı: ${e.javaClass.simpleName}")
            false
        }

        /**
         * Servisi durdurur.
         *
         * Yalnızca ön plana geçmiş servis durduruluyor: başlatılıp henüz
         * `startForeground` çağırmamış bir servisi durdurmak uygulamayı
         * çökertir. O ara durumdaki servis zâten gösterecek bir şey
         * bulamayınca kendini kapatıyor.
         */
        fun stop(context: Context) {
            if (!isRunning) return
            runCatching { context.stopService(Intent(context, OngoingService::class.java)) }
        }
    }
}
