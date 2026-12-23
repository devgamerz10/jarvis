// Places Dev saved, and the reminders that wait for one of them. iOS watches the
// places itself and shows the notification, so Jarvis does not run in the
// background or follow the phone for this.

import Combine
import CoreLocation
import Foundation
import JarvisCore
import MapKit
import UserNotifications

@MainActor
final class PlaceStore: NSObject, ObservableObject, CLLocationManagerDelegate {
  static let categoryID = "jarvis.place"
  static let doneActionID = "jarvis.place.done"
  static let groupKey = "placeGroup"
  /// iOS watches at most 20 places for one app.
  static let mostGroups = 16

  @Published private(set) var places: [Place] = []
  @Published private(set) var reminders: [PlaceReminder] = []
  @Published private(set) var allowed = true

  /// Called after every change, so the notifications are rebuilt.
  var onChange: (() -> Void)?

  private let placeFile = JSONFile<Place>(name: "places")
  private let reminderFile = JSONFile<PlaceReminder>(name: "place-reminders")
  private let manager = CLLocationManager()
  /// The notifications iOS is holding for one visit only, and the reminders in each. One
  /// that iOS no longer holds has been shown.
  private static let armedKey = "armedPlaces"
  private var armed: [String: [String]] = [:]
  private var armedRound = 0
  /// A reminder already shown stays in the list this long, in case it was missed.
  private static let shownKept: TimeInterval = 7 * 24 * 60 * 60
  private var fixWaiters: [CheckedContinuation<Spot?, Never>] = []
  private var fixRound = 0
  private var permissionWaiters: [CheckedContinuation<Void, Never>] = []

  struct Spot: Equatable, Identifiable {
    let id = UUID()
    var name: String?
    /// The address under the name, when Apple Maps gives one.
    var detail: String?
    var latitude: Double
    var longitude: Double
  }

  override init() {
    super.init()
    manager.delegate = self
    manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    places = placeFile.load()
    reminders = reminderFile.load()
    armed = UserDefaults.standard.dictionary(forKey: Self.armedKey) as? [String: [String]] ?? [:]
    refreshAllowed()
  }

  // MARK: Reading

  func place(_ id: UUID) -> Place? { places.first { $0.id == id } }

  /// The reminders still to come, and those already shown; newest first.
  var stillWaiting: [PlaceReminder] { reminders.filter(\.isWaiting).sorted { $0.createdAt > $1.createdAt } }
  var shown: [PlaceReminder] {
    reminders.filter { !$0.isWaiting }.sorted { ($0.firedAt ?? $0.createdAt) > ($1.firedAt ?? $1.createdAt) }
  }

  func waiting(at id: UUID) -> Int { reminders.filter { $0.placeID == id && $0.isWaiting }.count }

  /// One notification: a place, a direction, once or on every visit, and what waits there.
  struct Group {
    let place: Place
    let onArrive: Bool
    let every: Bool
    let reminders: [PlaceReminder]

    var key: String { place.id.uuidString + "|" + (onArrive ? "in" : "out") + (every ? "|every" : "") }
  }


  var groups: [Group] {
    var result: [Group] = []
    for place in places {
      for arriving in [true, false] {
        for every in [false, true] {
          let here = reminders
            .filter {
              $0.placeID == place.id && $0.onArrive == arriving && $0.isEveryVisit == every && $0.isWaiting
            }
            .sorted { $0.createdAt < $1.createdAt }
          if !here.isEmpty {
            result.append(Group(place: place, onArrive: arriving, every: every, reminders: here))
          }
        }
      }
    }
    return Array(result.prefix(Self.mostGroups))
  }

  // MARK: Changes

  /// Applies a spoken command and gives back the sentence to speak.
  func handle(_ command: PlaceCommand, now: Date) async -> String {
    switch command {
    case .savePlace(let name):
      guard let here = await here() else {
        return "I could not get your location. Open Jarvis and save the place from Places."
      }
      save(name: name, latitude: here.latitude, longitude: here.longitude)
      return "Saved this place as \(Format.capitalized(name))."
    case .remind(let title, let spoken, let onArrive, let every):
      guard let place = PlaceRules.find(spoken, in: places) else {
        return "I do not have a place called \(spoken) yet. When you are there, say: save this place as \(spoken)."
      }
      // iOS watches a limited number of places; past that a reminder would never fire.
      let watched = groups.contains { $0.place.id == place.id && $0.onArrive == onArrive && $0.every == every }
      if groups.count >= Self.mostGroups && !watched {
        return "I am already watching as many places as iOS allows. Finish one of those reminders first."
      }
      await askPermission()
      addReminder(title: title, placeID: place.id, onArrive: onArrive, every: every, now: now)
      let name = Format.capitalized(place.name)
      let tail = allowed ? "" : " Allow Location for Jarvis in Settings, or it cannot fire."
      return "Okay. I will remind you to \(title) \(every ? "every time" : "when") you \(onArrive ? "reach" : "leave") \(name)." + tail
    }
  }

