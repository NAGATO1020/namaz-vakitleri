package com.tunahan.namaz_vakitleri

import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.time.Instant
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.ZoneId
import java.time.ZoneOffset
import java.time.ZonedDateTime
import java.time.format.DateTimeFormatter

/**
 * Vakitleri **Flutter'ı uyandırmadan** çeker.
 *
 * Uygulama günlerce açılmasa da bildirim ve widget'lar çalışsın diye günlük
 * arka plan yenilemesi burada yapılır. Ayrıştırma mantığı Dart tarafındaki
 * `TurktakvimParser` ve `FaziletSource` ile aynı kuralları uygular; ikisi
 * ayrışmasın diye her ikisinin de birim testleri var.
 *
 * Not: `java.time` API'leri core library desugaring ile eski Android
 * sürümlerinde de çalışıyor (bkz. `build.gradle.kts`).
 */
object SourceFetcher {

    private const val TIMEOUT_MS = 8_000

    private const val USER_AGENT =
        "NamazVakitleri/2.0 (Android; arka plan yenilemesi)"

    /** Fazilet'in JSON alan adları → uygulamadaki vakit sırası. */
    private val FAZILET_FIELDS = listOf(
        "imsak" to 0, "sabah" to 1, "gunes" to 2, "israk" to 3,
        "ogle" to 6, "ikindi" to 7, "aksam" to 10, "yatsi" to 12
    )

    /** Gelen günler ve (çözülebildiyse) şehrin saat dilimi. */
    data class Fetched(val days: List<PrayerStore.Day>, val zone: ZoneId?)

    /** Arka arkaya istekler en çok bu kadar sürer; yayın alıcısı beklemesin. */
    private const val BUDGET_MS = 14_000L

    fun fetch(snapshot: PrayerStore.Snapshot, dates: List<LocalDate>): Fetched =
        if (snapshot.sourceId == "fazilet") fetchFazilet(snapshot.cityPage)
        else fetchTurktakvim(snapshot.cityId, dates)

    // --- Fazilet Takvimi ---

    /** Şehir sayfası dün/bugün/yarını verir; saatler UTC'dir. */
    private fun fetchFazilet(page: String): Fetched {
        val body = page.takeIf { it.isNotEmpty() }
            ?.let { get("https://fazilettakvimi.com/tr/namaz-vakitleri/$it/") }
            ?: return Fetched(emptyList(), null)
        return Fetched(parseFazilet(body), faziletZone(body))
    }

    private val CHUNK = Regex("""self\.__next_f\.push\(\[1,"((?:[^"\\]|\\.)*+)"\]\)""")
    private val DATA_START = Regex("""\{"timeZone":"[^"]+","days":\[""")

    /**
     * Sayfaya gömülü `{"timeZone":…,"days":[…]}`. Metin herhangi bir yerden
     * parçalara bölünebildiği için önce birleştirilir.
     */
    private fun faziletData(html: String): JSONObject? = runCatching {
        val text = CHUNK.findAll(html).joinToString("") {
            org.json.JSONArray("[\"${it.groupValues[1]}\"]").getString(0)
        }
        // JSONObject nesnenin bittiği yerde durur, ardındaki metne bakmaz.
        DATA_START.find(text)?.let { JSONObject(org.json.JSONTokener(text.substring(it.range.first))) }
    }.getOrNull()

    internal fun faziletZone(body: String): ZoneId? =
        faziletData(body)?.let { PrayerStore.parseZone(it.optString("timeZone")) }

    internal fun parseFazilet(body: String): List<PrayerStore.Day> {
        val root = faziletData(body) ?: return emptyList()
        val zone = runCatching { ZoneId.of(root.optString("timeZone")) }.getOrNull()
            ?: return emptyList()
        val days = root.optJSONArray("days") ?: return emptyList()
        val indexOf = FAZILET_FIELDS.toMap()
        val out = ArrayList<PrayerStore.Day>(days.length())

        for (i in 0 until days.length()) {
            val entry = days.optJSONObject(i) ?: continue
            val date = entry.optString("date").takeIf { it.length == 10 } ?: continue
            val list = entry.optJSONArray("times") ?: continue

            val times = arrayOfNulls<String>(PrayerStore.PRAYER_COUNT)
            for (k in 0 until list.length()) {
                val item = list.optJSONObject(k) ?: continue
                val index = indexOf[item.optString("key")] ?: continue
                times[index] = localTimeOf(item.optString("at"), zone)
            }
            if (times.all { it == null }) continue
            out.add(PrayerStore.Day(date, times.toList(), entry.optString("hijri").trim()))
        }
        return out
    }

