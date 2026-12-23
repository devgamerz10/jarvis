// Status: is each part working (glasses, voice start, Action Button, speech
// and model, alerts), the two settings, and the temporary test screen.

import SwiftUI
import UIKit

struct StatusScreen: View {
  @ObservedObject var notifier: Notifier
  @ObservedObject var listener: Listener
  @ObservedObject var metaStart: MetaStart
  @ObservedObject var button: GlassesButton

  @AppStorage("speakBack") private var speakBack = true
  @ObservedObject private var gujaratiPack = GujaratiPack.shared
  @StateObject private var offline = OfflineStatus()
  @ObservedObject private var brain = Brain.shared
  @AppStorage(NeuralVoice.enabledKey) private var naturalVoice = true
  @AppStorage(NeuralVoice.voiceKey) private var voiceIndex = NeuralVoice.defaultVoice
  @AppStorage(ArjunVoice.enabledKey) private var arjunVoice = true
  @AppStorage("meetingLead") private var meetingLead = 10
  @AppStorage("morningBrief") private var morningBrief = true
  @Environment(\.openURL) private var openURL
  @State private var showProbe = false
  @State private var showFixes = false
  @State private var teaching = false
  @State private var forgetting = false
  @ObservedObject private var ownerVoice = OwnerVoiceStore.shared
  @ObservedObject private var wordFixes = WordFixStore.shared
  @ObservedObject private var wakeWord = AppRuntime.shared.wakeWord

