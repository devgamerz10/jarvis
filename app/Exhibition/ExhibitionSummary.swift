// The end-of-day list: everyone met, nearest follow-up first, with the note,
// the phone and company, buttons to call or WhatsApp, one tap to set all the
// reminders, and the list as text to share.

import JarvisCore
import SwiftUI

struct ExhibitionSummary: View {
  let show: Exhibition
  let onBack: () -> Void
  /// Sets the reminders and returns the sentence to show.
  let onRemindAll: () -> String

  @State private var message: String?

  var body: some View {
    TimelineView(.everyMinute) { context in
      content(now: context.date)
    }
  }

  private func content(now: Date) -> some View {
    let calendar = Calendar.current
    let entries = ExhibitionRules.ordered(show.entries)
    let waiting = ExhibitionRules.pendingReminders(show.entries, now: now, calendar: calendar).count
    return List {
      HStack(spacing: Theme.Space.x8) {
        Button(action: onBack) {
          Text("Back")
            .textRole(.button)
            .foregroundStyle(Theme.text)
            .padding(.horizontal, Theme.Space.x14)
            .frame(minHeight: Theme.Size.touch)
            .glassPill()
            .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(PressStyle())
        Spacer(minLength: Theme.Space.x8)
        GlassChip(text: ExhibitionRules.countWords(entries.count))
      }
      .padding(.top, Theme.Space.x12)
      .bareRow(below: Theme.Space.x12)

      Text(show.name)
        .textRole(.title)
        .foregroundStyle(Theme.text)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityAddTraits(.isHeader)
        .bareRow(below: Theme.Space.x16)

      Button {
        message = onRemindAll()
        Haptic.strong()
      } label: {
        CaptureButtonLabel(
          title: waiting > 0 ? "Remind me of all (\(waiting))" : "Remind me of all",
          symbol: "bell", isMain: true, isEnabled: waiting > 0)
      }
      .buttonStyle(PressStyle())
      .disabled(waiting == 0)
      .accessibilityHint("Sets one reminder at 10:00 AM on each follow-up day.")
      .bareRow(below: Theme.Space.x10)

      if let message {
        Text(message)
          .textRole(.label)
          .foregroundStyle(Theme.good)
          .frame(maxWidth: .infinity, alignment: .leading)
          .bareRow(below: Theme.Space.x10)
      }

      ShareLink(item: ExhibitionRules.shareText(show, calendar: calendar)) {
        CaptureButtonLabel(title: "Share as text", symbol: "square.and.arrow.up", isMain: false)
      }
      .buttonStyle(PressStyle())
      .bareRow(below: Theme.Space.x16)

      ForEach(entries) { entry in
        EntryRow(entry: entry, now: now)
          .bareRow(below: Theme.Space.x12)
      }
    }
    .bareList()
  }
}

private struct EntryRow: View {
  let entry: ExhibitionEntry
  let now: Date

  private var company: String? {
    guard let company = entry.company, !company.isEmpty, company != entry.heading else { return nil }
    return company
  }

  private var overdue: Bool {
    guard let day = entry.followUp else { return false }
    return day < Calendar.current.startOfDay(for: now)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: Theme.Space.x8) {
      Text(entry.heading)
        .textRole(.rowTitle)
        .foregroundStyle(Theme.text)
      if let company {
        Text(company)
          .textRole(.meta)
          .foregroundStyle(Theme.soft)
      }
      let note = entry.note.trimmingCharacters(in: .whitespacesAndNewlines)
      if !note.isEmpty {
        Text(note)
          .textRole(.body)
          .foregroundStyle(Theme.text)
          .fixedSize(horizontal: false, vertical: true)
      }
      if let day = entry.followUp {
        HStack(spacing: Theme.Space.x6) {
          Image(systemName: entry.reminderID == nil ? "calendar" : "bell.fill")
            .accessibilityHidden(true)
          Text("Follow up " + Format.day(day, now: now) + (entry.reminderID == nil ? "" : ". Reminder set"))
        }
        .textRole(.meta)
        .foregroundStyle(overdue ? Theme.warning : Theme.muted)
      }
      if let phone = entry.phone, !phone.isEmpty {
        Text(phone)
          .textRole(.meta)
          .foregroundStyle(Theme.soft)
        HStack(spacing: Theme.Space.x8) {
          if let url = ReachRules.link(.call, phone: phone).flatMap({ URL(string: $0) }) {
            ReachPill(title: "Call", symbol: "phone.fill", url: url, label: "Call \(entry.heading)")
          }
          if let url = ReachRules.link(.whatsapp, phone: phone).flatMap({ URL(string: $0) }) {
            ReachPill(title: "WhatsApp", symbol: "message.fill", url: url, label: "WhatsApp \(entry.heading)")
          }
        }
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(Theme.Space.x12)
    .glassPanel()
    .accessibilityElement(children: .contain)
  }
}

private struct ReachPill: View {
  let title: String
  let symbol: String
  let url: URL
  let label: String

  var body: some View {
    Link(destination: url) {
      HStack(spacing: Theme.Space.x6) {
        Image(systemName: symbol)
          .font(.system(size: Theme.Size.controlIcon - 3, weight: .semibold))
          .accessibilityHidden(true)
        Text(title)
          .textRole(.button)
      }
      .foregroundStyle(Theme.text)
      .padding(.horizontal, Theme.Space.x14)
      .frame(minHeight: Theme.Size.touch)
      .background(Capsule(style: .continuous).fill(Theme.Glass.flatSelected))
      .contentShape(Capsule(style: .continuous))
    }
    .buttonStyle(PressStyle())
    .accessibilityLabel(label)
  }
}
