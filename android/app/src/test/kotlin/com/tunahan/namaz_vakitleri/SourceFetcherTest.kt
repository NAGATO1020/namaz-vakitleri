package com.tunahan.namaz_vakitleri

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Arka plan indirmesinin ayrıştırıcıları.
 *
 * Bu kod Flutter uyandırılmadan çalıştığı için Dart tarafındaki ayrıştırıcıların
 * ikizi; ikisi ayrışmasın diye **aynı gerçek yanıtlarla** test ediliyor
 * (`test/fazilet_source_test.dart` ve `test/turktakvim_parser_test.dart`).
 */
class SourceFetcherTest {

    /** Fribourg sayfasının veri kısmı; Dart testi de aynı dosyayı okur. */
    private val faziletPage = generateSequence(java.io.File("").absoluteFile) { it.parentFile }
        .map { java.io.File(it, "test/fixtures/fazilet_page.html") }
        .first { it.exists() }.readText()

    /** gadget.turktakvim.com/gadget.php?pg=1&sid=64814 — gerçek yanıt. */
    private val turktakvimSchonberg =
        "Schönberg;46;48;N;7;11;E;03:59;04:19;06:17;07:11;12:27;13:25;13:48;" +
            "17:45;18:49;20:12;20:56;22:00;22:55;23:12;00:28;01:39;02:50;11:06;" +
            "11/08/2026 11:25:00 ;28  SAFER  1448 ;Fribourg"

    @Test
    fun `fazilet sayfasindan uc gun okunur, saatler sehrin saatine cevrilir`() {
        val days = SourceFetcher.parseFazilet(faziletPage)
        assertEquals(listOf("2026-12-27", "2026-12-28", "2026-12-29"), days.map { it.date })
        val today = days[1]
        assertEquals("19 Receb 1448", today.hijri)
        assertEquals(
            listOf("06:14", "06:34", "08:12", null, null, null, "12:40", "14:38", null, null, "16:58", null, "18:40"),
            today.times.take(13)
        )
        assertEquals("Europe/Zurich", SourceFetcher.faziletZone(faziletPage)?.id)
    }

    @Test
    fun `fazilet vakitsiz sayfada bos doner`() {
        assertTrue(SourceFetcher.parseFazilet("<html>bakım</html>").isEmpty())
        assertNull(SourceFetcher.faziletZone(""))
    }

    @Test
    fun `turktakvim 18 vakti dogru siraya koyar`() {
        val day = SourceFetcher.parseTurktakvim(turktakvimSchonberg, "2026-08-11")!!
        assertEquals("2026-08-11", day.date)
        assertEquals("03:59", day.times[0])
        assertEquals("13:48", day.times[6])
        assertEquals("22:55", day.times[12])
        assertEquals("02:50", day.times[16]) // Seher
        assertEquals("11:06", day.times[17]) // Kıble Sâati
        assertEquals("28 SAFER 1448", day.hijri)
    }

    @Test
    fun `turktakvim VY yanitini reddeder`() {
        val vy = "Longyearbyen;78;13;N;15;38;E;VY;11/08/2026 11:25:00 ;28 SAFER 1448 ;Spitsbergen"
        assertNull(SourceFetcher.parseTurktakvim(vy, "2026-08-11"))
    }

    @Test
    fun `turktakvim eksik yaniti reddeder`() {
        assertNull(SourceFetcher.parseTurktakvim("bir;iki;uc", "2026-08-11"))
        assertNull(SourceFetcher.parseTurktakvim("", "2026-08-11"))
    }

    @Test
    fun `gunler birlestirilirken yenisi eskisinin yerini alir`() {
        val eski = listOf(
            PrayerStore.Day("2026-08-11", PrayerStore.parseTimes("03:59"), "28 SAFER"),
            PrayerStore.Day("2026-08-12", PrayerStore.parseTimes("04:01"), "29 SAFER")
        )
        val encoded = PrayerStore.encodeDays(eski)
        val parsed = PrayerStore.parseDays(encoded)

        assertEquals(2, parsed.size)
        assertEquals("03:59", parsed[0].times[0])
        assertEquals("28 SAFER", parsed[0].hijri)
    }

    @Test
    fun `gun kodlama gidis donusu bozulmaz`() {
        val original = PrayerStore.Day(
            date = "2026-08-11",
            times = PrayerStore.parseTimes(
                "03:59,04:19,06:17,07:11,12:27,13:25,13:48,17:45,18:49,20:12," +
                    "20:56,22:00,22:55,23:12,00:28,01:39,02:50,11:06"
            ),
            hijri = "28 SAFER 1448"
        )
        val restored = PrayerStore.parseDays(PrayerStore.encodeDays(listOf(original))).single()
        assertEquals(original.date, restored.date)
        assertEquals(original.hijri, restored.hijri)
        assertEquals(original.times, restored.times)
    }

    @Test
    fun `turktakvim sehir saatinden dilim cikarilir`() {
        val now = at("2026-12-28T12:01")
        val body = "x;28/12/2026 12:01:22 ;y"
        assertEquals("UTC+01:00", SourceFetcher.turktakvimZone(body, now)?.id)
        assertNull(SourceFetcher.turktakvimZone("bozuk", now))
    }

    @Test
    fun `eski surumden kalan fark dilime cevrilir`() {
        val now = at("2026-12-28T12:00")
        assertEquals(ZURICH, PrayerStore.legacyZone(0, ZURICH, now))
        assertEquals(java.time.ZoneOffset.ofHours(3), PrayerStore.legacyZone(120, ZURICH, now))
        assertNull(PrayerStore.parseZone("Bilinmeyen/Yer"))
    }

    @Test
    fun `telefonun dilim tablosu eskiyse uygulamanin farki gecerlidir`() {
        val now = at("2026-12-28T12:00")
        val start = now / 1000 - 100
        assertEquals(ZURICH, PrayerStore.currentZone("Europe/Zurich", "$start:3600", now))
        assertEquals(
            java.time.ZoneOffset.UTC,
            PrayerStore.currentZone("Africa/Casablanca", "$start:0,${start + 9999}:3600", now)
                ?.rules?.getOffset(java.time.Instant.ofEpochMilli(now))
        )
        assertEquals(java.time.ZoneOffset.ofHours(2), PrayerStore.currentZone("Yeni/Yer", "$start:7200", now))
        assertNull(PrayerStore.currentZone("", "", now))
    }

    @Test
    fun `yildizli takdiri vakitler okunur`() {
        val body = "Berlin;52;31;N;13;24;E;*01:11;*02:02;" + "12:00;".repeat(16) + "x"
        val day = SourceFetcher.parseTurktakvim(body, "2026-05-21")!!
        assertEquals("01:11", day.times[0])
    }
}
