// One recap: the summary, the action items with tick boxes, and the full
// transcript folded away. Share sends the whole recap as plain text.

import JarvisCore
import SwiftUI

struct RecapDetailScreen: View {
  @ObservedObject var store: RecapStore
  /// Where follow-up reminders are saved. The default is the app's own list.
  @ObservedObject var items: ItemStore
  let recapID: UUID

  @Environment(\.dismiss) private var dismiss
  @State private var renaming = false
  @State private var nameDraft = ""
  @State private var confirmingDelete = false
  @State private var showsTranscript = false
  @State private var links = FollowUpLinks.load()
  /// Times changed in the picker, by action index.
  @State private var chosenTimes: [Int: Date] = [:]
  @State private var pickingIndex: PickedAction?
  @State private var fixing: TappedWord?
  @State private var pickingPromise: PickedAction?
  @State private var showsTalk = false

  init(store: RecapStore, recapID: UUID, items: ItemStore = AppRuntime.shared.store) {
    self.store = store
    self.items = items
    self.recapID = recapID
  }

  var body: some View {
    NavigationStack {
      Group {
        if let recap = store.recap(recapID) {
          page(recap)
        } else {
          Text("This recap was deleted.")
            .textRole(.body)
            .foregroundStyle(Theme.soft)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
      }
      .background(Backdrop(layout: .notes))
      .navigationTitle("")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar { toolbar }
      .navigationDestination(isPresented: $showsTalk) { TalkScreen(store: store, recapID: recapID) }
      .alert("Rename recap", isPresented: $renaming) {
        TextField("Title", text: $nameDraft)
        Button("Cancel", role: .cancel) {}
        Button("Save") { store.rename(recapID, to: nameDraft) }
      }
      .alert("Delete this recap?", isPresented: $confirmingDelete) {
        Button("Delete", role: .destructive) {
          store.delete(recapID)
          dismiss()
        }
        Button("Cancel", role: .cancel) {}
      } message: {
        Text("The summary and the transcript are removed from this phone.")
      }
    }
    .tint(Theme.accent)
    .preferredColorScheme(.dark)
    .sheet(item: $fixing) { tapped in
      FixWordSheet(word: tapped.word, saveTitle: "Save") { meant, remember in
        if remember { WordFixStore.shared.learn(tapped.word, meant: meant) }
        store.fix(recapID, heard: tapped.word, meant: meant)
      }
    }
    .sheet(item: $pickingIndex) { picked in
      FollowUpTimeSheet(date: picked.date) { chosenTimes[picked.index] = $0 }
    }
    .sheet(item: $pickingPromise) { picked in
      FollowUpTimeSheet(date: picked.date) { date in
        guard let recap = store.recap(recapID),
          let promise = recap.promises.first(where: { $0.line == picked.index })
        else { return }
        clearReminder(recap, promise)
        setReminder(recap, promise, at: date)
      }
    }
  }

  @ToolbarContentBuilder
  private var toolbar: some ToolbarContent {
    ToolbarItem(placement: .cancellationAction) {
      Button("Done") { dismiss() }
    }
    // With voices the page keeps to its picture; holding the title opens these instead.
    if let recap = store.recap(recapID), !recap.hasVoices {
      ToolbarItem(placement: .primaryAction) {
        Button {
          listen(recap)
        } label: {
          Image(systemName: "speaker.wave.2")
        }
        .accessibilityLabel("Listen to this recap. Tap again to stop")
      }
      ToolbarItem(placement: .primaryAction) {
        ShareLink(item: shareText(recap), subject: Text(recap.title)) {
          Image(systemName: "square.and.arrow.up")
        }
        .accessibilityLabel("Share recap as text")
      }
      ToolbarItem(placement: .primaryAction) {
        Menu {
          Button {
            nameDraft = recap.title
            renaming = true
          } label: {
            Label("Rename", systemImage: "pencil")
          }
          Button(role: .destructive) {
            confirmingDelete = true
          } label: {
            Label("Delete", systemImage: "trash")
          }
        } label: {
          Image(systemName: "ellipsis.circle")
        }
        .accessibilityLabel("More")
      }
    }
  }

  private func listen(_ recap: Recap) {
    let speaker = AppRuntime.shared.speaker
    if speaker.isBusy {
      speaker.stop()
    } else {
      Task { await speaker.say(spokenText(recap), playbackOnly: true) }
    }
  }

  /// What the Listen button reads: the summary and the action items when there are
  /// any, the transcript otherwise.
  private func spokenText(_ recap: Recap) -> String {
    guard !recap.summary.isEmpty else { return recap.transcript }
    func sentence(_ line: String) -> String {
      let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
      return ".!?".contains(trimmed.last ?? ".") ? trimmed : trimmed + "."
    }
    var parts = recap.summary.map(sentence)
    if !recap.actions.isEmpty {
      parts.append("Action items.")
      parts += recap.actions.map(sentence)
    }
    return parts.joined(separator: " ")
  }

  private func shareText(_ recap: Recap) -> String {
    let dateLine = Format.longDate(recap.startedAt) + " " + Format.time(recap.startedAt)
    return RecapExport.text(recap, dateLine: dateLine)
  }

  @ViewBuilder
  private func page(_ recap: Recap) -> some View {
    if recap.hasVoices { voicesPage(recap) } else { plainPage(recap) }
  }

  /// The picture and the promises first; the summary is below, for whoever scrolls.
  private func voicesPage(_ recap: Recap) -> some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Theme.Space.x32) {
        VStack(alignment: .leading, spacing: Theme.Space.x6) {
          Text(recap.title)
            .textRole(.page)
            .foregroundStyle(Theme.text)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
          Text(Format.dayTime(recap.startedAt, now: Date()) + ", " + RecapFormat.duration(recap.durationSeconds))
            .textRole(.cardTitle)
            .fontWeight(.regular)
            .foregroundStyle(Theme.soft)
        }
        .contentShape(Rectangle())
        .contextMenu {
          Button { listen(recap) } label: { Label("Listen", systemImage: "speaker.wave.2") }
          ShareLink(item: shareText(recap), subject: Text(recap.title)) {
            Label("Share", systemImage: "square.and.arrow.up")
          }
          Button {
            nameDraft = recap.title
            renaming = true
          } label: {
            Label("Rename", systemImage: "pencil")
          }
          Button(role: .destructive) { confirmingDelete = true } label: {
            Label("Delete", systemImage: "trash")
          }
        }
        MeetingVoices(
          recap: recap,
          reminder: { promise in reminder(recap, promise) },
          due: { promise in promise.due(meetingEnded: recap.endedAt, now: Date(), calendar: .current) },
          onPromise: { promise in togglePromise(recap, promise) },
          onChangeTime: { promise in
            let due = reminder(recap, promise)
              ?? promise.due(meetingEnded: recap.endedAt, now: Date(), calendar: .current)
            pickingPromise = PickedAction(index: promise.line, date: due)
          },
          onRemove: { promise in
            clearReminder(recap, promise)
            store.removePromise(recap.id, line: promise.line)
          })
        notes(recap, showsActions: recap.promises.isEmpty)
      }
      .padding(.horizontal, Theme.Space.x22)
      .padding(.top, Theme.Space.x8)
      .padding(.bottom, Theme.Space.x32)
    }
    .safeAreaInset(edge: .bottom) {
      Button { showsTalk = true } label: { WhiteButtonLabel(title: "See who said what") }
        .buttonStyle(PressStyle())
        .padding(.horizontal, Theme.Space.x22)
        .padding(.vertical, Theme.Space.x8)
    }
  }

  private func plainPage(_ recap: Recap) -> some View {
    ScrollView {
      VStack(alignment: .leading, spacing: Theme.Space.x16) {
        DetailHeader(recap: recap)
        notes(recap, showsActions: true)
        TranscriptPanel(text: recap.transcript, expanded: $showsTranscript) { fixing = TappedWord(word: $0) }
      }
      .padding(.horizontal, Theme.Space.gutter)
      .padding(.top, Theme.Space.x8)
      .padding(.bottom, Theme.Space.x32)
    }
  }

  private func notes(_ recap: Recap, showsActions: Bool) -> some View {
    VStack(alignment: .leading, spacing: Theme.Space.x16) {
        if store.summarisingID == recap.id {
          SummarisingPanel()
        } else if recap.summary.isEmpty {
          RecapNotePanel(text: recap.note ?? RecapPhrases.summaryUnavailable)
          Button {
            Task { await store.summariseAgain(recap.id) }
          } label: {
            Label("Write summary", systemImage: "text.badge.checkmark")
              .frame(maxWidth: .infinity, minHeight: 44)
          }
          .buttonStyle(.borderedProminent)
          .disabled(store.summarisingID != nil || store.isRecording)
        } else {
          SummaryPanel(points: recap.summary)
        }
        if showsActions, !recap.actions.isEmpty {
          ActionsPanel(
            recap: recap,
            followUps: followUps(for: recap),
            onToggle: { store.toggleAction(recap.id, index: $0) },
            onRemind: { remind(recap, [$0]) },
            onRemindAll: { remind(recap, followUps(for: recap).map(\.index)) },
            onUndo: { undo(recap, $0) },
            onPickTime: { index in
              let due = followUps(for: recap).first { $0.index == index }?.due ?? Date()
              pickingIndex = PickedAction(index: index, date: due)
            }
          )
        }
    }
  }
}

