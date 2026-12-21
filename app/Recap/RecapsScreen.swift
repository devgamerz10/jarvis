// Meeting recaps: the recorder at the top (start, the live clock, stop), then
// every saved recap, newest first. Tap a recap to read it; swipe to delete.

import JarvisCore
import SwiftUI

struct RecapsScreen: View {
  @ObservedObject var store: RecapStore

  @State private var opened: Recap?
  @State private var pendingDelete: Recap?
  @State private var titleDraft = ""
  @State private var lastResult: String?

  var body: some View {
    TimelineView(.everyMinute) { context in
      content(now: context.date)
    }
    .background(Backdrop(layout: .status))
    .alert(
      "Delete this recap?",
      isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
      presenting: pendingDelete
    ) { recap in
      Button("Delete", role: .destructive) { store.delete(recap.id) }
      Button("Cancel", role: .cancel) {}
    } message: { _ in
      Text("The summary and the transcript are removed from this phone.")
    }
    .sheet(item: $opened) { recap in
      RecapDetailScreen(store: store, recapID: recap.id)
    }
  }

  private func content(now: Date) -> some View {
    List {
      header
        .padding(.top, Theme.Space.x12)
        .bareRow(below: Theme.Space.x16)

      MascotLine(mood: mood, text: line)
        .bareRow(below: Theme.Space.x16)

      RecorderPanel(store: store, titleDraft: $titleDraft) { lastResult = $0 }
        .bareRow(below: Theme.Space.x22)

      if store.recaps.isEmpty {
        Text("No recaps yet. Tap Start recording, or say \u{201C}start meeting\u{201D}. The transcript and a short summary land here.")
          .textRole(.body)
          .foregroundStyle(Theme.soft)
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(.vertical, Theme.Space.x16)
          .padding(.horizontal, Theme.Space.x18)
          .glassPanel()
          .bareRow(below: Theme.Space.x16)
      } else {
        ForEach(store.recaps) { recap in
          Button { opened = recap } label: {
            RecapCard(recap: recap, isSummarising: store.summarisingID == recap.id, now: now)
          }
          .buttonStyle(PressStyle())
          .bareRow(below: Theme.Space.x16)
          .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button { pendingDelete = recap } label: {
              Label("Delete", systemImage: "trash")
            }
            .tint(.red)
          }
          .accessibilityHint("Opens the recap. Swipe to delete.")
        }
      }
    }
    .bareList()
  }

  private var header: some View {
    HStack(alignment: .center) {
      Text("Recaps")
        .textRole(.title)
        .foregroundStyle(Theme.text)
        .accessibilityAddTraits(.isHeader)
      Spacer(minLength: Theme.Space.x8)
      GlassChip(text: store.isRecording ? "Recording" : "\(store.recaps.count) saved")
    }
  }

  private var mood: MascotMood {
    if store.isSaving { return .think }
    if store.isRecording { return store.isWaitingForMicrophone ? .oops : .calm }
    if lastResult != nil { return store.recaps.first?.summary.isEmpty == false ? .happy : .oops }
    return .calm
  }

  private var line: String {
    if store.isSaving {
      return store.summarisingID == nil ? "Saving the meeting." : "Writing the summary. Long meetings take a minute."
    }
    if store.isRecording {
      if store.isWaitingForMicrophone { return "The microphone dropped. I will carry on when it is back." }
      return "Listening to the meeting. Say \u{201C}stop meeting\u{201D} when you are done."
    }
    if let lastResult { return lastResult }
    if store.recaps.isEmpty { return "I can write down a meeting and sum it up for you." }
    return "\(Format.count(store.recaps.count, "recap")) saved, on this phone only."
  }
}

// MARK: - The recorder

/// Start, the running clock and stop, in one panel. Its height changes with the
/// state, never its place on the screen.
private struct RecorderPanel: View {
  @ObservedObject var store: RecapStore
  @Binding var titleDraft: String
  let onResult: (String) -> Void

  @State private var problem: String?
  @State private var teaching = false
  @ObservedObject private var ownerVoice = OwnerVoiceStore.shared
  @FocusState private var titleFocused: Bool

