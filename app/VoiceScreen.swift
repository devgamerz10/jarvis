import SwiftUI

/// Voice mode: speak into the glasses, the laptop types what it heard.
struct VoiceScreen: View {
  @ObservedObject var voice: VoiceCapture
  @ObservedObject var bridge: Bridge
  @ObservedObject var mic: MicMonitor
  @AppStorage("voice.lang") private var lang = "gu"
  @AppStorage("voice.enter") private var pressEnter = false

  private static let languages = [("gu", "ગુજરાતી"), ("hi", "हिन्दी"), ("en", "English")]

  var body: some View {
    NavigationStack {
      List {
        Section {
          Picker("Language", selection: $lang) {
            ForEach(Self.languages, id: \.0) { code, name in
              Text(name).tag(code)
            }
          }
          .pickerStyle(.segmented)
          .disabled(voice.isRecording)

          Button {
            if voice.isRecording {
              voice.stop(enter: pressEnter)
            } else {
              // The mic test on the Glasses tab uses the same microphone.
              if mic.isRunning { mic.stop() }
              voice.start(lang: lang, bridge: bridge)
            }
          } label: {
            HStack {
              Image(systemName: voice.isRecording ? "stop.circle.fill" : "mic.circle.fill")
                .font(.system(size: 44))
              VStack(alignment: .leading) {
                Text(buttonTitle).font(.title3.weight(.semibold))
                Text(buttonDetail).font(.footnote).foregroundStyle(.secondary)
              }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 8)
          }
          .tint(voice.isRecording ? .red : .accentColor)
          .disabled(!bridge.isConnected || voice.isOpening)

          Toggle("Press Enter after typing", isOn: $pressEnter)
        } footer: {
          Text(
            "Click into a window on the laptop, tap, speak, tap again. "
              + "Keep this screen open while you talk.")
        }

        Section("Status") {
          row("Laptop", bridge.status)
          row(
            "Microphone",
            voice.isOpen ? (voice.isBluetoothInput ? voice.inputName : "\(voice.inputName) (not the glasses)") : "closed")
          row("Level", voice.isOpen ? String(format: "%.0f dB", voice.levelDb) : "-")
          if !bridge.speechLangs.isEmpty {
            row("Laptop can hear", bridge.speechLangs.joined(separator: ", "))
          }
          if let error = voice.lastError {
            Text(error).foregroundStyle(.red)
          }
          if voice.isOpen && !voice.isRecording {
            Button("Release the microphone") { voice.close() }
          }
        }

        Section("Heard") {
          if bridge.isTranscribing {
            HStack {
              ProgressView()
              Text("  Laptop is listening…").foregroundStyle(.secondary)
            }
          }
          if bridge.transcripts.isEmpty && !bridge.isTranscribing {
            Text("Nothing yet.").foregroundStyle(.secondary)
          }
          ForEach(bridge.transcripts) { item in
            VStack(alignment: .leading, spacing: 2) {
              Text(item.text)
              Text(item.detail).font(.caption).foregroundStyle(.secondary)
            }
          }
        }
      }
      .navigationTitle("Voice")
    }
  }

  private var buttonTitle: String {
    if voice.isOpening { return "Opening the microphone…" }
    return voice.isRecording ? "Stop and type" : "Start talking"
  }

  private var buttonDetail: String {
    if !bridge.isConnected { return "Connect to the laptop first (Laptop tab)" }
    if voice.isRecording {
      return String(format: "Recording %.0f s of %.0f", voice.seconds, VoiceCapture.maxSeconds)
    }
    return "Tap, speak, tap again"
  }

  private func row(_ title: String, _ value: String) -> some View {
    HStack {
      Text(title)
      Spacer()
      Text(value).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
    }
  }
}
