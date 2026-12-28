package com.tunahan.namaz_vakitleri

import java.time.Instant
import java.time.LocalDate
import java.time.LocalTime

/**
 * Takvimdeki "HH:mm" değerlerini **gerçek ânlara** çevirir ve sıradaki vakti bulur.
 *
 * Bütün hesap şehrin IANA saat dilimiyle (ör. `Europe/Zurich`) yapılır; cihazın
 * saat dilimi ve kayıtlı bir "saat farkı" hiçbir yerde kullanılmaz. Eski
 * sürümler şehir ile cihaz arasındaki farkı dakika olarak saklıyordu; saatler
 * değişince fark bayatlıyor, ekrandaki vakit doğru kalırken alarm bir saat
 * erken ya da geç çalıyordu. Yaz saati kuralı ülkeye göre değiştiği için onu
 * bilen tek şey saat diliminin kendisidir.
 *
 * Gün kuralları (Dart'taki `PrayerDay` ile aynı):
 *  - Öğle kendi günündedir. Ondan önceki vakitler saati Öğle'den büyükse bir
 *    önceki geceye, sonrakiler Öğle'den küçükse ertesi güne düşer. Vakitlerin
 *    birbirine göre sırası kuzeyde değişebildiği için kullanılmaz.
 *  - Kıble Sâati (17) zincire girmez, sıradaki vakit olarak seçilmez.
 */
class PrayerSchedule(private val snapshot: PrayerStore.Snapshot) {

    /** Bir vaktin gerçek ânı ve takvimde yazan saati. */
    data class Entry(val index: Int, val atMillis: Long, val time: String)

    /** Sıradaki vakit ve varsa o an içinde bulunulan vakit. */
    data class Upcoming(val next: Entry, val current: Entry?)

    /** Elde bulunan bütün günlerin istenen vakitleri, zaman sırasıyla. */
    fun entries(indices: Set<Int> = snapshot.visible): List<Entry> =
        snapshot.days.flatMap { entriesOf(it, indices) }.sortedBy { it.atMillis }

    /**
     * [now] çevresindeki günler. Elde bir yıllık gün bulunabilir; hepsini her
     * dakika âna çevirmek gereksizdir. Arada boş günler olsa da ileriye doğru
     * eldeki ilk günler alınır.
     */
    private fun entriesNear(from: Long, indices: Set<Int>): List<Entry> {
        val first = snapshot.dateAt(from).minusDays(2).toString()
        return snapshot.days.asSequence().filter { it.date >= first }.take(NEAR_DAYS)
            .flatMap { entriesOf(it, indices) }.sortedBy { it.atMillis }.toList()
    }

    /** Veri yoksa ya da elde gelecek vakit kalmadıysa `null`. */
    fun next(now: Long = System.currentTimeMillis()): Upcoming? {
        // Kullanıcı bütün vakitleri gizlediyse geri sayım beş vakit için sürsün.
        val wanted = (snapshot.visible - PrayerStore.QIBLA_INDEX).ifEmpty { PrayerStore.FARD }
        var current: Entry? = null
        for (entry in entriesNear(now, wanted)) {
            if (entry.atMillis > now) return Upcoming(entry, current)
            current = entry
        }
        return null
    }

    /** Bildirim istenen vakitler. Kıble Sâati namaz vakti değildir. */
    private fun alerts(from: Long): List<Entry> {
        if (!snapshot.notificationsEnabled) return emptyList()
        val wanted = snapshot.notify - PrayerStore.QIBLA_INDEX
        return if (wanted.isEmpty()) emptyList() else entriesNear(from, wanted)
    }

    /** [since] ile [now] arasında girmiş, bildirimi verilecek vakitler. */
    fun alertsBetween(since: Long, now: Long): List<Entry> =
        alerts(since).filter { it.atMillis in (since + 1)..now }

    /** Bir şeyin değişeceği ilk an: sıradaki vakit ya da sıradaki bildirim. */
    fun nextEventAt(now: Long = System.currentTimeMillis()): Long? =
        listOfNotNull(
            next(now)?.next?.atMillis,
            alerts(now).firstOrNull { it.atMillis > now }?.atMillis
        ).minOrNull()

    /** Şehrin takvimine göre bugünün satırı. */
    fun today(now: Long = System.currentTimeMillis()): PrayerStore.Day? {
        val key = snapshot.dateAt(now).toString()
        return snapshot.days.firstOrNull { it.date == key }
            ?: snapshot.days.lastOrNull { it.date <= key }
    }

    /** Bugünün görünen vakitleri — genişletilmiş bildirim ve 4×2 widget için. */
    fun todayEntries(now: Long = System.currentTimeMillis()): List<Entry> =
        today(now)?.let { entriesOf(it, snapshot.visible) }.orEmpty().sortedBy { it.atMillis }

    private fun entriesOf(day: PrayerStore.Day, wanted: Set<Int>): List<Entry> {
        val date = runCatching { LocalDate.parse(day.date) }.getOrNull() ?: return emptyList()
        val out = ArrayList<Entry>(wanted.size)
        val noon = day.times.getOrNull(NOON_INDEX)?.let(::minutesOf) ?: (12 * 60)
        for (index in 0 until PrayerStore.PRAYER_COUNT) {
            val time = day.times.getOrNull(index) ?: continue
            val minutes = minutesOf(time) ?: continue
            if (index !in wanted) continue
            val dayOffset = when {
                index == PrayerStore.QIBLA_INDEX -> 0L
                index < NOON_INDEX -> if (minutes > noon) -1L else 0L
                else -> if (minutes < noon) 1L else 0L
            }
            val at = date.plusDays(dayOffset)
                .atTime(LocalTime.of(minutes / 60, minutes % 60))
                .atZone(snapshot.zone)
                .toInstant().toEpochMilli()
            out.add(Entry(index, at, time))
        }
        return out
    }

    companion object {
        private const val NOON_INDEX = 6
        private const val NEAR_DAYS = 8

        /** "13:48" → 828 */
        fun minutesOf(hhmm: String): Int? {
            if (hhmm.length != 5 || hhmm[2] != ':') return null
            val h = hhmm.substring(0, 2).toIntOrNull() ?: return null
            val m = hhmm.substring(3).toIntOrNull() ?: return null
            return if (h in 0..23 && m in 0..59) h * 60 + m else null
        }
    }
}

/** Verilen ânın şehirdeki takvim günü. */
fun PrayerStore.Snapshot.dateAt(millis: Long): LocalDate =
    Instant.ofEpochMilli(millis).atZone(zone).toLocalDate()