  var body: some View {
    VStack(alignment: .leading, spacing: Theme.Space.x14) {
      if store.isSaving {
        SavingState(isSummarising: store.summarisingID != nil)
      } else if store.isRecording {
        RecordingState(store: store)
        RecapConsentLine()
        RecapButton(title: "Stop and summarise", icon: "stop.fill", prominent: true) {
          Task { onResult(await store.stop()) }
        }
      } else {
        idle
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.vertical, Theme.Space.x18)
    .padding(.horizontal, Theme.Space.x18)
    .glassPanel()
    // Not on the button: that one goes away as soon as the voice is known.
    .fullScreenCover(isPresented: $teaching) { TeachVoiceScreen() }
  }

  private var idle: some View {
    VStack(alignment: .leading, spacing: Theme.Space.x14) {
      Text("New recording")
        .textRole(.cardTitle)
        .foregroundStyle(Theme.text)
      TextField(
        "",
        text: $titleDraft,
        prompt: Text("Title, if you like").foregroundStyle(Theme.muted))
        .textRole(.body)
        .foregroundStyle(Theme.text)
        .tint(Theme.accent)
        .focused($titleFocused)
        .submitLabel(.done)
        .padding(.horizontal, Theme.Space.x14)
        .frame(minHeight: Theme.Size.touch)
        .background(
          RoundedRectangle(cornerRadius: Theme.Radius.inner, style: .continuous)
            .fill(Theme.Glass.flat))
        .accessibilityLabel("Recap title, optional")
      Picker("Meeting language", selection: $store.language) {
        ForEach(RecapLanguage.allCases) { language in
          Text(language.label).tag(language)
        }
      }
      .pickerStyle(.segmented)
      .disabled(store.isRecording || store.isSaving || store.isPreparing)
      if store.isPreparing {
        HStack(spacing: Theme.Space.x8) {
          ProgressView()
            .tint(Theme.accent)
          Text(GujaratiPhrases.gettingFiles)
            .textRole(.label)
            .foregroundStyle(Theme.muted)
        }
        .accessibilityElement(children: .combine)
      }
      RecapConsentLine()
      if let problem {
        Label(problem, systemImage: "exclamationmark.circle")
          .textRole(.label)
          .foregroundStyle(Theme.warning)
      }
      if store.language == .gujarati, !ownerVoice.isTaught {
        RecapButton(title: "Teach me your voice first", icon: "waveform") { teaching = true }
          .accessibilityHint("Twenty seconds, once. Meetings then show which words are yours.")
      }
      RecapButton(title: "Start recording", icon: "record.circle", prominent: true) {
        titleFocused = false
        let title = titleDraft
        Task {
          let sentence = await store.start(title: title)
          if store.isRecording {
            problem = nil
            titleDraft = ""
          } else {
            problem = sentence
          }
        }
      }
      // A second tap during the download would only be told a recording is starting.
      .disabled(store.isPreparing)
    }
  }
}

/// While recording: a worded badge (not colour alone), the clock, and the last words heard.
private struct RecordingState: View {
  @ObservedObject var store: RecapStore

  var body: some View {
    VStack(alignment: .leading, spacing: Theme.Space.x10) {
      HStack(spacing: Theme.Space.x8) {
        Label(
          store.isWaitingForMicrophone ? "Waiting for the microphone" : "Recording",
          systemImage: store.isWaitingForMicrophone ? "mic.slash" : "waveform")
          .textRole(.status)
          .foregroundStyle(store.isWaitingForMicrophone ? Theme.warning : Theme.good)
        Spacer(minLength: Theme.Space.x8)
        if !store.inputName.isEmpty && !store.isWaitingForMicrophone {
          Text(store.inputName)
            .textRole(.meta)
            .foregroundStyle(Theme.muted)
            .lineLimit(1)
        }
      }
      .accessibilityElement(children: .combine)

      Text(RecapFormat.clock(Int(store.elapsed)))
        .textRole(.display)
        .foregroundStyle(Theme.text)
        .accessibilityLabel("Elapsed time " + RecapFormat.clock(Int(store.elapsed)))

      if let title = store.recordingTitle {
        Text(title)
          .textRole(.rowTitle)
          .foregroundStyle(Theme.soft)
      }

      Text(tail)
        .textRole(.body)
        .foregroundStyle(store.liveTranscript.isEmpty ? Theme.muted : Theme.soft)
        .lineLimit(3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityLabel(store.liveTranscript.isEmpty ? "Nothing heard yet" : "Last words heard: " + tail)
    }
  }

  /// The last few lines of what was heard, cut at a word.
  private var tail: String {
    let text = store.liveTranscript
    if text.isEmpty { return "Listening\u{2026}" }
    let limit = 180
    guard text.count > limit else { return text }
    let end = String(text.suffix(limit))
    if let space = end.firstIndex(of: " ") {
      return "\u{2026}" + String(end[end.index(after: space)...])
    }
    return "\u{2026}" + end
  }
}

private struct SavingState: View {
  /// False for the moment before the summary starts, and for Gujarati, which has none.
  let isSummarising: Bool

