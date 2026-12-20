// Money: the month's spent, received and net at the top, the business and
// personal split, where the money went with a thin bar for each budget, the
// entries newest first (swipe to delete, tap to edit) and the budgets.
// The arrows step through the months; the plus adds an entry by hand.

import JarvisCore
import SwiftUI

/// What the entry sheet is editing.
private enum MoneyEditTarget: Identifiable {
  case new
  case entry(MoneyEntry)
  case bill(BillPrefill)

  var id: String {
    switch self {
    case .new: return "new"
    case .bill: return "bill"
    case .entry(let entry): return entry.id.uuidString
    }
  }
}

/// What the budget sheet is editing.
private enum MoneyBudgetTarget: Identifiable {
  case new
  case budget(Budget)

  var id: String {
    switch self {
    case .new: return "new"
    case .budget(let budget): return budget.category.rawValue
    }
  }
}

struct MoneyScreen: View {
  @ObservedObject var store: MoneyStore
  @ObservedObject var capture: CaptureRequest

  @State private var editing: MoneyEditTarget?
  @State private var budgeting: MoneyBudgetTarget?
  @State private var pendingDelete: MoneyEntry?
  @State private var scanningBill = false

  var body: some View {
    TimelineView(.everyMinute) { context in
      content(now: context.date)
    }
    .background(Backdrop(layout: .status))
    .sheet(item: $editing) { target in
      entryEditor(target)
    }
    .onChange(of: capture.wantsBill, initial: true) { _, wanted in
      guard wanted else { return }
      capture.wantsBill = false
      scanningBill = true
    }
    .billScanner(start: $scanningBill) { editing = .bill($0) }
    .sheet(item: $budgeting) { target in
      budgetEditor(target)
    }
    // A full swipe must not delete at once.
    .alert("Delete this entry?", isPresented: deleteAsked, presenting: pendingDelete) { entry in
      Button("Delete", role: .destructive) { store.delete(entry.id) }
      Button("Cancel", role: .cancel) {}
    } message: { _ in
      Text("This cannot be undone.")
    }
  }

  private var deleteAsked: Binding<Bool> {
    Binding(
      get: { pendingDelete != nil },
      set: { if !$0 { pendingDelete = nil } })
  }

  private func content(now: Date) -> some View {
    let summary = store.summary
    let previous = store.previousSummary
    let lines = MoneyMath.budgetLines(summary, budgets: store.budgets)
    let isCurrent = store.isCurrentMonth(now: now)
    let mascot = mascotLine(summary: summary, lines: lines, isCurrent: isCurrent)
    return List {
      MoneyHeader(
        title: monthTitle(summary.start, now: now),
        canGoForward: !isCurrent,
        onBack: { store.stepMonth(by: -1) },
        onForward: { store.stepMonth(by: 1) },
        onAdd: { editing = .new })
        .padding(.top, Theme.Space.x12)
        .bareRow(below: Theme.Space.x12)

      Button { scanningBill = true } label: {
        CaptureButtonLabel(title: "Scan a bill", symbol: "doc.text.viewfinder", isMain: false)
      }
      .buttonStyle(PressStyle())
      .accessibilityHint("Photographs a bill and fills in a new entry for you to check.")
      .bareRow(below: Theme.Space.x16)

      MascotLine(mood: mascot.mood, text: mascot.text)
        .bareRow(below: Theme.Space.x16)

      MoneyTotalsCard(
        summary: summary,
        previous: previous,
        previousName: monthName(previous.start))
        .bareRow(below: Theme.Space.x16)

      categorySection(summary: summary, lines: lines)
      entrySection(summary: summary, now: now)
      budgetSection()
    }
    .bareList()
  }

  // MARK: Sections

  @ViewBuilder
  private func categorySection(summary: MonthSummary, lines: [BudgetLine]) -> some View {
    let rows = MoneyCategoryFigure.rows(summary: summary, lines: lines)
    if !rows.isEmpty {
      let count = rows.count + 1
      MoneyCardHeader(text: "Where it went")
        .cardRow(.first)
      ForEach(Array(rows.enumerated()), id: \.element.category) { index, row in
        MoneyCategoryRow(figure: row)
          .cardRow(CardPart.of(index: index + 1, count: count), below: Theme.Space.x16)
      }
    }
  }