  private static let leadChoices = [5, 10, 15, 30]

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Theme.Space.x16) {
        header
        MascotLine(mood: mood, text: problems.first ?? "Everything is working.")
        partsCard
        settingsCard
        supportSection
        Text("Jarvis \(version), your data stays on this phone")
          .textRole(.meta)
          .foregroundStyle(Theme.muted)
          .frame(maxWidth: .infinity)
          .multilineTextAlignment(.center)
          .padding(.top, Theme.Space.x8)
      }
      .padding(.horizontal, Theme.Space.gutter)
      .padding(.top, Theme.Space.x12)
      .padding(.bottom, Theme.Space.x20)
    }
    .background(Backdrop(layout: .status))
    .sheet(isPresented: $showFixes) { WordFixesScreen() }
    .fullScreenCover(isPresented: $teaching) { TeachVoiceScreen() }
    .alert("Delete your voice?", isPresented: $forgetting) {
      Button("Delete", role: .destructive) { ownerVoice.forget() }
      Button("Cancel", role: .cancel) {}
    } message: {
      Text("New meetings will not know which words are yours. Saved meetings stay as they are.")
    }
    .sheet(isPresented: $showProbe) {
      // Its tests use the microphone in their own way.
      ProbeScreen(configureError: GlassesToolkit.shared.configureError, metaStart: metaStart)
        .onAppear { wakeWord.isPaused = true }
        .onDisappear { wakeWord.isPaused = false }
    }
  }

  // MARK: Pieces

  private var header: some View {
    HStack(alignment: .center) {
      Text("Status")
        .textRole(.title)
        .foregroundStyle(Theme.text)
        .accessibilityAddTraits(.isHeader)
      Spacer(minLength: Theme.Space.x8)
      GlassChip(text: problems.isEmpty ? "All working" : "\(problems.count) to check")
    }
  }

  private var partsCard: some View {
    VStack(spacing: 0) {
      StatusRow(
        title: "Glasses",
        detail: listener.inputName.isEmpty ? "No microphone open yet" : listener.inputName,
        value: listener.isBluetooth ? "Connected" : "Not connected",
        tone: listener.isBluetooth ? .good : .warning,
        first: true)
      SettingRow(title: "Glasses button starts Jarvis", detail: buttonDetail) {
        Toggle("Glasses button starts Jarvis", isOn: Binding(get: { button.isOn }, set: { button.setOn($0) }))
          .labelsHidden()
          .tint(Theme.accent)
      }
      SettingRow(title: "Say \u{201C}Hey Jarvis\u{201D}", detail: wakeWord.detail) {
        Toggle("Say Hey Jarvis", isOn: Binding(get: { wakeWord.isOn }, set: { wakeWord.setOn($0) }))
          .labelsHidden()
          .tint(Theme.accent)
      }
      StatusRow(
        title: "Action Button",
        detail: "Settings, Action Button, Shortcut, then \u{201C}Talk to Jarvis\u{201D}",
        value: "Backup",
        tone: .plain)
      StatusRow(
        title: "Speech and understanding",
        detail: "Runs on this iPhone, nothing is sent out",
        value: Understander.isAvailable ? "Ready" : "Model off",
        tone: Understander.isAvailable ? .good : .warning)
      Button { fixAlerts() } label: {
        StatusRow(
          title: "Alerts",
          detail: alertDetail,
          value: notifier.allowed ? "Allowed" : "Turn on",
          tone: notifier.allowed ? (notifier.dropped > 0 ? .warning : .good) : .action)
      }
      .buttonStyle(PressStyle())
      .disabled(notifier.allowed)
      // ProbeScreen has its own NavigationStack, so it opens as a sheet rather
      // than being pushed into a second stack.
      Button { showProbe = true } label: {
        StatusRow(
          title: "Developer checks", detail: "Tests for the microphone, speech and Gujarati",
          value: "Open", tone: .action)
      }
      .buttonStyle(PressStyle())
    }
    .padding(.vertical, Theme.Space.x4)
    .padding(.horizontal, Theme.Space.x18)
    .glassPanel()
  }

  private var settingsCard: some View {
    VStack(spacing: 0) {
      Button { showFixes = true } label: {
        StatusRow(
          title: "Words you corrected", detail: "Put right in every command and meeting",
          value: wordFixes.fixes.isEmpty ? "None yet" : "\(wordFixes.fixes.count)", tone: .action, first: true)
      }
      .buttonStyle(PressStyle())
      SettingRow(title: "Speak back what was saved", detail: "So a wrong time is caught at once") {
        Toggle("Speak back what was saved", isOn: $speakBack)
          .labelsHidden()
          .tint(Theme.accent)
      }
      SettingRow(title: "Natural voice", detail: "A neural voice made on this iPhone") {
        Toggle("Natural voice", isOn: $naturalVoice)
          .labelsHidden()
          .tint(Theme.accent)
          .onChange(of: naturalVoice) { _, on in if on { NeuralVoice.shared.prepare() } }
      }
      if naturalVoice {
        // Its own layout: a menu's label wraps badly inside the narrow control column.
        HStack(spacing: Theme.Space.x12) {
          Menu {
            ForEach(NeuralVoice.voices.indices, id: \.self) { index in
              Button(NeuralVoice.voices[index]) { voiceIndex = index }
            }
          } label: {
            HStack(spacing: Theme.Space.x8) {
              VStack(alignment: .leading, spacing: Theme.Space.x4) {
                Text("Voice")
                  .textRole(.rowTitle)
                  .foregroundStyle(Theme.text)
                Text(verbatim: NeuralVoice.voices[voiceIndex])
                  .textRole(.meta)
                  .foregroundStyle(Theme.muted)
                  .lineLimit(1)
              }
              Image(systemName: "chevron.up.chevron.down")
                .font(.system(size: Theme.Size.controlIcon - 4, weight: .semibold))
                .foregroundStyle(Theme.muted)
                .accessibilityHidden(true)
              Spacer(minLength: 0)
            }
            .frame(minHeight: Theme.Size.touch)
            .contentShape(Rectangle())
          }
          .accessibilityLabel("Voice, \(NeuralVoice.voices[voiceIndex])")
          Button {
            Task {
              await AppRuntime.shared.speaker.say(
                "Good evening. I am Jarvis. Your next meeting is at four.", playbackOnly: true)
            }
          } label: {
            Label("Hear", systemImage: "speaker.wave.2.fill")
              .textRole(.rowTitle)
              .foregroundStyle(Theme.accent)
              .padding(.horizontal, Theme.Space.x12)
              .frame(minHeight: Theme.Size.touch)
              .contentShape(Rectangle())
          }
          .buttonStyle(PressStyle())
        }
        .padding(.vertical, Theme.Space.x8)
        .overlay(alignment: .top) { RowDivider(hidden: false) }
      }
      SettingRow(title: "Arjun, the Gujarati voice", detail: ArjunVoice.detail) {
        Toggle("Arjun, the Gujarati voice", isOn: $arjunVoice)
          .labelsHidden()
          .tint(Theme.accent)
          .disabled(!ArjunVoice.filesPresent)
          .onChange(of: arjunVoice) { _, on in if !on { Task { await ArjunVoice.shared.release() } } }
      }
      SettingRow(
        title: "Works offline", detail: offline.detail(gujaratiReady: gujaratiPack.state == .ready)
      ) {
        Image(systemName: offline.isOffline ? "airplane" : "checkmark.circle.fill")
          .foregroundStyle(Theme.accent)
          .accessibilityHidden(true)
      }
      SettingRow(title: "Gujarati notes model", detail: brain.detail) {
        switch brain.state {
        case .missing, .failed:
          Button("Download") { brain.download() }
            .buttonStyle(.bordered)
            .tint(Theme.accent)
        case .downloading, .checking:
          ProgressView()
        case .ready:
          Image(systemName: "checkmark.circle.fill")
            .foregroundStyle(Theme.accent)
            .accessibilityLabel("Ready")
        }
      }
      SettingRow(title: "Gujarati", detail: gujaratiPack.detail) {
        if gujaratiPack.state == .fetching {
          ProgressView()
        } else {
          Image(systemName: gujaratiPack.state == .ready ? "checkmark.circle.fill" : "arrow.down.circle")
            .foregroundStyle(Theme.accent)
        }
      }
      SettingRow(title: "Your voice", detail: ownerVoice.detail) {
        if ownerVoice.isTaught {
          Menu {
            Button { teaching = true } label: { Label("Teach again", systemImage: "waveform") }
            Button(role: .destructive) { forgetting = true } label: { Label("Delete my voice", systemImage: "trash") }
          } label: {
            Image(systemName: "ellipsis.circle")
              .foregroundStyle(Theme.accent)
              .frame(width: Theme.Size.touch, height: Theme.Size.touch)
              .contentShape(Rectangle())
          }
          .accessibilityLabel("Your voice")
        } else {
          Button("Teach") { teaching = true }
            .buttonStyle(.bordered)
            .tint(Theme.accent)
        }
      }
      SettingRow(title: "Morning brief at 8:00 AM", detail: "The day's reminders on the Lock Screen") {
        Toggle("Morning brief at 8:00 AM", isOn: $morningBrief)
          .labelsHidden()
          .tint(Theme.accent)
          .onChange(of: morningBrief) { _, _ in AppRuntime.shared.resync() }
      }
      SettingRow(title: "Meeting alert", detail: "Before each meeting") {
        Picker("Meeting alert", selection: $meetingLead) {
          ForEach(Self.leadChoices, id: \.self) { minutes in
            Text(verbatim: "\(minutes) min").tag(minutes)
          }
        }
        .pickerStyle(.menu)
        .labelsHidden()
        .tint(Theme.text)
      }
    }
    .padding(.vertical, Theme.Space.x4)
    .padding(.horizontal, Theme.Space.x18)
    .glassPanel()
  }

  /// The raw error text from the voice and button code, kept for whoever helps with a problem.
  @ViewBuilder
  private var supportSection: some View {
    let lines = supportLines
    if !lines.isEmpty {
      Text("For support")
        .textRole(.label)
        .foregroundStyle(Theme.soft)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, Theme.Space.x8)
        .accessibilityAddTraits(.isHeader)
      VStack(spacing: 0) {
        ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
          SupportRow(title: line.title, detail: line.detail, first: index == 0)
        }
      }
      .padding(.vertical, Theme.Space.x4)
      .padding(.horizontal, Theme.Space.x18)
      .glassPanel()
    }
  }

  private var supportLines: [(title: String, detail: String)] {
    var lines: [(title: String, detail: String)] = [("Speaking voice", Speaker.voiceName)]
    if VoiceSession.lastError != "none" { lines.append(("Voice audio", VoiceSession.lastError)) }
    if button.lastError != "none" { lines.append(("Glasses button", button.lastError)) }
    if !Conversation.lastTiming.isEmpty { lines.append(("Last command", Conversation.lastTiming)) }
    let island = AppRuntime.shared.island.lastError
    if island != "none" { lines.append(("Dynamic Island", island)) }
    return lines
  }

  // MARK: State in words

  /// While on, the capture button talks to Jarvis and takes no photos.
  private var buttonDetail: String {
    guard button.isOn else { return "Off, the button takes photos" }
    if button.lastPress != "never" { return "\(button.state). Last press \(button.lastPress)" }
    return button.state
  }

  private var alertDetail: String {
    if !notifier.allowed { return "Off, so Jarvis cannot remind you" }
    if notifier.dropped > 0 { return "\(notifier.dropped) saved without an alert, the limit is reached" }
    return "Repeats every 5 minutes, up to 3 times"
  }

  /// Each thing that needs attention, most important first.
  private var problems: [String] {
    var list: [String] = []
    if !listener.isBluetooth { list.append("The glasses are not connected.") }
    if !notifier.allowed { list.append("Alerts are off, so I can't remind you.") }
    if notifier.dropped > 0 { list.append("\(notifier.dropped) saved without an alert.") }
    if button.isOn && !button.state.hasPrefix("On") { list.append("The glasses button is not connected yet.") }
    if !Understander.isAvailable { list.append("The on-device model is off, so I understand less.") }
    return list
  }

  private var mood: MascotMood {
    if !listener.isBluetooth { return .sleep }
    return problems.isEmpty ? .happy : .oops
  }

  private var version: String {
    let info = Bundle.main.infoDictionary
    let number = info?["CFBundleVersion"] as? String ?? ""
    return (info?["CFBundleShortVersionString"] as? String ?? "") + " (\(number))"
  }

  private func fixAlerts() {
    Task {
      await notifier.requestPermission()
      if !notifier.allowed, let url = URL(string: UIApplication.openNotificationSettingsURLString) {
        openURL(url)
      }
    }
  }
}

