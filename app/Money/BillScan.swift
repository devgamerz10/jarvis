// Scan a bill: the camera opens, the bill is read on the phone with Vision and
// the rules in JarvisCore (Receipt), and the money entry editor opens filled in.
// Nothing is saved until the person taps Save there.

import AVFoundation
import JarvisCore
import SwiftUI
import UIKit

/// What the editor starts with after a bill was read.
struct BillPrefill: Equatable {
  var paise: Int?
  var note: String
  var date: Date
  var category: MoneyCategory
  /// The line shown under the amount.
  var message: String

  static func from(_ reading: ReceiptReading, now: Date) -> BillPrefill {
    let shop = reading.shop ?? ""
    return BillPrefill(
      paise: reading.totalPaise,
      note: shop,
      date: reading.date ?? now,
      category: MoneyRules.category(for: shop),
      message: reading.totalPaise == nil ? "I could not read the amount." : "Read from the bill. Check the amount.")
  }
}

/// Opens the camera once it is allowed; a refusal says so instead of a black
/// camera. Without a camera (the simulator) the photo library opens.
enum CameraAccess {
  static func request(allowed: @escaping () -> Void, denied: @escaping () -> Void) {
    guard CameraPicker.hasCamera else {
      allowed()
      return
    }
    switch AVCaptureDevice.authorizationStatus(for: .video) {
    case .denied, .restricted:
      denied()
    case .notDetermined:
      AVCaptureDevice.requestAccess(for: .video) { granted in
        DispatchQueue.main.async { if granted { allowed() } else { denied() } }
      }
    default:
      allowed()
    }
  }
}

@MainActor
private struct BillScanner: ViewModifier {
  @Binding var start: Bool
  let onRead: (BillPrefill) -> Void

  @State private var showCamera = false
  @State private var cameraOff = false
  @State private var reading = false

  func body(content: Content) -> some View {
    content
      .onChange(of: start) { _, wanted in
        guard wanted else { return }
        start = false
        CameraAccess.request(allowed: { showCamera = true }, denied: { cameraOff = true })
      }
      .fullScreenCover(isPresented: $showCamera) {
        CameraPicker { image in
          showCamera = false
          if let image { read(image) }
        }
        .ignoresSafeArea()
      }
      .overlay {
        if reading {
          ProgressView("Reading the bill")
            .padding(Theme.Space.x18)
            .glassPanel()
        }
      }
      .alert("Camera is off", isPresented: $cameraOff) {
        Button("Open Settings") {
          if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
        }
        Button("Cancel", role: .cancel) {}
      } message: {
        Text("Allow the camera for Jarvis in Settings to scan a bill.")
      }
  }

  private func read(_ picked: UIImage) {
    reading = true
    Task {
      let upright = await Task.detached(priority: .userInitiated) { PhotoPrep.upright(picked) }.value
      let lines = await TextReader.receiptLines(in: upright)
      let now = Date()
      let found = Receipt.read(lines, now: now, calendar: Calendar.current)
      reading = false
      onRead(BillPrefill.from(found, now: now))
    }
  }
}

extension View {
  /// Setting `start` to true opens the camera; `onRead` gets what the bill said.
  func billScanner(start: Binding<Bool>, onRead: @escaping (BillPrefill) -> Void) -> some View {
    modifier(BillScanner(start: start, onRead: onRead))
  }
}
