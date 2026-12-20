// Correcting a misheard word: text whose words can be tapped, the sheet that asks what
// was meant, and the list of what Jarvis has remembered.

import JarvisCore
import SwiftUI

/// The word that was tapped.
struct TappedWord: Identifiable, Equatable {
  let word: String
  var id: String { word }
}

/// Text that wraps as usual, with every word a button. A dotted line marks them.
struct TappableWords: View {
  let text: String
  let onTap: (String) -> Void

  var body: some View {
    let words = text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
    Text(Self.linked(words))
      .tint(Theme.text)
      .environment(\.openURL, OpenURLAction { url in
        if let index = Int(url.lastPathComponent), words.indices.contains(index) {
          let word = WordFixes.bare(words[index])
          if !word.isEmpty { onTap(word) }
        }
        return .handled
      })
  }

  private static func linked(_ words: [String]) -> AttributedString {
    var whole = AttributedString()
    for (index, word) in words.enumerated() {
      if index > 0 { whole += AttributedString(" ") }
      var part = AttributedString(word)
      part.link = URL(string: "jarvis-word://fix/\(index)")
      part.swiftUI.underlineStyle = Text.LineStyle(pattern: .dot, color: Theme.muted)
      whole += part
    }
    return whole
  }
}

/// "What should this say?" with names he already has as one-tap answers.
struct FixWordSheet: View {
  let word: String
  let saveTitle: String
  /// The corrected word, and whether to remember it.
  let onSave: (_ meant: String, _ remember: Bool) -> Void

  @Environment(\.dismiss) private var dismiss
  @State private var meant: String
  @State private var remember = true
  @FocusState private var typing: Bool

  init(word: String, saveTitle: String, onSave: @escaping (_ meant: String, _ remember: Bool) -> Void) {
    self.word = word
    self.saveTitle = saveTitle
    self.onSave = onSave
    _meant = State(initialValue: word)
  }

  private var cleaned: String { meant.trimmingCharacters(in: .whitespacesAndNewlines) }
  private var canSave: Bool { !cleaned.isEmpty && cleaned != word }
  private var canRemember: Bool { WordFixes.canRemember(word) }

  private var suggestions: [String] {
    let runtime = AppRuntime.shared
    let names = runtime.clients.clients.flatMap { [$0.name, $0.company ?? ""] }
      + runtime.cards.cards.flatMap { [$0.fields.name ?? "", $0.fields.company ?? ""] }
      + WordFixStore.shared.fixes.map(\.meant)
    return WordFixes.suggestions(for: word, names: names)
  }

  var body: some View {
    let suggestions = self.suggestions
    ScrollView {
      VStack(alignment: .leading, spacing: Theme.Space.x16) {
        Text("I heard \u{201C}\(word)\u{201D}")
          .textRole(.title)
          .foregroundStyle(Theme.text)
          .fixedSize(horizontal: false, vertical: true)
          .accessibilityAddTraits(.isHeader)
        TextField("What it should say", text: $meant)
          .textRole(.spoken)
          .foregroundStyle(Theme.text)
          .focused($typing)
          .autocorrectionDisabled()
          .submitLabel(.done)
          .onSubmit(save)
          .padding(.horizontal, Theme.Space.x18)
          .frame(minHeight: Theme.Size.control)
          .glassPanel()
        if !suggestions.isEmpty {
          HStack(spacing: Theme.Space.x8) {
            ForEach(suggestions, id: \.self) { name in
              Button { meant = name } label: {
                Text(name)
                  .textRole(.button)
                  .foregroundStyle(Theme.text)
                  .lineLimit(1)
                  .padding(.horizontal, Theme.Space.x14)
                  .frame(minHeight: Theme.Size.touch)
                  .glassPill()
              }
              .buttonStyle(PressStyle())
            }
          }
        }
        if canRemember {
          Toggle(isOn: $remember) {
            Text("Remember this for next time")
              .textRole(.rowTitle)
              .foregroundStyle(Theme.text)
          }
          .tint(Theme.accent)
        } else {
          Text("Numbers, days and command words are fixed here only, so a later amount or time is never changed.")
            .textRole(.meta)
            .foregroundStyle(Theme.soft)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
      .padding(.horizontal, Theme.Space.gutter)
      .padding(.top, Theme.Space.x22)
    }
    .safeAreaInset(edge: .bottom) {
      HStack(spacing: Theme.Space.x10) {
        Button { dismiss() } label: { CaptureButtonLabel(title: "Cancel", symbol: nil, isMain: false) }
          .buttonStyle(PressStyle())
        Button(action: save) {
          CaptureButtonLabel(title: saveTitle, symbol: nil, isMain: true, isEnabled: canSave)
        }
        .buttonStyle(PressStyle())
        .disabled(!canSave)
      }
      .padding(.horizontal, Theme.Space.gutter)
      .padding(.vertical, Theme.Space.x8)
    }
    .background(Backdrop(layout: .notes))
    .presentationDetents([.medium, .large])
    .preferredColorScheme(.dark)
    .onAppear { typing = true }
  }

  private func save() {
    guard canSave else { return }
    onSave(cleaned, remember && canRemember)
    dismiss()
  }
}

/// Every remembered correction; swipe to forget one.
struct WordFixesScreen: View {
  @ObservedObject private var store = WordFixStore.shared
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    NavigationStack {
      List {
        if store.fixes.isEmpty {
          Text("Nothing yet. After a command, tap a word I got wrong and type the right one.")
            .textRole(.body)
            .foregroundStyle(Theme.soft)
            .listRowBackground(Color.clear)
        }
        ForEach(store.fixes) { fix in
          HStack(spacing: Theme.Space.x10) {
            Text(fix.heard).foregroundStyle(Theme.muted)
            Image(systemName: "arrow.right")
              .foregroundStyle(Theme.muted)
              .accessibilityLabel("becomes")
            Text(fix.meant).foregroundStyle(Theme.text)
          }
          .textRole(.rowTitle)
          .frame(minHeight: Theme.Size.touch)
          .listRowBackground(Color.clear)
          .swipeActions(edge: .trailing) {
            Button("Forget", role: .destructive) { store.forget(fix) }
          }
        }
      }
      .scrollContentBackground(.hidden)
      .background(Backdrop(layout: .notes))
      .navigationTitle("Words you corrected")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
      }
    }
    .tint(Theme.accent)
    .preferredColorScheme(.dark)
  }
}
