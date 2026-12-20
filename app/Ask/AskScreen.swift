// Ask Jarvis: type a question about your own business and get one short answer
// with the notes, recaps, cards or entries it came from. The newest question is
// on top. The same engine answers questions asked by voice, so those show here too.

import JarvisCore
import SwiftUI

struct AskScreen: View {
  @ObservedObject var engine: AskEngine
  /// Speaks an answer aloud; set by the integrator.
  let speak: (String) -> Void

  @State private var draft = ""
  @State private var modelReady = AskEngine.modelAvailable
  @FocusState private var fieldFocused: Bool
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  init(engine: AskEngine, speak: @escaping (String) -> Void = { _ in }) {
    _engine = ObservedObject(wrappedValue: engine)
    self.speak = speak
  }

  var body: some View {
    TimelineView(.everyMinute) { context in
      content(now: context.date)
    }
    .background(Backdrop(layout: .notes))
    .onAppear { modelReady = AskEngine.modelAvailable }
  }

  private func content(now: Date) -> some View {
    List {
      Text("Ask Jarvis")
        .textRole(.title)
        .foregroundStyle(Theme.text)
        .accessibilityAddTraits(.isHeader)
        .padding(.top, Theme.Space.x12)
        .bareRow(below: Theme.Space.x16)

      MascotLine(mood: mood, text: line)
        .bareRow(below: Theme.Space.x16)

      askField
        .bareRow(below: modelReady ? Theme.Space.x16 : Theme.Space.x8)

      if !modelReady {
        Text("Apple Intelligence is off on this phone, so I read the best match straight from your notes.")
          .textRole(.meta)
          .foregroundStyle(Theme.muted)
          .fixedSize(horizontal: false, vertical: true)
          .padding(.horizontal, Theme.Space.x6)
          .bareRow(below: Theme.Space.x16)
      }

      if let asking = engine.asking {
        AskWaitingCard(question: asking)
          .bareRow(below: Theme.Space.x16)
      } else if engine.history.isEmpty {
        examples
          .bareRow(below: Theme.Space.x16)
      }

      ForEach(engine.history) { turn in
        AskTurnCard(turn: turn, now: now)
          .bareRow(below: Theme.Space.x16)
      }
    }
    .bareList()
    .scrollDismissesKeyboard(.immediately)
    .animation(reduceMotion ? nil : Theme.Motion.easeOut(Theme.Motion.move), value: engine.history.first?.id)
    .animation(reduceMotion ? nil : Theme.Motion.easeOut(Theme.Motion.quick), value: engine.asking)
  }

  // MARK: Parts

  private var askField: some View {
    HStack(spacing: Theme.Space.x10) {
      TextField(
        "Ask a question",
        text: $draft,
        prompt: Text("Ask about a client, a meeting or money").foregroundStyle(Theme.muted)
      )
      .textRole(.body)
      .foregroundStyle(Theme.text)
      .tint(Theme.accent)
      .submitLabel(.send)
      .focused($fieldFocused)
      .onSubmit { send(draft) }
      .frame(minHeight: Theme.Size.touch)
      Button { send(draft) } label: {
        Image(systemName: "arrow.up")
          .font(.system(size: Theme.Size.controlIcon, weight: .semibold))
          .foregroundStyle(canSend ? Theme.onAccent : Theme.muted)
          .frame(width: Theme.Size.touch, height: Theme.Size.touch)
          .background(Circle().fill(canSend ? Theme.accent : Theme.Glass.flat))
      }
      .buttonStyle(PressStyle())
      .disabled(!canSend)
      .accessibilityLabel("Ask")
    }
    .padding(.vertical, Theme.Space.x4)
    .padding(.leading, Theme.Space.x18)
    .padding(.trailing, Theme.Space.x6)
    .glassPanel()
  }

  private var examples: some View {
    VStack(alignment: .leading, spacing: 0) {
      Text("Try asking")
        .textRole(.label)
        .foregroundStyle(Theme.muted)
        .padding(.horizontal, Theme.Space.x18)
        .padding(.top, Theme.Space.x14)
        .padding(.bottom, Theme.Space.x4)
      ForEach(engine.examples, id: \.self) { example in
        Button { send(example) } label: {
          HStack(spacing: Theme.Space.x12) {
            Text(example)
              .textRole(.rowTitle)
              .foregroundStyle(Theme.text)
              .multilineTextAlignment(.leading)
              .fixedSize(horizontal: false, vertical: true)
              .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "arrow.up.right")
              .font(.system(size: Theme.Size.controlIcon - 4, weight: .semibold))
              .foregroundStyle(Theme.muted)
              .accessibilityHidden(true)
          }
          .padding(.horizontal, Theme.Space.x18)
          .padding(.vertical, Theme.Space.x10)
          .frame(minHeight: Theme.Size.tab)
          .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityHint("Asks this question.")
      }
    }
    .padding(.bottom, Theme.Space.x6)
    .glassPanel()
  }

