# Drift for macOS and iOS

Native SwiftUI apps for local control of the air conditioner: a Mac window app with a
Notification Center widget, and an iPhone app with Home Screen and Lock Screen widgets
and a Control Center power control. All depend on the **MideaKit** Swift package
([`hafacc/MideaKit`](https://github.com/hafacc/MideaKit))
and share the set-up device (credentials + nickname) through a shared **Keychain**
group; the widgets read it and fetch live state themselves.

```
App/           The macOS window app's views
iOSApp/        The iPhone app's views
AppCore/       Both apps' state and first-run setup (DeviceStore, SetupFlow)
Widget/        The macOS widget's views
iOSWidget/     The iOS widgets and Control Center control
WidgetCore/    Both widget extensions' timeline, buttons and intents
Shared/        Code compiled into every target (Keychain, Snapshot, DeviceService)
ci_scripts/    What Xcode Cloud runs after cloning
project.yml    xcodegen spec → Drift.xcodeproj (points at the MideaKit package)
```

One `Drift` target builds both apps and one `DriftWidget` target builds both widget
extensions; `App/` and `Widget/` are compiled only for macOS, `iOSApp/` and `iOSWidget/`
only for iOS, and each platform keeps its own Info.plist and entitlements in its folder.
The two apps share the bundle ID `cc.hafa.Drift`, for a universal purchase.

## First-time setup

1. One-time Xcode component install (only if `xcodebuild` complains about plugins):
   ```
   sudo xcodebuild -runFirstLaunch
   ```
2. Open the project:
   ```
   open apple/Drift.xcodeproj
   ```
3. For the app and widget targets (`Drift`, `DriftWidget`) → *Signing & Capabilities*,
   confirm the **Keychain Sharing** group `cc.hafa.Drift.shared` is present.
   (Keychain sharing works within your team — no paid account needed.) On iOS they
   also share the App Group `group.cc.hafa.Drift`; on macOS they use the
   Team-ID-prefixed form.
4. Select the `Drift` scheme, pick a Mac or an iPhone destination, and Run.

On first run the app shows a **Set Up** screen: it discovers the AC on the LAN
and fetches its key once from Midea's cloud, signing in with the Midea account
the AC was added to. The password is kept only in memory for setup.
The device (credentials + nickname) is stored in the shared Keychain. The widget
reads that and fetches live state itself. Allow the **Local Network** prompt when it appears.

While the iPhone app is in the foreground it holds the AC's only connection, and the
widgets and the power control hand their taps to it; in the background it lets go, and
they connect themselves.

### Multicast on iOS

iOS blocks broadcast sends without the `com.apple.developer.networking.multicast`
entitlement, which has been requested from Apple. Until it's granted, the discovery
broadcast fails and the probes sent to each host on the subnet find the AC. Once Apple
grants it, add `com.apple.developer.networking.multicast` (true) to
`iOSApp/Drift.entitlements` and `iOSWidget/DriftWidget.entitlements`.

## Regenerating the project

`project.yml` is the source of truth. After editing it:
```
cd apple && xcodegen generate
```

## Linting

The `tests` workflow in Xcode Cloud (below) fails on any formatting difference:
```
cd apple && swift format lint --recursive --strict App AppCore Shared Widget WidgetCore iOSApp iOSWidget Tests
```
`swift format --in-place --recursive` with the same folders fixes what it can. The check is in
`ci_scripts/ci_post_clone.sh`, which also fails when `Drift.xcodeproj` isn't what
`project.yml` generates.

## Tests (Xcode Cloud)

GitHub only waits for the results. The tests run in an Xcode Cloud workflow set up in App
Store Connect:

- name `tests`
- start conditions: every pull request change and every change to `main`, with no file
  filter, because a release looks up the result of main's tip whatever it touched
- auto-cancel off for `main`, so that each of its commits gets a result
- two Test actions with scheme `Drift`: platform macOS and platform iOS

`.github/workflows/apple.yml` looks on the exact commit for the checks
`Drift | tests | Test - macOS` and `Drift | tests | Test - iOS`, and fails if either failed
or never ran, so renaming the workflow or an action breaks it.

## Releases (Xcode Cloud)

`Config/Versions.xcconfig` is the project's base configuration and holds
`MARKETING_VERSION` per platform, each shared by that platform's app and widget; keep it
out of `project.yml`'s settings, which would override it.
`.github/workflows/macos-cut.yml` and `ios-cut.yml` (run by hand with patch/minor/major,
or `cut.yml` for every app) wait for the `tests` results of main's tip, bump that
platform's lines, commit and tag `macos-v<version>` or `ios-v<version>`. Xcode Cloud
builds the archive from the tag, so it uses the committed `Drift.xcodeproj`: regenerate and commit it after
every `project.yml` change (the `tests` workflow fails when the two differ).

## App Store listing

`store/` holds the App Store Connect listing for the one universal app: `en-US/` the
fields shared by iPhone and Mac (name, subtitle, URLs), `ios/` and `macos/` each
platform's description and keywords, `review_notes.txt` the App Review
notes, and `screenshots/` the framed screenshots. Nothing uploads them; paste them in.

App Review has no AC, so entering `demo` as the email on the Set Up screen, with any password
or none, opens a simulated one (`Shared/SimulatedAC.swift`) that never uses the network. In
App Store Connect's App Review Information, give the user name `demo` and the password `demo`.

Screenshots: a debug build launched with `-DriftScreenshot cool` (or heat, dry, fan, auto)
shows a fixed reading with no AC; on the Mac, adding `-DriftScreenshotFile YES` writes its
window to standard output as a base64 PNG (`open -n --stdout <file> Drift.app --args …`).
Put raw captures (iPhone at 1206x2622 or 1179x2556; Mac window captures) in `store/captures/iphone` or `store/captures/mac` under the names in
that folder's `captions.txt`, then run `swift tools/framescreenshots.swift iphone` (or
`mac`) from the repository root. The raw captures aren't committed.

## MideaKit on its own

The protocol library is the standalone
[`hafacc/MideaKit`](https://github.com/hafacc/MideaKit) package; clone it to run
its tests or the CLI:

```
cd MideaKit         # a checkout of hafacc/MideaKit
swift test          # protocol unit tests
swift run mideacli  # read/control the AC from the command line
```

Review video: `tools/recorddemo.sh` records the iPhone simulator while a debug build
launched with `-DriftDemo YES` turns the AC on, changes the mode and temperature, and
turns it off.