  @ViewBuilder
  private func entrySection(summary: MonthSummary, now: Date) -> some View {
    if summary.entries.isEmpty {
      Text("Nothing recorded in \(monthName(summary.start)). Press the talk button and say something like \u{201C}spent 450 on lunch\u{201D}, or tap the plus to add one by hand.")
        .textRole(.body)
        .foregroundStyle(Theme.soft)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, Theme.Space.x16)
        .padding(.horizontal, Theme.Space.x18)
        .glassPanel()
        .bareRow(below: Theme.Space.x16)
    } else {
      let count = summary.entries.count + 1
      MoneyCardHeader(text: "Entries")
        .cardRow(.first)
      ForEach(Array(summary.entries.enumerated()), id: \.element.id) { index, entry in
        Button { editing = .entry(entry) } label: {
          MoneyEntryRow(entry: entry, now: now)
        }
        .buttonStyle(PressStyle())
        .cardRow(CardPart.of(index: index + 1, count: count), below: Theme.Space.x16)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
          // No destructive role: the row must stay until the delete is confirmed.
          Button { pendingDelete = entry } label: {
            Label("Delete", systemImage: "trash")
          }
          .tint(.red)
        }
        .accessibilityHint("Opens the editor. Swipe to delete.")
      }
    }
  }

  @ViewBuilder
  private func budgetSection() -> some View {
    let budgets = store.budgets.filter { $0.monthlyPaise > 0 }
    let free = freeCategories
    let count = budgets.count + (free.isEmpty ? 1 : 2)
    MoneyCardHeader(text: "Budgets")
      .cardRow(.first)
    ForEach(Array(budgets.enumerated()), id: \.element.category) { index, budget in
      Button { budgeting = .budget(budget) } label: {
        MoneyBudgetRow(budget: budget)
      }
      .buttonStyle(PressStyle())
      .cardRow(CardPart.of(index: index + 1, count: count))
      .accessibilityHint("Opens the budget.")
    }
    if !free.isEmpty {
      Button { budgeting = .new } label: {
        MoneyAddBudgetRow(isFirst: budgets.isEmpty)
      }
      .buttonStyle(PressStyle())
      .cardRow(CardPart.of(index: count - 1, count: count))
    }
  }

  // MARK: Sheets

  @ViewBuilder
  private func entryEditor(_ target: MoneyEditTarget) -> some View {
    switch target {
    case .new:
      MoneyEntryEditor(
        entry: nil,
        now: newEntryDate(now: Date()),
        onSave: { store.add($0) })
    case .bill(let prefill):
      MoneyEntryEditor(
        entry: nil,
        now: prefill.date,
        prefill: prefill,
        onSave: { store.add($0) })
    case .entry(let entry):
      MoneyEntryEditor(
        entry: entry,
        onSave: { store.update($0) },
        onDelete: { store.delete(entry.id) })
    }
  }

  @ViewBuilder
  private func budgetEditor(_ target: MoneyBudgetTarget) -> some View {
    switch target {
    case .new:
      MoneyBudgetEditor(
        budget: nil,
        free: freeCategories,
        onSave: { store.setBudget($0, paise: $1) })
    case .budget(let budget):
      MoneyBudgetEditor(
        budget: budget,
        free: [],
        onSave: { store.setBudget($0, paise: $1) },
        onRemove: { store.removeBudget(budget.category) })
    }
  }

  // MARK: Helpers

  /// Spending categories that have no budget yet.
  private var freeCategories: [MoneyCategory] {
    MoneyCategory.expenseCategories.filter { store.budget(for: $0) == nil }
  }

  /// Today when the screen shows this month, otherwise midday on the 1st of the month shown.
  private func newEntryDate(now: Date) -> Date {
    if store.isCurrentMonth(now: now) { return now }
    return store.calendar.date(byAdding: .hour, value: 12, to: store.selectedMonth) ?? store.selectedMonth
  }

  private func monthName(_ start: Date) -> String {
    let symbols = store.calendar.monthSymbols
    let month = store.calendar.component(.month, from: start)
    return symbols.indices.contains(month - 1) ? symbols[month - 1] : ""
  }

  /// "December", or "December 2025" outside the current year.
  private func monthTitle(_ start: Date, now: Date) -> String {
    let name = monthName(start)
    let year = store.calendar.component(.year, from: start)
    if year == store.calendar.component(.year, from: now) { return name }
    return "\(name) \(year)"
  }

  private func mascotLine(summary: MonthSummary, lines: [BudgetLine], isCurrent: Bool)
    -> (mood: MascotMood, text: String)
  {
    if let over = lines.first(where: { $0.status == .over }), let text = MoneyPhrases.budgetWarning(over) {
      return (.oops, text)
    }
    if let near = lines.first(where: { $0.status == .near }) {
      return (.think, "\(near.category.name) is at \(near.percent)% of its budget.")
    }
    if summary.entries.isEmpty {
      return (.calm, isCurrent ? "Tell me what you spend or receive and it lands here." : "Nothing was recorded that month.")
    }
    if isCurrent {
      return (.happy, MoneyPhrases.monthTotal(spentPaise: summary.spentPaise, receivedPaise: summary.receivedPaise))
    }
    let spent = MoneyPhrases.rupees(summary.spentPaise)
    let received = MoneyPhrases.rupees(summary.receivedPaise)
    return (.calm, "In \(monthName(summary.start)) you spent \(spent) and received \(received).")
  }
}
