// Follow-ups: an open action line becomes a reminder in one tap. The row under
// the line shows the time Jarvis suggests; once set it says so and offers Undo.

import JarvisCore
import SwiftUI

/// Which action of which recap became which reminder. Kept across launches so a
/// reopened recap still shows "Reminder set".
enum FollowUpLinks {
  private static let key = "followUpReminders"

  static func id(_ recap: UUID, _ index: Int) -> String { "\(recap.uuidString)#\(index)" }

  static func load() -> [String: UUID] {
    guard let data = UserDefaults.standard.data(forKey: key),
      let links = try? JSONDecoder().decode([String: UUID].self, from: data)
    else { return [:] }
    return links
  }

  static func save(_ links: [String: UUID]) {
    guard let data = try? JSONEncoder().encode(links) else { return }
    UserDefaults.standard.set(data, forKey: key)
  }
}

/// "Tomorrow, 10:00 AM" / "Fri 18 Dec, 10:00 AM".
enum FollowUpWords {
  static func when(_ date: Date, now: Date) -> String {
    Format.capitalized(Format.day(date, now: now)) + ", " + Format.time(date)
  }
}

struct FollowUpRow: View {
  let action: String
  let due: Date
  /// The reminder's own time once it exists; nil while it is only a suggestion.
  let setFor: Date?
  let now: Date
  let onRemind: () -> Void
  let onUndo: () -> Void
  let onPickTime: () -> Void

  var body: some View {
    HStack(spacing: Theme.Space.x8) {
      if let setFor {
        confirmed(setFor)
      } else {
        suggested
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .animation(Theme.Motion.easeOut(Theme.Motion.quick), value: setFor)
  }

  private var suggested: some View {
    Group {
      Button(action: onPickTime) {
        HStack(spacing: Theme.Space.x6) {
          Image(systemName: "clock")
            .accessibilityHidden(true)
          Text(FollowUpWords.when(due, now: now))
            .lineLimit(1)
            .minimumScaleFactor(0.85)
        }
        .textRole(.meta)
        .foregroundStyle(Theme.soft)
        .frame(minHeight: Theme.Size.touch)
        .contentShape(Rectangle())
      }
      .buttonStyle(PressStyle())
      .accessibilityLabel("Reminder time, \(FollowUpWords.when(due, now: now))")
      .accessibilityHint("Double-tap to change it.")

      Spacer(minLength: Theme.Space.x8)

      Button {
        onRemind()
      } label: {
        Text("Remind me")
          .textRole(.chip)
          .foregroundStyle(Theme.onAccent)
          .padding(.vertical, Theme.Space.x6)
          .padding(.horizontal, Theme.Space.x12)
          .background(Capsule(style: .continuous).fill(Theme.accent))
          .frame(minHeight: Theme.Size.touch)
          .contentShape(Rectangle())
      }
      .buttonStyle(PressStyle())
      .accessibilityLabel("Remind me, \(action)")
      .accessibilityValue(FollowUpWords.when(due, now: now))
    }
  }

  private func confirmed(_ date: Date) -> some View {
    Group {
      Label {
        Text("Reminder set, " + Format.day(date, now: now) + ", " + Format.time(date))
          .fixedSize(horizontal: false, vertical: true)
      } icon: {
        Image(systemName: "checkmark.circle.fill")
          .foregroundStyle(Theme.good)
      }
      .textRole(.meta)
      .foregroundStyle(Theme.muted)
      .frame(maxWidth: .infinity, minHeight: Theme.Size.touch, alignment: .leading)
      .accessibilityElement(children: .combine)

      Button(action: onUndo) {
        Text("Undo")
          .textRole(.chip)
          .foregroundStyle(Theme.accent)
          .padding(.horizontal, Theme.Space.x8)
          .frame(minHeight: Theme.Size.touch)
          .contentShape(Rectangle())
      }
      .buttonStyle(PressStyle())
      .accessibilityLabel("Undo reminder, \(action)")
    }
  }
}

/// The button above the list when two or more actions still have no reminder.
struct FollowUpAllButton: View {
  let count: Int
  let onTap: () -> Void

  var body: some View {
    Button(action: onTap) {
      Label("Remind me of all \(count)", systemImage: "bell.badge")
        .textRole(.button)
        .foregroundStyle(Theme.text)
        .padding(.horizontal, Theme.Space.x14)
        .frame(minHeight: Theme.Size.touch)
        .glassPill()
        .contentShape(Rectangle())
    }
    .buttonStyle(PressStyle())
    .accessibilityLabel("Remind me of all \(count) actions")
  }
}

/// A compact picker for changing the suggested time before saving.
struct FollowUpTimeSheet: View {
  @State private var date: Date
  let onDone: (Date) -> Void
  @Environment(\.dismiss) private var dismiss

  init(date: Date, onDone: @escaping (Date) -> Void) {
    _date = State(initialValue: date)
    self.onDone = onDone
  }

  var body: some View {
    NavigationStack {
      DatePicker("Reminder time", selection: $date, in: Date()..., displayedComponents: [.date, .hourAndMinute])
        .datePickerStyle(.graphical)
        .labelsHidden()
        .padding(.horizontal, Theme.Space.gutter)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Backdrop(layout: .notes))
        .navigationTitle("Remind me")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
          ToolbarItem(placement: .cancellationAction) {
            Button("Cancel") { dismiss() }
          }
          ToolbarItem(placement: .confirmationAction) {
            Button("Done") {
              onDone(date)
              dismiss()
            }
          }
        }
    }
    .tint(Theme.accent)
    .preferredColorScheme(.dark)
    .presentationDetents([.medium])
  }
}
