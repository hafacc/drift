import Foundation
import MideaKit
import Synchronization
import Testing

// Inside SetupRetryTests because its tests clear the same shared store, and its suite is what
// keeps them from running at the same time as these.
extension SetupRetryTests {
  /// How the set-up app retries, and what cancelling a call leaves behind.
  @MainActor
  struct StoreRetries {
    @Test func aChangeWaitsBeforeItsSecondTry() async {
      let harness = await ReachHarness.connected(then: [.refuses, .answers])
      harness.store.setPower(true)
      await eventually("the pause") { harness.clock.pending == 1 }
      #expect(harness.clock.requested == [.seconds(1)])
      #expect(harness.aircon.calls == 2)
      #expect(harness.store.busy)

      harness.clock.release()
      await eventually("the change to land") { harness.store.snapshot?.powerOn == true }
      await eventually("the action to end") { !harness.store.busy }
      #expect(harness.aircon.calls == 3)
      #expect(harness.store.connection == .connected)
      #expect(harness.aircon.searches == 0)
      harness.store.forget()
    }

    @Test func aChangeFollowsTheACToANewAddress() async {
      let harness = await ReachHarness.connected(then: [.refuses, .refuses, .answers])
      harness.aircon.move(to: "192.0.2.9")
      harness.store.setPower(true)
      await eventually("the pause") { harness.clock.pending == 1 }
      harness.clock.release()
      await eventually("the change to land") { harness.store.snapshot?.powerOn == true }
      #expect(harness.aircon.addresses.last == "192.0.2.9")
      #expect(harness.aircon.searches == 1)
      #expect(harness.clock.requested == [.seconds(1)])
      #expect(harness.store.connection == .connected)
      harness.store.forget()
    }

    @Test func aStoppedPollIsNotAFailure() async {
      let harness = ReachHarness([.hangs, .refuses, .answers])
      harness.setUp()
      await eventually("the first poll") { harness.aircon.calls == 1 }
      await harness.store.stopPolling().value
      #expect(harness.aircon.cancelled == 1)
      #expect(harness.aircon.disconnects >= 1)
      #expect(harness.store.connection == .connecting)

      // Counted together with the stopped poll, this failure would show as disconnected.
      harness.store.startPolling()
      await eventually("the second poll") { harness.aircon.calls == 2 }
      await settle()
      #expect(harness.store.connection == .connecting)
      #expect(harness.aircon.searches == 0)

      await harness.store.stopPolling().value
      harness.store.startPolling()
      await eventually("a reading") { harness.store.connection == .connected }
      #expect(harness.store.snapshot != nil)
      #expect(harness.clock.requested.isEmpty)
      harness.store.forget()
    }

    @Test func aCancelledRefreshIsNotRetried() async {
      let harness = await ReachHarness.connected(then: [.hangs, .answers])
      let refresh = Task { await harness.store.refreshNow() }
      await eventually("the refresh") { harness.aircon.calls == 2 }
      refresh.cancel()
      await refresh.value
      #expect(harness.aircon.calls == 2)
      #expect(harness.store.connection == .connected)
      #expect(!harness.store.busy)
      #expect(harness.aircon.searches == 0)

      await harness.store.refreshNow()
      #expect(harness.aircon.calls == 3)
      harness.store.forget()
    }

    @Test func cancellingThePausePreventsTheSecondTry() async {
      let harness = await ReachHarness.connected(then: [.refuses, .answers])
      let refresh = Task { await harness.store.refreshNow() }
      await eventually("the pause") { harness.clock.pending == 1 }
      refresh.cancel()
      await refresh.value
      #expect(harness.aircon.calls == 2)
      #expect(harness.store.connection == .connected)
      #expect(!harness.store.busy)
      #expect(harness.aircon.searches == 0)
      harness.store.forget()
    }

    @Test func aNewerTargetDoesNotCutOffTheOneBeingSent() async {
      let harness = await ReachHarness.connected(then: [.answersSlowly, .answers])
      harness.store.setTemperature(20)
      await eventually("the first target to be sent") { harness.aircon.calls == 2 }
      harness.store.setTemperature(21)
      await eventually("the newer target to land") {
        harness.store.snapshot?.targetTemperature == 21
      }
      #expect(harness.aircon.cancelled == 0)
      #expect(harness.aircon.calls == 3)
      #expect(harness.clock.requested.isEmpty)
      #expect(harness.store.connection == .connected)
      harness.store.forget()
    }
  }
}

