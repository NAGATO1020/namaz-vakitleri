package com.tunahan.namaz_vakitleri

import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.LocalDate
import java.time.ZoneId
import java.util.TimeZone

class PrayerScheduleTest {

    private val originalZone: TimeZone = TimeZone.getDefault()

    @After
    fun restore() = TimeZone.setDefault(originalZone)

    @Test
    fun `gun ortasinda siradaki vakit ikindi`() {
        val upcoming = PrayerSchedule(snapshot()).next(at("2026-08-11T14:30"))!!
        assertEquals(6, upcoming.current?.index)
        assertEquals(7, upcoming.next.index)
        assertEquals("17:45", upcoming.next.time)
        assertEquals(at("2026-08-11T17:45"), upcoming.next.atMillis)
    }

    @Test
    fun `vaktin tam uzerinde o vakit girmis sayilir`() {
        val upcoming = PrayerSchedule(snapshot()).next(at("2026-08-11T17:45"))!!
        assertEquals(7, upcoming.current?.index)
        assertEquals(10, upcoming.next.index)
    }

    @Test
    fun `gece vakitleri ertesi gune tasinir, kible saati kendi gununde kalir`() {
        val entries = PrayerSchedule(snapshot("2026-08-11")).entries(setOf(14, 16, 17))
        assertEquals(
            listOf(at("2026-08-11T11:06"), at("2026-08-12T00:28"), at("2026-08-12T02:50")),
            entries.map { it.atMillis }
        )
    }

    @Test
    fun `kible saati siradaki vakit olmaz`() =
        assertEquals(6, PrayerSchedule(snapshot()).next(at("2026-08-11T10:00"))!!.next.index)

    @Test
    fun `telefonun saat dilimi sonucu hic etkilemez`() {
        // 1.2.3'teki asıl hata: telefonun dilimi değişince kayıtlı fark
        // bayatlıyor, İkindi alarmı bir saat erkene kuruluyordu.
        val now = at("2026-08-11T14:30")
        for (device in listOf("Europe/Zurich", "UTC", "Asia/Tokyo", "America/Los_Angeles")) {
            TimeZone.setDefault(TimeZone.getTimeZone(device))
            val schedule = PrayerSchedule(snapshot())
            assertEquals(device, at("2026-08-11T17:45"), schedule.nextEventAt(now))
            assertEquals(device, "2026-08-11", schedule.today(now)?.date)
        }
    }

    @Test
    fun `saatlerin degistigi gunlerde vakit duvar saatinde kalir`() {
        for (date in listOf("2026-10-25", "2027-03-28")) {
            val ogle = PrayerSchedule(snapshot(date)).entries(setOf(6)).single()
            assertEquals(at("${date}T13:48"), ogle.atMillis)
        }
    }

    @Test
    fun `turkiye sehri isvicredeki telefonda yil boyu dogru`() {
        // Türkiye saatini değiştirmez; İsviçre değiştirir. Fark 1 ya da 2 saat.
        TimeZone.setDefault(TimeZone.getTimeZone("Europe/Zurich"))
        val istanbul = ZoneId.of("Europe/Istanbul")
        for (date in listOf("2026-07-01", "2026-10-25", "2026-12-28")) {
            val entry = PrayerSchedule(snapshot(date, zone = istanbul)).entries(setOf(6)).single()
            assertEquals(at("${date}T10:48", ZoneId.of("UTC")), entry.atMillis)
        }
    }

    @Test
    fun `bugunun listesi dunku ayni vakti gostermez`() {
        val schedule = PrayerSchedule(snapshot("2026-08-10", "2026-08-11", "2026-08-12"))
        val now = at("2026-08-11T12:01")
        val today = schedule.todayEntries(now)
        assertTrue(today.all { it.atMillis >= at("2026-08-11T00:00") })
        assertTrue(schedule.next(now)!!.next in today)
    }

