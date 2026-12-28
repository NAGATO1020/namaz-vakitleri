package com.tunahan.namaz_vakitleri

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

/** Geri sayım eksiye düşmesin: vakit alarmı kaybolsa da yenileme sürer. */
class CountdownGuardTest {

    private val minute = 60_000L
    private val now = 1_798_473_000_000L

    @Test
    fun `vakit yaklasinca yedek alarm vaktin ardina kurulur, iptal edilmez`() {
        val event = now + 7 * minute
        assertEquals(event + minute, AlarmScheduler.heartbeatAt(event, now))
    }

    @Test
    fun `vakit uzaksa ya da yoksa on bes dakikada bir`() {
        assertEquals(now + 15 * minute, AlarmScheduler.heartbeatAt(now + 90 * minute, now))
        assertEquals(now + 15 * minute, AlarmScheduler.heartbeatAt(null, now))
    }

    @Test
    fun `hedef gectiyse yenilenir`() {
        assertTrue(OngoingNotification.hasPassed(now, now))
        assertTrue(OngoingNotification.hasPassed(now - 1, now))
        assertFalse(OngoingNotification.hasPassed(now + 1, now))
        assertFalse(OngoingNotification.hasPassed(0L, now))
    }

    @Test
    fun `sistemin kaldirma suresi vakitten once dolmaz`() {
        assertTrue(OngoingNotification.timeoutFor(now + minute, now) > minute)
        assertTrue(OngoingNotification.timeoutFor(now - minute, now) > 0)
    }
}
