package com.tunahan.namaz_vakitleri

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Test
import java.time.Instant
import java.time.ZoneId

/** Kuzey şehirlerinde gün kayması; gerçek sunucu yanıtlarıyla. */
class NorthernDaysTest {

    private val stockholmDec =
        "Stokholm;59;19;N;18;4;E;05:37;06:05;08:35;10:31;10:21;11:30;12:09;13:06;13:26;13:26;15:05;16:45;" +
            "17:46;18:02;22:21;00:46;03:11;09:29;28/12/2026 12:29:30 ;19  RECEB  1448 ;Stockholm"
    private val zurichJun =
        "Zürih;47;22;N;8;32;E;01:39;02:26;05:23;06:21;11:36;13:16;13:39;17:53;19:07;20:44;21:33;22:53;" +
            "00:20;01:16;23:36;00:17;00:58;11:29;28/12/2026 12:30:42 ;6  MUHARREM  1448 ;Zürich"
    private val berlinJun =
        "Berlin;52;31;N;13;24;E;*01:11;*02:02;04:36;05:44;11:26;12:55;13:22;17:47;19:02;20:44;21:41;23:26;" +
            "*23:55; - ; - ; - ; - ;11:27;28/12/2026 12:29:27 ;6  MUHARREM  1448 ;Berlin"

    private fun instant(body: String, date: String, zone: String, index: Int): String {
        val day = SourceFetcher.parseTurktakvim(body, date)!!
        val snap = snapshot(zone = ZoneId.of(zone)).copy(days = listOf(day))
        return Instant.ofEpochMilli(PrayerSchedule(snap).entries(setOf(index)).single().atMillis).toString()
    }

    @Test
    fun `stokholm kisin ogle ayni gun`() =
        assertEquals("2026-12-28T11:09:00Z", instant(stockholmDec, "2026-12-28", "Europe/Stockholm", 6))

    @Test
    fun `zurih yazin gece yarisi ve teheccud bir gun kaymaz`() {
        assertEquals("2026-06-21T21:36:00Z", instant(zurichJun, "2026-06-21", "Europe/Zurich", 14))
        assertEquals("2026-06-21T22:17:00Z", instant(zurichJun, "2026-06-21", "Europe/Zurich", 15))
    }

    @Test
    fun `berlin yazin yildizli sabah ve yatsi kaybolmaz`() {
        val day = SourceFetcher.parseTurktakvim(berlinJun, "2026-06-21")!!
        assertNotNull("Sabah *02:02", day.times[1])
        assertNotNull("Yatsı *23:55", day.times[12])
    }
}