    @Test
    fun `hicbir vakit gorunmuyorsa geri sayim bes vakitle surer`() =
        assertEquals(
            7, PrayerSchedule(snapshot(visible = emptySet())).next(at("2026-08-11T14:30"))!!.next.index
        )

    @Test
    fun `yalnizca aradaki secili vakitler bildirilir`() {
        val schedule = PrayerSchedule(snapshot(notify = setOf(6, 7, 17)))
        val due = { a: String, b: String ->
            schedule.alertsBetween(at("2026-08-11T$a"), at("2026-08-11T$b")).map { it.index }
        }
        assertEquals(listOf(6), due("13:47", "13:48"))
        assertEquals(emptyList<Int>(), due("13:48", "13:49"))
        assertEquals(emptyList<Int>(), due("11:00", "12:48"))
        assertEquals(listOf(6, 7), due("12:00", "18:00"))
        assertEquals(
            emptyList<Int>(),
            PrayerSchedule(snapshot(notificationsEnabled = false))
                .alertsBetween(at("2026-08-11T12:00"), at("2026-08-11T18:00")).map { it.index }
        )
    }

    @Test
    fun `gecmise ne kadar bakilacagi`() {
        val now = 10_000_000_000L
        val minute = 60_000L
        assertEquals(now, PrayerEngine.announceSince(0, now, false))
        assertEquals(now, PrayerEngine.announceSince(now - minute, now, true))
        assertEquals(now, PrayerEngine.announceSince(now + minute, now, false))
        assertEquals(now - minute, PrayerEngine.announceSince(now - minute, now, false))
        assertEquals(now - 30 * minute, PrayerEngine.announceSince(now - 600 * minute, now, false))
    }

    @Test
    fun `veri bitince siradaki vakit kalmaz`() {
        assertNull(PrayerSchedule(snapshot("2026-08-11")).next(at("2026-08-12T04:00")))
        assertNull(PrayerSchedule(snapshot(*emptyArray<String>())).nextEventAt())
    }

    @Test
    fun `eksik gunler ve azalan veri`() {
        val today = LocalDate.parse("2026-08-11")
        val data = snapshot()
        assertTrue(DailyRefresh.isRunningLow(data, today))
        assertEquals(LocalDate.parse("2026-08-13"), DailyRefresh.missingDates(data, today).first())
        val week = Array(8) { "2026-08-%02d".format(11 + it) }
        assertTrue(!DailyRefresh.isRunningLow(snapshot(*week), today))
        assertTrue(DailyRefresh.isRunningLow(snapshot(*week, zoneKnown = false), today))
        assertTrue(!DailyRefresh.isRunningLow(snapshot(sourceId = "fazilet"), today))
    }

    @Test
    fun `gunluk yenileme saat degisiminde de gece ucte`() {
        val next = AlarmScheduler.nextDailyRun(at("2026-10-24T12:00"), ZURICH)
        assertEquals(at("2026-10-25T03:00"), next)
        assertEquals(at("2026-10-26T03:00"), AlarmScheduler.nextDailyRun(next, ZURICH))
    }

    @Test
    fun `saat metni ayristirilir`() {
        assertEquals(828, PrayerSchedule.minutesOf("13:48"))
        for (bad in listOf("25:00", "1348", "", "-1:30")) assertNull(PrayerSchedule.minutesOf(bad))
    }

    @Test
    fun `gece yarisi da uyanilir, hemen ardindan vakit varsa yalniz vakitte`() {
        val midnight = at("2026-08-12T00:00")
        val minute = 60_000L
        assertEquals(midnight, AlarmScheduler.nextWake(midnight + 28 * minute, midnight))
        assertEquals(midnight + 5 * minute, AlarmScheduler.nextWake(midnight + 5 * minute, midnight))
        assertEquals(midnight - minute, AlarmScheduler.nextWake(midnight - minute, midnight))
        assertNull(AlarmScheduler.nextWake(null, midnight))
    }
}
