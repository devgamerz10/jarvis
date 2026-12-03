import SwiftUI

/// Phase 0 screen: is the glasses' motion stream arriving, and how fast?
struct SensorsScreen: View {
  @ObservedObject var glasses: GlassesSession
  @ObservedObject var mic: MicMonitor

  /// Phase 0 passes when the stream stays unbroken for this long.
  private let passSeconds = 120.0

  var body: some View {
    NavigationStack {
      List {
        Section("Connection") {
          row("Meta AI registration", glasses.registration)
          row("Session", glasses.sessionState)
          row("Motion", glasses.motionState)
        }

        Section("Glasses found") {
          if glasses.deviceLines.isEmpty {
            Text("None. Register with Meta AI, and wear the glasses with Developer Mode on.")
              .foregroundStyle(.secondary)
          }
          ForEach(glasses.deviceLines, id: \.self) { line in
            Text(line).font(.footnote)
          }
        }

        Section("Sample rate") {
          row("Requested", glasses.requestedHz.map { "\($0) Hz" } ?? "-")
          row("Measured", String(format: "%.1f Hz", glasses.measuredHz))
          row("Samples received", "\(glasses.sampleCount)")
          HStack {
            Text("Stable for")
            Spacer()
            Text(duration(glasses.stableSeconds))
              .monospacedDigit()
              .foregroundStyle(passed ? .green : .primary)
            if passed {
              Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            }
          }
          ProgressView(value: min(glasses.stableSeconds, passSeconds), total: passSeconds)
            .tint(passed ? .green : .accentColor)
        }

        Section("Live values") {
          row("Accel (m/s²)", vector(glasses.accel))
          row("Gyro (rad/s)", vector(glasses.gyro))
          row("Orientation (w x y z)", quaternion(glasses.orientation))
        }

        Section {
          row("Input", mic.inputName)
          row("Bluetooth mic", mic.isRunning ? (mic.isBluetoothInput ? "yes" : "no, phone mic") : "-")
          row("Reported rate", mic.isRunning ? String(format: "%.0f Hz", mic.formatHz) : "-")
          row("Measured rate", mic.isRunning ? String(format: "%.0f Hz", mic.measuredHz) : "-")
          row("Level", mic.isRunning ? String(format: "%.0f dB", mic.levelDb) : "-")
          if let error = mic.lastError {
            Text(error).foregroundStyle(.red)
          }
          Button(mic.isRunning ? "Stop mic test" : "Start mic test") {
            if mic.isRunning { mic.stop() } else { mic.start() }
          }
        } header: {
          Text("Glasses microphone")
        } footer: {
          Text("Speak with the glasses on. Input should name the glasses and Level should move.")
        }

        if let error = glasses.lastError {
          Section("Last message") {
            Text(error).foregroundStyle(.red).textSelection(.enabled)
          }
        }

        Section {
          if !glasses.isRegistered && !glasses.useMock {
            Button("Register with Meta AI") { glasses.register() }
          }
          if glasses.needsGlassesAppUpdate {
            Button("Update the app on the glasses") { glasses.openGlassesAppUpdate() }
          }
          if glasses.isConnected {
            Button("Disconnect", role: .destructive) { glasses.disconnect() }
          } else {
            Button("Connect") { glasses.connect() }
          }
          Toggle(
            "Use mock glasses",
            isOn: Binding(get: { glasses.useMock }, set: { glasses.setMock($0) }))
        } footer: {
          Text("Pass mark: the stream stays unbroken for 2 minutes at a steady measured rate.")
        }
      }
      .navigationTitle("Jarvis · Phase 0")
    }
  }

  private var passed: Bool { glasses.stableSeconds >= passSeconds }

  private func row(_ label: String, _ value: String) -> some View {
    HStack {
      Text(label)
      Spacer()
      Text(value).monospacedDigit().foregroundStyle(.secondary).multilineTextAlignment(.trailing)
    }
  }

  private func duration(_ seconds: Double) -> String {
    String(format: "%d:%02d", Int(seconds) / 60, Int(seconds) % 60)
  }

  private func vector(_ v: SIMD3<Double>?) -> String {
    guard let v else { return "none" }
    return String(format: "%+.2f  %+.2f  %+.2f", v.x, v.y, v.z)
  }

  private func quaternion(_ q: SIMD4<Double>?) -> String {
    guard let q else { return "none" }
    return String(format: "%+.2f  %+.2f  %+.2f  %+.2f", q.x, q.y, q.z, q.w)
  }
}
