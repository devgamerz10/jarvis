// Capture, shown as a sheet: take or choose a photo of a business card, a bill
// or anything for a photo note; Jarvis reads the text on the phone and fills in
// the fields; the person checks them and saves. Results go back through the
// closures; this screen writes to no store itself.

import AVFoundation
import JarvisCore
import PhotosUI
import SwiftUI
import UIKit

struct CaptureScreen: View {
  let onCard: (_ fields: CardFields, _ photo: Data?, _ back: Data?) -> Void
  let onBill: (_ totalPaise: Int, _ merchant: String, _ date: Date, _ isBusiness: Bool) -> Void
  let onPhotoNote: (_ text: String, _ imageData: Data) -> Void
  let onClose: () -> Void

  @StateObject private var model: CaptureModel
  @State private var showCamera = false
  @State private var forBack = false
  @State private var typing = false
  @State private var libraryItem: PhotosPickerItem?
  @State private var photoFailed = false
  @State private var cameraOff = false

  /// Save hands the result to the matching closure, then calls `onClose`.
  init(
    mode: CaptureCommand,
    onCard: @escaping (_ fields: CardFields, _ photo: Data?, _ back: Data?) -> Void = { _, _, _ in },
    onBill: @escaping (_ totalPaise: Int, _ merchant: String, _ date: Date, _ isBusiness: Bool) -> Void = { _, _, _, _ in },
    onPhotoNote: @escaping (_ text: String, _ imageData: Data) -> Void = { _, _ in },
    onClose: @escaping () -> Void
  ) {
    self.onCard = onCard
    self.onBill = onBill
    self.onPhotoNote = onPhotoNote
    self.onClose = onClose
    _model = StateObject(wrappedValue: CaptureModel(mode: mode))
  }

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Theme.Space.x16) {
        CaptureTopBar(mood: mood, line: statusLine, onClose: onClose)
        Text(heading)
          .textRole(.title)
          .foregroundStyle(Theme.text)
          .fixedSize(horizontal: false, vertical: true)
          .accessibilityAddTraits(.isHeader)
        CapturePhotoSlot(
          photo: model.photo,
          aspect: model.mode == .card ? 16.0 / 9.0 : 4.0 / 3.0,
          isReading: model.phase == .reading,
          label: photoLabel)
        if model.phase == .ready {
          result
        }
      }
      .padding(.horizontal, Theme.Space.gutter)
      .padding(.top, Theme.Space.x16)
      .padding(.bottom, Theme.Space.x16)
      // A tap anywhere off a field puts the keyboard away.
      .contentShape(Rectangle())
      .onTapGesture { hideKeyboard() }
    }
    .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
      typing = true
    }
    .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
      typing = false
    }
    .scrollDismissesKeyboard(.interactively)
    .safeAreaInset(edge: .bottom) { CaptureFoot { footButtons } }
    .background(Backdrop(layout: .notes))
    .environment(\.colorScheme, .dark)
    .tint(Theme.accent)
    .fullScreenCover(isPresented: $showCamera) {
      CameraPicker { image in
        showCamera = false
        if let image {
          if forBack { model.useBack(image) } else { model.use(image) }
        }
        forBack = false
      }
      .ignoresSafeArea()
    }
    .onChange(of: libraryItem) { _, item in
      load(item)
    }
    .alert("Camera is off", isPresented: $cameraOff) {
      Button("Open Settings") {
        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
      }
      Button("Cancel", role: .cancel) {}
    } message: {
      Text("Allow the camera for Jarvis in Settings to take photos here. You can still choose a photo.")
    }
  }

  // MARK: Parts

  @ViewBuilder
  private var result: some View {
    switch model.mode {
    case .card:
      CardPanel(form: $model.card)
      Button {
        forBack = true
        openCamera()
      } label: {
        CaptureButtonLabel(
          title: model.backPhoto == nil ? "Add the back side" : "Back side added. Scan it again",
          symbol: "rectangle.on.rectangle", isMain: false)
      }
      .buttonStyle(PressStyle())
      .accessibilityHint("Photographs the back of the card and adds what the front did not have.")
    case .bill: BillPanel(form: $model.bill)
    case .photoNote: NotePanel(text: $model.noteText)
    }
  }

  @ViewBuilder
  private var footButtons: some View {
    if typing {
      // The number pad has no return key, so this is the way out of it.
      Button(action: hideKeyboard) {
        CaptureButtonLabel(title: "Done typing", symbol: "keyboard.chevron.compact.down", isMain: true)
      }
      .buttonStyle(PressStyle())
    } else if model.phase == .waiting {
      PhotosPicker(selection: $libraryItem, matching: .images) {
        CaptureButtonLabel(title: "Choose photo", symbol: "photo.on.rectangle", isMain: false)
      }
      .buttonStyle(PressStyle())
      Button { openCamera() } label: {
        CaptureButtonLabel(title: CameraPicker.hasCamera ? "Take photo" : "Open photos", symbol: "camera", isMain: true)
      }
      .buttonStyle(PressStyle())
    } else {
      Button { model.clear() } label: {
        CaptureButtonLabel(title: "Retake", symbol: "arrow.counterclockwise", isMain: false)
      }
      .buttonStyle(PressStyle())
      .accessibilityHint("Clears this photo so you can take or choose another.")
      Button(action: save) {
        CaptureButtonLabel(title: saveTitle, symbol: nil, isMain: true, isEnabled: model.canSave)
      }
      .buttonStyle(PressStyle())
      .disabled(!model.canSave)
    }
  }

  // MARK: Words

  private var heading: String {
    switch model.mode {
    case .card: return "Details read from the card"
    case .bill: return "Bill read from the photo"
    case .photoNote: return "Photo note"
    }
  }

  private var thing: String {
    switch model.mode {
    case .card: return "the card"
    case .bill: return "the bill"
    case .photoNote: return "the photo"
    }
  }

  private var photoLabel: String {
    switch model.mode {
    case .card: return "Photo of the card"
    case .bill: return "Photo of the bill"
    case .photoNote: return "Photo for the note"
    }
  }

  private var saveTitle: String {
    switch model.mode {
    case .card: return "Save card"
    case .bill: return "Save bill"
    case .photoNote: return "Save note"
    }
  }

  private var mood: MascotMood {
    switch model.phase {
    case .waiting: return .calm
    case .reading: return .think
    case .ready: return model.readNothing ? .oops : .happy
    }
  }

  private var statusLine: String {
    switch model.phase {
    case .waiting:
      if photoFailed { return "That photo could not be opened. Try another." }
      return model.mode == .photoNote ? "Take a photo, or choose one." : "Take a photo of \(thing), or choose one."
    case .reading:
      return "Reading \(thing)."
    case .ready:
      if model.readNothing { return CapturePhrases.nothingRead }
      switch model.mode {
      case .card: return "Check the details, then save."
      case .bill: return "Check the amount, then save."
      case .photoNote: return "Check the text, then save."
      }
    }
  }

  // MARK: Actions

  private func load(_ item: PhotosPickerItem?) {
    guard let item else { return }
    photoFailed = false
    Task {
      if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
        model.use(image)
      } else {
        photoFailed = true
      }
      libraryItem = nil
    }
  }

  /// Opens the camera once it is allowed; a refusal shows the way to Settings
  /// instead of a black camera. Without a camera the photo library opens, which needs no check.
  private func openCamera() {
    photoFailed = false
    guard CameraPicker.hasCamera else {
      showCamera = true
      return
    }
    switch AVCaptureDevice.authorizationStatus(for: .video) {
    case .denied, .restricted:
      cameraOff = true
    case .notDetermined:
      AVCaptureDevice.requestAccess(for: .video) { granted in
        DispatchQueue.main.async {
          if granted { showCamera = true } else { cameraOff = true }
        }
      }
    default:
      showCamera = true
    }
  }

  private func hideKeyboard() {
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
  }

  private func save() {
    switch model.mode {
    case .card:
      onCard(model.card.fields, model.photoData(), model.backData())
    case .bill:
      guard let paise = model.bill.paise, paise > 0 else { return }
      let merchant = model.bill.merchant.trimmingCharacters(in: .whitespacesAndNewlines)
      onBill(paise, merchant, model.bill.date, model.bill.isBusiness)
    case .photoNote:
      guard let data = model.photoData() else { return }
      onPhotoNote(model.noteText.trimmingCharacters(in: .whitespacesAndNewlines), data)
    }
    UINotificationFeedbackGenerator().notificationOccurred(.success)
    onClose()
  }
}

/// The foot of the screen: two buttons side by side over a soft fade of the
/// ground, so text scrolling beneath stays out of the way. Not glass.
private struct CaptureFoot<Buttons: View>: View {
  @ViewBuilder let buttons: Buttons

  var body: some View {
    HStack(spacing: Theme.Space.x10) {
      buttons
    }
    .padding(.horizontal, Theme.Space.gutter)
    .padding(.top, Theme.Space.x16)
    .padding(.bottom, Theme.Space.x8)
    .background(
      LinearGradient(colors: [Theme.ground.opacity(0), Theme.ground], startPoint: .top, endPoint: .bottom)
        .ignoresSafeArea())
  }
}
