// Places: the reminders waiting for a place, then the saved places. A reminder is
// swiped right when it is done; a place is added from where the phone is now or
// by searching for it.

import JarvisCore
import SwiftUI

struct PlacesScreen: View {
  @ObservedObject var store: PlaceStore

  @State private var addingPlace = false
  @State private var addingReminder = false
  @State private var pendingDelete: Place?

  var body: some View {
    List {
      HStack(alignment: .center, spacing: Theme.Space.x8) {
        Text("Places")
          .textRole(.title)
          .foregroundStyle(Theme.text)
          .accessibilityAddTraits(.isHeader)
        Spacer(minLength: Theme.Space.x8)
        GlassChip(text: "\(store.stillWaiting.count) waiting")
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

      ForEach(store.stillWaiting) { reminder in
        PlaceLine(
          symbol: reminder.onArrive ? "arrow.down.to.line" : "arrow.up.forward",
          title: Format.capitalized(reminder.title),
          detail: (reminder.isEveryVisit ? "Every time you " : "Once, when you ") + (reminder.onArrive ? "reach " : "leave ")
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

      if !store.shown.isEmpty {
        Text("Already reminded")
          .textRole(.label)
          .foregroundStyle(Theme.soft)
          .padding(.horizontal, Theme.Space.x6)
          .bareRow(below: Theme.Space.x10)
        ForEach(store.shown) { reminder in
          PlaceLine(
            symbol: "checkmark",
            title: Format.capitalized(reminder.title),
            detail: "Swipe right to be reminded once more at "
              + Format.capitalized(store.place(reminder.placeID)?.name ?? "that place"))
            .bareRow(below: Theme.Space.x12)
            .swipeActions(edge: .leading, allowsFullSwipe: true) {
              Button { store.remindAgain(reminder.id) } label: { Label("Again", systemImage: "arrow.clockwise") }
                .tint(Theme.Blue.mid)
            }
            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
              Button(role: .destructive) { store.finish(reminder.id) } label: {
                Label("Delete", systemImage: "trash")
              }
            }
        }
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
            Button { pendingDelete = place } label: {
              Label("Delete", systemImage: "trash")
            }
            .tint(.red)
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
    .alert(
      "Delete this place?",
      isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
      presenting: pendingDelete
    ) { place in
      Button("Delete", role: .destructive) { store.deletePlace(place.id) }
      Button("Cancel", role: .cancel) {}
    } message: { _ in
      Text("The reminders waiting there are deleted too.")
    }
    .sheet(isPresented: $addingReminder) { PlaceReminderAdder(store: store) }
  }

  private var line: String {
    if !store.allowed { return "Location is off for Jarvis. Allow it in Settings, or these cannot fire." }
    if store.places.isEmpty { return "Save a place first, like your factory or home." }
    if store.stillWaiting.isEmpty {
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
  @State private var found: [PlaceStore.Spot] = []
  @State private var status = ""
  @State private var busy = false
  @FocusState private var searching: Bool
  @Environment(\.dismiss) private var dismiss

  private var cleanName: String { PlaceRules.clean(name) }
  private var cleanWords: String { words.trimmingCharacters(in: .whitespaces) }

  var body: some View {
    NavigationStack {
      Form {
        Section("Name") {
          TextField("Factory, home, Rao's office", text: $name)
        }
        Section {
          Button {
            useHere()
          } label: {
            Label("Use where I am now", systemImage: "location.fill")
          }
          .disabled(busy)
        } header: {
          Text("Where it is")
        }
        Section {
          HStack(spacing: Theme.Space.x8) {
            Image(systemName: "magnifyingglass")
              .foregroundStyle(Theme.muted)
            TextField("A name or an address", text: $words)
              .focused($searching)
              .submitLabel(.search)
              .autocorrectionDisabled()
              .onSubmit { search() }
            if !cleanWords.isEmpty {
              Button("Search") { search() }
                .buttonStyle(.borderless)
                .disabled(busy)
            }
          }
          ForEach(found) { place in
            Button {
              spot = place
              searching = false
              status = ""
            } label: {
              HStack {
                VStack(alignment: .leading, spacing: 2) {
                  Text(place.name ?? "Place")
                    .foregroundStyle(Theme.text)
                  if let detail = place.detail {
                    Text(detail)
                      .textRole(.meta)
                      .foregroundStyle(Theme.muted)
                      .lineLimit(2)
                  }
                }
                Spacer(minLength: Theme.Space.x8)
                if spot == place {
                  Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(Theme.good)
                }
              }
            }
          }
        } header: {
          Text("Or search for it")
        } footer: {
          if busy {
            Label("Looking\u{2026}", systemImage: "hourglass")
          } else if let spot {
            Label(spot.name.map { "Chosen: \($0)" } ?? "Chosen: where you are now", systemImage: "checkmark.circle.fill")
              .foregroundStyle(Theme.good)
          } else if !status.isEmpty {
            Text(status)
          }
        }
      }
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

  private func useHere() {
    busy = true
    status = ""
    Task {
      let here = await store.here()
      busy = false
      if let here {
        spot = here
        found = []
      } else {
        status = store.allowed
          ? "Could not get your location. Try near a window, or search for the place."
          : "Location is switched off for Jarvis. Allow it in Settings > Jarvis > Location."
      }
    }
  }

  private func search() {
    guard !cleanWords.isEmpty else { return }
    busy = true
    status = ""
    Task {
      let results = await store.searchAll(cleanWords)
      busy = false
      found = results
      if results.isEmpty { status = "Nothing found. Try the area or city name too. Search needs the internet." }
    }
  }
}

private struct PlaceReminderAdder: View {
  @ObservedObject var store: PlaceStore

  @State private var title = ""
  @State private var placeID: UUID?
  @State private var onArrive = true
  @State private var every = false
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
          Toggle("Every time", isOn: $every)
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
              store.addReminder(title: title, placeID: placeID, onArrive: onArrive, every: every)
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
