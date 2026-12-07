package cc.hafa.drift

import io.hafa.mideakt.ACState
import io.hafa.mideakt.FanSpeed
import io.hafa.mideakt.OperationalMode
import io.hafa.mideakt.SetState
import io.hafa.mideakt.SwingMode

/** The settings a control can change, on either a command or a predicted reading. */
interface ControlSettings {
    /** Whether the unit is powered on. */
    var powerOn: Boolean

    /** Target temperature in °C. */
    var targetTemperature: Double

    /** Operating mode. */
    var mode: OperationalMode

    /** Fan speed. */
    var fanSpeed: FanSpeed

    /** Energy-saving eco mode. */
    var eco: Boolean

    /** Turbo mode. */
    var turbo: Boolean

    /** Which louvers swing. */
    var swingMode: SwingMode
}

/** [ControlSettings] that write through to a command about to be sent. */
class CommandSettings(command: SetState) : ControlSettings {
    override var powerOn by command::powerOn
    override var targetTemperature by command::targetTemperature
    override var mode by command::mode
    override var fanSpeed by command::fanSpeed
    override var eco by command::eco
    override var turbo by command::turbo
    override var swingMode by command::swingMode
}

/** [ControlSettings] that rewrite a reading, to predict what a command will make of it. */
class PredictedSettings(var state: ACState) : ControlSettings {
    override var powerOn
        get() = state.powerOn
        set(value) { state = state.copy(powerOn = value) }
    override var targetTemperature
        get() = state.targetTemperature
        set(value) { state = state.copy(targetTemperature = value) }
    override var mode
        get() = state.mode
        set(value) { state = state.copy(mode = value) }
    override var fanSpeed
        get() = state.fanSpeed
        set(value) { state = state.copy(fanSpeed = value) }
    override var eco
        get() = state.eco
        set(value) { state = state.copy(eco = value) }
    override var turbo
        get() = state.turbo
        set(value) { state = state.copy(turbo = value) }
    override var swingMode
        get() = state.swingMode
        set(value) { state = state.copy(swingMode = value) }
}

/** A change shown on screen before a reading confirms it, held until [deadlineMillis]. */
data class PendingChange(val expected: ACState, val deadlineMillis: Long) {
    /** [reading] with this change's user-settable fields laid over it. */
    fun shownOver(reading: ACState): ACState = reading.copy(
        powerOn = expected.powerOn,
        targetTemperature = expected.targetTemperature,
        mode = expected.mode,
        fanSpeed = expected.fanSpeed,
        eco = expected.eco,
        turbo = expected.turbo,
        swingMode = expected.swingMode,
        displayOn = expected.displayOn,
    )

    /** Whether [reading] ends this change: it agrees on every user-settable field, or came past the deadline. */
    fun settledBy(reading: ACState, nowMillis: Long): Boolean =
        nowMillis >= deadlineMillis || (
            reading.powerOn == expected.powerOn &&
                reading.targetTemperature == expected.targetTemperature &&
                reading.mode == expected.mode &&
                reading.fanSpeed == expected.fanSpeed &&
                reading.eco == expected.eco &&
                reading.turbo == expected.turbo &&
                // The unit may report a different swinging mode than the one sent; on vs. off is what's shown.
                (reading.swingMode != SwingMode.OFF) == (expected.swingMode != SwingMode.OFF) &&
                reading.displayOn == expected.displayOn
            )

    companion object {
        // The unit keeps reporting its pre-change state for a poll or two after a command, so
        // a change outlives readings that disagree with it, but only this long: past that it
        // didn't stick, and the truth beats a stale promise.
        /** How long a change is held while readings disagree with it. */
        const val SETTLE_MILLIS = 10_000L

        /** A change predicted by running [change] over [shown], held from [nowMillis]. */
        fun predict(shown: ACState, nowMillis: Long, change: (ACState) -> ACState): PendingChange =
            PendingChange(change(shown), nowMillis + SETTLE_MILLIS)
    }
}

/** What the controls show: [reading] with [pending] laid over it, or null with no reading. */
fun displayedState(reading: ACState?, pending: PendingChange?): ACState? =
    reading?.let { pending?.shownOver(it) ?: it }
