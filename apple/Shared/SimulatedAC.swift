import Foundation
import MideaKit

/// The AC behind the demo account: it keeps its state in the App Group, where the app and the
/// widgets share it, and never uses the network.
struct SimulatedAC: Sendable {
  /// What setting up the demo account saves.
  static let device = StoredDevice(
    credentials: DeviceCredentials(
      name: "Demo AC", id: 0, ip: "", port: 0, version: 3, token: [], key: [], serialNumber: nil),
    nickname: nil, simulated: true)

  /// Return the AC to how it first appears: turned off, with its filter due for cleaning.
  static func reset() {
    SharedStore.simulatedReading = nil
  }

  private static var initialReading: Snapshot {
    var reading = Snapshot(
      deviceName: device.displayName, powerOn: false, mode: .cool, targetTemperature: 24,
      indoorTemperature: 26, outdoorTemperature: 31)
    reading.filterAlert = true
    return reading
  }

  // ACState has no public initializer, so this parses an all-zero status report instead.
  private static let blankState: ACState = {
    let header: [UInt8] = [0xAA, 28, 0xAC, 0, 0, 0, 0, 0, 0, 3]
    var frame = header + [0xC0] + Array(repeating: 0, count: 16)
    frame.append(0 &- frame.dropFirst().reduce(0, &+))
    return try! ACState.parse(frame: frame)!
  }()

  /// Read the current state.
  func refresh() -> ACState {
    let reading = SharedStore.simulatedReading ?? Self.initialReading
    var state = Self.blankState
    state.powerOn = reading.powerOn
    state.targetTemperature = reading.targetTemperature
    state.indoorTemperature = reading.indoorTemperature
    state.outdoorTemperature = reading.outdoorTemperature
    state.mode = reading.mode
    state.fanSpeed = reading.fanSpeed
    state.eco = reading.eco
    state.turbo = reading.turbo
    state.swingMode = reading.swingOn ? .vertical : .off
    state.displayOn = reading.displayOn
    state.filterAlert = reading.filterAlert
    return state
  }

  /// Apply a change on top of the current state and return the result.
  func apply(_ change: (inout SetState) -> Void) -> ACState {
    var state = refresh()
    var set = SetState(from: state)
    change(&set)
    state.powerOn = set.powerOn
    // The range MideaKit clamps to when it sends to a real AC.
    state.targetTemperature = min(max(set.targetTemperature, 17), 30)
    state.mode = set.mode
    state.fanSpeed = set.fanSpeed
    state.eco = set.eco
    state.turbo = set.turbo
    state.swingMode = set.swingMode
    return save(state)
  }

  /// Turn the display on or off and return the result.
  func setDisplay(_ displayOn: Bool) -> ACState {
    var state = refresh()
    state.displayOn = displayOn
    return save(state)
  }

  private func save(_ state: ACState) -> ACState {
    SharedStore.simulatedReading = Snapshot(
      state: state, deviceName: Self.device.displayName, updated: Date())
    return state
  }
}
