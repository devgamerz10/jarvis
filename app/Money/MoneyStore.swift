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
  func handle(_ command: MoneyCommand, now: Date) -> String {
    switch command {
    case .entry(let draft):
      let entry = draft.entry(now: now, calendar: calendar)
      add(entry)
      return sentence(MoneyPhrases.noted(entry), then: warning(after: entry))
    case .setBudget(let category, let paise):
      setBudget(category, paise: paise)
      return MoneyPhrases.budgetSet(category, paise: paise)
    case .monthTotal:
      let month = MoneyMath.month(of: now, entries: entries, calendar: calendar)
      return MoneyPhrases.monthTotal(spentPaise: month.spentPaise, receivedPaise: month.receivedPaise)
    }
  }

  /// A total read from a scanned bill. Returns the sentence to speak.
  @discardableResult
  func addFromBill(totalPaise: Int, merchant: String?, date: Date, isBusiness: Bool = false) -> String {
    let name = merchant?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    let entry = MoneyEntry(
      paise: totalPaise,
      isIncome: false,
      isBusiness: isBusiness,
      category: MoneyRules.category(for: name),
      note: name,
      date: date)
    add(entry)
    return sentence(
      MoneyPhrases.billNoted(entry, merchant: name.isEmpty ? nil : name),
      then: warning(after: entry))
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

  func budget(for category: MoneyCategory) -> Budget? {
    budgets.first { $0.category == category }
  }

  /// Sets a monthly budget; zero or less removes it.
  func setBudget(_ category: MoneyCategory, paise: Int) {
    var next = budgets.filter { $0.category != category }
    if paise > 0 { next.append(Budget(category: category, monthlyPaise: paise)) }
    next.sort { order($0.category) < order($1.category) }
    budgets = next
    budgetFile.save(next)
  }

  func removeBudget(_ category: MoneyCategory) {
    setBudget(category, paise: 0)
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

  /// The budget sentence to add after an expense, when it is near or over.
  private func warning(after entry: MoneyEntry) -> String? {
    guard !entry.isIncome, let budget = budget(for: entry.category) else { return nil }
    let month = MoneyMath.month(of: entry.date, entries: entries, calendar: calendar)
    let line = BudgetLine(
      category: entry.category,
      spentPaise: month.spent(on: entry.category),
      budgetPaise: budget.monthlyPaise)
    return MoneyPhrases.budgetWarning(line)
  }

  private func sentence(_ first: String, then second: String?) -> String {
    guard let second else { return first }
    return first + " " + second
  }

  private func order(_ category: MoneyCategory) -> Int {
    MoneyCategory.allCases.firstIndex(of: category) ?? 0
  }

  private func commitEntries(_ next: [MoneyEntry]) {
    entries = next
    entryFile.save(next)
  }
}
