import Foundation
import MideaKit
import Testing

/// Recognizing the demo account, and reading devices saved before it existed.
struct DemoAccountFormatTests {
  @Test(arguments: ["demo", "Demo", "DEMO", "  demo ", "demo\n"], ["", "demo", "anything"])
  func recognizesTheAccount(email: String, password: String) {
    let account = CloudAccount(email: email, password: password)
    #expect(account.isDemo)
    #expect(account.isComplete)
  }

  @Test(arguments: ["", "demo@example.com", "demos", "de mo", "demo1", "a demo"])
  func leavesOtherAccountsAlone(email: String) {
    #expect(!CloudAccount(email: email, password: "demo").isDemo)
    #expect(!CloudAccount(email: email, password: "").isComplete)
  }

  @Test func devicesSavedByEarlierVersionsAreReal() throws {
    let saved = """
      {"nickname":"Bedroom","credentials":{"name":"net_ac_1","id":42,"ip":"192.0.2.7",\
      "port":6444,"version":3,"token":"00ff","key":"0102","serialNumber":"SN"}}
      """
    let device = try JSONDecoder().decode(StoredDevice.self, from: Data(saved.utf8))
    #expect(!device.isSimulated)
    #expect(device.displayName == "Bedroom")
    #expect(device.credentials.id == 42)
    #expect(device.credentials.token == [0x00, 0xFF])
    // Real devices are still saved the way earlier versions read them.
    let resaved = String(decoding: try JSONEncoder().encode(device), as: UTF8.self)
    #expect(!resaved.contains("simulated"))
  }

  @Test func simulatedDeviceSurvivesSaving() throws {
    let data = try JSONEncoder().encode(SimulatedAC.device)
    #expect(try JSONDecoder().decode(StoredDevice.self, from: data).isSimulated)
  }
}

// Inside SetupRetryTests because its tests clear the same shared store, and its suite is what
// keeps them from running at the same time as these.
extension SetupRetryTests {
  @MainActor
  struct DemoAccount {
    /// Enter the demo account, press Set Up, and wait for the first reading.
    private func setUpDemo(password: String = "") async -> Harness {
      let harness = Harness()
      harness.store.cloudAccount = CloudAccount(email: "demo", password: password)
      harness.store.setup()
      #expect(!harness.store.needsSetup)
      await eventually("the first reading") {
        harness.store.snapshot != nil && harness.store.connection == .connected
      }
      return harness
    }

    @Test(arguments: ["", "demo"])
    func opensATurnedOffACWithoutTheNetwork(password: String) async {
      let harness = await setUpDemo(password: password)
      #expect(harness.network.calls.isEmpty)
      #expect(harness.clock.requested.isEmpty)
      #expect(harness.takePhases() == ["idle"])
      #expect(harness.store.cloudAccount.email.isEmpty)
      let shown = harness.store.snapshot
      #expect(shown?.powerOn == false)
      #expect(shown?.mode == .cool)
      #expect(shown?.targetTemperature == 24)
      #expect(shown?.indoorTemperature == 26)
      #expect(shown?.outdoorTemperature == 31)
      #expect(shown?.filterAlert == true)
      harness.store.forget()
    }

    @Test func anotherAccountStillSearches() async {
      let harness = Harness()
      harness.network.update { $0.keys = .missing }
      harness.store.cloudAccount = CloudAccount(email: "demo@example.com", password: "demo")
      harness.store.setup()
      await eventually("setup to fail") { harness.store.setupPhase.failure != nil }
      #expect(
        harness.network.calls == [
          .discover, .login(email: "demo@example.com", password: "demo"), .credentials,
        ])
      #expect(harness.store.needsSetup)
      harness.store.forget()
    }

