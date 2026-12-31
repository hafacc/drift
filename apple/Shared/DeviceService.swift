import Foundation
import MideaKit

/// Stateless local operations against the AC, shared by the app and the widget.
/// Each call opens a fresh authenticated connection, unless the AC is simulated.
enum DeviceService {
  static func fetchSnapshot(_ device: StoredDevice) async throws -> Snapshot {
    let state: ACState
    if device.isSimulated {
      state = SimulatedAC().refresh()
    } else {
      state = try await MideaClient.withSession(credentials: device.credentials) { client in
        try await client.refresh()
      }
    }
    return Snapshot(state: state, deviceName: device.displayName, updated: Date())
  }

  /// Refresh current state, apply a change on top of it, and return the result.
  static func apply(
    _ device: StoredDevice, _ change: @escaping @Sendable (inout SetState) -> Void
  ) async throws -> Snapshot {
    let state: ACState
    if device.isSimulated {
      state = SimulatedAC().apply(change)
    } else {
      state = try await MideaClient.withSession(credentials: device.credentials) { client in
        let current = try await client.refresh()
        var set = SetState(from: current)
        change(&set)
        return try await client.apply(set)
      }
    }
    return Snapshot(state: state, deviceName: device.displayName, updated: Date())
  }
}