/// An AC whose calls behave as told, in order, across every session opened with it.
private final class FakeAC: Sendable {
  enum Behavior { case answers, answersSlowly, refuses, hangs }

  private struct Log {
    var behaviors: [Behavior]
    var newAddress: String?
    var addresses: [String] = []
    var calls = 0
    var cancelled = 0
    var disconnects = 0
    var searches = 0
  }

  private struct Refused: Error {}

  private let log: Mutex<Log>

  init(_ behaviors: [Behavior]) {
    log = Mutex(Log(behaviors: behaviors))
  }

  /// The address of each session opened.
  var addresses: [String] { log.withLock { $0.addresses } }
  var calls: Int { log.withLock { $0.calls } }
  /// Calls that ended because their task was cancelled.
  var cancelled: Int { log.withLock { $0.cancelled } }
  var disconnects: Int { log.withLock { $0.disconnects } }
  var searches: Int { log.withLock { $0.searches } }

  /// Have searches find the AC at `address`.
  func move(to address: String) {
    log.withLock { $0.newAddress = address }
  }

  func open(_ device: StoredDevice) -> any ACSession {
    log.withLock { $0.addresses.append(device.credentials.ip) }
    return FakeSession(aircon: self)
  }

  func relocate(_ device: StoredDevice) -> DeviceCredentials? {
    let known = device.credentials
    return log.withLock { log in
      log.searches += 1
      return log.newAddress.map { address in
        DeviceCredentials(
          name: known.name, id: known.id, ip: address, port: known.port, version: known.version,
          token: known.token, key: known.key, serialNumber: known.serialNumber)
      }
    }
  }

  /// Behave as the next call should; calls past the last one told answer.
  func call() async throws {
    let behavior = log.withLock { log in
      log.calls += 1
      return log.behaviors.isEmpty ? .answers : log.behaviors.removeFirst()
    }
    switch behavior {
    case .answers: break
    case .refuses: throw Refused()
    case .answersSlowly: try await pause(.milliseconds(300))
    case .hangs: try await pause(.seconds(60))
    }
  }

  func disconnect() {
    log.withLock { $0.disconnects += 1 }
  }

  private func pause(_ duration: Duration) async throws {
    do {
      try await Task.sleep(for: duration)
    } catch {
      log.withLock { $0.cancelled += 1 }
      throw error
    }
  }
}

private struct FakeSession: ACSession {
  let aircon: FakeAC

  func refresh() async throws -> ACState {
    try await aircon.call()
    return SimulatedAC().refresh()
  }

  func apply(beep: Bool, _ change: @Sendable @escaping (inout SetState) -> Void) async throws
    -> ACState
  {
    try await aircon.call()
    return SimulatedAC().apply(change)
  }

  func setDisplay(_ displayOn: Bool, beep: Bool, toggle: DisplayToggle) async throws -> ACState {
    try await aircon.call()
    return SimulatedAC().setDisplay(displayOn)
  }

  func disconnect() async {
    aircon.disconnect()
  }
}

/// A store wired to a `FakeAC` and a held clock.
@MainActor
private final class ReachHarness {
  let aircon: FakeAC
  let clock = FakeClock()
  let store: DeviceStore

  init(_ behaviors: [FakeAC.Behavior]) {
    aircon = FakeAC(behaviors)
    store = DeviceStore(
      reachEnvironment: ReachEnvironment(
        makeSession: { [aircon] in aircon.open($0) },
        relocate: { [aircon] in aircon.relocate($0) }, sleep: clock.sleep))
  }

  /// Set up with the demo account, which needs no network, and start polling.
  func setUp() {
    store.cloudAccount = CloudAccount(email: "demo", password: "")
    store.setup()
  }

  /// A store that has read the AC once, whose next calls behave as told.
  static func connected(then behaviors: [FakeAC.Behavior]) async -> ReachHarness {
    let harness = ReachHarness([.answers] + behaviors)
    harness.setUp()
    await eventually("the first reading") { harness.store.connection == .connected }
    return harness
  }
}
