// The pieces of the Money screen: header, totals card with the business and
// personal split, category rows with their budget bars, entry rows and
// budget rows. Bars are hand-drawn; nothing here moves.

import JarvisCore
import SwiftUI

// MARK: - Header

/// The month name, arrows to step through months, and the add button.
struct MoneyHeader: View {
  let title: String
  let canGoForward: Bool
  let onBack: () -> Void
  let onForward: () -> Void
  let onAdd: () -> Void

  var body: some View {
    HStack(spacing: Theme.Space.x8) {
      Text(title)
        .textRole(.title)
        .foregroundStyle(Theme.text)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .accessibilityAddTraits(.isHeader)
      Spacer(minLength: Theme.Space.x8)
      MoneyRoundButton(systemImage: "chevron.left", label: "Previous month", action: onBack)
      MoneyRoundButton(systemImage: "chevron.right", label: "Next month", action: onForward)
        .disabled(!canGoForward)
        .opacity(canGoForward ? 1 : 0.4)
      MoneyRoundButton(systemImage: "plus", label: "Add an entry", isPrimary: true, action: onAdd)
    }
  }
}

/// A round icon button, 44 points: glass on the backdrop, or the accent for the main action.
private struct MoneyRoundButton: View {
  let systemImage: String
  let label: String
  var isPrimary = false
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Image(systemName: systemImage)
        .font(.system(size: Theme.Size.controlIcon, weight: .semibold))
        .foregroundStyle(isPrimary ? Theme.onAccent : Theme.text)
        .frame(width: Theme.Size.touch, height: Theme.Size.touch)
        .background {
          if isPrimary {
            Circle().fill(Theme.accent)
          } else {
            GlassSurface(shape: Circle())
          }
        }
        .contentShape(Circle())
    }
    .buttonStyle(PressStyle())
    .accessibilityLabel(label)
  }
}

// MARK: - Totals

/// Spent, with the change from last month, then received and net, then the split.
struct MoneyTotalsCard: View {
  let summary: MonthSummary
  let previous: MonthSummary
  let previousName: String

  private var comparison: String? {
    guard previous.spentPaise > 0 else { return nil }
    let change = summary.spentPaise - previous.spentPaise
    if change == 0 { return "The same as \(previousName)" }
    let amount = MoneyPhrases.rupees(abs(change))
    return change > 0 ? "\(amount) more than \(previousName)" : "\(amount) less than \(previousName)"
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text("Spent")
        .textRole(.label)
        .foregroundStyle(Theme.soft)
      Text(verbatim: MoneyPhrases.rupees(summary.spentPaise))
        .textRole(.display)
        .foregroundStyle(Theme.text)
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .padding(.top, Theme.Space.x4)
      if let comparison {
        Text(verbatim: comparison)
          .textRole(.meta)
          .foregroundStyle(Theme.muted)
          .padding(.top, Theme.Space.x4)
      }
      Rectangle()
        .fill(Theme.Glass.divider)
        .frame(height: Theme.Size.hairline)
        .padding(.vertical, Theme.Space.x16)
        .accessibilityHidden(true)
      HStack(alignment: .top, spacing: Theme.Space.x16) {
        MoneyFigure(label: "Received", value: MoneyPhrases.rupees(summary.receivedPaise))
        MoneyFigure(label: "Net", value: MoneyPhrases.rupees(summary.netPaise))
      }
      if summary.spentPaise > 0 {
        MoneySplitBar(businessPaise: summary.businessSpentPaise, personalPaise: summary.personalSpentPaise)
          .padding(.top, Theme.Space.x18)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.vertical, Theme.Space.x18)
    .padding(.horizontal, Theme.Space.x20)
    .glassPanel()
  }
}

/// A smaller figure with its label beneath.
private struct MoneyFigure: View {
  let label: String
  let value: String

  var body: some View {
    VStack(alignment: .leading, spacing: Theme.Space.x4) {
      Text(verbatim: value)
        .textRole(.cardTitle)
        .foregroundStyle(Theme.text)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
      Text(label)
        .textRole(.meta)
        .foregroundStyle(Theme.muted)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("\(label), \(value)")
  }
}

/// One thin bar split between business and personal spending, named in words below.
private struct MoneySplitBar: View {
  let businessPaise: Int
  let personalPaise: Int

