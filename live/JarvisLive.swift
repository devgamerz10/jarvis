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
    TalkWidget()
  }
}

struct JarvisLive: Widget {
  var body: some WidgetConfiguration {
    ActivityConfiguration(for: JarvisActivity.self) { context in
      LockCard(state: context.state)
        .activityBackgroundTint(Look.ground)
        .activitySystemActionForegroundColor(.white)
    } dynamicIsland: { context in
      let state = context.state
      return DynamicIsland {
        DynamicIslandExpandedRegion(.leading) {
          Face(state: state, size: 46)
        }
        DynamicIslandExpandedRegion(.trailing) {
          Signal(state: state, height: 30).frame(height: 46)
        }
        DynamicIslandExpandedRegion(.center) {
          Text(state.label)
            .font(.system(.headline, design: .rounded))
            .foregroundStyle(Look.colour(state.stage))
            .lineLimit(1)
            .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
        }
        DynamicIslandExpandedRegion(.bottom) {
          Words(state: state)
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
  static let ground = Color(red: 21 / 255, green: 23 / 255, blue: 27 / 255).opacity(0.92)

  static func colour(_ stage: LiveState.Stage) -> Color {
    switch stage {
    case .ready, .listening, .answer: return Color(red: 64 / 255, green: 156 / 255, blue: 1)
    case .thinking, .asking: return Color(red: 150 / 255, green: 148 / 255, blue: 1)
    case .done: return Color(red: 48 / 255, green: 209 / 255, blue: 88 / 255)
    case .trouble: return Color(red: 1, green: 208 / 255, blue: 138 / 255)
    }
  }
}

private struct LockCard: View {
  let state: LiveState

  var body: some View {
    HStack(spacing: 14) {
      Face(state: state, size: 46)
      VStack(alignment: .leading, spacing: 4) {
        Text(state.label)
          .font(.system(.headline, design: .rounded))
          .foregroundStyle(Look.colour(state.stage))
        Words(state: state)
      }
      .frame(maxWidth: .infinity, alignment: .leading)
      Signal(state: state, height: 30)
    }
    .padding(16)
  }
}

private struct Words: View {
  let state: LiveState

  var body: some View {
    Text(state.text)
      .font(.system(.subheadline, design: .rounded))
      .foregroundStyle(.white)
      .lineLimit(2)
      .frame(maxWidth: .infinity, alignment: .leading)
  }
}

/// The mascot. iOS may refuse an activity whose pictures are larger than its
/// presentation, so this target has its own small copies.
private struct Face: View {
  let state: LiveState
  let size: CGFloat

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
      .background(Color(red: 47 / 255, green: 75 / 255, blue: 1))
      .clipShape(Circle())
      .accessibilityHidden(true)
  }
}

/// Bars while listening, dots while thinking, then a tick or a mark.
private struct Signal: View {
  let state: LiveState
  let height: CGFloat

  var body: some View {
    let colour = Look.colour(state.stage)
    Group {
      switch state.stage {
      case .ready, .listening:
        HStack(spacing: height / 8) {
          ForEach(Array(state.bars.enumerated()), id: \.offset) { _, bar in
            Capsule()
              .fill(colour)
              .frame(width: height / 7, height: max(height / 7, height * bar))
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
