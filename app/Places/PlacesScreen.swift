// Places: the reminders waiting for a place, then the saved places. A reminder is
// swiped right when it is done; a place is added from where the phone is now or
// by searching for it.

import JarvisCore
import SwiftUI

struct PlacesScreen: View {
  @ObservedObject var store: PlaceStore

  @State private var addingPlace = false
  @State private var addingReminder = false

  var body: some View {
    List {
      HStack(alignment: .center, spacing: Theme.Space.x8) {
        Text("Places")
          .textRole(.title)
          .foregroundStyle(Theme.text)
          .accessibilityAddTraits(.isHeader)
        Spacer(minLength: Theme.Space.x8)
        GlassChip(text: "\(store.reminders.count) waiting")
      }
      .padding(.top, Theme.Space.x12)
      .bareRow(below: Theme.Space.x16)

      MascotLine(mood: store.allowed ? .calm : .oops, text: line)
        .bareRow(below: Theme.Space.x16)

      if !store.places.isEmpty {
        Button { addingReminder = true } label: {
          CaptureButtonLabel(title: "Add a reminder at a place", symbol: "bell.badge", isMain: true)
        }
        .buttonStyle(PressStyle())
        .bareRow(below: Theme.Space.x16)
      }

      ForEach(store.reminders.sorted { $0.createdAt > $1.createdAt }) { reminder in
        PlaceLine(
          symbol: reminder.onArrive ? "arrow.down.to.line" : "arrow.up.forward",
          title: Format.capitalized(reminder.title),
          detail: (reminder.onArrive ? "When you reach " : "When you leave ")
            + Format.capitalized(store.place(reminder.placeID)?.name ?? "a deleted place"))
          .bareRow(below: Theme.Space.x12)
          .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button { store.finish(reminder.id) } label: { Label("Done", systemImage: "checkmark") }
              .tint(Theme.good)
          }
          .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive) { store.finish(reminder.id) } label: {
              Label("Delete", systemImage: "trash")
            }
          }
          .accessibilityHint("Swipe right when it is done, left to delete.")
      }

      Text("Saved places")
        .textRole(.label)
        .foregroundStyle(Theme.soft)
        .padding(.horizontal, Theme.Space.x6)
        .bareRow(below: Theme.Space.x10)

      ForEach(store.places) { place in
        PlaceLine(
          symbol: "mappin.and.ellipse",
          title: Format.capitalized(place.name),
          detail: store.waiting(at: place.id) == 0 ? "Nothing waiting" : "\(store.waiting(at: place.id)) waiting here")
          .bareRow(below: Theme.Space.x12)
          .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) { store.deletePlace(place.id) } label: {
              Label("Delete", systemImage: "trash")
            }
          }
          .accessibilityHint("Swipe left to delete the place and what waits there.")
      }

      Button { addingPlace = true } label: {
        CaptureButtonLabel(title: "Add a place", symbol: "plus", isMain: store.places.isEmpty)
      }
      .buttonStyle(PressStyle())
      .bareRow(below: Theme.Space.x16)
    }
    .bareList()
    .background(Backdrop(layout: .notes))
    .sheet(isPresented: $addingPlace) { PlaceAdder(store: store) }
    .sheet(isPresented: $addingReminder) { PlaceReminderAdder(store: store) }
  }

  private var line: String {
    if !store.allowed { return "Location is off for Jarvis. Allow it in Settings, or these cannot fire." }
    if store.places.isEmpty { return "Save a place first, like your factory or home." }
    if store.reminders.isEmpty {
      return "Say \u{201C}remind me to collect the samples when I reach the factory\u{201D}."
    }
    return "I will tell you when you get there."
  }
}

private struct PlaceLine: View {
  let symbol: String
  let title: String
  let detail: String

  var body: some View {
    HStack(spacing: Theme.Space.x12) {
      Image(systemName: symbol)
        .font(.system(size: Theme.Size.controlIcon, weight: .semibold))
        .foregroundStyle(Theme.accent)
        .frame(width: Theme.Size.touch, height: Theme.Size.touch)
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: Theme.Space.x4) {
        Text(title)
          .textRole(.body)
          .foregroundStyle(Theme.text)
          .fixedSize(horizontal: false, vertical: true)
        Text(detail)
          .textRole(.meta)
          .foregroundStyle(Theme.muted)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
    }
    .padding(.vertical, Theme.Space.x10)
    .padding(.horizontal, Theme.Space.x14)
    .glassPanel()
    .accessibilityElement(children: .combine)
  }
}

/// Name a place, then take it from where the phone is or from a search.
private struct PlaceAdder: View {
  @ObservedObject var store: PlaceStore

  @State private var name = ""
  @State private var words = ""
  @State private var spot: PlaceStore.Spot?
  @State private var status = "Choose where it is."
  @State private var busy = false
  @Environment(\.dismiss) private var dismiss

  private var cleanName: String { PlaceRules.clean(name) }

  var body: some View {
    NavigationStack {
      Form {
        Section("Name") {
          TextField("Factory, home, Rao's office", text: $name)
        }
        Section("Where it is") {
          Button("Use where I am now") {
            find { await store.here() }
          }
          TextField("Or search: a name or an address", text: $words)
            .submitLabel(.search)
            .onSubmit { find { await store.search(words) } }
          Button("Search") {
            find { await store.search(words) }
          }
          .disabled(words.trimmingCharacters(in: .whitespaces).isEmpty)
          Text(status)
            .foregroundStyle(spot == nil ? Theme.muted : Theme.good)
        }
      }
      .disabled(busy)
      .scrollContentBackground(.hidden)
      .background(Theme.ground)
      .navigationTitle("Add a place")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Save") {
            if let spot { store.save(name: cleanName, latitude: spot.latitude, longitude: spot.longitude) }
            dismiss()
          }
          .disabled(cleanName.isEmpty || spot == nil)
        }
      }
    }
    .tint(Theme.accent)
    .presentationDetents([.large])
    .preferredColorScheme(.dark)
  }

  private func find(_ look: @escaping () async -> PlaceStore.Spot?) {
    busy = true
    status = "Looking."
    Task {
      spot = await look()
      if let spot {
        status = spot.name.map { "Found: \($0)." } ?? "Got where you are now."
      } else {
        status = "Could not find it. Check that Location is allowed for Jarvis."
      }
      busy = false
    }
  }
}

private struct PlaceReminderAdder: View {
  @ObservedObject var store: PlaceStore

  @State private var title = ""
  @State private var placeID: UUID?
  @State private var onArrive = true
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      Form {
        Section("Remind me to") {
          TextField("Collect the samples", text: $title, axis: .vertical)
        }
        Section("Where") {
          Picker("Place", selection: $placeID) {
            ForEach(store.places) { place in
              Text(Format.capitalized(place.name)).tag(Optional(place.id))
            }
          }
          Picker("When", selection: $onArrive) {
            Text("When I reach it").tag(true)
            Text("When I leave it").tag(false)
          }
          .pickerStyle(.segmented)
        }
      }
      .scrollContentBackground(.hidden)
      .background(Theme.ground)
      .navigationTitle("Reminder at a place")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Save") {
            if let placeID {
              Task { await store.askPermission() }
              store.addReminder(title: title, placeID: placeID, onArrive: onArrive)
            }
            dismiss()
          }
          .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || placeID == nil)
        }
      }
    }
    .tint(Theme.accent)
    .presentationDetents([.medium, .large])
    .preferredColorScheme(.dark)
    .onAppear { if placeID == nil { placeID = store.places.first?.id } }
  }
}
