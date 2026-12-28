package com.tunahan.namaz_vakitleri

import android.app.ActivityManager
import android.app.ApplicationExitInfo
import android.app.usage.UsageStatsManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.PowerManager
import androidx.core.app.NotificationManagerCompat
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter

/**
 * "Bildirim neden kayboldu?" sorusunu tahminle değil kayıtla cevaplar: izinler,
 * sıradaki uyanış ve Android'in uygulamayı en son **neden** kapattığı.
 */
object Diagnostics {

    private val FORMAT = DateTimeFormatter.ofPattern("dd.MM HH:mm")

    private fun clock(millis: Long, zone: ZoneId = ZoneId.systemDefault()) =
        Instant.ofEpochMilli(millis).atZone(zone).format(FORMAT)

    fun report(context: Context): String = buildString {
        val now = System.currentTimeMillis()
        val snapshot = PrayerStore.read(context)
        val activity = context.getSystemService(ActivityManager::class.java)
        val power = context.getSystemService(PowerManager::class.java)

        appendLine("Sürüm: ${SelfUpdater.installedVersion(context)}")
        appendLine("Telefon: ${Build.MANUFACTURER} ${Build.MODEL}, Android ${Build.VERSION.RELEASE}")
        appendLine("Takvim: ${snapshot.sourceId}, şehir ${snapshot.cityId} ${snapshot.cityDisplay}")
        appendLine("Şehrin saat dilimi: ${snapshot.zone.id}${if (snapshot.zoneKnown) "" else " (geçici)"}")
        appendLine("Şehirde saat: ${clock(now, snapshot.zone)}, telefonda: ${clock(now)} ${ZoneId.systemDefault().id}")
        appendLine("Elde: ${snapshot.days.firstOrNull()?.date} – ${snapshot.days.lastOrNull()?.date}")
        PrayerSchedule(snapshot).nextEventAt(now)?.let {
            appendLine("Sıradaki uyanış: ${clock(it)}")
        }
        appendLine("Bildirim izni: ${yes(NotificationManagerCompat.from(context).areNotificationsEnabled())}")
        appendLine("Tam zamanlı alarm: ${yes(AlarmScheduler.canScheduleExact(context))}")
        appendLine("Pil muafiyeti: ${yes(power?.isIgnoringBatteryOptimizations(context.packageName) == true)}")
        appendLine("Güncelleme kurma izni: ${yes(SelfUpdater.canInstall(context))}")
        appendLine("Kalıcı bildirim servisi: ${yes(OngoingService.isRunning)}")
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            appendLine("Arka plan kısıtlı: ${yes(activity?.isBackgroundRestricted == true)}")
            context.getSystemService(UsageStatsManager::class.java)?.let {
                appendLine("Bekleme grubu: ${it.appStandbyBucket}")
            }
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            appendLine().appendLine("Son kapanmalar:")
            runCatching { activity?.getHistoricalProcessExitReasons(null, 0, 12) }
                .getOrNull().orEmpty()
                .forEach { appendLine("${clock(it.timestamp)} ${reason(it)} ${it.description.orEmpty()}") }
        }
        appendLine().appendLine("Günlük:")
        EventLog.read(context).asReversed().take(40).forEach(::appendLine)
    }

    private fun yes(value: Boolean) = if (value) "evet" else "HAYIR"

    private fun reason(info: ApplicationExitInfo): String =
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) "" else when (info.reason) {
            ApplicationExitInfo.REASON_USER_REQUESTED -> "zorla durduruldu/kullanıcı"
            ApplicationExitInfo.REASON_USER_STOPPED -> "kullanıcı profili durdu"
            ApplicationExitInfo.REASON_LOW_MEMORY -> "bellek yetersiz"
            ApplicationExitInfo.REASON_CRASH -> "çökme"
            ApplicationExitInfo.REASON_CRASH_NATIVE -> "çökme (native)"
            ApplicationExitInfo.REASON_ANR -> "yanıt vermedi"
            ApplicationExitInfo.REASON_EXCESSIVE_RESOURCE_USAGE -> "aşırı kaynak kullanımı"
            ApplicationExitInfo.REASON_SIGNALED -> "sistem öldürdü (sinyal ${info.status})"
            ApplicationExitInfo.REASON_PERMISSION_CHANGE -> "izin değişti"
            ApplicationExitInfo.REASON_OTHER -> "sistem/üretici kapattı"
            else -> "neden ${info.reason}"
        }

    /** Üreticilerin "otomatik başlatma / korunan uygulamalar" ekranları. */
    private val AUTOSTART = listOf(
        "com.miui.securitycenter" to "com.miui.permcenter.autostart.AutoStartManagementActivity",
        "com.huawei.systemmanager" to "com.huawei.systemmanager.startupmgr.ui.StartupNormalAppListActivity",
        "com.huawei.systemmanager" to "com.huawei.systemmanager.optimize.process.ProtectActivity",
        "com.hihonor.systemmanager" to "com.hihonor.systemmanager.startupmgr.ui.StartupNormalAppListActivity",
        "com.coloros.safecenter" to "com.coloros.safecenter.permission.startup.StartupAppListActivity",
        "com.oplus.safecenter" to "com.oplus.safecenter.permission.startup.StartupAppListActivity",
        "com.vivo.permissionmanager" to "com.vivo.permissionmanager.activity.BgStartUpManagerActivity",
        "com.iqoo.secure" to "com.iqoo.secure.ui.phoneoptimize.BgStartUpManager",
        "com.samsung.android.lool" to "com.samsung.android.sm.ui.battery.BatteryActivity",
        "com.samsung.android.lool" to "com.samsung.android.sm.battery.ui.BatteryActivity"
    )

    /** Üreticinin ekranını açar; yoksa `false`. */
    fun openAutostart(context: Context): Boolean = AUTOSTART.any { (pkg, cls) ->
        runCatching {
            context.startActivity(
                Intent().setComponent(ComponentName(pkg, cls)).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            )
        }.isSuccess
    }
}
