// More: the places that do not fit in the bar (Notes, Ideas, Meetings, Status)
// and the three camera jobs. Each row opens its screen; the bar keeps More lit,
// and tapping More again comes back here.

import JarvisCore
import SwiftUI

struct MoreScreen: View {
  @Binding var tab: RootTab
  @ObservedObject var recaps: RecapStore
  @ObservedObject var cards: CardStore
  @ObservedObject var exhibitions: ExhibitionStore
  let onCapture: (CaptureCommand) -> Void

  var body: some View {
    List {
      Text("More")
        .textRole(.title)
        .foregroundStyle(Theme.text)
        .accessibilityAddTraits(.isHeader)
        .padding(.top, Theme.Space.x12)
        .bareRow(below: Theme.Space.x16)

      MascotLine(mood: .calm, text: line)
        .bareRow(below: Theme.Space.x16)

      VStack(spacing: 0) {
        MoreRow(icon: "sparkle.magnifyingglass", title: "Ask Jarvis", detail: "Questions about your clients, meetings and money") {
          tab = .ask
        }
        MoreDivider()
        MoreRow(icon: "note.text", title: "Notes", detail: "What you asked me to note") { tab = .notes }
        MoreDivider()
        MoreRow(icon: "lightbulb", title: "Ideas", detail: "Your inbox for Claude Code") { tab = .ideas }
        MoreDivider()
        MoreRow(icon: "mappin.and.ellipse", title: "Places", detail: "Reminders when you reach or leave a place") {
          tab = .places
        }
        MoreDivider()
        MoreRow(
          icon: "person.2.wave.2", title: "Meetings",
          detail: recaps.isRecording ? "Recording now" : "Recaps and action items"
        ) { tab = .recaps }
        MoreDivider()
        MoreRow(icon: "gearshape", title: "Status", detail: "Glasses, voice start, alerts") { tab = .status }
      }
      .glassPanel()
      .bareRow(below: Theme.Space.x16)

      VStack(spacing: 0) {
        MoreRow(icon: "person.text.rectangle", title: "Business cards", detail: cardsDetail) {
          tab = .cards
        }
        MoreDivider()
        MoreRow(icon: "person.crop.rectangle.stack", title: "Exhibition mode", detail: exhibitionDetail) {
          tab = .exhibition
        }
        MoreDivider()
        MoreRow(icon: "receipt", title: "Scan a bill", detail: "Adds it to Money") { onCapture(.bill) }
        MoreDivider()
        MoreRow(icon: "camera", title: "Photo note", detail: "A picture and the text in it") {
          onCapture(.photoNote)
        }
      }
      .glassPanel()
      .bareRow(below: Theme.Space.x16)
    }
    .bareList()
    .background(Backdrop(layout: .status))
  }

  private var cardsDetail: String {
    switch cards.cards.count {
    case 0: return "Scan a card and keep it here"
    case 1: return "1 card saved. Scan another"
    default: return "\(cards.cards.count) cards saved. Scan another"
    }
  }

  private var exhibitionDetail: String {
    if let active = exhibitions.active {
      return "Open now, \(ExhibitionRules.countWords(active.entries.count))"
    }
    return "Scan many cards with a note, then one follow-up list"
  }

  private var line: String {
    recaps.isRecording
      ? "I am recording a meeting. Say stop meeting when you are done."
      : "Everything else lives here."
  }
}

private struct MoreRow: View {
  let icon: String
  let title: String
  let detail: String
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      HStack(spacing: Theme.Space.x12) {
        Image(systemName: icon)
          .font(.system(size: Theme.Size.controlIcon, weight: .medium))
          .foregroundStyle(Theme.accent)
          .frame(width: Theme.Space.x16 * 2)
          .accessibilityHidden(true)
        VStack(alignment: .leading, spacing: Theme.Space.x4) {
          Text(title)
            .textRole(.rowTitle)
            .foregroundStyle(Theme.text)
          Text(detail)
            .textRole(.meta)
            .foregroundStyle(Theme.muted)
        }
        Spacer(minLength: Theme.Space.x8)
        Image(systemName: "chevron.right")
          .font(.system(size: Theme.Size.controlIcon - 4, weight: .semibold))
          .foregroundStyle(Theme.muted)
          .accessibilityHidden(true)
      }
      .padding(.horizontal, Theme.Space.x18)
      .padding(.vertical, Theme.Space.x12)
      .frame(minHeight: 56)
      .contentShape(Rectangle())
    }
    .buttonStyle(PressStyle())
  }
}

private struct MoreDivider: View {
  var body: some View {
    Rectangle()
      .fill(Theme.text.opacity(0.08))
      .frame(height: 1)
      .padding(.leading, Theme.Space.x18 + Theme.Space.x16 * 2 + Theme.Space.x12)
  }
}