  /// Adds the place, or moves the one already saved under that name.
  func save(name: String, latitude: Double, longitude: Double) {
    let clean = PlaceRules.clean(name)
    guard !clean.isEmpty else { return }
    var next = places
    if let index = next.firstIndex(where: { PlaceRules.clean($0.name) == clean }) {
      next[index].latitude = latitude
      next[index].longitude = longitude
    } else {
      next.append(Place(name: clean, latitude: latitude, longitude: longitude))
    }
    places = next
    placeFile.save(next)
    onChange?()
  }

  func deletePlace(_ id: UUID) {
    places.removeAll { $0.id == id }
    reminders.removeAll { $0.placeID == id }
    placeFile.save(places)
    reminderFile.save(reminders)
    onChange?()
  }

  func addReminder(title: String, placeID: UUID, onArrive: Bool, every: Bool = false, now: Date = Date()) {
    let clean = title.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !clean.isEmpty, place(placeID) != nil else { return }
    reminders.append(PlaceReminder(
      title: clean, placeID: placeID, onArrive: onArrive, createdAt: now, everyVisit: every ? true : nil))
    reminderFile.save(reminders)
    onChange?()
  }

  func finish(_ id: UUID) {
    reminders.removeAll { $0.id == id }
    reminderFile.save(reminders)
    onChange?()
  }

  /// Waits for the next visit again.
  func remindAgain(_ id: UUID) {
    guard let index = reminders.firstIndex(where: { $0.id == id }) else { return }
    reminders[index].firedAt = nil
    reminderFile.save(reminders)
    onChange?()
  }

  /// "Done" on the notification: the reminders it showed. Ones for every visit stay.
  func finishGroup(_ key: String) {
    if !key.contains("|") {
      let ids = Set(key.split(separator: ",").map(String.init))
      reminders.removeAll { ids.contains($0.id.uuidString) && !$0.isEveryVisit }
      reminderFile.save(reminders)
      onChange?()
      return
    }
    // A notification from an older version names the place and the direction.
    let parts = key.split(separator: "|").map(String.init)
    guard parts.count == 2, let id = UUID(uuidString: parts[0]) else { return }
    let arriving = parts[1] == "in"
    reminders.removeAll { $0.placeID == id && $0.onArrive == arriving }
    reminderFile.save(reminders)
    onChange?()
  }

  // MARK: Notifications

  /// Marks the reminders whose notification iOS has shown, so they are not set again.
  /// Called before the notifications are cleared to be rebuilt.
  func noteShown() async {
    let before = armed
    let round = armedRound
    if !before.isEmpty {
      let held = Set(await UNUserNotificationCenter.current().pendingNotificationRequests().map(\.identifier))
      // Rebuilt by someone else meanwhile: what iOS holds no longer says what was shown.
      guard round == armedRound else { return }
      let gone = Set(before.filter { !held.contains($0.key) }.values.flatMap { $0 })
      if !gone.isEmpty {
        for index in reminders.indices where gone.contains(reminders[index].id.uuidString) {
          reminders[index].firedAt = Date()
        }
        setArmed(before.filter { held.contains($0.key) })
        reminderFile.save(reminders)
      }
    }
    let oldest = Date().addingTimeInterval(-Self.shownKept)
    let kept = reminders.filter { $0.isWaiting || ($0.firedAt ?? .distantFuture) >= oldest }
    if kept.count != reminders.count {
      reminders = kept
      reminderFile.save(kept)
    }
  }

  /// Every notification is about to be cleared: one that is missing now was not shown.
  func disarm() { setArmed([:]) }

  private func setArmed(_ next: [String: [String]]) {
    armed = next
    armedRound += 1
    UserDefaults.standard.set(next, forKey: Self.armedKey)
  }

