import Foundation
import MideaKit
import Synchronization
import Testing

/// How a widget tries, searches and tries again within its budget.
struct WidgetReachTests {
  private let saved = device(at: "192.0.2.1")
  private let moved = device(at: "192.0.2.2")

  @Test func triesABusyACAgainAfterAPause() async throws {
    let attempts = Attempts([.refuses, .answers])
    let locations = Locations(finding: saved)
    let result = try await quickReach(locations).run(saved, deadline: Date() + 5, attempts.next)
    #expect(result == "192.0.2.1")
    #expect(attempts.addresses == ["192.0.2.1", "192.0.2.1"])
    #expect(locations.searches == 1)
    // The search returned at once, so only the pause kept the tries apart.
    #expect(attempts.starts[1].timeIntervalSince(attempts.starts[0]) >= 0.1)
  }

  @Test func followsAnACThatMoved() async throws {
    let attempts = Attempts([.hangs, .answers])
    let locations = Locations(finding: moved)
    let result = try await quickReach(locations).run(saved, deadline: Date() + 5, attempts.next)
    #expect(result == "192.0.2.2")
    #expect(attempts.addresses == ["192.0.2.1", "192.0.2.2"])
    #expect(attempts.cancelled == 1)
  }

  @Test func givesUpAtTheDeadline() async {
    let attempts = Attempts([.hangs, .hangs])
    let start = Date()
    await #expect(throws: WidgetFetchTimeout.self) {
      try await quickReach(Locations(finding: saved)).run(
        saved, deadline: start + 1, attempts.next)
    }
    let taken = Date().timeIntervalSince(start)
    #expect(taken >= 0.9)
    #expect(taken < 3)
    #expect(attempts.addresses.count == 2)
    #expect(attempts.cancelled == 2)
  }

  @Test func onlySearchesWhenTooLittleTimeIsLeft() async {
    let attempts = Attempts([.refuses, .answers])
    let locations = Locations(finding: moved)
    var reach = quickReach(locations)
    reach.minimumRetrySeconds = 10
    await #expect(throws: Refused.self) {
      try await reach.run(saved, deadline: Date() + 5, attempts.next)
    }
    #expect(locations.searches == 1)
    #expect(attempts.addresses.count == 1)
  }

  @Test func leavesAForgottenACAlone() async {
    let attempts = Attempts([.refuses, .answers])
    await #expect(throws: Refused.self) {
      try await quickReach(Locations(finding: nil)).run(
        saved, deadline: Date() + 5, attempts.next)
    }
    #expect(attempts.addresses.count == 1)
  }

  @Test func cancellingATryEndsIt() async {
    let attempts = Attempts([.hangs, .answers])
    let locations = Locations(finding: saved)
    var reach = quickReach(locations)
    reach.firstTrySeconds = 60
    let run = Task { [reach, saved] in
      try await reach.run(saved, deadline: Date() + 60, attempts.next)
    }
    await untilTrue { attempts.addresses.count == 1 }
    run.cancel()
    await #expect(throws: CancellationError.self) { try await run.value }
    #expect(attempts.cancelled == 1)
    #expect(attempts.addresses.count == 1)
    #expect(locations.searches == 0)
  }

  @Test func cancellingTheSearchPreventsAnotherTry() async {
    let attempts = Attempts([.refuses, .answers])
    let locations = Locations(finding: saved, listeningFor: .seconds(60))
    let run = Task { [saved] in
      try await quickReach(locations).run(saved, deadline: Date() + 60, attempts.next)
    }
    await untilTrue { locations.searches == 1 }
    run.cancel()
    await #expect(throws: CancellationError.self) { try await run.value }
    #expect(attempts.addresses.count == 1)
  }

  @Test func theBudgetFitsEveryStep() {
    let reach = WidgetReach()
    #expect(reach.searchSeconds >= reach.retryDelay)
    #expect(
      reach.firstTrySeconds + reach.searchSeconds + reach.minimumRetrySeconds
        <= ACProvider.fetchBudget)
  }

  @Test func timeoutCancelsTheOperationBeforeReturning() async {
    let attempts = Attempts([.hangs])
    await #expect(throws: WidgetFetchTimeout.self) {
      try await withTimeout(seconds: 0.05) { [saved] in try await attempts.next(saved) }
    }
    #expect(attempts.cancelled == 1)
  }

  @Test func timeoutPassesOnTheResult() async throws {
    let start = Date()
    #expect(try await withTimeout(seconds: 60) { 7 } == 7)
    #expect(Date().timeIntervalSince(start) < 5)
  }
}

private struct Refused: Error {}

/// Tries that behave as told, in order, noting where and when each ran.
private final class Attempts: Sendable {
  enum Behavior { case answers, refuses, hangs }

  private struct Log {
    var behaviors: [Behavior]
    var addresses: [String] = []
    var starts: [Date] = []
    var cancelled = 0
  }

  private let log: Mutex<Log>

  init(_ behaviors: [Behavior]) {
    log = Mutex(Log(behaviors: behaviors))
  }

  var addresses: [String] { log.withLock { $0.addresses } }
  var starts: [Date] { log.withLock { $0.starts } }
  var cancelled: Int { log.withLock { $0.cancelled } }

  /// Run the next try, returning the address it reached.
  @Sendable func next(_ device: StoredDevice) async throws -> String {
    let behavior = log.withLock { log in
      log.addresses.append(device.credentials.ip)
      log.starts.append(Date())
      return log.behaviors.removeFirst()
    }
    switch behavior {
    case .answers: break
    case .refuses: throw Refused()
    case .hangs:
      do {
        try await Task.sleep(for: .seconds(60))
      } catch {
        log.withLock { $0.cancelled += 1 }
        throw error
      }
    }
    return device.credentials.ip
  }
}

/// A search with a set outcome, counting how often it ran.
private final class Locations: Sendable {
  private let found: StoredDevice?
  private let listening: Duration
  private let count = Mutex(0)

  init(finding found: StoredDevice?, listeningFor listening: Duration = .zero) {
    self.found = found
    self.listening = listening
  }

  var searches: Int { count.withLock { $0 } }

  /// Listen, ending early without an error when cancelled, as the real search does.
  func search() async -> StoredDevice? {
    count.withLock { $0 += 1 }
    try? await Task.sleep(for: listening)
    return found
  }
}

/// A reach with every step shortened, searching with `locations`.
private func quickReach(_ locations: Locations) -> WidgetReach {
  WidgetReach(
    firstTrySeconds: 0.2, searchSeconds: 0.2, minimumSearchSeconds: 0.05, retryDelay: 0.1,
    minimumRetrySeconds: 0.1, locate: { _, _ in await locations.search() })
}

private func device(at address: String) -> StoredDevice {
  StoredDevice(
    credentials: DeviceCredentials(
      name: "Test AC", id: 42, ip: address, port: 6444, version: 3, token: [], key: [],
      serialNumber: nil),
    nickname: nil)
}

/// Wait up to a few seconds for `condition` to hold, failing the test if it doesn't.
private func untilTrue(_ condition: @Sendable () -> Bool) async {
  #expect(await waitUntil(timeout: 5, checkingEvery: 0.001, condition))
}
