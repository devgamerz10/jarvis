// "Up next": the briefing for the meeting about to start, at the top of Today.
// The same lines as the Lock Screen notification, with a way to hear them and
// a way to the client.

import JarvisCore
import SwiftUI

struct PrepCard: View {
  let prep: MeetingPrep
  let now: Date
  let onHear: () -> Void
  let onOpenClient: () -> Void

  /// "in 25 minutes", "now".
  private var countdown: String {
    Format.relative(prep.meetingAt, now: now)
  }

  /// The whole briefing as one sentence run, for VoiceOver.
  private var readOut: String {
    (["Up next", "\(prep.headline), \(countdown)"] + prep.lines.map { $0.text })
      .joined(separator: ". ")
  }

  var body: some View {
    VStack(alignment: .leading, spacing: Theme.Space.x14) {
      VStack(alignment: .leading, spacing: Theme.Space.x12) {
        HStack(alignment: .center, spacing: Theme.Space.x8) {
          VStack(alignment: .leading, spacing: Theme.Space.x4) {
            Text("Up next")
              .textRole(.meta)
              .foregroundStyle(Theme.soft)
            Text(prep.headline)
              .textRole(.cardTitle)
              .foregroundStyle(Theme.text)
              .lineLimit(2)
          }
          Spacer(minLength: Theme.Space.x8)
          AccentChip(text: countdown)
            .fixedSize()
        }
        VStack(alignment: .leading, spacing: Theme.Space.x8) {
          ForEach(Array(prep.lines.enumerated()), id: \.offset) { _, line in
            PrepLineRow(line: line)
          }
        }
      }
      .accessibilityElement(children: .ignore)
      .accessibilityLabel(readOut)

      HStack(spacing: Theme.Space.x10) {
        Button(action: onHear) {
          Image(systemName: "speaker.wave.2.fill")
            .font(.system(size: Theme.Size.controlIcon, weight: .medium))
            .foregroundStyle(Theme.text)
            .frame(width: Theme.Size.touch, height: Theme.Size.touch)
            .background(Circle().fill(Theme.Glass.flat))
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel("Hear the briefing")

        Button(action: onOpenClient) {
          Text("Open client")
            .textRole(.button)
            .foregroundStyle(Theme.text)
            .frame(maxWidth: .infinity, minHeight: Theme.Size.touch)
            .background(Capsule(style: .continuous).fill(Theme.Glass.flat))
            .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel("Open \(prep.client.name)")
      }
    }
    .padding(.vertical, Theme.Space.x16)
    .padding(.horizontal, Theme.Space.x18)
    .glassPanel()
  }
}

/// One briefing line: a small mark for what it is about, then the words.
private struct PrepLineRow: View {
  let line: PrepLine

  private var icon: String {
    switch line.kind {
    case .who: return "person.fill"
    case .note: return "note.text"
    case .decided: return "checkmark.seal"
    case .promised: return "arrow.uturn.backward.circle"
    case .reminder: return "bell"
    case .nothing: return "questionmark.bubble"
    }
  }

  var body: some View {
    HStack(alignment: .firstTextBaseline, spacing: Theme.Space.x10) {
      Image(systemName: icon)
        .textRole(.meta)
        .foregroundStyle(Theme.soft)
        .frame(width: Theme.Space.x18)
      Text(line.text)
        .textRole(.body)
        .foregroundStyle(Theme.text)
        .lineLimit(2)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
  }
}