// MARK: - Follow-ups

/// An action line waiting for the time picker; the sheet needs something identifiable.
private struct PickedAction: Identifiable {
  let index: Int
  let date: Date
  var id: Int { index }
}

/// One open action with its suggested time, and the reminder's time once it exists.
private struct FollowUpState {
  let index: Int
  let title: String
  let due: Date
  let setFor: Date?
}

extension RecapDetailScreen {
  /// The open actions only. A link whose reminder is gone counts as not set.
  fileprivate func followUps(for recap: Recap) -> [FollowUpState] {
    let now = Date()
    return recap.actions.enumerated().compactMap { index, line in
      guard !recap.doneActions.contains(index) else { return nil }
      let suggestion = FollowUp.suggestion(
        for: line, meetingEnded: recap.endedAt, now: now, calendar: .current)
      let item = links[FollowUpLinks.id(recap.id, index)].flatMap { id in
        items.items.first { $0.id == id }
      }
      return FollowUpState(
        index: index, title: suggestion.title, due: chosenTimes[index] ?? suggestion.due,
        setFor: item.map { $0.due ?? suggestion.due })
    }
  }

  fileprivate func remind(_ recap: Recap, _ indexes: [Int]) {
    let pending = followUps(for: recap).filter { indexes.contains($0.index) && $0.setFor == nil }
    guard !pending.isEmpty else { return }
    for follow in pending {
      let item = Item(kind: .reminder, title: follow.title, due: follow.due, createdAt: Date())
      items.apply(.save(item))
      links[FollowUpLinks.id(recap.id, follow.index)] = item.id
    }
    FollowUpLinks.save(links)
    TickCue.done()
  }

