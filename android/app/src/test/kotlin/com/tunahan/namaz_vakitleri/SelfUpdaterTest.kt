package com.tunahan.namaz_vakitleri

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class SelfUpdaterTest {

    private val sha = "9D7C7DF1ABA7EFE541E5C76171AF5604396C945CFD09AFC208496D94003A87CF"

    @Test
    fun `surumler sayi olarak karsilastirilir`() {
        assertTrue(SelfUpdater.compareVersions("1.10.0", "1.9.9") > 0)
        assertTrue(SelfUpdater.compareVersions("2.0.0", "1.2.3") > 0)
        assertTrue(SelfUpdater.compareVersions("1.1.0", "1.2.0") < 0)
        assertEquals(0, SelfUpdater.compareVersions("1.2", "1.2.0"))
    }

    private fun manifest(sha: String = this.sha) =
        """{"versionCode":2007,"versionName":"2.0.1","apkUrl":"https://a/64.apk","notes":"n",
           "apks":{"arm64-v8a":{"url":"https://a/64.apk","sha256":"$sha"},
                   "armeabi-v7a":{"url":"https://a/32.apk","sha256":"$sha"}}}"""

    @Test
    fun `telefonun islemcisine uyan dosya secilir`() {
        val new = SelfUpdater.parse(manifest(), listOf("arm64-v8a", "armeabi-v7a"))!!
        assertEquals("https://a/64.apk", new.url)
        assertEquals(sha.lowercase(), new.sha256)
        assertEquals("https://a/32.apk", SelfUpdater.parse(manifest(), listOf("armeabi-v7a"))!!.url)
        assertNull(SelfUpdater.parse(manifest(), listOf("x86")))
    }

    @Test
    fun `ozeti olmayan ya da bozuk duyuru reddedilir`() {
        val abis = listOf("arm64-v8a")
        assertNull(SelfUpdater.parse(manifest(sha = ""), abis))
        assertNull(SelfUpdater.parse("""{"versionName":"1.2.3","apkUrl":"https://a/b.apk"}""", abis))
        assertNull(SelfUpdater.parse("<html>404</html>", abis))
    }
}
