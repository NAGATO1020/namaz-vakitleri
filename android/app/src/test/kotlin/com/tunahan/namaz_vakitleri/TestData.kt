package com.tunahan.namaz_vakitleri

import java.time.LocalDateTime
import java.time.ZoneId

/** 11 Ağustos 2026, Schönberg — turktakvim'den gelen gerçek vakitler. */
val TIMES: List<String?> = listOf(
    "03:59", "04:19", "06:17", "07:11", "12:27", "13:25", "13:48", "17:45",
    "18:49", "20:12", "20:56", "22:00", "22:55", "23:12", "00:28", "01:39",
    "02:50", "11:06"
)

val ZURICH: ZoneId = ZoneId.of("Europe/Zurich")

fun day(date: String) = PrayerStore.Day(date, TIMES, "28 SAFER 1448")

fun snapshot(
    vararg dates: String = arrayOf("2026-08-11", "2026-08-12"),
    visible: Set<Int> = setOf(0, 1, 2, 3, 6, 7, 10, 12, 17),
    notify: Set<Int> = PrayerStore.FARD,
    zone: ZoneId = ZURICH,
    zoneKnown: Boolean = true,
    persistentEnabled: Boolean = true,
    notificationsEnabled: Boolean = true,
    sourceId: String = "turktakvim"
) = PrayerStore.Snapshot(
    cityDisplay = "Schönberg - Fribourg", sourceId = sourceId, cityId = 64814, cityPage = "",
    days = dates.map(::day), visible = visible, notify = notify,
    zone = zone, zoneKnown = zoneKnown, language = "tr",
    persistentEnabled = persistentEnabled, notificationsEnabled = notificationsEnabled,
    namesTr = List(18) { "vakit$it" }, namesEn = List(18) { "prayer$it" }
)

/** "2026-08-11T14:30" — şehrin duvar saati → gerçek ân. */
fun at(local: String, zone: ZoneId = ZURICH): Long =
    LocalDateTime.parse(local).atZone(zone).toInstant().toEpochMilli()
