// The Dynamic Island and Lock Screen card shown while Jarvis is started by the
// Action Button. iOS ignores looping animations here, so every movement comes
// from a new state sent by the app (app/Start/Island.swift).

import ActivityKit
import JarvisCore
import SwiftUI
import WidgetKit

@main
struct JarvisLiveBundle: WidgetBundle {
  var body: some Widget {
    JarvisLive()
    TodayWidget()
    TodoWidget()
    TalkWidget()
    UpNextWidget()
    MoneyWidget()
  }
}

struct JarvisLive: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: JarvisActivity.self) { context in
      LockCard(state: context.state)
        .dynamicTypeSize(...DynamicTypeSize.large)
        .activityBackgroundTint(Look.blue)
        .activitySystemActionForegroundColor(.white)
    } dynamicIsland: { context in
      let state = context.state
      return DynamicIsland {
        // Laid out like a call: the mascot on the left, who and what beside him,
        // the voice on the right, and one row of buttons underneath.
        DynamicIslandExpandedRegion(.leading) {
          Hero(state: state)
            .padding(.leading, 4)
        }
        DynamicIslandExpandedRegion(.trailing) {
          Signal(state: state, height: 30, barsOnly: true)
            .padding(.top, 10)
            .padding(.trailing, 6)
        }
        DynamicIslandExpandedRegion(.center) {
          VStack(alignment: .leading, spacing: 1) {
            Text(state.text.isEmpty ? "Jarvis" : state.label)
              .font(.system(.caption, design: .rounded).weight(.medium))
              .foregroundStyle(state.text.isEmpty ? Color.white.opacity(0.55) : Look.colour(state.stage))
              .lineLimit(1)
            Text(state.text.isEmpty ? state.label : state.text)
              .font(.system(.headline, design: .rounded))
              .foregroundStyle(state.text.isEmpty ? Look.colour(state.stage) : Color.white)
              .lineLimit(1)
              // While he listens the newest words matter, so the start is what gets cut.
              .truncationMode(Look.isLive(state.stage) ? .head : .tail)
              .minimumScaleFactor(0.75)
              .contentTransition(.opacity)
          }
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(.leading, 6)
          .dynamicTypeSize(...DynamicTypeSize.large)
        }
        DynamicIslandExpandedRegion(.bottom) {
          IslandButtons(
            live: Look.isLive(state.stage), listening: Look.isListening(state.stage), muted: state.muted,
            recordingSince: state.recordingSince)
            .padding(.top, 6)
            .padding(.horizontal, 4)
            .dynamicTypeSize(...DynamicTypeSize.large)
        }
      } compactLeading: {
        Face(state: state, size: 24)
      } compactTrailing: {
        if let time = state.time {
          Text(time)
            .font(.system(.footnote, design: .rounded).weight(.semibold))
            .foregroundStyle(Look.colour(state.stage))
        } else {
          Signal(state: state, height: 18)
        }
      } minimal: {
        Signal(state: state, height: 16)
      }
      .keylineTint(Look.colour(state.stage))
    }
  }
}

private enum Look {
  static let blue = Color(red: 47 / 255, green: 75 / 255, blue: 1)
  static let deep = Color(red: 12 / 255, green: 31 / 255, blue: 181 / 255)
  static let pale = Color(red: 221 / 255, green: 227 / 255, blue: 1)

  static func isLive(_ stage: LiveState.Stage) -> Bool {
    switch stage {
    case .ready, .listening, .thinking, .asking: return true
    case .done, .answer, .trouble: return false
    }
  }

  static func isListening(_ stage: LiveState.Stage) -> Bool {
    stage == .ready || stage == .listening
  }

  static func colour(_ stage: LiveState.Stage) -> Color {
    switch stage {
    case .ready, .listening, .answer: return Color(red: 64 / 255, green: 156 / 255, blue: 1)
    case .thinking, .asking: return Color(red: 150 / 255, green: 148 / 255, blue: 1)
    case .done: return Color(red: 48 / 255, green: 209 / 255, blue: 88 / 255)
    case .trouble: return Color(red: 1, green: 208 / 255, blue: 138 / 255)
    }
  }
}

/// The mascot in the middle of the island, inside a ring in the colour of the moment.
/// The ring grows a little with the voice, so he seems to listen.
private struct Hero: View {
  let state: LiveState
  static let size: CGFloat = 50

  private var loudness: CGFloat {
    guard Look.isListening(state.stage), !state.bars.isEmpty else { return 0 }
    return CGFloat(state.bars.reduce(0, +) / Double(state.bars.count))
  }

  private var badge: String? {
    switch state.stage {
    case .done: return "checkmark.circle.fill"
    case .answer: return "text.bubble.fill"
    case .asking: return "questionmark.circle.fill"
    case .trouble: return "exclamationmark.circle.fill"
    case .ready, .listening, .thinking: return nil
    }
  }

  var body: some View {
    let colour = Look.colour(state.stage)
    ZStack {
      Circle()
        .fill(colour.opacity(0.28))
        .frame(width: Self.size, height: Self.size)
        .scaleEffect(1.04 + loudness * 0.22)
        .blur(radius: 5)
      Face(state: state, size: Self.size - 6)
        .overlay(Circle().strokeBorder(colour, lineWidth: 2))
      // The outcome sits on him as a small badge.
      if let badge {
        Image(systemName: badge)
          .font(.system(size: 15, weight: .semibold))
          .foregroundStyle(colour)
          .background(Circle().fill(Color.black).padding(1))
          .offset(x: Self.size * 0.36, y: Self.size * 0.34)
      }
    }
    .frame(width: Self.size, height: Self.size)
    .animation(.smooth(duration: 0.4), value: state.bars)
    .animation(.smooth(duration: 0.4), value: state.stage)
  }
}

