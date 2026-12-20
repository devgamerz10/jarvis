// Compiled into both the app and the widget extension: what the app leaves for
// the Home Screen and Lock Screen widgets, and where.
//
// The two can only share a file through an App Group. Sideloading tools sign the
// app again with the owner's Apple ID and may register the group under a new
// name, so the name is looked up at run time: the one this build asks for, then
// the ones in the signing profile. When no group is there, `folder` is nil, the
// app writes nothing and the widgets say so instead of going blank.

import Foundation
import JarvisCore

/// What the widgets draw from. Small on purpose: no notes, nothing older than needed.
struct WidgetSnapshot: Codable, Equatable {
  struct Money: Codable, Equatable {
    var paise: Int
    var isIncome: Bool
    var date: Date
  }

  /// Meetings and reminders: every open one, and those done in the last two days.
  var items: [Item]
  /// Money entries of the last two months.
  var money: [Money]
}

enum WidgetShare {
  /// The group this build asks for (signing/*.entitlements).
  static let wantedGroup = "group.com.devgamerz.jarvis"
  /// The link scheme the widgets open the app with (app/Info.plist).
  static let scheme = "jarvisglasses"

  private static let fileName = "widgets.json"
  private static let groupsKey = "com.apple.security.application-groups"

  /// The shared folder; nil when this copy of Jarvis was signed without a group.
  static let folder: URL? = {
    for group in candidates() {
      if let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) {
        return url
      }
    }
    return nil
  }()

  static var isAvailable: Bool { folder != nil }

  /// False when there is no shared folder or the file could not be written.
  @discardableResult
  static func write(_ snapshot: WidgetSnapshot) -> Bool {
    guard let folder else { return false }
    guard let data = try? JSONEncoder().encode(snapshot) else { return false }
    do {
      // Readable on the Lock Screen once the phone has been unlocked after a restart.
      try data.write(
        to: folder.appendingPathComponent(fileName),
        options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
      return true
    } catch {
      return false
    }
  }

  /// Nil when there is no shared folder, no file yet, or a file this build cannot read.
  static func read() -> WidgetSnapshot? {
    guard let folder else { return nil }
    guard let data = try? Data(contentsOf: folder.appendingPathComponent(fileName)) else { return nil }
    return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
  }

  // MARK: - Finding the group

  private static func candidates() -> [String] {
    var names = [wantedGroup]
    let bundle = Bundle.main.bundleURL
    var profiles = [bundle]
    // The extension sits in Jarvis.app/PlugIns: the app's own profile is two folders up.
    if bundle.pathExtension == "appex" {
      profiles.append(bundle.deletingLastPathComponent().deletingLastPathComponent())
    }
    for profile in profiles {
      for name in groups(inProfileOf: profile) where !names.contains(name) {
        names.append(name)
      }
    }
    return names
  }

  /// The groups in a bundle's `embedded.mobileprovision`: a signed file with a
  /// plain property list inside, from "<?xml" to "</plist>".
  private static func groups(inProfileOf bundle: URL) -> [String] {
    let url = bundle.appendingPathComponent("embedded.mobileprovision")
    guard let data = try? Data(contentsOf: url) else { return [] }
    guard let start = data.range(of: Data("<?xml".utf8)) else { return [] }
    let rest: Range<Data.Index> = start.lowerBound..<data.endIndex
    guard let end = data.range(of: Data("</plist>".utf8), options: [], in: rest) else { return [] }
    let inner = data.subdata(in: start.lowerBound..<end.upperBound)
    guard let parsed = try? PropertyListSerialization.propertyList(from: inner, options: [], format: nil) else {
      return []
    }
    guard let plist = parsed as? [String: Any] else { return [] }
    guard let entitlements = plist["Entitlements"] as? [String: Any] else { return [] }
    return entitlements[groupsKey] as? [String] ?? []
  }
}
