// Shows a conversation in the Dynamic Island and on the Lock Screen. iOS only lets
// this begin from the background inside StartIntent, so only the Action Button
// (or the shortcut) starts it. One loop sends every update, so they stay in order.

import ActivityKit
import Foundation
import JarvisCore

@MainActor
final class Island {
  /// Why the last activity did not start, shown on Status.
  private(set) var lastError = "none"
  var isShowing: Bool { worker != nil }

  private let conversation: Conversation
  private let listener: Listener
  private var worker: Task<Void, Never>?

  private static let step: UInt64 = 250_000_000
  private static let holdSteps = 16  // four seconds with the result on show

  init(conversation: Conversation, listener: Listener) {
    self.conversation = conversation
    self.listener = listener
    // Left over from a run that iOS ended early.
    for old in Activity<JarvisActivity>.activities {
      Task { await old.end(nil, dismissalPolicy: .immediate) }
    }
  }

  /// Call just before `conversation.start`, in the same turn of the main actor.
  func begin() {
    guard worker == nil else { return }
    note = nil
    let first = LiveState(stage: .ready, label: "Jarvis")
    do {
      let activity = try Activity.request(
        attributes: JarvisActivity(), content: ActivityContent(state: first, staleDate: nil))
      lastError = "none"
      worker = Task { [weak self] in
        await self?.follow(activity, from: first)
        self?.worker = nil
      }
    } catch {
      lastError = error.localizedDescription
    }
  }

  /// A message to show after the conversation was stopped by an island button
  /// (starting a meeting recap). Replaced once with the outcome, then cleared.
  var note: LiveState?

  /// True while a meeting recap is recording. iOS expects the Live Activity to stay
  /// up for as long as the microphone is in use, so the island stays until it stops.
  var isRecordingMeeting: () -> Bool = { false }
  var meetingStartedAt: () -> Date? = { nil }

  private func follow(_ activity: Activity<JarvisActivity>, from first: LiveState) async {
    var sent = first
    repeat {
      var tick = 0
      while conversation.phase != .idle {
        let next = current(beat: tick / 2)
        if next != sent {
          // An alert opens the island for a moment and lights a dark Lock Screen.
          let opens = next.stage == .listening && sent.stage != .listening
          await send(next, to: activity, opening: opens)
          sent = next
        }
        tick += 1
        try? await Task.sleep(nanoseconds: Self.step)
      }
      if let pending = note {
        await send(pending, to: activity, opening: false)
        // Wait for the outcome, then show it for the usual time.
        // Up to a minute: stopping a meeting writes its summary first.
        for _ in 0..<240 where note == pending && conversation.phase == .idle {
          try? await Task.sleep(nanoseconds: Self.step)
        }
        if let outcome = note, outcome != pending {
          await send(outcome, to: activity, opening: true)
          sent = outcome
          for _ in 0..<Self.holdSteps where conversation.phase == .idle {
            try? await Task.sleep(nanoseconds: Self.step)
          }
        }
        note = nil
      } else if conversation.mood != .calm {
        // (Cancelled leaves the mood calm: nothing to show.)
        let last = result()
        if last != sent {
          await send(last, to: activity, opening: last.stage != sent.stage)
          sent = last
        }
        for _ in 0..<Self.holdSteps where conversation.phase == .idle {
          try? await Task.sleep(nanoseconds: Self.step)
        }
      }
      if isRecordingMeeting() && conversation.phase == .idle {
        let meeting = LiveState(
          stage: .done, label: "Meeting recording", text: "Tap Stop when it ends.",
          recordingSince: meetingStartedAt() ?? Date())
        if meeting != sent {
          await send(meeting, to: activity, opening: false)
          sent = meeting
        }
        while isRecordingMeeting() && conversation.phase == .idle {
          try? await Task.sleep(nanoseconds: Self.step)
        }
      }
    } while conversation.phase != .idle || note != nil || isRecordingMeeting()
    // Free the slot first, so a conversation started this instant gets its own island.
    worker = nil
    await activity.end(nil, dismissalPolicy: .immediate)
  }

  private func send(_ state: LiveState, to activity: Activity<JarvisActivity>, opening: Bool) async {
    let content = ActivityContent(state: state, staleDate: nil)
    guard opening else {
      await activity.update(content)
      return
    }
    // The ding is Jarvis's own, timed to the microphone, so the alert itself is silent.
    let alert = AlertConfiguration(
      title: "Jarvis", body: "\(state.label)", sound: .named("silent.wav"))
    await activity.update(content, alertConfiguration: alert)
  }

  // MARK: - What to show

  private func current(beat: Int) -> LiveState {
    switch conversation.phase {
    case .listening:
      if listener.micPaused {
        return LiveState(
          stage: .listening, label: "Mic off", text: LiveState.latest(listener.partial),
          bars: LiveState.bars(level: 0, beat: 0), muted: true)
      }
      // The bars come from the real microphone level; the beat changes twice a second.
      return LiveState(
        stage: .listening, label: "Listening", text: LiveState.latest(listener.partial),
        bars: LiveState.bars(level: listener.level, beat: beat))
    case .thinking:
      return LiveState(
        stage: .thinking, label: "Thinking", text: LiveState.latest(conversation.lastHeard), beat: beat % 3)
    case .speaking, .idle:
      return result()
    }
  }

  private func result() -> LiveState {
    let said = LiveState.opening(conversation.lastSentence)
    switch conversation.mood {
    case .calm, .sleep:
      return LiveState(stage: .ready, label: "Jarvis")
    case .think:
      return LiveState(stage: .asking, label: "One question", text: said)
    case .oops:
      return LiveState(stage: .trouble, label: "Not done", text: said)
    case .happy:
      switch conversation.lastOutcome {
      case .save(let item)?:
        let time = item.due.map { Format.time($0) }
        return LiveState(stage: .done, label: "Saved", text: said, time: time)
      case .answer?:
        return LiveState(stage: .answer, label: "Answer", text: said)
      default:
        return LiveState(stage: .done, label: "Done", text: said)
      }
    }
  }
}
