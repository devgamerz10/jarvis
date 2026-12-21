// Add or edit one money entry by hand: amount, expense or income, what it was
// for in his own words, and date. Opens as a sheet from Money.

import JarvisCore
import SwiftUI

struct MoneyEntryEditor: View {
  let isNew: Bool
  let onSave: (MoneyEntry) -> Void
  let onDelete: (() -> Void)?
  /// Shown under the amount when the entry was read from a bill.
  private let notice: String?

  private let id: UUID
  /// As it came in. The category is never asked for; it only feeds category budgets.
  private let original: MoneyEntry?
  private let startNote: String
  private let startCategory: MoneyCategory
  @State private var amountText: String
  @State private var isIncome: Bool
  @State private var note: String
  @State private var date: Date
  @State private var askDelete = false
  @FocusState private var amountFocused: Bool
  @Environment(\.dismiss) private var dismiss

  /// `entry` nil adds a new expense dated `now`, or one read from a bill.
  init(
    entry: MoneyEntry?,
    now: Date = Date(),
    prefill: BillPrefill? = nil,
    onSave: @escaping (MoneyEntry) -> Void,
    onDelete: (() -> Void)? = nil
  ) {
    self.isNew = entry == nil
    self.onSave = onSave
    self.onDelete = onDelete
    notice = prefill?.message
    id = entry?.id ?? UUID()
    _amountText = State(initialValue: entry.map { Self.typed($0.paise) } ?? prefill?.paise.map(Self.typed) ?? "")
    _isIncome = State(initialValue: entry?.isIncome ?? false)
    original = entry
    startNote = entry?.note ?? prefill?.note ?? ""
    startCategory = entry?.category ?? prefill?.category ?? .other
    _note = State(initialValue: entry?.note ?? prefill?.note ?? "")
    _date = State(initialValue: entry?.date ?? prefill?.date ?? now)
  }

  /// 45050 -> "450.50", 45000 -> "450": plain digits that are easy to edit.
  private static func typed(_ paise: Int) -> String {
    let cents = paise % 100
    let whole = String(paise / 100)
    if cents == 0 { return whole }
    return whole + "." + (cents < 10 ? "0" : "") + String(cents)
  }

  private var paise: Int? { MoneyRules.typedAmount(amountText) }

  var body: some View {
    NavigationStack {
      Form {
        Section {
          HStack(spacing: Theme.Space.x6) {
            Text(verbatim: "₹")
              .foregroundStyle(Theme.muted)
              .accessibilityHidden(true)
            TextField("0", text: $amountText)
              .focused($amountFocused)
              .keyboardType(.decimalPad)
              .monospacedDigit()
              .accessibilityLabel("Amount in rupees")
          }
          Picker("Kind", selection: $isIncome) {
            Text("Expense").tag(false)
            Text("Income").tag(true)
          }
          .pickerStyle(.segmented)
        } header: {
          Text("Amount")
        } footer: {
          if let notice { Text(notice) }
        }
        Section {
          TextField(isIncome ? "From whom" : "What for, such as chocolate", text: $note)
          DatePicker("Date", selection: $date, displayedComponents: .date)
        }
        if onDelete != nil {
          Section {
            Button("Delete", role: .destructive) { askDelete = true }
          }
        }
      }
      .scrollContentBackground(.hidden)
      .scrollDismissesKeyboard(.interactively)
      .background(Theme.ground)
      .navigationTitle(isNew ? "New entry" : "Entry")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Save") { save() }
            .disabled(paise == nil)
        }
        ToolbarItemGroup(placement: .keyboard) {
          Spacer()
          Button("Done") {
            // Whichever field has the keyboard, not only the amount.
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
          }
        }
      }
      .alert("Delete this entry?", isPresented: $askDelete) {
        Button("Delete", role: .destructive) {
          onDelete?()
          dismiss()
        }
        Button("Cancel", role: .cancel) {}
      } message: {
        Text("This cannot be undone.")
      }
    }
    .tint(Theme.accent)
    .presentationDetents([.large])
    .preferredColorScheme(.dark)
  }

  private func save() {
    guard let paise = paise else { return }
    let words = note.trimmingCharacters(in: .whitespacesAndNewlines)
    let unchanged = words == startNote && isIncome == (original?.isIncome ?? false)
    onSave(MoneyEntry(
      id: id,
      paise: paise,
      isIncome: isIncome,
      isBusiness: original?.isBusiness ?? false,
      category: unchanged ? startCategory : MoneyRules.category(for: words, isIncome: isIncome),
      note: words,
      date: date))
    dismiss()
  }
}

/// Set or change a monthly budget for a word of his own, or a category such as Food.
struct MoneyBudgetEditor: View {
  let isNew: Bool
  let onSave: (Budget) -> Void
  let onRemove: (() -> Void)?

  private let existing: Budget?
  @State private var name: String
  @State private var amountText: String
  @FocusState private var amountFocused: Bool
  @Environment(\.dismiss) private var dismiss

  /// `budget` nil asks what the new budget is for.
  init(
    budget: Budget?,
    onSave: @escaping (Budget) -> Void,
    onRemove: (() -> Void)? = nil
  ) {
    isNew = budget == nil
    existing = budget
    self.onSave = onSave
    self.onRemove = onRemove
    _name = State(initialValue: budget?.name ?? "")
    _amountText = State(initialValue: budget.map { String($0.monthlyPaise / 100) } ?? "")
  }

  private var paise: Int? { MoneyRules.typedAmount(amountText) }

  /// The budget as typed; nil until there is a name and an amount.
  private var edited: Budget? {
    guard let paise else { return nil }
    if var budget = existing {
      budget.monthlyPaise = paise
      return budget
    }
    return Budget(named: name, monthlyPaise: paise)
  }

  var body: some View {
    NavigationStack {
      Form {
        Section {
          if isNew {
            TextField("What for, such as chocolate", text: $name)
          } else {
            LabeledContent("For", value: name)
          }
          HStack(spacing: Theme.Space.x6) {
            Text(verbatim: "₹")
              .foregroundStyle(Theme.muted)
              .accessibilityHidden(true)
            TextField("Each month", text: $amountText)
              .focused($amountFocused)
              .keyboardType(.decimalPad)
              .monospacedDigit()
              .accessibilityLabel("Monthly budget in rupees")
          }
        } footer: {
          Text("Counts every expense with these words in it. Jarvis tells you when it reaches 80 percent, and again when it goes over.")
        }
        if let onRemove {
          Section {
            Button("Remove budget", role: .destructive) {
              onRemove()
              dismiss()
            }
          }
        }
      }
      .scrollContentBackground(.hidden)
      .scrollDismissesKeyboard(.interactively)
      .background(Theme.ground)
      .navigationTitle(isNew ? "New budget" : "\(name) budget")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Save") {
            guard let budget = edited else { return }
            onSave(budget)
            dismiss()
          }
          .disabled(edited == nil)
        }
        ToolbarItemGroup(placement: .keyboard) {
          Spacer()
          Button("Done") {
            // Whichever field has the keyboard, not only the amount.
            UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
          }
        }
      }
    }
    .tint(Theme.accent)
    .presentationDetents([.medium, .large])
    .preferredColorScheme(.dark)
  }
}
