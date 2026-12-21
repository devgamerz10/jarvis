// Starts Meta's toolkit only once Bluetooth is on. The toolkit uses Bluetooth as
// soon as it starts, and with Bluetooth off iOS then shows its "would like to use
// Bluetooth" alert on every launch. Our own check asks iOS not to show that alert.

import Combine
import CoreBluetooth
import Foundation
import MWDATCore

@MainActor
final class GlassesToolkit: NSObject, ObservableObject, CBCentralManagerDelegate {
  static let shared = GlassesToolkit()

  /// `Wearables.shared` may only be used once this is true.
  @Published private(set) var isReady = false
  /// Set when the toolkit cannot read its settings from Info.plist.
  @Published private(set) var configureError: String?

  private var bluetooth: CBCentralManager?

  /// Safe to call twice.
  func begin() {
    guard bluetooth == nil else { return }
    bluetooth = CBCentralManager(
      delegate: self, queue: .main, options: [CBCentralManagerOptionShowPowerAlertKey: false])
  }

  /// Returns when the toolkit has started, or when the calling task is cancelled.
  func waitUntilReady() async {
    if isReady { return }
    for await ready in $isReady.values where ready { return }
  }

  nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
    let isOn = central.state == .poweredOn
    MainActor.assumeIsolated {
      if isOn { configure() }
    }
  }

  private func configure() {
    guard !isReady, configureError == nil else { return }
    do {
      try Wearables.configure()
      isReady = true
    } catch {
      configureError = "SDK configure failed: \(error)"
    }
  }
}