  // Promises share the store of follow-up links; their keys sit far above any action's.
  private func promiseKey(_ recap: Recap, _ promise: RecapPromise) -> String {
    FollowUpLinks.id(recap.id, 1_000_000 + promise.line)
  }

  /// When the reminder rings, or nil when there is none.
  fileprivate func reminder(_ recap: Recap, _ promise: RecapPromise) -> Date? {
    guard let id = links[promiseKey(recap, promise)] else { return nil }
    return items.items.first { $0.id == id }?.due
  }

  fileprivate func togglePromise(_ recap: Recap, _ promise: RecapPromise) {
    if reminder(recap, promise) != nil {
      clearReminder(recap, promise)
      TickCue.undone()
    } else {
      setReminder(
        recap, promise, at: promise.due(meetingEnded: recap.endedAt, now: Date(), calendar: .current))
    }
  }

  fileprivate func setReminder(_ recap: Recap, _ promise: RecapPromise, at date: Date) {
    let speaker = recap.speaker(of: promise)
    // Someone else's promise is something to ask them about.
    let title = speaker?.isMe == true ? promise.text : (speaker?.label ?? "Someone") + ": " + promise.text
    let item = Item(kind: .reminder, title: title, due: date, createdAt: Date())
    items.apply(.save(item))
    links[promiseKey(recap, promise)] = item.id
    FollowUpLinks.save(links)
    TickCue.done()
  }

