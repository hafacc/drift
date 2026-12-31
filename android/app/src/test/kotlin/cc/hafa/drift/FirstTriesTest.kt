package cc.hafa.drift

import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.delay
import kotlinx.coroutines.test.currentTime
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** When the first tries at reaching the AC run, on a virtual clock. */
@OptIn(ExperimentalCoroutinesApi::class)
class FirstTriesTest {
    @Test
    fun `a refusing AC is tried again after one second, then two`() = runTest {
        val triedAt = mutableListOf<Long>()
        val result = firstTries<String>(earlySearch = null) { triedAt += currentTime; null }
        assertNull(result)
        assertEquals(listOf(0L, 1_000L, 3_000L), triedAt)
    }

    @Test
    fun `an early search still leaves a busy AC several spaced tries within the widget's limit`() = runTest {
        val triedAt = mutableListOf<Long>()
        val search = suspend { delay(DeviceManager.EARLY_SEARCH_MS.toLong()) }
        firstTries<String>(search) { triedAt += currentTime; null }
        assertEquals(listOf(0L, 2_000L, 3_000L, 5_000L), triedAt)
    }

    @Test
    fun `an AC at a new address is reached with time left for a cold connection`() = runTest {
        var address = "old"
        val search = suspend { delay(DeviceManager.EARLY_SEARCH_MS.toLong()); address = "new" }
        var lastTryAt = 0L
        val result = firstTries(search) {
            lastTryAt = currentTime
            if (address == "new") address else { delay(DeviceManager.CONNECT_TIMEOUT_MS.toLong()); null }
        }
        assertEquals("new", result)
        assertEquals(4_500L, lastTryAt)
    }

    @Test
    fun `a first answer runs no search`() = runTest {
        var searches = 0
        assertEquals("on", firstTries(suspend { searches += 1 }) { "on" })
        assertEquals(0, searches)
    }
}
