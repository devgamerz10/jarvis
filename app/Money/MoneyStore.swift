// Money: entries and budgets on disk, the spoken commands, and the month the
// screen is showing.

import Combine
import Foundation
import JarvisCore

@MainActor
final class MoneyStore: ObservableObject {
  @Published private(set) var entries: [MoneyEntry] = []
  @Published private(set) var budgets: [Budget] = []
  /// The first moment of the month the screen shows.
  @Published private(set) var selectedMonth: Date

  let calendar: Calendar
  private let entryFile = JSONFile<MoneyEntry>(name: "money")
  private let budgetFile = JSONFile<Budget>(name: "budgets")

  init(calendar: Calendar = .current, now: Date = Date()) {
    self.calendar = calendar
    selectedMonth = MoneyMath.monthStart(of: now, calendar: calendar)
    entries = entryFile.load()
    budgets = budgetFile.load()
  }

  // MARK: - Speech

  /// Applies a spoken command and returns the sentence to speak.
  /// What to ask before this command is carried out; nil when it only answers.
  func question(for command: MoneyCommand, now: Date, gujarati: Bool) -> Confirmation? {
    switch command {
    case .entry(let draft):
      return .money(draft.entry(now: now, calendar: calendar), now: now, calendar: calendar, gujarati: gujarati)
    case .setBudget(let budget):
      return .budget(budget, gujarati: gujarati)
    case .monthTotal:
      return nil
    }
  }

  /// Carries out a command that was agreed to.
  func handle(_ command: MoneyCommand, now: Date) -> String {
    switch command {
    case .entry(let draft):
      let entry = draft.entry(now: now, calendar: calendar)
      add(entry)
      return sentence(Confirmation.saved, then: warning(after: entry))
    case .setBudget(let budget):
      setBudget(budget)
      return MoneyPhrases.budgetSet(budget)
    case .monthTotal:
      let month = MoneyMath.month(of: now, entries: entries, calendar: calendar)
      return MoneyPhrases.monthTotal(spentPaise: month.spentPaise, receivedPaise: month.receivedPaise)
    }
  }

  // MARK: - Entries

  func add(_ entry: MoneyEntry) {
    var next = entries
    next.removeAll { $0.id == entry.id }
    next.append(entry)
    commitEntries(next)
    selectedMonth = MoneyMath.monthStart(of: entry.date, calendar: calendar)
  }

  func update(_ entry: MoneyEntry) {
    guard let index = entries.firstIndex(where: { $0.id == entry.id }) else { return }
    var next = entries
    next[index] = entry
    commitEntries(next)
  }

  func delete(_ id: UUID) {
    guard entries.contains(where: { $0.id == id }) else { return }
    commitEntries(entries.filter { $0.id != id })
  }

  // MARK: - Budgets

  /// Sets a monthly budget, in place of an earlier one for the same thing.
  func setBudget(_ budget: Budget) {
    var next = budgets
    if let place = next.firstIndex(where: { $0.id == budget.id }) {
      next[place] = budget
    } else {
      next.append(budget)
    }
    commitBudgets(next)
  }

  func removeBudget(_ budget: Budget) {
    commitBudgets(budgets.filter { $0.id != budget.id })
  }

  // MARK: - The month on screen

  var summary: MonthSummary {
    MoneyMath.month(of: selectedMonth, entries: entries, calendar: calendar)
  }

  var previousSummary: MonthSummary {
    MoneyMath.previousMonth(of: selectedMonth, entries: entries, calendar: calendar)
  }

  func stepMonth(by months: Int) {
    selectedMonth = MoneyMath.month(months, from: selectedMonth, calendar: calendar)
  }

  func showMonth(of date: Date) {
    selectedMonth = MoneyMath.monthStart(of: date, calendar: calendar)
  }

  /// True while the screen shows the month holding `now`.
  func isCurrentMonth(now: Date) -> Bool {
    calendar.isDate(selectedMonth, equalTo: now, toGranularity: .month)
  }

  // MARK: - Helpers

  /// What to say about every budget this expense counts towards, when near or over.
  private func warning(after entry: MoneyEntry) -> String? {
    let month = MoneyMath.month(of: entry.date, entries: entries, calendar: calendar)
    let warnings = MoneyMath.budgetLines(month, budgets: budgets.filter { $0.covers(entry) })
      .compactMap { MoneyPhrases.budgetWarning($0) }
    return warnings.isEmpty ? nil : warnings.joined(separator: " ")
  }

  private func sentence(_ first: String, then second: String?) -> String {
    guard let second else { return first }
    return first + " " + second
  }

  private func commitBudgets(_ next: [Budget]) {
    budgets = next
    budgetFile.save(next)
  }

  private func commitEntries(_ next: [MoneyEntry]) {
    entries = next
    entryFile.save(next)
  }
}