  private var businessShare: CGFloat {
    let total = businessPaise + personalPaise
    guard total > 0 else { return 0 }
    return CGFloat(businessPaise) / CGFloat(total)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: Theme.Space.x8) {
      GeometryReader { geo in
        ZStack(alignment: .leading) {
          Capsule(style: .continuous).fill(Theme.Glass.track)
          Capsule(style: .continuous)
            .fill(Theme.accent)
            .frame(width: geo.size.width * businessShare)
        }
      }
      .frame(height: Theme.Size.trackBar)
      .accessibilityHidden(true)
      HStack(spacing: Theme.Space.x8) {
        MoneyLegend(color: Theme.accent, text: "Business \(MoneyPhrases.rupees(businessPaise))")
        Spacer(minLength: Theme.Space.x8)
        MoneyLegend(color: Theme.Glass.track, text: "Personal \(MoneyPhrases.rupees(personalPaise))")
      }
    }
  }
}

private struct MoneyLegend: View {
  let color: Color
  let text: String

  var body: some View {
    HStack(spacing: Theme.Space.x6) {
      Circle()
        .fill(color)
        .frame(width: Theme.Size.itemDot, height: Theme.Size.itemDot)
        .accessibilityHidden(true)
      Text(verbatim: text)
        .textRole(.meta)
        .foregroundStyle(Theme.soft)
    }
  }
}

// MARK: - Card parts

/// The small heading at the top of a card made of list rows.
struct MoneyCardHeader: View {
  let text: String

  var body: some View {
    Text(text)
      .textRole(.status)
      .foregroundStyle(Theme.soft)
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.top, Theme.Space.x12)
      .padding(.bottom, Theme.Space.x8)
      .padding(.horizontal, Theme.Space.x18)
      .accessibilityAddTraits(.isHeader)
  }
}

/// One category's spending this month, and its budget if it has one.
struct MoneyCategoryFigure {
  let category: MoneyCategory
  let spentPaise: Int
  let line: BudgetLine?

  /// Spending categories largest first, then budgeted categories with nothing spent yet.
  static func rows(summary: MonthSummary, lines: [BudgetLine]) -> [MoneyCategoryFigure] {
    var rows = summary.byCategory.map { total in
      MoneyCategoryFigure(
        category: total.category,
        spentPaise: total.paise,
        line: lines.first(where: { $0.category == total.category }))
    }
    let shown = Set(rows.map(\.category))
    for line in lines where !shown.contains(line.category) {
      rows.append(MoneyCategoryFigure(category: line.category, spentPaise: 0, line: line))
    }
    return rows
  }
}

/// Name and amount; with a budget, a thin bar and its state in words.
struct MoneyCategoryRow: View {
  let figure: MoneyCategoryFigure

  private var amount: String {
    let spent = MoneyPhrases.rupees(figure.spentPaise)
    guard let line = figure.line else { return spent }
    return "\(spent) of \(MoneyPhrases.rupees(line.budgetPaise))"
  }

  var body: some View {
    VStack(alignment: .leading, spacing: Theme.Space.x8) {
      HStack(alignment: .firstTextBaseline, spacing: Theme.Space.x8) {
        Text(verbatim: figure.category.name)
          .textRole(.rowTitle)
          .foregroundStyle(Theme.text)
        Spacer(minLength: Theme.Space.x8)
        Text(verbatim: amount)
          .textRole(.time)
          .foregroundStyle(Theme.soft)
          .lineLimit(1)
          .minimumScaleFactor(0.8)
      }
      if let line = figure.line {
        MoneyBudgetBar(line: line)
        MoneyBudgetState(line: line)
      }
    }
    .padding(.vertical, Theme.Space.x13)
    .padding(.horizontal, Theme.Space.x18)
    .accessibilityElement(children: .combine)
  }
}

/// The thin budget bar: accent while under, the warning colour when near or over.
private struct MoneyBudgetBar: View {
  let line: BudgetLine

  private var fraction: CGFloat {
    guard line.budgetPaise > 0 else { return 0 }
    return min(1, CGFloat(line.spentPaise) / CGFloat(line.budgetPaise))
  }

  var body: some View {
    GeometryReader { geo in
      ZStack(alignment: .leading) {
        Capsule(style: .continuous).fill(Theme.Glass.track)
        Capsule(style: .continuous)
          .fill(line.status == .under ? Theme.accent : Theme.warning)
          .frame(width: geo.size.width * fraction)
      }
    }
    .frame(height: Theme.Size.trackBar)
    .accessibilityHidden(true)
  }
}

