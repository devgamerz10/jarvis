import SwiftUI

/// Pairing with the Windows helper and test buttons that type on the laptop.
struct LaptopScreen: View {
  @ObservedObject var bridge: Bridge
  @State private var code = ""
  @State private var custom = ""

  var body: some View {
    NavigationStack {
      List {
        Section {
          HStack {
            Text("Status")
            Spacer()
            Text(bridge.status)
              .foregroundStyle(bridge.isConnected ? .green : .secondary)
              .multilineTextAlignment(.trailing)
          }
          HStack {
            Text("Latency")
            Spacer()
            Text(bridge.latencyMs.map { String(format: "%.0f ms", $0) } ?? "-")
              .monospacedDigit().foregroundStyle(.secondary)
          }
          HStack {
            Text("Last result")
            Spacer()
            Text(bridge.lastResult).foregroundStyle(.secondary)
          }
        } header: {
          Text("Laptop")
        }

        Section {
          TextField("Laptop address, e.g. 192.168.1.20", text: $bridge.host)
            .keyboardType(.numbersAndPunctuation)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
          if bridge.isPaired {
            if bridge.isConnected {
              Button("Disconnect") { bridge.disconnect() }
            } else {
              Button("Connect") { bridge.connect() }
            }
            Button("Forget this laptop", role: .destructive) { bridge.forget() }
          } else {
            TextField("6-digit code from the laptop", text: $code)
              .keyboardType(.numberPad)
            Button("Pair") { bridge.pair(code: code) }
              .disabled(bridge.host.isEmpty || code.filter(\.isNumber).count != 6)
          }
        } header: {
          Text("Pairing")
        } footer: {
          Text(
            "On the laptop, right-click the Jarvis tray icon and choose Pair a phone. "
              + "Phone and laptop must be on the same Wi-Fi or hotspot.")
        }

        Section {
          Button("Type Gujarati test text") {
            bridge.sendText("નમસ્તે, આ ફાઇલ ઠીક કર", lang: "gu")
          }
          Button("Type English test text") {
            bridge.sendText("Hello from Jarvis", lang: "en")
          }
          Button("Press Enter") { bridge.sendKey("Enter") }
          Button("Press Esc") { bridge.sendKey("Esc") }
          Button("Command: aage") { bridge.sendCommand("aage") }
          HStack {
            TextField("Type anything", text: $custom)
            Button("Send") {
              bridge.sendText(custom)
              custom = ""
            }
            .disabled(custom.isEmpty)
          }
        } header: {
          Text("Test")
        } footer: {
          Text("These type into whatever window is active on the laptop. Click into Notepad first.")
        }
        .disabled(!bridge.isConnected)
      }
      .navigationTitle("Laptop")
    }
  }
}
