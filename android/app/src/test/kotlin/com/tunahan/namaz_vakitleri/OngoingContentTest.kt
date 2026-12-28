package com.tunahan.namaz_vakitleri

import org.junit.Assert.assertEquals
import org.junit.Assert.assertSame
import org.junit.Test

class OngoingContentTest {

    private val now = at("2026-08-11T14:30")

    @Test
    fun `vakit varsa geri sayim gosterilir`() {
        val content = OngoingContent.decide(snapshot(), now) as OngoingContent.Countdown
        assertEquals(7, content.upcoming.next.index)
    }

    @Test
    fun `kapaliyken ya da veri yokken gizlenir`() {
        assertSame(OngoingContent.Hidden, OngoingContent.decide(snapshot(persistentEnabled = false), now))
        assertSame(OngoingContent.Hidden, OngoingContent.decide(snapshot(*emptyArray<String>()), now))
    }

    @Test
    fun `veri bitince bildirim kaybolmaz yenileme ister`() =
        assertSame(OngoingContent.Stale, OngoingContent.decide(snapshot(), at("2026-08-14T09:00")))
}
