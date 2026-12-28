package com.tunahan.namaz_vakitleri

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * Bütün alarmların alıcısı. Hangi alarm olduğu önemli değil; 1.x sürümünden
 * kalmış bir alarm da gelse yalnızca durumu yeniden hesaplatır.
 */
class PrayerAlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val action = intent.action.orEmpty()
        PrayerEngine.tick(context, "alarm ${action.substringAfterLast('.')}")
        val pending = goAsync()
        DailyRefresh.runIfNeeded(
            context, force = action == AlarmScheduler.ACTION_DAILY_REFRESH
        ) { pending.finish() }
    }
}