  fileprivate func clearReminder(_ recap: Recap, _ promise: RecapPromise) {
    let key = promiseKey(recap, promise)
    if let id = links[key] { items.remove(id) }
    links[key] = nil
    FollowUpLinks.save(links)
  }

  fileprivate func undo(_ recap: Recap, _ index: Int) {
    let key = FollowUpLinks.id(recap.id, index)
    if let id = links[key] { items.remove(id) }
    links[key] = nil
    FollowUpLinks.save(links)
    TickCue.undone()
  }
}

// MARK: - Parts

private struct DetailHeader: View {
  let recap: Recap

  var body: some View {
    VStack(alignment: .leading, spacing: Theme.Space.x6) {
      Text(recap.title)
        .textRole(.title)
        .foregroundStyle(Theme.text)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityAddTraits(.isHeader)
      Text(Format.dayTime(recap.startedAt, now: Date()) + " \u{00B7} " + RecapFormat.duration(recap.durationSeconds))
        .textRole(.meta)
        .foregroundStyle(Theme.muted)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}

/// A heading inside a panel ("Summary", "Actions").
private struct PanelHeading: View {
  let text: String

  var body: some View {
    Text(text)
      .textRole(.label)
      .foregroundStyle(Theme.muted)
      .accessibilityAddTraits(.isHeader)
  }
}

private struct SummaryPanel: View {
  let points: [String]

  var body: some View {
    VStack(alignment: .leading, spacing: Theme.Space.x12) {
      PanelHeading(text: "Summary")
      ForEach(Array(points.enumerated()), id: \.offset) { pair in
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.x10) {
          Circle()
            .fill(Theme.accent)
            .frame(width: Theme.Size.pastDot, height: Theme.Size.pastDot)
            .alignmentGuide(.firstTextBaseline) { d in d[VerticalAlignment.center] + Theme.Space.x4 }
            .accessibilityHidden(true)
          Text(pair.element)
            .textRole(.body)
            .foregroundStyle(Theme.text)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.vertical, Theme.Space.x16)
    .padding(.horizontal, Theme.Space.x18)
    .glassPanel()
  }
}

private struct ActionsPanel: View {
  let recap: Recap
  let followUps: [FollowUpState]
  let onToggle: (Int) -> Void
  let onRemind: (Int) -> Void
  let onRemindAll: () -> Void
  let onUndo: (Int) -> Void
  let onPickTime: (Int) -> Void

  var body: some View {
    let waiting = followUps.filter { $0.setFor == nil }.count
    VStack(alignment: .leading, spacing: Theme.Space.x4) {
      PanelHeading(text: "Actions")
        .padding(.bottom, Theme.Space.x4)
      if waiting >= 2 {
        FollowUpAllButton(count: waiting, onTap: onRemindAll)
      }
      ForEach(Array(recap.actions.enumerated()), id: \.offset) { pair in
        let done = recap.doneActions.contains(pair.offset)
        VStack(alignment: .leading, spacing: 0) {
          Button { onToggle(pair.offset) } label: {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.x12) {
              Image(systemName: done ? "checkmark.circle.fill" : "circle")
                .font(.system(size: Theme.Size.controlIcon))
                .foregroundStyle(done ? Theme.good : Theme.muted)
              Text(pair.element)
                .textRole(.body)
                .foregroundStyle(done ? Theme.muted : Theme.text)
                .strikethrough(done, color: Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(minHeight: Theme.Size.touch)
            .contentShape(Rectangle())
          }
          .buttonStyle(PressStyle())
          .accessibilityElement(children: .ignore)
          .accessibilityLabel(pair.element)
          .accessibilityValue(done ? "Done" : "Not done")
          .accessibilityAddTraits(.isButton)
          .accessibilityHint("Double-tap to tick or untick.")
          if let follow = followUps.first(where: { $0.index == pair.offset }) {
            FollowUpRow(
              action: follow.title, due: follow.due, setFor: follow.setFor, now: Date(),
              onRemind: { onRemind(pair.offset) }, onUndo: { onUndo(pair.offset) },
              onPickTime: { onPickTime(pair.offset) }
            )
            .padding(.leading, Theme.Size.controlIcon + Theme.Space.x12)
          }
        }
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.vertical, Theme.Space.x14)
    .padding(.horizontal, Theme.Space.x18)
    .glassPanel()
  }
}

private struct RecapNotePanel: View {
  let text: String

  var body: some View {
    Label {
      Text(text)
        .fixedSize(horizontal: false, vertical: true)
    } icon: {
      Image(systemName: "exclamationmark.circle")
        .foregroundStyle(Theme.warning)
    }
    .textRole(.body)
    .foregroundStyle(Theme.soft)
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.vertical, Theme.Space.x16)
    .padding(.horizontal, Theme.Space.x18)
    .glassPanel()
  }
}

private struct SummarisingPanel: View {
  var body: some View {
    HStack(spacing: Theme.Space.x12) {
      ProgressView()
        .tint(Theme.accent)
      Text("Writing the summary. The transcript is already saved.")
        .textRole(.body)
        .foregroundStyle(Theme.soft)
        .fixedSize(horizontal: false, vertical: true)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.vertical, Theme.Space.x16)
    .padding(.horizontal, Theme.Space.x18)
    .glassPanel()
    .accessibilityElement(children: .combine)
  }
}

/// The full transcript, folded away until asked for.
private struct TranscriptPanel: View {
  let text: String
  @Binding var expanded: Bool
  let onTapWord: (String) -> Void
  @State private var fixes = false

  var body: some View {
    DisclosureGroup(isExpanded: $expanded) {
      VStack(alignment: .leading, spacing: Theme.Space.x12) {
        if !text.isEmpty {
          Button { fixes.toggle() } label: {
            Label(fixes ? "Done fixing" : "Fix a word", systemImage: fixes ? "checkmark" : "character.cursor.ibeam")
              .textRole(.button)
              .foregroundStyle(Theme.accent)
              .frame(minHeight: Theme.Size.touch)
              .contentShape(Rectangle())
          }
          .buttonStyle(PressStyle())
          .accessibilityHint("Lets you tap a misheard word to correct it.")
        }
        if fixes {
          // In pieces: an hour of talk as one text with every word a link is slow to lay out.
          ForEach(Array(pieces.enumerated()), id: \.offset) { _, piece in
            TappableWords(text: piece, onTap: onTapWord)
              .fixedSize(horizontal: false, vertical: true)
          }
        } else {
          Text(text.isEmpty ? "Nothing was heard." : text)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
      .textRole(.body)
      .foregroundStyle(Theme.soft)
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(.top, Theme.Space.x12)
    } label: {
      HStack(spacing: Theme.Space.x8) {
        Text("Transcript")
          .textRole(.label)
          .foregroundStyle(Theme.muted)
        Spacer(minLength: Theme.Space.x8)
        Text(Format.count(wordCount, "word"))
          .textRole(.meta)
          .foregroundStyle(Theme.muted)
      }
      .frame(minHeight: Theme.Size.touch)
    }
    .tint(Theme.muted)
    .padding(.vertical, Theme.Space.x6)
    .padding(.horizontal, Theme.Space.x18)
    .glassPanel()
  }

  private var pieces: [String] {
    let words = text.split(whereSeparator: { $0.isWhitespace })
    return stride(from: 0, to: words.count, by: 80).map {
      words[$0..<min($0 + 80, words.count)].joined(separator: " ")
    }
  }

  private var wordCount: Int {
    text.split(whereSeparator: { $0.isWhitespace }).count
  }
}
