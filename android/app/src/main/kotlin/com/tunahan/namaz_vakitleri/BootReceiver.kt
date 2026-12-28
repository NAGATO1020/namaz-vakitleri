package com.tunahan.namaz_vakitleri

import android.app.AlarmManager
import android.app.NotificationManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * Yeniden başlatma, uygulama güncellemesi, saat/saat dilimi değişimi, bildirim
 * ve tam zamanlı alarm izninin değişmesi: alarmlar silinmiş ya da kaymış olabilir.
 */
class BootReceiver : BroadcastReceiver() {

    private val actions = setOf(
        Intent.ACTION_BOOT_COMPLETED,
        Intent.ACTION_MY_PACKAGE_REPLACED,
        Intent.ACTION_TIME_CHANGED,
        Intent.ACTION_TIMEZONE_CHANGED,
        NotificationManager.ACTION_APP_BLOCK_STATE_CHANGED,
        AlarmManager.ACTION_SCHEDULE_EXACT_ALARM_PERMISSION_STATE_CHANGED,
        "android.intent.action.QUICKBOOT_POWERON"
    )

    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action ?: return
        if (action !in actions) return
        if (action == Intent.ACTION_MY_PACKAGE_REPLACED) {
            AlarmScheduler.cancelLegacy(context)
            SelfUpdater.onInstalled(context)
        }
        PrayerEngine.tick(context, "sistem ${action.substringAfterLast('.')}")
        val pending = goAsync()
        DailyRefresh.runIfNeeded(context) { pending.finish() }
    }
}
