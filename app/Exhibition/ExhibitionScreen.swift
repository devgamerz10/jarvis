// Exhibition mode: start a trade-fair visit, scan visiting cards one after
// another with a note and a follow-up day on each, and at the end of the day
// get one follow-up list. Scanned cards stay in Business cards; none becomes a
// client from here.

import AVFoundation
import JarvisCore
import SwiftUI
import UIKit

struct ExhibitionScreen: View {
  @ObservedObject var store: ExhibitionStore
  @ObservedObject var cards: CardStore
  @ObservedObject var items: ItemStore

  /// A finished exhibition whose list is open.
  @State private var viewing: UUID?
  @State private var name = ExhibitionRules.defaultName(now: Date(), calendar: .current)
  /// Set by Start so the camera opens by itself on the first card.
  @State private var openFirst = false

  var body: some View {
    Group {
      if let active = store.active {
        ExhibitionScanView(
          show: active, cards: cards, openFirst: openFirst,
          onAdd: { store.add($0, to: active.id) },
          onFinish: {
            store.finish(active.id)
            openFirst = false
            viewing = store.exhibition(active.id)?.id
          })
        .id(active.id)
      } else if let id = viewing, let show = store.exhibition(id) {
        ExhibitionSummary(
          show: show, onBack: { viewing = nil },
          onRemindAll: { remindAll(show.id) })
      } else {
        start
      }
    }
    .background(Backdrop(layout: .notes))
  }

  // MARK: Start

  private var start: some View {
    let past = store.past
    return List {
      HStack(spacing: Theme.Space.x8) {
        Text("Exhibition")
          .textRole(.title)
          .foregroundStyle(Theme.text)
          .accessibilityAddTraits(.isHeader)
        Spacer(minLength: Theme.Space.x8)
        if !past.isEmpty { GlassChip(text: past.count == 1 ? "1 visit" : "\(past.count) visits") }
      }
      .padding(.top, Theme.Space.x12)
      .bareRow(below: Theme.Space.x16)

      Text("Scan visiting cards one after another, add a note to each, and get one follow-up list at the end of the day. Cards are kept as cards, never added to Clients.")
        .textRole(.body)
        .foregroundStyle(Theme.soft)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, Theme.Space.x16)
        .padding(.horizontal, Theme.Space.x18)
        .glassPanel()
        .bareRow(below: Theme.Space.x16)

      CaptureRow(label: "Name") {
        CaptureTextField(label: "Name", text: $name)
      }
      .padding(.horizontal, Theme.Space.x18)
      .glassPanel()
      .bareRow(below: Theme.Space.x16)

      Button {
        Haptic.strong()
        openFirst = true
        store.start(name: name)
      } label: {
        CaptureButtonLabel(title: "Start scanning", symbol: "camera", isMain: true)
      }
      .buttonStyle(PressStyle())
      .bareRow(below: Theme.Space.x16)

      ForEach(past) { show in
        Button { viewing = show.id } label: {
          PastRow(show: show)
        }
        .buttonStyle(PressStyle())
        .bareRow(below: Theme.Space.x12)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
          Button(role: .destructive) { store.delete(show.id) } label: {
            Label("Delete", systemImage: "trash")
          }
        }
        .accessibilityHint("Opens the follow-up list. Swipe left to delete. The cards stay in Business cards.")
      }
    }
    .bareList()
  }

  // MARK: Reminders

  /// One reminder per person who has a follow-up day, at 10:00 AM that day. Someone
  /// who already has one, or whose 10:00 AM has gone, is left out. Returns the sentence to show.
  private func remindAll(_ id: UUID) -> String {
    guard let show = store.exhibition(id) else { return "" }
    let now = Date()
    let calendar = Calendar.current
    let pending = ExhibitionRules.pendingReminders(show.entries, now: now, calendar: calendar)
    let skipped = ExhibitionRules.skippedCount(show.entries, now: now, calendar: calendar)
    for reminder in pending {
      let item = Item(kind: .reminder, title: reminder.title, due: reminder.due, createdAt: now)
      items.apply(.save(item))
      store.markReminded(entry: reminder.entryID, reminder: item.id, in: id)
    }
    guard !pending.isEmpty else {
      return "No new reminders. People need a follow-up day that is still ahead."
    }
    var line = pending.count == 1 ? "1 reminder set for 10:00 AM." : "\(pending.count) reminders set for 10:00 AM."
    if skipped > 0 { line += " \(skipped) left out, their day has passed." }
    return line
  }
}

private struct PastRow: View {
  let show: Exhibition

