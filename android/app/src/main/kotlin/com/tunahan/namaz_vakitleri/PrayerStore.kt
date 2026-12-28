package com.tunahan.namaz_vakitleri

import android.content.Context
import android.content.SharedPreferences
import java.time.Instant
import java.time.ZoneId
import java.time.ZoneOffset

/**
 * Flutter'ın `home_widget` üzerinden yazdığı veriyi okur/yazar.
 *
 * Sıradaki vakit ve geri sayım native tarafta hesaplanır; Flutter yalnızca ham
 * vakitleri ve ayarları bırakır. Anahtarlar `lib/platform/widget_bridge.dart`
 * ile birebir aynıdır.
 */
object PrayerStore {

    private const val PREFS = "HomeWidgetPreferences"

    const val PRAYER_COUNT = 18

    /** Uygulamanın hesapladığı takvim. */
    const val SOURCE_OWN = "hesap"

    /** Kıble Sâati kronolojik zincire girmez. */
    const val QIBLA_INDEX = 17

    /** Beş vakit: Sabâh, Öğle, İkindi, Akşam, Yatsı. */
    val FARD = setOf(1, 6, 7, 10, 12)

    private const val KEY_ZONE = "city_zone"
    private const val KEY_DAYS = "days"
    private const val MAX_DAYS = 420

    /** Bir günün vakitleri; [date] "yyyy-MM-dd", [times] 18 elemanlı. */
    data class Day(val date: String, val times: List<String?>, val hijri: String,
        /** Takvimden gelmedi, uygulama hesapladı; resmîsi gelince yerini bırakır. */
        val computed: Boolean = false
    ) {
        val hasTimes: Boolean get() = times.any { it != null }
    }

    data class Snapshot(
        val cityDisplay: String,
        /** "turktakvim", "fazilet" ya da [SOURCE_OWN]. */
        val sourceId: String,
        val cityId: Int,
        /** Fazilet'teki sayfa yolu: `isvicre/fribourg`; ötekinde boş. */
        val cityPage: String,
        /** Elde bulunan bütün günler, târih sırasıyla. */
        val days: List<Day>,
        val visible: Set<Int>,
        val notify: Set<Int>,
        /** Şehrin saat dilimi; bütün hesap bununla yapılır. */
        val zone: ZoneId,
        /** Dilim kesin mi, yoksa eski sürümden kalan farktan mı türetildi. */
        val zoneKnown: Boolean,
        val language: String,
        val persistentEnabled: Boolean,
        val notificationsEnabled: Boolean,
        private val namesTr: List<String>,
        private val namesEn: List<String>
    ) {
        val hasData: Boolean get() = days.any { it.hasTimes }
        val english: Boolean get() = language == "en"

        fun nameOf(index: Int): String =
            (if (english) namesEn else namesTr).getOrNull(index).orEmpty()
    }

    private fun prefs(context: Context): SharedPreferences =
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun read(context: Context): Snapshot {
        val prefs = prefs(context)
        val stored = currentZone(
            prefs.string(KEY_ZONE), prefs.string("zone_offsets"), System.currentTimeMillis()
        )
        return Snapshot(
            cityDisplay = prefs.string("city_display"),
            sourceId = prefs.string("source").ifEmpty { "turktakvim" },
            cityId = prefs.string("city_id").toIntOrNull() ?: 0,
            cityPage = prefs.string("city_page"),
            days = parseDays(prefs.string(KEY_DAYS)),
            visible = parseIndices(prefs.string("visible_prayers")),
            notify = parseIndices(prefs.string("notify_prayers")),
            zone = stored ?: legacyZone(prefs.string("city_offset_minutes").toLongOrNull() ?: 0L),
            // "UTC+03:00" gibi sâbit farklar yaz saatini bilmez; kesin sayılmaz.
            zoneKnown = '/' in prefs.string(KEY_ZONE),
            language = prefs.string("language"),
            persistentEnabled = prefs.bool("persistent_enabled", true),
            notificationsEnabled = prefs.bool("notifications_enabled", true),
            namesTr = prefs.string("prayer_names_tr").split("|"),
            namesEn = prefs.string("prayer_names_en").split("|")
        )
    }