    @Test func typedDuringAPauseIsNeverSentToMidea() async {
      let harness = Harness()
      harness.network.update { $0.login = .unreachable }
      harness.store.setup()
      #expect(await harness.pause(1) == .seconds(5))
      _ = harness.takeCalls()
      harness.store.cloudAccount = CloudAccount(email: "demo", password: "")
      harness.clock.release()
      await eventually("setup to finish") { !harness.store.needsSetup }
      #expect(harness.takeCalls().isEmpty)
      harness.store.forget()
    }

    @Test func everyChangeSticks() async {
      let harness = await setUpDemo()
      let store = harness.store
      let changes: [(String, @MainActor () -> Void, (Snapshot) -> Bool)] = [
        ("target", { store.setTemperature(21) }, { $0.targetTemperature == 21 }),
        ("mode", { store.setMode(.dry) }, { $0.mode == .dry }),
        ("fan", { store.apply { $0.fanSpeed = .high } }, { $0.fanSpeed == .high }),
        ("eco", { store.apply { $0.eco = true } }, { $0.eco }),
        ("turbo", { store.apply { $0.turbo = true } }, { $0.turbo }),
        ("swing", { store.apply { $0.swingMode = .vertical } }, { $0.swingOn }),
        ("display", { store.toggleDisplay() }, { !$0.displayOn }),
        ("power", { store.setPower(false) }, { !$0.powerOn }),
      ]
      for (name, change, landed) in changes {
        #expect(store.snapshot.map(landed) == false, "\(name) before the change")
        change()
        // The target is sent only after a pause.
        try? await Task.sleep(for: .milliseconds(700))
      }
      await store.refreshNow()
      let reread = Snapshot(state: SimulatedAC().refresh(), deviceName: "", updated: Date())
      for (name, _, landed) in changes {
        #expect(store.snapshot.map(landed) == true, "\(name) in the app")
        #expect(landed(reread), "\(name) in the AC")
      }
      #expect(harness.network.calls.isEmpty)

      store.setNickname("Study")
      #expect(store.deviceName == "Study")
      store.forget()
    }

    @Test func widgetsAndAppShareTheState() async throws {
      let harness = await setUpDemo()
      let applied = try await DeviceService.apply(SimulatedAC.device) { set in
        WidgetCommand.setMode(OperationalMode.fanOnly.rawValue).apply(to: &set)
      }
      #expect(applied.mode == .fanOnly)
      await harness.store.refreshNow()
      #expect(harness.store.snapshot?.mode == .fanOnly)
      #expect(harness.store.snapshot?.powerOn == true)

      harness.store.setPower(false)
      await eventually("power to land") { harness.store.snapshot?.powerOn == false }
      #expect(try await DeviceService.fetchSnapshot(SimulatedAC.device).powerOn == false)
      harness.store.forget()
    }

    @Test func targetStaysInTheRange() {
      SimulatedAC.reset()
      #expect(SimulatedAC().apply { $0.targetTemperature = 40 }.targetTemperature == 30)
      #expect(SimulatedAC().apply { $0.targetTemperature = 10 }.targetTemperature == 17)
      SimulatedAC.reset()
    }

    @Test func isNeverSearchedFor() async {
      let start = ContinuousClock.now
      #expect(await DeviceSearch.relocate(SimulatedAC.device) == nil)
      // A search would listen for four seconds.
      #expect(ContinuousClock.now - start < .seconds(1))
    }

    @Test func forgetClearsIt() async {
      let harness = await setUpDemo()
      harness.store.setMode(.dry)
      await eventually("the mode to land") { harness.store.snapshot?.mode == .dry }
      #expect(SharedStore.simulatedReading != nil)

      harness.store.forget()
      #expect(harness.store.needsSetup)
      #expect(harness.store.snapshot == nil)
      #expect(SharedStore.simulatedReading == nil)
      #expect(SharedStore.loadSnapshot() == nil)
      #expect(SharedStore.loadDevice() == nil)

      let again = await setUpDemo()
      #expect(again.store.snapshot?.mode == .cool)
      #expect(again.store.snapshot?.powerOn == false)
      again.store.forget()
    }
  }
}