    /** `"2026-08-11T01:05:00Z"` → `"04:05"` */
    private fun localTimeOf(raw: String, zone: ZoneId): String? = runCatching {
        ZonedDateTime.ofInstant(Instant.parse(raw), zone)
            .format(DateTimeFormatter.ofPattern("HH:mm"))
    }.getOrNull()

    // --- Türkiye Takvimi ---

    /** `gadget.php` tek bir günü verir. */
    private fun fetchTurktakvim(cityId: Int, dates: List<LocalDate>): Fetched {
        val started = System.nanoTime()
        val days = ArrayList<PrayerStore.Day>(dates.size)
        var zone: ZoneId? = null
        for (date in dates) {
            if ((System.nanoTime() - started) / 1_000_000 > BUDGET_MS) break
            val body = get(
                "https://gadget.turktakvim.com/gadget.php" +
                    "?pg=1&sid=$cityId&cityID=$cityId&tarih=$date"
            ) ?: break // takvim bu güne dek yayınlanmış ya da ağ yok
            parseTurktakvim(body, date.toString())?.let(days::add)
            if (zone == null) zone = turktakvimZone(body, System.currentTimeMillis())
            // Kaynağa yük bindirmemek için nefes payı.
            Thread.sleep(150)
        }
        return Fetched(days, zone)
    }

    /**
     * turktakvim bölge adı değil yalnızca şehrin o andaki saatini verir; sâbit
     * fark olarak saklanır ve her yenilemede yeniden bakılır. Asıl dilimi
     * uygulama bulup yazar (bkz. `lib/domain/city_zone.dart`); burası yalnızca
     * 1.x'ten güncelleyip uygulamayı henüz açmamış telefonlar içindir.
     */
    internal fun turktakvimZone(
        body: String,
        now: Long
    ): ZoneId? {
        val raw = body.split(";").map { it.trim() }.firstOrNull(LOCAL_NOW::matches) ?: return null
        val local = runCatching { LocalDateTime.parse(raw, LOCAL_NOW_FORMAT) }.getOrNull()
            ?: return null
        val seconds = local.toEpochSecond(ZoneOffset.UTC) - now / 1000
        // Dünyadaki bütün farklar 15 dakikanın katıdır; ağ gecikmesi yuvarlanır.
        val rounded = Math.round(seconds / 900.0) * 900
        if (rounded !in -18 * 3600L..18 * 3600L) return null
        return ZoneId.ofOffset("UTC", ZoneOffset.ofTotalSeconds(rounded.toInt()))
    }

    /** "11/08/2026 11:25:00" */
    private val LOCAL_NOW = Regex("""\d{2}/\d{2}/\d{4} \d{2}:\d{2}:\d{2}""")

    private val LOCAL_NOW_FORMAT: DateTimeFormatter =
        DateTimeFormatter.ofPattern("dd/MM/uuuu HH:mm:ss")

    /**
     * `Schönberg;46;48;N;7;11;E;03:59;…;11:06;11/08/2026 11:25:00 ;28 SAFER 1448 ;Fribourg`
     *
     * Alan 7..24 vakitler, 26 hicrî târih. Kutup şehirlerinde 7. alan `VY`
     * gelir; o zaman vakit yoktur.
     */
    internal fun parseTurktakvim(body: String, date: String): PrayerStore.Day? {
        val fields = body.trim().split(";")
        if (fields.size < 25) return null
        if (fields[7].trim().equals("VY", ignoreCase = true)) return null

        val times = arrayOfNulls<String>(PrayerStore.PRAYER_COUNT)
        var any = false
        for (index in 0 until PrayerStore.PRAYER_COUNT) {
            // "*23:55": güneşin yeterince alçalmadığı gecelerde takdirî vakit.
            val raw = fields.getOrNull(index + 7)?.trim()?.removePrefix("*") ?: continue
            if (raw.length == 5 && raw[2] == ':' && PrayerSchedule.minutesOf(raw) != null) {
                times[index] = raw
                any = true
            }
        }
        if (!any) return null

        val hijri = fields.getOrNull(26)?.trim()?.replace(Regex("\\s+"), " ").orEmpty()
        return PrayerStore.Day(date = date, times = times.toList(), hijri = hijri)
    }

    // --- ortak ---

    private fun get(url: String): String? {
        var connection: HttpURLConnection? = null
        return try {
            connection = (URL(url).openConnection() as HttpURLConnection).apply {
                requestMethod = "GET"
                connectTimeout = TIMEOUT_MS
                readTimeout = TIMEOUT_MS
                setRequestProperty("User-Agent", USER_AGENT)
                setRequestProperty("Accept", "text/html, text/plain, */*")
            }
            if (connection.responseCode != 200) return null
            connection.inputStream.bufferedReader(Charsets.UTF_8).use { it.readText() }
        } catch (_: Exception) {
            null
        } finally {
            connection?.disconnect()
        }
    }
}