  /// Replaces the place notifications. Called after the timed ones are rebuilt.
  func schedule() async {
    let center = UNUserNotificationCenter.current()
    disarm()
    let old = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix("place-") }
    center.removePendingNotificationRequests(withIdentifiers: old)
    for group in groups {
      let key = group.key
      let region = CLCircularRegion(
        center: CLLocationCoordinate2D(latitude: group.place.latitude, longitude: group.place.longitude),
        radius: group.place.radius, identifier: key)
      region.notifyOnEntry = group.onArrive
      region.notifyOnExit = !group.onArrive
      let content = UNMutableNotificationContent()
      content.title = "Jarvis"
      content.body = PlaceRules.alertText(
        titles: group.reminders.map { Format.capitalized($0.title) }, place: Format.capitalized(group.place.name), onArrive: group.onArrive)
      content.sound = .default
      let ids = group.reminders.map { $0.id.uuidString }
      // Nothing to mark done on one that comes back every visit.
      if !group.every { content.categoryIdentifier = Self.categoryID }
      content.userInfo = [Self.groupKey: ids.joined(separator: ",")]
      let request = UNNotificationRequest(
        identifier: "place-" + key, content: content,
        trigger: UNLocationNotificationTrigger(region: region, repeats: group.every))
      do {
        try await center.add(request)
        if !group.every { setArmed(armed.merging([request.identifier: ids]) { _, new in new }) }
      } catch {}
    }
  }

  // MARK: Location

  func askPermission() async {
    if manager.authorizationStatus == .notDetermined {
      await withCheckedContinuation { waiter in
        permissionWaiters.append(waiter)
        manager.requestWhenInUseAuthorization()
      }
    }
    refreshAllowed()
  }

  /// Where the phone is now, or nil when iOS will not say.
  func here() async -> Spot? {
    await askPermission()
    guard allowed else { return nil }
    fixRound += 1
    let round = fixRound
    // iOS can take a long time indoors: give up after ten seconds instead of hanging.
    Task { [weak self] in
      try? await Task.sleep(nanoseconds: 10_000_000_000)
      guard let self, self.fixRound == round else { return }
      self.deliver(nil)
    }
    return await withCheckedContinuation { waiter in
      fixWaiters.append(waiter)
      manager.requestLocation()
    }
  }

  /// Up to six places Apple Maps finds for the words, nearest matches first.
  func searchAll(_ words: String) async -> [Spot] {
    let request = MKLocalSearch.Request()
    request.naturalLanguageQuery = words
    guard let items = try? await MKLocalSearch(request: request).start().mapItems else { return [] }
    return items.prefix(6).compactMap { item in
      let found: CLLocation? = item.location
      guard let found else { return nil }
      return Spot(
        name: item.name, detail: item.placemark.title,
        latitude: found.coordinate.latitude, longitude: found.coordinate.longitude)
    }
  }

  /// The first place Apple Maps finds for the words, or nil.
  func search(_ words: String) async -> Spot? {
    let request = MKLocalSearch.Request()
    request.naturalLanguageQuery = words
    guard let item = try? await MKLocalSearch(request: request).start().mapItems.first else { return nil }
    let found: CLLocation? = item.location
    guard let found else { return nil }
    return Spot(name: item.name, latitude: found.coordinate.latitude, longitude: found.coordinate.longitude)
  }

  private func refreshAllowed() {
    switch manager.authorizationStatus {
    case .denied, .restricted: allowed = false
    default: allowed = true
    }
  }

  private func deliver(_ spot: Spot?) {
    fixRound += 1
    let waiters = fixWaiters
    fixWaiters = []
    for waiter in waiters { waiter.resume(returning: spot) }
  }

  nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
    let spot = locations.last.map {
      Spot(name: nil, latitude: $0.coordinate.latitude, longitude: $0.coordinate.longitude)
    }
    Task { @MainActor in self.deliver(spot) }
  }

  nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
    Task { @MainActor in self.deliver(nil) }
  }

  nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
    Task { @MainActor in
      guard self.manager.authorizationStatus != .notDetermined else { return }
      self.refreshAllowed()
      let waiters = self.permissionWaiters
      self.permissionWaiters = []
      for waiter in waiters { waiter.resume() }
    }
  }
}
