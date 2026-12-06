package cc.hafa.drift

import io.hafa.mideakt.ACState
import io.hafa.mideakt.FanSpeed
import io.hafa.mideakt.OperationalMode
import io.hafa.mideakt.SwingMode
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class PendingChangeTest {
    private val reading = ACState(
        powerOn = true,
        targetTemperature = 24.0,
        mode = OperationalMode.COOL,
        fanSpeed = FanSpeed.LOW,
        indoorTemperature = 26.0,
        outdoorTemperature = 30.0,
        swingMode = SwingMode.OFF,
        eco = false,
        turbo = false,
        sleep = false,
        fahrenheit = false,
        purifier = false,
        displayOn = true,
        filterAlert = false,
        freezeProtection = false,
        targetHumidity = null,
    )

    private fun predictFan(shown: ACState, fanSpeed: FanSpeed, nowMillis: Long = 0): PendingChange =
        PendingChange.predict(shown, nowMillis) { state ->
            PredictedSettings(state).also { it.fanSpeed = fanSpeed }.state
        }

    @Test
    fun showsTheChangeOverAnOldReading() {
        val pending = predictFan(reading, FanSpeed.HIGH)
        assertEquals(FanSpeed.HIGH, displayedState(reading, pending)?.fanSpeed)
    }

    @Test
    fun keepsTheReadingsMeasurements() {
        val pending = predictFan(reading, FanSpeed.HIGH)
        val warmer = reading.copy(indoorTemperature = 27.0)
        assertEquals(27.0, displayedState(warmer, pending)?.indoorTemperature)
    }

    @Test
    fun holdsWhileReadingsDisagreeBeforeTheDeadline() {
        val pending = predictFan(reading, FanSpeed.HIGH, nowMillis = 1_000)
        assertFalse(pending.settledBy(reading, nowMillis = 1_000 + PendingChange.SETTLE_MILLIS - 1))
    }

    @Test
    fun settlesOnAConfirmingReading() {
        val pending = predictFan(reading, FanSpeed.HIGH)
        assertTrue(pending.settledBy(reading.copy(fanSpeed = FanSpeed.HIGH), nowMillis = 0))
    }

    @Test
    fun settlesPastTheDeadline() {
        val pending = predictFan(reading, FanSpeed.HIGH, nowMillis = 1_000)
        assertTrue(pending.settledBy(reading, nowMillis = 1_000 + PendingChange.SETTLE_MILLIS))
    }

    @Test
    fun aSecondChangeKeepsTheFirst() {
        val first = PendingChange.predict(reading, 0) { it.copy(powerOn = false) }
        val second = predictFan(displayedState(reading, first)!!, FanSpeed.HIGH)
        val shown = displayedState(reading, second)!!
        assertFalse(shown.powerOn)
        assertEquals(FanSpeed.HIGH, shown.fanSpeed)
    }

    @Test
    fun swingSettlesOnAnySwingingMode() {
        val pending = PendingChange.predict(reading, 0) { it.copy(swingMode = SwingMode.VERTICAL) }
        assertTrue(pending.settledBy(reading.copy(swingMode = SwingMode.BOTH), nowMillis = 0))
    }

    @Test
    fun noReadingShowsNothing() {
        assertNull(displayedState(null, predictFan(reading, FanSpeed.HIGH)))
    }
}