/// How a status value is coloured. Colour is never the only sign: the word says it too.
enum StatusTone {
  case good, warning, plain, action

  var color: Color {
    switch self {
    case .good: return Theme.good
    case .warning: return Theme.warning
    case .plain: return Theme.text
    case .action: return Theme.accent
    }
  }
}

/// A row in a status card: title, one line of detail, a value on the right.
private struct StatusRow: View {
  let title: String
  let detail: String
  let value: String
  let tone: StatusTone
  var first = false

  var body: some View {
    HStack(alignment: .center, spacing: Theme.Space.x12) {
      VStack(alignment: .leading, spacing: Theme.Space.x4) {
        Text(title)
          .textRole(.rowTitle)
          .foregroundStyle(Theme.text)
        Text(detail)
          .textRole(.meta)
          .foregroundStyle(Theme.muted)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      HStack(spacing: Theme.Space.x4) {
        Text(value)
          .textRole(.status)
        if tone == .action {
          Image(systemName: "chevron.right")
            .font(.system(size: Theme.TextRole.status.size, weight: .semibold))
            .accessibilityHidden(true)
        }
      }
      .foregroundStyle(tone.color)
      .fixedSize()
    }
    .padding(.vertical, Theme.Space.x12)
    .frame(minHeight: Theme.Size.touch)
    .overlay(alignment: .top) { RowDivider(hidden: first) }
    .contentShape(Rectangle())
    .accessibilityElement(children: .combine)
  }
}

/// A settings row: title and detail on the left, a native control on the right.
private struct SettingRow<Control: View>: View {
  let title: String
  let detail: String
  var first = false
  @ViewBuilder let control: () -> Control