    /**
     * Kayıtlı dilim; telefonun dilim tablosu eskiyse (ülke kuralını sonradan
     * değiştirmişse) [offsets] içindeki o anki sâbit fark kullanılır.
     * [offsets]: `başlangıç:fark,…` saniye, Flutter tarafı yazar.
     */
    fun currentZone(id: String, offsets: String, now: Long): ZoneId? {
        val zone = parseZone(id)
        if (id.isBlank()) return null
        val expected = offsets.split(",").mapNotNull { part ->
            val (start, offset) = part.split(":").takeIf { it.size == 2 } ?: return@mapNotNull null
            (start.toLongOrNull() ?: return@mapNotNull null) to
                (offset.toIntOrNull() ?: return@mapNotNull null)
        }.lastOrNull { it.first * 1000 <= now }?.second ?: return zone
        val actual = zone?.rules?.getOffset(Instant.ofEpochMilli(now))?.totalSeconds
        return if (actual == expected) zone
        else runCatching { ZoneOffset.ofTotalSeconds(expected) }.getOrNull() ?: zone
    }

    fun parseZone(raw: String): ZoneId? =
        if (raw.isBlank()) null else runCatching { ZoneId.of(raw.trim()) }.getOrNull()

    /**
     * 1.x sürümünden kalan "cihazla fark" değerinden dilim türetir. Yalnızca
     * güncellemeden sonraki ilk yenilemeye kadar kullanılır.
     */
    fun legacyZone(
        offsetMinutes: Long,
        device: ZoneId = ZoneId.systemDefault(),
        now: Long = System.currentTimeMillis()
    ): ZoneId {
        if (offsetMinutes == 0L) return device
        val seconds = device.rules.getOffset(Instant.ofEpochMilli(now)).totalSeconds +
            offsetMinutes * 60
        return runCatching { ZoneOffset.ofTotalSeconds(seconds.toInt()) }.getOrDefault(device)
    }

    fun storeZone(context: Context, zone: ZoneId) {
        prefs(context).edit().putString(KEY_ZONE, zone.id).remove("zone_offsets").apply()
    }

    /** Arka planda çekilen günleri eldekilerle birleştirip yazar. */
    fun mergeDays(context: Context, fetched: List<Day>) {
        if (fetched.isEmpty()) return
        val merged = merge(read(context).days, fetched)
        prefs(context).edit().putString(KEY_DAYS, encodeDays(merged)).apply()
    }

    /** Aynı târih iki kez gelirse yenisi eskisinin yerini alır. */
    fun merge(existing: List<Day>, fetched: List<Day>): List<Day> =
        (existing + fetched).associateBy { it.date }.values
            .sortedBy { it.date }.takeLast(MAX_DAYS)

    /** `yyyy-MM-dd<TAB>03:59,04:19,…<TAB>28 SAFER 1448` satırları. */
    fun parseDays(raw: String): List<Day> = raw.split("\n").mapNotNull { line ->
        val parts = line.split("\t")
        val date = parts[0].trim()
        if (parts.size < 2 || date.length != 10) return@mapNotNull null
        Day(date, parseTimes(parts[1]), parts.getOrNull(2)?.trim().orEmpty(),
            computed = parts.getOrNull(3)?.trim() == "h")
    }.sortedBy { it.date }

    fun encodeDays(days: List<Day>): String = days.joinToString("\n") { day ->
        val times = (0 until PRAYER_COUNT).joinToString(",") { day.times.getOrNull(it).orEmpty() }
        "${day.date}\t$times\t${day.hijri}" + if (day.computed) "\th" else ""
    }

    /** "03:59,04:19,,13:48…" → 18 elemanlı liste. */
    fun parseTimes(raw: String): List<String?> {
        val parts = raw.split(",")
        return List(PRAYER_COUNT) { i ->
            parts.getOrNull(i)?.takeIf { PrayerSchedule.minutesOf(it) != null }
        }
    }

    private fun parseIndices(raw: String): Set<Int> =
        raw.split(",").mapNotNull { it.trim().toIntOrNull() }.toSet()

    private fun SharedPreferences.string(key: String): String =
        runCatching { getString(key, "") }.getOrNull().orEmpty()

    private fun SharedPreferences.bool(key: String, fallback: Boolean): Boolean =
        runCatching { getBoolean(key, fallback) }.getOrDefault(fallback)
}
