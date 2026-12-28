package com.tunahan.namaz_vakitleri

import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context

/** Üç widget'ı da tek noktadan yeniler. */
object PrayerWidgetUpdater {

    private val providers = listOf(
        NextPrayerWidgetProvider(), DailyTimesWidgetProvider(), CompactWidgetProvider()
    )

    fun updateAll(context: Context, snapshot: PrayerStore.Snapshot) {
        val manager = AppWidgetManager.getInstance(context) ?: return
        for (provider in providers) {
            val ids = manager.getAppWidgetIds(ComponentName(context, provider.javaClass))
            if (ids.isNotEmpty()) provider.update(context, manager, ids, snapshot)
        }
    }
}
