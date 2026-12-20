// Add or edit one money entry by hand: amount, expense or income, category,
// business or personal, note and date. Opens as a sheet from Money.

import JarvisCore
import SwiftUI

struct MoneyEntryEditor: View {
  let isNew: Bool
  let onSave: (MoneyEntry) -> Void
  let onDelete: (() -> Void)?
  /// Shown under the amount when the entry was read from a bill.
  private let notice: String?

  private let id: UUID
  @State private var amountText: String
  @State private var isIncome: Bool
  @State private var category: MoneyCategory
  @State private var isBusiness: Bool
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
    _category = State(initialValue: entry?.category ?? prefill?.category ?? .food)
    _isBusiness = State(initialValue: entry?.isBusiness ?? false)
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

  private var categories: [MoneyCategory] {
    isIncome ? MoneyCategory.incomeCategories : MoneyCategory.expenseCategories
  }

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
          Picker("Category", selection: $category) {
            ForEach(categories) { option in
              Text(verbatim: option.name).tag(option)
            }
          }
          Toggle("Business", isOn: $isBusiness)
          TextField("Note", text: $note)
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
      .onChange(of: isIncome) { _, income in
        let allowed = income ? MoneyCategory.incomeCategories : MoneyCategory.expenseCategories
        if !allowed.contains(category) {
          category = income ? .consulting : .food
        }
        if isNew { isBusiness = income && category == .consulting }
      }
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
    onSave(MoneyEntry(
      id: id,
      paise: paise,
      isIncome: isIncome,
      isBusiness: isBusiness,
      category: category,
      note: note.trimmingCharacters(in: .whitespacesAndNewlines),
      date: date))
    dismiss()
  }
}

/// Set or change the monthly budget of one spending category.
struct MoneyBudgetEditor: View {
  let isNew: Bool
  let choices: [MoneyCategory]
  let onSave: (MoneyCategory, Int) -> Void
  let onRemove: (() -> Void)?

  @State private var category: MoneyCategory
  @State private var amountText: String
  @FocusState private var amountFocused: Bool
  @Environment(\.dismiss) private var dismiss

  /// `budget` nil picks from `free`, the spending categories with no budget yet.
  init(
    budget: Budget?,
    free: [MoneyCategory],
    onSave: @escaping (MoneyCategory, Int) -> Void,
    onRemove: (() -> Void)? = nil
  ) {
    isNew = budget == nil
    choices = budget.map { [$0.category] } ?? free
    self.onSave = onSave
    self.onRemove = onRemove
    _category = State(initialValue: budget?.category ?? free.first ?? .food)
    _amountText = State(initialValue: budget.map { String($0.monthlyPaise / 100) } ?? "")
  }

  private var paise: Int? { MoneyRules.typedAmount(amountText) }

  var body: some View {
    NavigationStack {
      Form {
        Section {
          if isNew {
            Picker("Category", selection: $category) {
              ForEach(choices) { option in
                Text(verbatim: option.name).tag(option)
              }
            }
          } else {
            LabeledContent("Category", value: category.name)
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
          Text("Jarvis tells you when a category reaches 80 percent of its budget, and again when it goes over.")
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
      .navigationTitle(isNew ? "New budget" : "\(category.name) budget")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Save") {
            guard let paise = paise else { return }
            onSave(category, paise)
            dismiss()
          }
          .disabled(paise == nil || choices.isEmpty)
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
