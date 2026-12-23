// Keeps the widgets' copy of the day up to date: whenever the saved items or the
// money entries change, a small file goes to the shared folder and the widgets
// are asked to draw again. Without a shared folder (see shared/WidgetShare.swift)
// nothing is written and the widgets show their own message.

import Combine
import Foundation
import JarvisCore
import UIKit
import WidgetKit

@MainActor
final class WidgetFeed {
  static let shared = WidgetFeed()

  /// Done items stay in the widgets' list this long (they show only on their own day).
  private static let doneKept: TimeInterval = 2 * 24 * 60 * 60
  /// Money older than this cannot be in the month a widget shows.
  private static let moneyKept: TimeInterval = 62 * 24 * 60 * 60
  private static let pause: UInt64 = 400_000_000

  private var watch: Set<AnyCancellable> = []
  private var pending: Task<Void, Never>?
  private var last: WidgetSnapshot?

  private init() {}

  /// Called once at launch, after the runtime exists.
  func start() {
    guard watch.isEmpty else { return }
    let runtime = AppRuntime.shared
    runtime.store.$items
      .sink { [weak self] _ in Task { @MainActor in self?.schedule() } }
      .store(in: &watch)
    NotificationCenter.default.publisher(for: UIApplication.willResignActiveNotification)
      .sink { [weak self] _ in Task { @MainActor in self?.pushNow() } }
      .store(in: &watch)
    runtime.money.$entries
      .sink { [weak self] _ in Task { @MainActor in self?.schedule() } }
      .store(in: &watch)
  }

  /// Writes now. For a tick on the widget itself, which redraws as soon as this returns,
  /// and for leaving the app, when the Home Screen is about to show the widget.
  func pushNow() {
    pending?.cancel()
    pending = nil
    push()
  }

  /// Several changes in a row become one write.
  private func schedule() {
    pending?.cancel()
    pending = Task { @MainActor [weak self] in
      try? await Task.sleep(nanoseconds: WidgetFeed.pause)
      if Task.isCancelled { return }
      self?.push()
    }
  }

  private func push() {
    let runtime = AppRuntime.shared
    let now = Date()
    let doneAfter = now.addingTimeInterval(-WidgetFeed.doneKept)
    let moneyAfter = now.addingTimeInterval(-WidgetFeed.moneyKept)
    let items = runtime.store.items.filter { item in
      if item.kind == .note { return false }
      if let doneAt = item.doneAt { return doneAt > doneAfter }
      return true
    }
    let money = runtime.money.entries
      .filter { $0.date > moneyAfter }
      .map { WidgetSnapshot.Money(paise: $0.paise, isIncome: $0.isIncome, date: $0.date) }
    let snapshot = WidgetSnapshot(items: items, money: money, changedAt: now)
    if let last, last.items == items, last.money == money { return }
    if WidgetShare.write(snapshot) {
      last = snapshot
      // The list first: it is the one he taps and watches.
      for kind in ["JarvisTodo", "JarvisUpNext", "JarvisToday", "JarvisMoney"] {
        WidgetCenter.shared.reloadTimelines(ofKind: kind)
      }
    }
  }
}