  // MARK: Actions and words

  private var canSend: Bool {
    engine.asking == nil && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }

  private func send(_ text: String) {
    let question = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !question.isEmpty, engine.asking == nil else { return }
    draft = ""
    fieldFocused = false
    Task {
      let answer = await engine.answer(question)
      speak(answer.sentence)
    }
  }

  private var mood: MascotMood {
    if engine.asking != nil { return .think }
    guard let latest = engine.history.first else { return .calm }
    return latest.answer.found ? .happy : .oops
  }

  private var line: String {
    if engine.asking != nil { return "Looking through your notes\u{2026}" }
    guard let latest = engine.history.first else {
      return "Ask me about your clients, meetings, notes or money."
    }
    if latest.answer.found { return "Here is what I found." }
    return latest.answer.sources.isEmpty ? "Nothing saved about that yet." : "Your notes do not quite say."
  }
}

/// The question just asked, while its answer is being found.
private struct AskWaitingCard: View {
  let question: String

  var body: some View {
    HStack(spacing: Theme.Space.x12) {
      MascotView(mood: .think)
      Text(Format.capitalized(question))
        .textRole(.rowTitle)
        .foregroundStyle(Theme.soft)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    .padding(.vertical, Theme.Space.x14)
    .padding(.horizontal, Theme.Space.x18)
    .glassPanel()
    .accessibilityElement(children: .ignore)
    .accessibilityLabel("Looking through your notes for: \(question)")
  }
}

/// One question, its answer, and the stored things the answer came from.
private struct AskTurnCard: View {
  let turn: AskTurn
  let now: Date

  var body: some View {
    VStack(alignment: .leading, spacing: Theme.Space.x10) {
      HStack(alignment: .firstTextBaseline, spacing: Theme.Space.x8) {
        Text(Format.capitalized(turn.question))
          .textRole(.label)
          .foregroundStyle(Theme.muted)
          .fixedSize(horizontal: false, vertical: true)
          .frame(maxWidth: .infinity, alignment: .leading)
        Text(Format.time(turn.askedAt))
          .textRole(.meta)
          .foregroundStyle(Theme.muted)
      }

      Text(turn.answer.sentence)
        .textRole(.cardTitle)
        .foregroundStyle(turn.answer.found ? Theme.text : Theme.soft)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)

      if !turn.answer.sources.isEmpty {
        Rectangle()
          .fill(Theme.Glass.divider)
          .frame(height: Theme.Size.hairline)
        Text(turn.answer.found ? "From" : "Nearest")
          .textRole(.chip)
          .foregroundStyle(Theme.muted)
        VStack(alignment: .leading, spacing: 0) {
          ForEach(turn.answer.sources) { fact in
            AskSourceRow(fact: fact, now: now)
          }
        }
      }
    }
    .padding(.vertical, Theme.Space.x14)
    .padding(.horizontal, Theme.Space.x18)
    .glassPanel()
    .accessibilityElement(children: .combine)
  }
}

/// One source: an icon for what it is, its title, a line of its words and its day.
private struct AskSourceRow: View {
  let fact: Fact
  let now: Date

  var body: some View {
    HStack(spacing: Theme.Space.x12) {
      Image(systemName: icon)
        .font(.system(size: Theme.Size.controlIcon - 4, weight: .medium))
        .foregroundStyle(Theme.accent)
        .frame(width: Theme.Space.x32, height: Theme.Space.x32)
        .background(Circle().fill(Theme.Glass.flat))
        .accessibilityHidden(true)
      VStack(alignment: .leading, spacing: Theme.Space.x4) {
        Text(fact.title)
          .textRole(.rowTitle)
          .foregroundStyle(Theme.text)
          .lineLimit(1)
        Text(detail)
          .textRole(.meta)
          .foregroundStyle(Theme.muted)
          .lineLimit(1)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      Text(day)
        .textRole(.meta)
        .foregroundStyle(Theme.muted)
        .lineLimit(1)
        .layoutPriority(1)
    }
    .frame(minHeight: Theme.Size.touch)
  }

  private var icon: String {
    switch fact.kind {
    case .client: return "person"
    case .clientNote, .note: return "note.text"
    case .card: return "person.text.rectangle"
    case .recapPoint: return "person.2.wave.2"
    case .recapAction: return "checklist"
    case .recapPassage: return "text.quote"
    case .idea: return "lightbulb"
    case .reminder: return "bell"
    case .meeting: return "calendar"
    case .money: return "indianrupeesign"
    }
  }

  /// A client or a card is named by its title, so the line under it says what it is.
  private var detail: String {
    switch fact.kind {
    case .client: return "Client"
    case .card: return "Business card"
    default: return fact.text
    }
  }

  private var day: String {
    switch fact.kind {
    case .reminder, .meeting: return Format.dayTime(fact.date, now: now)
    default: return Format.capitalized(Format.day(fact.date, now: now))
    }
  }
}
