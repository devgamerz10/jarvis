// Ideas: open ideas newest first, each a glass card. Swipe right to mark done,
// left to delete, tap to edit. Finished ideas wait in a collapsed Done section.
// The share button sends the whole list out as a markdown checklist.

import JarvisCore
import SwiftUI

struct IdeasScreen: View {
  @ObservedObject var store: IdeaStore

  @State private var editing: Idea?
  @State private var pendingDelete: Idea?
  @State private var draft = ""
  @State private var showDone = false
  @FocusState private var fieldFocused: Bool
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    TimelineView(.everyMinute) { context in
      content(now: context.date)
    }
    .background(Backdrop(layout: .notes))
    .sheet(item: $editing) { idea in
      IdeaEditor(
        idea: idea,
        onSave: { store.edit(idea.id, text: $0) },
        onDelete: { store.delete(idea.id) })
    }
    // A full swipe must not delete at once.
    .alert("Delete this idea?", isPresented: deleteAsked, presenting: pendingDelete) { idea in
      Button("Delete", role: .destructive) { store.delete(idea.id) }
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

  private var open: [Idea] {
    store.ideas.filter { !$0.done }.sorted { $0.createdAt > $1.createdAt }
  }

  private var finished: [Idea] {
    store.ideas.filter { $0.done }.sorted { $0.createdAt > $1.createdAt }
  }

  private func content(now: Date) -> some View {
    let open = self.open
    let finished = self.finished
    return List {
      header(openCount: open.count, now: now)
        .bareRow(below: Theme.Space.x16)

      MascotLine(mood: open.isEmpty ? .calm : .happy, text: line(open: open.count, done: finished.count))
        .bareRow(below: Theme.Space.x16)

      addField
        .bareRow(below: Theme.Space.x16)

      if store.ideas.isEmpty {
        Text("No ideas yet. Type one above, or press the talk button and say \u{201C}idea: build a rate card page\u{201D}. Once you have one, the share button sends the list to Notes, Files or Claude.")
          .textRole(.body)
          .foregroundStyle(Theme.soft)
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(.vertical, Theme.Space.x16)
          .padding(.horizontal, Theme.Space.x18)
          .glassPanel()
          .bareRow(below: Theme.Space.x16)
      }

      ForEach(open) { idea in
        Button { editing = idea } label: {
          IdeaCard(idea: idea, now: now)
        }
        .buttonStyle(PressStyle())
        .bareRow(below: Theme.Space.x16)
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
          Button { store.toggleDone(idea.id) } label: {
            Label("Done", systemImage: "checkmark")
          }
          .tint(Theme.good)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
          // No destructive role: the row must stay until the delete is confirmed.
          Button { pendingDelete = idea } label: {
            Label("Delete", systemImage: "trash")
          }
          .tint(.red)
        }
        .accessibilityHint("Opens the editor. Swipe right to mark done, left to delete.")
      }

      if !finished.isEmpty {
        doneHeader(count: finished.count)
          .bareRow(below: showDone ? Theme.Space.x12 : Theme.Space.x16)

        if showDone {
          ForEach(finished) { idea in
            Button { editing = idea } label: {
              IdeaCard(idea: idea, now: now)
            }
            .buttonStyle(PressStyle())
            .bareRow(below: Theme.Space.x16)
            .swipeActions(edge: .leading, allowsFullSwipe: true) {
              Button { store.toggleDone(idea.id) } label: {
                Label("Reopen", systemImage: "arrow.uturn.backward")
              }
              .tint(Theme.accent)
            }
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
              Button { pendingDelete = idea } label: {
                Label("Delete", systemImage: "trash")
              }
              .tint(.red)
            }
            .accessibilityHint("Opens the editor. Swipe right to reopen, left to delete.")
          }
        }
      }
    }
    .bareList()
  }

  // MARK: Parts

  private func header(openCount: Int, now: Date) -> some View {
    HStack(alignment: .center, spacing: Theme.Space.x8) {
      Text("Ideas")
        .textRole(.title)
        .foregroundStyle(Theme.text)
        .accessibilityAddTraits(.isHeader)
      Spacer(minLength: Theme.Space.x8)
      GlassChip(text: "\(openCount) open")
      shareButton(now: now)
    }
    .padding(.top, Theme.Space.x12)
  }

  @ViewBuilder
  private func shareButton(now: Date) -> some View {
    if let url = store.exportFile(now: now) {
      ShareLink(item: url) {
        shareIcon(enabled: true)
      }
      .buttonStyle(PressStyle())
      .accessibilityLabel("Share ideas")
      .accessibilityHint("Sends your ideas as a markdown checklist.")
    } else {
      shareIcon(enabled: false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Share ideas")
        .accessibilityValue("Unavailable")
        .accessibilityHint("There are no ideas to share yet. Add one first.")
        .accessibilityAddTraits(.isButton)
    }
  }

  private func shareIcon(enabled: Bool) -> some View {
    Image(systemName: "square.and.arrow.up")
      .font(.system(size: Theme.Size.controlIcon, weight: .semibold))
      .foregroundStyle(enabled ? Theme.text : Theme.muted)
      .opacity(enabled ? 1 : 0.5)
      .frame(width: Theme.Size.touch, height: Theme.Size.touch)
      .glassPill()
      .contentShape(Circle())
  }

  private var addField: some View {
    HStack(spacing: Theme.Space.x10) {
      TextField("Add an idea", text: $draft, axis: .vertical)
        .textRole(.body)
        .foregroundStyle(Theme.text)
        .tint(Theme.accent)
        .lineLimit(1...4)
        .submitLabel(.done)
        .focused($fieldFocused)
        .onSubmit(addDraft)
        .frame(minHeight: Theme.Size.touch)
      Button(action: addDraft) {
        Image(systemName: "plus")
          .font(.system(size: Theme.Size.controlIcon, weight: .semibold))
          .foregroundStyle(canAdd ? Theme.onAccent : Theme.muted)
          .frame(width: Theme.Size.touch, height: Theme.Size.touch)
          .background(Circle().fill(canAdd ? Theme.accent : Theme.Glass.flat))
      }
      .buttonStyle(PressStyle())
      .disabled(!canAdd)
      .accessibilityLabel("Add idea")
    }
    .padding(.vertical, Theme.Space.x4)
    .padding(.leading, Theme.Space.x18)
    .padding(.trailing, Theme.Space.x6)
    .glassPanel()
  }

  private func doneHeader(count: Int) -> some View {
    Button {
      withAnimation(reduceMotion ? nil : Theme.Motion.easeOut(Theme.Motion.quick)) {
        showDone.toggle()
      }
    } label: {
      HStack(spacing: Theme.Space.x8) {
        Text("Done")
          .textRole(.label)
          .foregroundStyle(Theme.soft)
        Text("\(count)")
          .textRole(.label)
          .foregroundStyle(Theme.muted)
        Spacer(minLength: Theme.Space.x8)
        Image(systemName: "chevron.right")
          .font(.system(size: Theme.Size.controlIcon - 4, weight: .semibold))
          .foregroundStyle(Theme.muted)
          .rotationEffect(.degrees(showDone ? 90 : 0))
      }
      .padding(.horizontal, Theme.Space.x6)
      .frame(minHeight: Theme.Size.touch)
      .contentShape(Rectangle())
    }
    .buttonStyle(PressStyle())
    .accessibilityLabel("Done, \(count)")
    .accessibilityValue(showDone ? "Shown" : "Hidden")
    .accessibilityHint("Shows or hides finished ideas.")
  }

  // MARK: Actions and words

  private var canAdd: Bool {
    !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  private func addDraft() {
    guard canAdd else { return }
    store.add(draft)
    draft = ""
  }

  private func line(open: Int, done: Int) -> String {
    if open == 0 && done == 0 { return "Say \u{201C}idea\u{201D} and I will keep it for you." }
    if open == 0 { return "Nothing waiting, \(done) done." }
    return "\(Format.count(open, "idea")) waiting."
  }
}

/// One idea: when it was added, then the words. A finished idea is dimmed and ticked.
private struct IdeaCard: View {
  let idea: Idea
  let now: Date

  var body: some View {
    HStack(alignment: .top, spacing: Theme.Space.x12) {
      VStack(alignment: .leading, spacing: Theme.Space.x10) {
        Text("Added " + Format.day(idea.createdAt, now: now) + ", " + Format.time(idea.createdAt))
          .textRole(.meta)
          .foregroundStyle(Theme.muted)
        Text(Format.capitalized(idea.text))
          .textRole(.body)
          .foregroundStyle(idea.done ? Theme.soft : Theme.text)
          .strikethrough(idea.done, color: Theme.muted)
          .fixedSize(horizontal: false, vertical: true)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      if idea.done {
        Image(systemName: "checkmark.circle.fill")
          .font(.system(size: Theme.Size.controlIcon))
          .foregroundStyle(Theme.good)
          .accessibilityHidden(true)
      }
    }
    .padding(.vertical, Theme.Space.x14)
    .padding(.horizontal, Theme.Space.x18)
    .glassPanel()
    .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
    .accessibilityElement(children: .combine)
    .accessibilityValue(idea.done ? "Done" : "Open")
  }
}

/// Edit one idea's words by hand. Opens as a sheet.
private struct IdeaEditor: View {
  let onSave: (String) -> Void
  let onDelete: () -> Void

  @State private var text: String
  @State private var askDelete = false
  @FocusState private var focused: Bool
  @Environment(\.dismiss) private var dismiss

  init(idea: Idea, onSave: @escaping (String) -> Void, onDelete: @escaping () -> Void) {
    self.onSave = onSave
    self.onDelete = onDelete
    _text = State(initialValue: idea.text)
  }

  private var trimmed: String {
    text.trimmingCharacters(in: .whitespacesAndNewlines)
  }

  var body: some View {
    NavigationStack {
      Form {
        Section("Idea") {
          TextField("Idea", text: $text, axis: .vertical)
            .focused($focused)
        }
        Section {
          Button("Delete", role: .destructive) { askDelete = true }
        }
      }
      .scrollContentBackground(.hidden)
      .background(Theme.ground)
      .navigationTitle("Idea")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) {
          Button("Cancel") { dismiss() }
        }
        ToolbarItem(placement: .confirmationAction) {
          Button("Save") {
            onSave(trimmed)
            dismiss()
          }
          .disabled(trimmed.isEmpty)
        }
        ToolbarItemGroup(placement: .keyboard) {
          Spacer()
          Button("Done") { focused = false }
        }
      }
      .alert("Delete this idea?", isPresented: $askDelete) {
        Button("Delete", role: .destructive) {
          onDelete()
          dismiss()
        }
        Button("Cancel", role: .cancel) {}
      } message: {
        Text("This cannot be undone.")
      }
    }
    .tint(Theme.accent)
    .presentationDetents([.medium, .large])
    .preferredColorScheme(.dark)
  }
}
