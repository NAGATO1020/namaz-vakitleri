package com.tunahan.namaz_vakitleri

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import androidx.annotation.NonNull
import androidx.core.app.ActivityCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.time.ZoneId
import kotlin.concurrent.thread

/**
 * Flutter ile native taraf arasındaki köprü.
 *
 * Flutter yalnızca "vakitler değişti, her şeyi yenile" der; sıradaki vaktin
 * hesabı, alarmların kurulması ve bildirimin çizilmesi native tarafta olur.
 * İzinler de burada istenir — ayrı bir izin paketine gerek kalmadı.
 */
class MainActivity : FlutterActivity() {

    companion object {
        private const val CHANNEL = "com.tunahan.namaz_vakitleri/platform"
        private const val REQUEST_NOTIFICATIONS = 5001

        /** Uygulama ekranda mı; ekrandayken sessiz güncelleme yapılmaz. */
        @Volatile
        var isVisible = false
            private set
    }

    private var channel: MethodChannel? = null
    private var pendingPermissionResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(@NonNull flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
        SelfUpdater.onFailed = { message ->
            runOnUiThread { channel?.invokeMethod("updateFailed", message) }
        }
        channel?.setMethodCallHandler { call, result ->
                when (call.method) {
                    // Vakitler/ayarlar değişti: alarmları ve bildirimi yeniden kur.
                    "syncSchedule" -> {
                        PrayerEngine.tick(this, "uygulama")
                        DailyRefresh.runIfNeeded(this)
                        result.success(true)
                    }
                    "deviceTimeZone" -> result.success(ZoneId.systemDefault().id)
                    "diagnostics" -> result.success(Diagnostics.report(this))
                    "openAutostartSettings" -> {
                        if (!Diagnostics.openAutostart(this)) openAppSettings()
                        result.success(true)
                    }

                    "notificationsAllowed" ->
                        result.success(
                            NotificationManagerCompat.from(this).areNotificationsEnabled()
                        )

                    "requestNotificationPermission" -> requestNotifications(result)

                    "canScheduleExactAlarms" ->
                        result.success(AlarmScheduler.canScheduleExact(this))

                    "openExactAlarmSettings" -> {
                        openExactAlarmSettings()
                        result.success(true)
                    }

                    "isIgnoringBatteryOptimizations" ->
                        result.success(isIgnoringBatteryOptimizations())

                    "openBatterySettings" -> {
                        openBatterySettings()
                        result.success(true)
                    }

                    "openNotificationSettings" -> {
                        openNotificationSettings()
                        result.success(true)
                    }

                    // --- havadan güncelleme ---

                    "canInstallPackages" -> result.success(SelfUpdater.canInstall(this))

                    "openInstallPermissionSettings" -> {
                        openInstallPermissionSettings()
                        result.success(true)
                    }

                    "checkUpdate" -> inBackground(result) {
                        SelfUpdater.check(applicationContext)?.let {
                            mapOf(
                                "versionName" to it.versionName, "apkUrl" to it.url,
                                "sha256" to it.sha256, "notes" to it.notes
                            )
                        }
                    }
                    "installUpdate" -> {
                        val release = SelfUpdater.Release(
                            versionName = call.argument<String>("versionName").orEmpty(),
                            url = call.argument<String>("apkUrl").orEmpty(),
                            sha256 = call.argument<String>("sha256").orEmpty(),
                            notes = ""
                        )
                        inBackground(result) {
                            try {
                                SelfUpdater.downloadAndInstall(applicationContext, release) { fraction ->
                                    runOnUiThread { channel?.invokeMethod("updateProgress", fraction) }
                                }
                            } catch (e: Exception) {
                                EventLog.add(
                                    applicationContext,
                                    "güncelleme kurulamadı: ${e.javaClass.simpleName} ${e.message}"
                                )
                                throw e
                            }
                            true
                        }
                    }

                    else -> result.notImplemented()
                }
            }
    }

    override fun onDestroy() {
        SelfUpdater.onFailed = null
        super.onDestroy()
    }

    override fun onStart() {
        super.onStart()
        isVisible = true
    }

    override fun onStop() {
        isVisible = false
        super.onStop()
    }

    /** Ağ işini arka planda yürütür, sonucu ya da hatayı Flutter'a döndürür. */
    private fun inBackground(result: MethodChannel.Result, work: () -> Any?) {
        thread {
            val outcome = runCatching(work)
            runOnUiThread {
                outcome.fold(
                    { result.success(it) },
                    { result.error("failed", it.message ?: it.javaClass.simpleName, null) }
                )
            }
        }
    }

    private fun requestNotifications(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            result.success(NotificationManagerCompat.from(this).areNotificationsEnabled())
            return
        }
        val granted = ContextCompat.checkSelfPermission(
            this, Manifest.permission.POST_NOTIFICATIONS
        ) == PackageManager.PERMISSION_GRANTED

        if (granted) {
            result.success(true)
            return
        }
        // Önceki istek hâlâ açıksa cevapsız kalmasın.
        pendingPermissionResult?.success(false)
        pendingPermissionResult = result
        ActivityCompat.requestPermissions(
            this,
            arrayOf(Manifest.permission.POST_NOTIFICATIONS),
            REQUEST_NOTIFICATIONS
        )
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != REQUEST_NOTIFICATIONS) return
        val granted = grantResults.isNotEmpty() &&
            grantResults[0] == PackageManager.PERMISSION_GRANTED
        pendingPermissionResult?.success(granted)
        pendingPermissionResult = null
        if (granted) PrayerEngine.tick(this, "bildirim izni verildi")
    }

    private fun openExactAlarmSettings() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return
        runCatching {
            startActivity(
                Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM)
                    .setData(Uri.parse("package:$packageName"))
            )
        }.onFailure {
            // Bazı üreticilerde bu ekran yok; uygulama ayarlarına düşelim.
            openAppSettings()
        }
    }

    private fun isIgnoringBatteryOptimizations(): Boolean {
        val power = getSystemService(Context.POWER_SERVICE) as? PowerManager ?: return true
        return power.isIgnoringBatteryOptimizations(packageName)
    }

    @Suppress("BatteryLife")
    private fun openBatterySettings() {
        runCatching {
            startActivity(
                Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS)
                    .setData(Uri.parse("package:$packageName"))
            )
        }.onFailure {
            runCatching {
                startActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
            }.onFailure { openAppSettings() }
        }
    }

    private fun openNotificationSettings() {
        runCatching {
            startActivity(
                Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                    .putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
            )
        }.onFailure { openAppSettings() }
    }

    // --- havadan güncelleme ---

    private fun openInstallPermissionSettings() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        runCatching {
            startActivity(
                Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES)
                    .setData(Uri.parse("package:$packageName"))
            )
        }.onFailure { openAppSettings() }
    }

    private fun openAppSettings() {
        runCatching {
            startActivity(
                Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS)
                    .setData(Uri.parse("package:$packageName"))
            )
        }
    }
}
