// Temporary Part A screen: one section per risk, each with a Run button and
// its result text. No styling on purpose; removed in Task 13.

import SwiftUI
import UIKit

@MainActor
final class ProbeState: ObservableObject {
  @Published var model = "Not run"
  @Published var speech = "Not run"
  @Published var alert = "Not run"
  @Published var lockedStart = LockedStartLog.lastResult()
  @Published var renewal = "Not run"
  @Published var memoryMB = AppFacts.availableMemoryMB
  @Published var running: Set<String> = []

  let bundleID = AppFacts.bundleID
  let teamID = AppFacts.teamIDPrefix()
  /// Kept alive while it writes, as the synthesiser stops if released.
  private let speechWriter = SpeechFileWriter()

  var teamText: String {
    if let teamID = teamID { return teamID }
    return "Not readable here. SideStore shows it: Settings > your Apple ID > Team ID."
  }

  func refreshMemory() {
    memoryMB = AppFacts.availableMemoryMB
  }

  func runModel() async {
    await track("model") { self.model = await ModelProbe.run() }
  }

  func runSpeech() async {
    speech = "Listening for \(SpeechProbe.seconds) seconds. Speak now..."
    await track("speech") { self.speech = await SpeechProbe.run() }
  }

  func runSpokenAlert() async {
    await track("alert") { self.alert = await AlertProbe.runSpoken(writer: self.speechWriter) }
  }

  func runDefaultAlert() async {
    await track("alert") { self.alert = await AlertProbe.runDefault() }
  }

  func refreshLockedStart() {
    lockedStart = LockedStartLog.lastResult()
  }

  /// Runs the intent's own code from inside the app, as a foreground baseline.
  func runLockedStartHere() async {
    lockedStart = "Recording 5 seconds..."
    await track("locked") {
      let outcome = await LockedStartLog.recordFiveSeconds()
      LockedStartLog.save(foreground: true, outcome: outcome)
      self.lockedStart = LockedStartLog.lastResult()
    }
  }

  func writeRenewalMarker() async {
    await track("renewal") { self.renewal = await RenewalProbe.write() }
  }

  func checkRenewal() async {
    await track("renewal") { self.renewal = await RenewalProbe.status() }
  }

  func isRunning(_ key: String) -> Bool { running.contains(key) }

  private func track(_ key: String, _ work: @MainActor () async -> Void) async {
    running.insert(key)
    await work()
    running.remove(key)
    refreshMemory()
  }

  var allResults: String {
    """
    Jarvis probe results
    Bundle ID: \(bundleID)
    Team ID: \(teamText)
    Available memory: \(memoryMB) MB

    [Model]
    \(model)

    [Speech]
    \(speech)

    [Spoken alert]
    \(alert)

    [Locked start]
    \(lockedStart)

    [Renewal marker]
    \(renewal)
    """
  }
}

struct ProbeScreen: View {
  /// Set when Wearables.configure() failed at launch.
  var configureError: String?
  @ObservedObject var metaStart: MetaStart
  @StateObject private var state = ProbeState()
  @StateObject private var inputsProbe = InputsProbe()
  @StateObject private var gujarati = GujaratiProbe()
  @StateObject private var onPhone = OnPhoneTest()

  var body: some View {
    NavigationStack {
      List {
        Section("App") {
          Text("Bundle ID: \(state.bundleID)")
          Text("Team ID: \(state.teamText)")
          Text("Available memory: \(state.memoryMB) MB")
          if let configureError = configureError {
            Text(configureError).foregroundStyle(.red)
          }
        }

        OnPhoneTestSection(test: onPhone)

        Section("Gujarati") {
          Button("1. Check this iPhone") { Task { await gujarati.checkSupport() } }
            .disabled(gujarati.busy)
          result(gujarati.support)
          Button("2. Listen (8 s)") { Task { await gujarati.listen() } }
            .disabled(gujarati.busy)
          result(gujarati.heard)
          Button("3. Speak Gujarati") { gujarati.speak() }
            .disabled(gujarati.busy)
          result(gujarati.voice)
        }

        Section("Hey Meta") {
          Button("Register with Meta AI") { metaStart.register() }
          result("State: \(metaStart.state)\nLast \"Hey Meta, start Jarvis\": \(metaStart.lastInvocation)\nLast error: \(metaStart.lastError)")
        }

        Section("Glasses touch") {
          Button(inputsProbe.running ? "Stop" : "Start listening for touches") {
            if inputsProbe.running { inputsProbe.stop() } else { inputsProbe.start() }
          }
          result(inputsProbe.log)
        }

        Section("Model") {
          runButton("Run", key: "model") { await state.runModel() }
          result(state.model)
        }

        Section("Speech") {
          runButton("Run (8 s)", key: "speech") { await state.runSpeech() }
          result(state.speech)
        }

        Section("Spoken alert") {
          runButton("Run: spoken sound", key: "alert") { await state.runSpokenAlert() }
          runButton("Run: default sound", key: "alert") { await state.runDefaultAlert() }
          result(state.alert)
        }

        Section("Locked start") {
          Button("Refresh last result") { state.refreshLockedStart() }
          runButton("Record 5 s here", key: "locked") { await state.runLockedStartHere() }
          result(state.lockedStart)
        }

        Section("Renewal marker") {
          runButton("Write marker + 8-day alert", key: "renewal") { await state.writeRenewalMarker() }
          runButton("Check", key: "renewal") { await state.checkRenewal() }
          result(state.renewal)
        }

        Section {
          Button("Copy results") {
            UIPasteboard.general.string = state.allResults
              + "\n\n[New voice test]\n\(onPhone.report)"
              + "\n\n[Gujarati]\n\(gujarati.report)"
              + "\n\n[Glasses touch]\n\(inputsProbe.log)"
              + "\n\n[Hey Meta]\nState: \(metaStart.state)\nLast invocation: \(metaStart.lastInvocation)\nLast error: \(metaStart.lastError)"
          }
        }
      }
      .navigationTitle("Jarvis probes")
    }
    .onAppear {
      state.refreshMemory()
      state.refreshLockedStart()
    }
  }

  private func runButton(_ title: String, key: String, action: @escaping () async -> Void) -> some View {
    Button(state.isRunning(key) ? "Running..." : title) {
      Task { await action() }
    }
    .disabled(state.isRunning(key))
  }

  private func result(_ text: String) -> some View {
    Text(text)
      .font(.footnote.monospaced())
      .textSelection(.enabled)
  }
}