  var body: some View {
    HStack(spacing: Theme.Space.x12) {
      ProgressView()
        .tint(Theme.accent)
      VStack(alignment: .leading, spacing: Theme.Space.x4) {
        Text(isSummarising ? "Writing the summary" : "Saving the meeting")
          .textRole(.cardTitle)
          .foregroundStyle(Theme.text)
        Text(isSummarising ? "The transcript is already saved." : "Catching the last words.")
          .textRole(.meta)
          .foregroundStyle(Theme.muted)
      }
    }
    .frame(minHeight: Theme.Size.control)
    .accessibilityElement(children: .combine)
  }
}

/// The reminder to tell people they are being transcribed.
struct RecapConsentLine: View {
  var body: some View {
    Label {
      Text(RecapPhrases.consent)
        .fixedSize(horizontal: false, vertical: true)
    } icon: {
      Image(systemName: "person.2")
    }
    .textRole(.label)
    .foregroundStyle(Theme.muted)
  }
}

/// A full-width button in the panel style: accent when it is the main action.
struct RecapButton: View {
  let title: String
  let icon: String
  var prominent: Bool = false
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Label(title, systemImage: icon)
        .textRole(.button)
        .foregroundStyle(prominent ? Theme.onAccent : Theme.text)
        .frame(maxWidth: .infinity, minHeight: Theme.Size.control)
        .background(
          RoundedRectangle(cornerRadius: Theme.Radius.inner, style: .continuous)
            .fill(prominent ? Theme.accent : Theme.Glass.flat))
        .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.inner, style: .continuous))
    }
    .buttonStyle(PressStyle())
  }
}

// MARK: - One saved recap

private struct RecapCard: View {
  let recap: Recap
  let isSummarising: Bool
  let now: Date

  private var firstLine: String {
    if let first = recap.summary.first { return first }
    if isSummarising { return "Writing the summary\u{2026}" }
    return recap.note ?? "Transcript only."
  }

  private var actionsLine: String? {
    guard !recap.actions.isEmpty else { return nil }
    let done = recap.doneActions.filter { recap.actions.indices.contains($0) }.count
    return "\(done) of \(Format.count(recap.actions.count, "action")) done"
  }

  var body: some View {
    VStack(alignment: .leading, spacing: Theme.Space.x8) {
      HStack(alignment: .firstTextBaseline, spacing: Theme.Space.x8) {
        Text(recap.title)
          .textRole(.rowTitle)
          .foregroundStyle(Theme.text)
          .lineLimit(2)
        Spacer(minLength: Theme.Space.x8)
        Text(RecapFormat.duration(recap.durationSeconds))
          .textRole(.meta)
          .foregroundStyle(Theme.muted)
      }
      Text(Format.dayTime(recap.startedAt, now: now))
        .textRole(.meta)
        .foregroundStyle(Theme.muted)
      Text(firstLine)
        .textRole(.body)
        .foregroundStyle(recap.summary.isEmpty ? Theme.muted : Theme.soft)
        .lineLimit(2)
        .fixedSize(horizontal: false, vertical: true)
      if let actionsLine {
        Label(actionsLine, systemImage: "checklist")
          .textRole(.label)
          .foregroundStyle(Theme.muted)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.vertical, Theme.Space.x14)
    .padding(.horizontal, Theme.Space.x18)
    .glassPanel()
    .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))
  }
}