/// The budget's state in words, so colour is never the only signal.
private struct MoneyBudgetState: View {
  let line: BudgetLine

  private var text: String {
    let left = MoneyPhrases.rupees(max(0, line.budgetPaise - line.spentPaise))
    switch line.status {
    case .under: return "\(left) left"
    case .near: return "\(line.percent)% used, \(left) left"
    case .over: return "over by \(MoneyPhrases.rupees(line.overByPaise))"
    }
  }

  var body: some View {
    Text(verbatim: text)
      .textRole(line.status == .under ? .meta : .status)
      .foregroundStyle(line.status == .under ? Theme.muted : Theme.warning)
  }
}

// MARK: - Entries

/// One entry: what it was, its category, side and day, and the amount.
struct MoneyEntryRow: View {
  let entry: MoneyEntry
  let now: Date

  private var title: String {
    entry.note.isEmpty ? entry.category.name : Format.capitalized(entry.note)
  }

  private var detail: String {
    var parts: [String] = []
    if !entry.note.isEmpty { parts.append(entry.category.name) }
    if entry.isIncome { parts.append(parts.isEmpty ? "Income" : "income") }
    let side = entry.isBusiness ? "business" : "personal"
    parts.append(parts.isEmpty ? Format.capitalized(side) : side)
    parts.append(Format.day(entry.date, now: now))
    return parts.joined(separator: ", ")
  }

  private var amount: String {
    let figure = MoneyPhrases.rupees(entry.paise)
    return entry.isIncome ? "+" + figure : figure
  }

  var body: some View {
    HStack(alignment: .center, spacing: Theme.Space.x12) {
      VStack(alignment: .leading, spacing: Theme.Space.x4) {
        Text(verbatim: title)
          .textRole(.rowTitle)
          .foregroundStyle(Theme.text)
          .lineLimit(2)
        Text(verbatim: detail)
          .textRole(.meta)
          .foregroundStyle(Theme.muted)
      }
      Spacer(minLength: Theme.Space.x8)
      Text(verbatim: amount)
        .textRole(.rowTitle)
        .foregroundStyle(entry.isIncome ? Theme.good : Theme.text)
        .fixedSize()
        .accessibilityLabel(entry.isIncome ? "received \(MoneyPhrases.rupees(entry.paise))" : MoneyPhrases.rupees(entry.paise))
    }
    .padding(.vertical, Theme.Space.x12)
    .padding(.horizontal, Theme.Space.x18)
    .contentShape(Rectangle())
    .accessibilityElement(children: .combine)
  }
}

// MARK: - Budgets

/// A budget: category, amount a month, and a chevron to open it.
struct MoneyBudgetRow: View {
  let budget: Budget

  var body: some View {
    HStack(spacing: Theme.Space.x12) {
      Text(verbatim: budget.category.name)
        .textRole(.rowTitle)
        .foregroundStyle(Theme.text)
      Spacer(minLength: Theme.Space.x8)
      Text(verbatim: "\(MoneyPhrases.rupees(budget.monthlyPaise)) a month")
        .textRole(.time)
        .foregroundStyle(Theme.soft)
      Image(systemName: "chevron.right")
        .font(.system(size: Theme.Size.controlIcon - Theme.Space.x4, weight: .semibold))
        .foregroundStyle(Theme.muted)
        .accessibilityHidden(true)
    }
    .frame(minHeight: Theme.Size.touch)
    .padding(.vertical, Theme.Space.x4)
    .padding(.horizontal, Theme.Space.x18)
    .contentShape(Rectangle())
    .accessibilityElement(children: .combine)
  }
}

/// The row that opens a new budget.
struct MoneyAddBudgetRow: View {
  let isFirst: Bool

  var body: some View {
    HStack(spacing: Theme.Space.x10) {
      Image(systemName: "plus.circle")
        .font(.system(size: Theme.Size.controlIcon, weight: .semibold))
        .accessibilityHidden(true)
      Text(isFirst ? "Set a monthly budget" : "Set another budget")
        .textRole(.button)
      Spacer(minLength: 0)
    }
    .foregroundStyle(Theme.accent)
    .frame(minHeight: Theme.Size.touch)
    .padding(.vertical, Theme.Space.x4)
    .padding(.horizontal, Theme.Space.x18)
    .contentShape(Rectangle())
  }
}