  var body: some View {
    HStack(alignment: .center, spacing: Theme.Space.x12) {
      VStack(alignment: .leading, spacing: Theme.Space.x4) {
        Text(title)
          .textRole(.rowTitle)
          .foregroundStyle(Theme.text)
        Text(detail)
          .textRole(.meta)
          .foregroundStyle(Theme.muted)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      .accessibilityHidden(true)
      control()
    }
    .padding(.vertical, Theme.Space.x12)
    .frame(minHeight: Theme.Size.touch)
    .overlay(alignment: .top) { RowDivider(hidden: first) }
  }
}

/// A raw technical line under "For support": a title and the text as the code wrote it.
private struct SupportRow: View {
  let title: String
  let detail: String
  let first: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: Theme.Space.x4) {
      Text(title)
        .textRole(.rowTitle)
        .foregroundStyle(Theme.text)
      Text(detail)
        .textRole(.meta)
        .foregroundStyle(Theme.muted)
        .textSelection(.enabled)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.vertical, Theme.Space.x12)
    .overlay(alignment: .top) { RowDivider(hidden: first) }
    .accessibilityElement(children: .combine)
  }
}

/// The hairline between rows inside a card.
private struct RowDivider: View {
  let hidden: Bool

  var body: some View {
    Rectangle()
      .fill(hidden ? Color.clear : Theme.Glass.divider)
      .frame(height: Theme.Size.hairline)
  }
}