/// The card on the Lock Screen, in Jarvis's own blue. Only white and amber read on it.
private struct LockCard: View {
  let state: LiveState

  private var colour: Color {
    state.stage == .trouble ? Look.colour(.trouble) : .white
  }

  var body: some View {
    if let since = state.recordingSince {
      recording(since)
    } else {
      talking
    }
  }

  private func recording(_ since: Date) -> some View {
    HStack(spacing: 12) {
      Face(state: state, size: 56, ground: Look.pale)
      VStack(alignment: .leading, spacing: 3) {
        Text(timerInterval: since...Date.distantFuture, countsDown: false)
          .font(.system(size: 26, weight: .bold))
          .fontWidth(.expanded)
          .monospacedDigit()
          .lineLimit(1)
          .minimumScaleFactor(0.6)
        Text("Recording meeting")
          .font(.system(size: 14, weight: .semibold))
          .lineLimit(1)
      }
      .foregroundStyle(.white)
      .frame(maxWidth: .infinity, alignment: .leading)
      Button(intent: StopRecapIntent()) {
        Text("Stop")
          .font(.system(size: 15, weight: .bold))
          .foregroundStyle(Look.deep)
          .padding(.horizontal, 20)
          .frame(height: 44)
          .background(Capsule().fill(Color.white))
      }
      .buttonStyle(.plain)
      .accessibilityLabel("Stop the meeting and save it")
    }
    .padding(16)
  }

  private var talking: some View {
    VStack(spacing: 0) {
      HStack(spacing: 14) {
        Face(state: state, size: 46, ground: Look.pale)
        VStack(alignment: .leading, spacing: 4) {
          Text(state.label)
            .font(.system(size: 17, weight: .bold))
            .foregroundStyle(colour)
          Words(state: state)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        Signal(state: state, height: 30, tint: colour)
      }
      .padding([.top, .horizontal], 16)
      IslandButtons(
        live: Look.isLive(state.stage), listening: Look.isListening(state.stage), muted: state.muted,
        onBlue: true)
        .padding(.horizontal, 16)
        .padding(.top, 10)
        .padding(.bottom, 14)
    }
  }
}

private struct Words: View {
  let state: LiveState

  var body: some View {
    Text(state.text)
      .font(.system(.subheadline, design: .rounded))
      .foregroundStyle(.white)
      .lineLimit(2)
      .truncationMode(Look.isLive(state.stage) ? .head : .tail)
      .frame(maxWidth: .infinity, alignment: .leading)
  }
}

/// The mascot. iOS may refuse an activity whose pictures are larger than its
/// presentation, so this target has its own small copies.
private struct Face: View {
  let state: LiveState
  let size: CGFloat
  var ground: Color = Look.blue

  private var mood: String {
    switch state.stage {
    case .ready, .listening: return "Calm"
    case .thinking, .asking: return "Think"
    case .done, .answer: return "Happy"
    case .trouble: return "Oops"
    }
  }

  var body: some View {
    Image((size > 30 ? "Face" : "Tiny") + mood)
      .resizable()
      .scaledToFill()
      .frame(width: size, height: size)
      .background(ground)
      .clipShape(Circle())
      .accessibilityHidden(true)
  }
}

/// Bars while listening, dots while thinking, then a tick or a mark.
private struct Signal: View {
  let state: LiveState
  let height: CGFloat
  /// The left-hand copy: bars while listening, nothing otherwise.
  var barsOnly = false
  /// On the blue card the usual colours do not show.
  var tint: Color?

  var body: some View {
    let colour = tint ?? Look.colour(state.stage)
    Group {
      switch state.stage {
      case .ready, .listening:
        // In silence the bars rest in the shape of a wave, not a row of dots.
        let middle = Double(max(state.bars.count - 1, 1)) / 2
        HStack(spacing: height / 8) {
          ForEach(Array(state.bars.enumerated()), id: \.offset) { index, bar in
            let rest = 0.5 - 0.3 * abs(Double(index) - middle) / middle
            Capsule()
              .fill(colour.opacity(bar > rest ? 1 : 0.6))
              .frame(width: height / 7, height: height * max(rest, bar))
          }
        }
        .animation(.smooth(duration: 0.45), value: state.bars)
      case .thinking:
        HStack(spacing: height / 6) {
          ForEach(0..<3, id: \.self) { dot in
            Circle()
              .fill(colour.opacity(dot == state.beat % 3 ? 1 : 0.35))
              .frame(width: height / 4, height: height / 4)
          }
        }
        .animation(.smooth(duration: 0.4), value: state.beat)
      case _ where barsOnly: Color.clear.frame(width: 1)
      case .done: mark("checkmark.circle.fill", colour)
      case .answer: mark("text.bubble.fill", colour)
      case .asking: mark("questionmark.circle.fill", colour)
      case .trouble: mark("exclamationmark.circle.fill", colour)
      }
    }
    .frame(height: height)
    .accessibilityHidden(true)
  }

  private func mark(_ name: String, _ colour: Color) -> some View {
    Image(systemName: name)
      .font(.system(size: height * 0.85, weight: .semibold))
      .foregroundStyle(colour)
  }
}
