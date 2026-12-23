// The to-do tick: a ring that fills green with a drawn check mark, a short sound
// and a tap in the hand. Used on the rows of Today.

import AudioToolbox
import SwiftUI
import UIKit

/// The sound and the tap for ticking a task. The sound follows the silent switch
/// and does not touch the audio session, so music and Jarvis's voice are left alone.
@MainActor
enum TickCue {
  private static let sound: SystemSoundID = {
    var id: SystemSoundID = 0
    if let url = Bundle.main.url(forResource: "tick", withExtension: "wav") {
      AudioServicesCreateSystemSoundID(url as CFURL, &id)
    }
    return id
  }()

  static func done() {
    UINotificationFeedbackGenerator().notificationOccurred(.success)
    if sound != 0 { AudioServicesPlaySystemSound(sound) }
  }

  static func undone() {
    UIImpactFeedbackGenerator(style: .light).impactOccurred()
  }
}

private struct CheckMark: Shape {
  func path(in rect: CGRect) -> Path {
    var path = Path()
    path.move(to: CGPoint(x: rect.minX + rect.width * 0.27, y: rect.minY + rect.height * 0.53))
    path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.44, y: rect.minY + rect.height * 0.69))
    path.addLine(to: CGPoint(x: rect.minX + rect.width * 0.74, y: rect.minY + rect.height * 0.34))
    return path
  }
}

/// The round box: empty ring, or filled with the mark drawn in.
struct CheckCircle: View {
  let checked: Bool
  static let size = TodoLayout.ring

  var body: some View {
    ZStack {
      // A ring that spreads out and fades as the box fills.
      Circle()
        .strokeBorder(Theme.good, lineWidth: 2)
        .scaleEffect(checked ? 1.8 : 1)
        .opacity(checked ? 0 : 0.001)
      Circle()
        .strokeBorder(Theme.soft, lineWidth: 2)
        .opacity(checked ? 0 : 1)
      Circle()
        .fill(Theme.good)
        .scaleEffect(checked ? 1 : 0.3)
        .opacity(checked ? 1 : 0)
      CheckMark()
        .trim(from: 0, to: checked ? 1 : 0)
        .stroke(Theme.ground, style: StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round))
    }
    .frame(width: Self.size, height: Self.size)
    .frame(width: Theme.Size.touch, height: Theme.Size.touch)
    .contentShape(Rectangle())
  }
}

/// Where things stand in a to-do row, so every row and the line above it agree: the ring
/// under the first letter of the card's heading, then every title at one edge.
enum TodoLayout {
  static let ring: CGFloat = 26
  /// Before the box: its touch area is wider than the ring drawn in it.
  static let box = Theme.Space.x18 - (Theme.Size.touch - ring) / 2
  /// Between the box and the title.
  static let gap = Theme.Space.x4
  /// Where the titles start.
  static let text = box + Theme.Size.touch + gap
}

/// One to-do row: the box on the left, the row beside it. Ticking plays the
/// animation first and marks the task done a moment later, so it is seen leaving.
struct TodoRow<Content: View>: View {
  let title: String
  let onCheck: () -> Void
  let onOpen: () -> Void
  @ViewBuilder let content: (_ struck: Bool) -> Content

  @State private var checked = false
  @State private var pending: Task<Void, Never>?
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    HStack(spacing: 0) {
      Button(action: tick) {
        CheckCircle(checked: checked)
      }
      .buttonStyle(PressStyle())
      .padding(.leading, TodoLayout.box)
      .accessibilityLabel("Mark done: \(title)")
      Button(action: onOpen) {
        content(checked)
          .opacity(checked ? 0.6 : 1)
      }
      .buttonStyle(PressStyle())
    }
    // A row that leaves the screen still finishes the tick it started.
    .onDisappear { pending?.cancel() }
  }

  private func tick() {
    guard !checked, pending == nil else { return }
    TickCue.done()
    withAnimation(reduceMotion ? .easeOut(duration: Theme.Motion.quick) : Theme.Motion.pop(Theme.Motion.move)) {
      checked = true
    }
    pending = Task {
      // A cancelled sleep ends early, so onCheck still fires exactly once.
      try? await Task.sleep(nanoseconds: 600_000_000)
      withAnimation(Theme.Motion.present) { onCheck() }
      // A repeating task stays in the list for its next time: clear its box again.
      try? await Task.sleep(nanoseconds: 500_000_000)
      checked = false
      pending = nil
    }
  }
}
