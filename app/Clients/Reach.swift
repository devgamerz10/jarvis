// "Call Rao", "WhatsApp Mehta": finds the person among the clients and the scanned
// cards and opens the phone, Messages or WhatsApp. iOS only lets an app open those
// while it is on screen, so from the Action Button a notification carries the button.

import Foundation
import JarvisCore
import UIKit
import UserNotifications

@MainActor
enum Reach {
  static let linkKey = "reachLink"

  /// `confirm` is asked before a call goes out; messages only open a chat he still has to send.
  static func handle(
    _ command: ReachCommand, clients: [Client], cards: [SavedCard], now: Date,
    confirm: (_ name: String, _ phone: String) async -> Bool
  ) async -> String {
    guard case .reach(let way, let spoken) = command else { return "" }

    // Scanned cards count too: they are people Dev has met but not made clients.
    let fromCards = cards.compactMap { card -> Client? in
      guard let name = card.fields.name ?? card.fields.company else { return nil }
      return Client(name: name, company: card.fields.company, phone: card.fields.phones.first, createdAt: card.scannedAt)
    }
    // Every spoken word must belong to the person or their company: a loose match
    // here would phone the wrong man.
    let known = (clients + fromCards).filter { person in
      ClientMatch.isClose(spoken, to: person)
        || person.company.map { ClientMatch.isClose(spoken, to: Client(name: $0, createdAt: now)) } == true
    }
    let rivals = ReachRules.rivals(spoken, among: known)
    if !rivals.isEmpty { return ReachRules.whichOne(rivals) }
    let withNumber = known.filter { $0.phone != nil }
    guard let person = ClientMatch.best(spoken, in: withNumber) ?? ClientMatch.best(spoken, in: known) else {
      return "I do not know anyone called \(Format.capitalized(spoken)). Add them as a client or scan their card first."
    }
    guard let phone = person.phone, let text = ReachRules.link(way, phone: phone), let link = URL(string: text) else {
      return way == .whatsapp && person.phone != nil
        ? "\(person.name)'s number needs its country code for WhatsApp."
        : "I have no phone number for \(person.name)."
    }

    if UIApplication.shared.applicationState == .active {
      if way == .call, await !confirm(person.name, phone) { return Confirmation.notCalled }
      guard await UIApplication.shared.open(link) else {
        return way == .whatsapp ? "WhatsApp would not open. Is it installed?" : "That would not open on this iPhone."
      }
      return ReachRules.doing(way, name: person.name)
    }

    let content = UNMutableNotificationContent()
    content.title = ReachRules.buttonTitle(way, name: person.name)
    content.body = "Tap to open. \(phone)"
    content.sound = nil
    content.interruptionLevel = .timeSensitive
    content.userInfo = [linkKey: text]
    let request = UNNotificationRequest(identifier: "reach-" + UUID().uuidString, content: content, trigger: nil)
    do {
      try await UNUserNotificationCenter.current().add(request)
      return "Tap the notification to \(way == .call ? "call" : "reach") \(person.name)."
    } catch {
      return "Open Jarvis and say it again, and I will \(way == .call ? "call" : "reach") \(person.name)."
    }
  }
}