  var body: some View {
    HStack(spacing: Theme.Space.x12) {
      VStack(alignment: .leading, spacing: Theme.Space.x4) {
        Text(show.name)
          .textRole(.rowTitle)
          .foregroundStyle(Theme.text)
          .lineLimit(2)
        Text(ExhibitionRules.countWords(show.entries.count))
          .textRole(.meta)
          .foregroundStyle(Theme.soft)
        Text(Format.longDate(show.startedAt))
          .textRole(.meta)
          .foregroundStyle(Theme.muted)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      Image(systemName: "chevron.right")
        .font(.system(size: Theme.Size.controlIcon - 4, weight: .semibold))
        .foregroundStyle(Theme.muted)
        .accessibilityHidden(true)
    }
    .padding(Theme.Space.x12)
    .glassPanel()
    .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
    .accessibilityElement(children: .combine)
  }
}

// MARK: - Scanning

/// The fast loop: camera, a compact card to check, a note, a follow-up day, and
/// one button that saves and opens the camera again.
private struct ExhibitionScanView: View {
  let show: Exhibition
  @ObservedObject var cards: CardStore
  let openFirst: Bool
  let onAdd: (ExhibitionEntry) -> Void
  let onFinish: () -> Void

  @StateObject private var capture = ExhibitionCapture()
  @State private var showCamera = false
  @State private var cameraOff = false
  @State private var typing = false
  @State private var lastSaved: String?
  @State private var didOpenFirst = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Theme.Space.x16) {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.x8) {
          Text(show.name)
            .textRole(.title)
            .foregroundStyle(Theme.text)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
          Spacer(minLength: Theme.Space.x8)
          GlassChip(text: "\(show.entries.count) scanned")
        }
        if capture.hasCard {
          confirm
        } else {
          waiting
        }
      }
      .padding(.horizontal, Theme.Space.gutter)
      .padding(.top, Theme.Space.x16)
      .padding(.bottom, Theme.Space.x16)
      .contentShape(Rectangle())
      .onTapGesture { hideKeyboard() }
    }
    .scrollDismissesKeyboard(.interactively)
    .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
      typing = true
    }
    .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
      typing = false
    }
    .safeAreaInset(edge: .bottom) { ExhibitionFoot { footButtons } }
    .environment(\.colorScheme, .dark)
    .tint(Theme.accent)
    .fullScreenCover(isPresented: $showCamera) {
      CameraPicker { image in
        showCamera = false
        if let image { capture.use(image) }
      }
      .ignoresSafeArea()
    }
    .alert("Camera is off", isPresented: $cameraOff) {
      Button("Open Settings") {
        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
      }
      Button("Cancel", role: .cancel) {}
    } message: {
      Text("Allow the camera for Jarvis in Settings to scan cards. You can still type a name and a note.")
    }
    .task {
      // The first card of a new exhibition opens the camera by itself, once.
      guard openFirst, !didOpenFirst, show.entries.isEmpty, !capture.hasCard else { return }
      didOpenFirst = true
      openCamera()
    }
    .animation(reduceMotion ? nil : Theme.Motion.easeOut(Theme.Motion.quick), value: capture.hasCard)
  }

  // MARK: Parts

  private var waiting: some View {
    VStack(alignment: .leading, spacing: Theme.Space.x8) {
      Text(lastSaved.map { "Saved \($0). Ready for the next card." } ?? "Scan the first card.")
        .textRole(.body)
        .foregroundStyle(Theme.text)
      Text("Each card stays in Business cards. It is not added to Clients.")
        .textRole(.meta)
        .foregroundStyle(Theme.muted)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.vertical, Theme.Space.x16)
    .padding(.horizontal, Theme.Space.x18)
    .glassPanel()
  }

  @ViewBuilder
  private var confirm: some View {
    CapturePhotoSlot(photo: capture.photo, aspect: 16.0 / 9.0, isReading: capture.isReading, label: "Photo of the card")
      .frame(maxHeight: 130)
      .frame(maxWidth: .infinity)
    if capture.readNothing {
      Text(CapturePhrases.nothingRead)
        .textRole(.label)
        .foregroundStyle(Theme.warning)
    }
    VStack(spacing: 0) {
      CaptureRow(label: "Name") {
        CaptureTextField(label: "Name", text: $capture.form.name, content: .name)
      }
      CaptureDivider()
      CaptureRow(label: "Company") {
        CaptureTextField(label: "Company", text: $capture.form.company, content: .organizationName)
      }
      CaptureDivider()
      CaptureRow(label: "Phone") {
        CaptureTextField(
          label: "Phone", text: $capture.form.phone, keyboard: .numbersAndPunctuation,
          content: .telephoneNumber, capitalization: .never)
      }
    }
    .padding(.vertical, Theme.Space.x6)
    .padding(.horizontal, Theme.Space.x18)
    .glassPanel()

    VStack(alignment: .leading, spacing: Theme.Space.x10) {
      Text("Note")
        .textRole(.label)
        .foregroundStyle(Theme.muted)
      TextField(
        "Note", text: $capture.note,
        prompt: Text("Wants 500 pieces, call Monday").foregroundStyle(Theme.muted), axis: .vertical
      )
      .lineLimit(1...3)
      .textRole(.rowTitle)
      .foregroundStyle(Theme.text)
      .textInputAutocapitalization(.sentences)
      Rectangle().fill(Theme.Glass.divider).frame(height: Theme.Size.hairline)
      Text("Follow up")
        .textRole(.label)
        .foregroundStyle(Theme.muted)
      HStack(spacing: Theme.Space.x6) {
        PickChip(title: "None", selected: capture.pick == .none) { capture.pick = .none }
        PickChip(title: "Tomorrow", selected: capture.pick == .tomorrow) { capture.pick = .tomorrow }
        PickChip(title: "Monday", selected: capture.pick == .monday) { capture.pick = .monday }
        PickChip(title: pickedTitle, selected: capture.pick == .date) { capture.pick = .date }
      }
      if capture.pick == .date {
        DatePicker("Follow-up day", selection: $capture.pickedDay, in: Date()..., displayedComponents: .date)
          .textRole(.label)
          .foregroundStyle(Theme.text)
          .tint(Theme.accent)
      }
    }
    .padding(.vertical, Theme.Space.x12)
    .padding(.horizontal, Theme.Space.x18)
    .glassPanel()
  }

  private var pickedTitle: String {
    guard capture.pick == .date else { return "Pick a date" }
    return Format.capitalized(Format.day(capture.pickedDay, now: Date()))
  }

  @ViewBuilder
  private var footButtons: some View {
    if typing {
      // The number pad has no return key, so this is the way out of it.
      Button(action: hideKeyboard) {
        CaptureButtonLabel(title: "Done typing", symbol: "keyboard.chevron.compact.down", isMain: true)
      }
      .buttonStyle(PressStyle())
    } else {
      Button(action: finish) {
        CaptureButtonLabel(title: "Finish", symbol: nil, isMain: false)
      }
      .buttonStyle(PressStyle())
      .accessibilityHint("Ends the exhibition and opens the follow-up list. A card on screen is saved first.")
      if capture.hasCard {
        Button { save(thenScan: true) } label: {
          CaptureButtonLabel(title: "Save and scan next", symbol: nil, isMain: true, isEnabled: capture.canSave)
        }
        .buttonStyle(PressStyle())
        .disabled(!capture.canSave)
      } else {
        Button(action: openCamera) {
          CaptureButtonLabel(
            title: CameraPicker.hasCamera ? "Scan a card" : "Open photos", symbol: "camera", isMain: true)
        }
        .buttonStyle(PressStyle())
      }
    }
  }

  // MARK: Actions

  /// Keeps the card as a scanned card (never a client) and notes it in this exhibition.
  private func save(thenScan: Bool) {
    guard capture.canSave else { return }
    let now = Date()
    let fields = capture.form.fields
    let cardID = cards.add(fields, photo: capture.photoData(), now: now)
    let day = ExhibitionRules.day(for: capture.choice, now: now, calendar: .current)
    onAdd(
      ExhibitionEntry(
        cardID: cardID,
        note: capture.note.trimmingCharacters(in: .whitespacesAndNewlines),
        followUp: day, scannedAt: now,
        name: fields.name, company: fields.company, phone: fields.phones.first))
    lastSaved = fields.name ?? fields.company ?? "the card"
    capture.reset()
    UINotificationFeedbackGenerator().notificationOccurred(.success)
    if thenScan { openCamera() }
  }

  private func finish() {
    if capture.hasCard && capture.canSave { save(thenScan: false) }
    onFinish()
  }

  /// Opens the camera once it is allowed; a refusal shows the way to Settings.
  private func openCamera() {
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
}

/// One of the follow-up choices.
private struct PickChip: View {
  let title: String
  let selected: Bool
  let action: () -> Void

  var body: some View {
    Button {
      Haptic.select()
      action()
    } label: {
      Text(title)
        .textRole(.chip)
        .foregroundStyle(selected ? Theme.onAccent : Theme.text)
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .padding(.horizontal, Theme.Space.x10)
        .frame(maxWidth: .infinity, minHeight: Theme.Size.touch)
        .background(Capsule(style: .continuous).fill(selected ? Theme.accent : Theme.Glass.flat))
        .contentShape(Capsule(style: .continuous))
    }
    .buttonStyle(PressStyle())
    .accessibilityAddTraits(selected ? .isSelected : [])
  }
}

/// The foot of the screen: buttons side by side over a soft fade of the ground.
private struct ExhibitionFoot<Buttons: View>: View {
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
