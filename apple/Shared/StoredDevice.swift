import Foundation
import MideaKit

/// What we persist about a set-up device: its credentials plus an optional
/// user-chosen nickname. Stored in the shared Keychain so the widget sees it too.
struct StoredDevice: Codable {
  var credentials: DeviceCredentials
  var nickname: String?
  /// `true` for the demo account's AC; `nil` for a real one, as in data saved before this
  /// field existed.
  var simulated: Bool?

  /// Whether this is the demo account's AC, which must never be looked for on the network.
  var isSimulated: Bool { simulated == true }

  var displayName: String {
    if let nickname, !nickname.isEmpty { return nickname }
    return credentials.name
  }
}
