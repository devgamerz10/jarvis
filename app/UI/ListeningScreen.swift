// Listening: shown over every tab while a conversation runs. The large mascot,
// what Jarvis is doing, the words heard, then what was understood with
// "Cancel that" and "Looks right".

import JarvisCore
import SwiftUI

struct ListeningScreen: View {
  @ObservedObject var conversation: Conversation
  @ObservedObject var listener: Listener
  /// Hides the screen (the conversation is already over or cancelled).
  let onDismiss: () -> Void

  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  /// The card rises a little as it fades in; with Reduce Motion it only fades.
  private var cardTransition: AnyTransition {
    if reduceMotion { return AnyTransition.opacity }
    return AnyTransition.opacity.combined(with: AnyTransition.offset(y: Theme.Space.x12))
  }

  var body: some View {
    GeometryReader { geo in
      ScrollView {
        VStack(spacing: Theme.Space.x22) {
          topBar
          BigMascot(mood: conversation.mood, label: phaseLabel)
            .padding(.top, Theme.Space.x18)
          VStack(spacing: Theme.Space.x10) {
            Text(phaseLabel)
              .textRole(.label)
              .foregroundStyle(Theme.soft)
            Text(words.isEmpty ? " " : words)
              .textRole(.spoken)
              .foregroundStyle(Theme.text)
              .multilineTextAlignment(.center)
              .fixedSize(horizontal: false, vertical: true)
              .padding(.horizontal, Theme.Space.x8)
          }
          .accessibilityElement(children: .combine)
          Spacer(minLength: Theme.Space.x16)
          if showsOutcome, let outcome = conversation.lastOutcome {
            OutcomeCard(
              outcome: outcome,
              sentence: conversation.lastSentence,
              onCancel: {
                conversation.cancelLast()
                onDismiss()
              },
              onConfirm: onDismiss)
              .transition(cardTransition)
          }
        }
        .padding(.horizontal, Theme.Space.gutter)
        .padding(.top, Theme.Space.x12)
        .padding(.bottom, Theme.Space.x20)
        .frame(minHeight: geo.size.height)
        .animation(Theme.Motion.easeOut(Theme.Motion.move), value: showsOutcome)
      }
    }
    .background(Backdrop(layout: .listening))
  }

  private var topBar: some View {
    HStack {
      GlassChip(text: listener.isBluetooth ? "Glasses microphone" : "iPhone microphone")
      Spacer(minLength: Theme.Space.x8)
      Button {
        conversation.cancel()
        onDismiss()
      } label: {
        Text("Close")
          .textRole(.button)
          .foregroundStyle(Theme.text)
          .padding(.horizontal, Theme.Space.x14)
          .frame(minHeight: Theme.Size.touch)
          .glassPill()
      }
      .buttonStyle(PressStyle())
    }
  }

  private var phaseLabel: String {
    switch conversation.phase {
    case .listening: return "Jarvis is listening"
    case .thinking: return "Working it out"
    case .speaking: return "Jarvis is speaking"
    case .idle: return "Done"
    }
  }

  /// Live words while listening, then the full sentence that was heard.
  private var words: String {
    if conversation.phase == .listening, !listener.partial.isEmpty { return listener.partial }
    if !conversation.lastHeard.isEmpty { return conversation.lastHeard }
    return listener.partial
  }

  private var showsOutcome: Bool {
    conversation.lastOutcome != nil && (conversation.phase == .speaking || conversation.phase == .idle)
  }
}

/// What Jarvis understood: a kind label, a time, the title, and two buttons.
private struct OutcomeCard: View {
  let outcome: Outcome
  let sentence: String
  let onCancel: () -> Void
  let onConfirm: () -> Void

  private var item: Item? {
    switch outcome {
    case .save(let item), .update(let item), .remove(let item): return item
    default: return nil
    }
  }

  private var kindLabel: String {
    switch outcome {
    case .save(let item):
      switch item.kind {
      case .reminder: return "Reminder"
      case .meeting: return "Meeting"
      case .note: return "Note"
      }
    case .update: return "Changed"
    case .remove: return "Deleted"
    case .answer: return "Answer"
    case .askBack, .choose: return "Need more"
    case .refuse: return "Not saved"
    case .cancelLast: return "Cancelled"
    }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: Theme.Space.x12) {
      HStack(alignment: .center) {
        AccentChip(text: kindLabel)
        Spacer(minLength: Theme.Space.x8)
        if let due = item?.due {
          Text(Format.dayTime(due, now: Date()))
            .textRole(.time)
            .foregroundStyle(Theme.text)
        }
      }
      Text(item.map { Format.capitalized($0.title) } ?? sentence)
        .textRole(.cardTitle)
        .foregroundStyle(Theme.text)
        .fixedSize(horizontal: false, vertical: true)
      HStack(spacing: Theme.Space.x10) {
        if item != nil {
          Button(action: onCancel) {
            Text("Cancel that")
              .textRole(.button)
              .foregroundStyle(Theme.text)
              .frame(maxWidth: .infinity, minHeight: Theme.Size.control)
              .background(
                RoundedRectangle(cornerRadius: Theme.Radius.inner, style: .continuous)
                  .fill(Theme.Glass.flat))
          }
          .buttonStyle(PressStyle())
        }
        Button(action: onConfirm) {
          Text(item != nil ? "Looks right" : "OK")
            .textRole(.button)
            .foregroundStyle(Theme.onAccent)
            .frame(maxWidth: .infinity, minHeight: Theme.Size.control)
            .background(
              RoundedRectangle(cornerRadius: Theme.Radius.inner, style: .continuous)
                .fill(Theme.accent))
        }
        .buttonStyle(PressStyle())
      }
    }
    .padding(.vertical, Theme.Space.x16)
    .padding(.horizontal, Theme.Space.x18)
    .glassPanel()
  }
}
