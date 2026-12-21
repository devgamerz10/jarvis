// A meeting whose speakers were told apart: the picture of who spoke when, what each
// person promised, the conversation as a chat, and the sheet that names a voice.

import JarvisCore
import SwiftUI

// MARK: - People

/// The owner is the mascot; everyone else is a letter in their colour.
struct PersonFace: View {
  let speaker: RecapSpeaker
  let size: CGFloat
  /// False for a line Jarvis is unsure of.
  var sure = true

  var body: some View {
    Group {
      if !sure || !speaker.isKnown {
        Text("?")
          .font(.system(size: size * 0.42, weight: .bold, design: .rounded))
          .foregroundStyle(Theme.text)
          .frame(width: size, height: size)
          .overlay(Circle().strokeBorder(Theme.Voice.dash, style: StrokeStyle(lineWidth: 2, dash: [5, 4])))
      } else if speaker.isMe {
        MascotView(mood: .calm, size: size)
      } else {
        Text(String(speaker.label.prefix(1)).uppercased())
          .font(.system(size: size * 0.42, weight: .bold, design: .rounded))
          .foregroundStyle(Theme.Voice.onPerson)
          .frame(width: size, height: size)
          .background(Circle().fill(Theme.Voice.person(speaker.id)))
      }
    }
    .accessibilityHidden(true)
  }
}

private func color(of speaker: RecapSpeaker) -> Color {
  speaker.isMe ? Theme.accent : Theme.Voice.person(speaker.id)
}

private func minutes(_ seconds: Double) -> String {
  seconds < 60 ? "\(Int(seconds.rounded())) sec" : "\(Int((seconds / 60).rounded())) min"
}

// MARK: - The meeting page's top

struct MeetingVoices: View {
  let recap: Recap
  /// When the reminder for a promise rings, by line; nil when it has none.
  let reminder: (RecapPromise) -> Date?
  let due: (RecapPromise) -> Date
  let onPromise: (RecapPromise) -> Void
  let onChangeTime: (RecapPromise) -> Void
  let onRemove: (RecapPromise) -> Void

  var body: some View {
    let people = recap.people
    VStack(alignment: .leading, spacing: Theme.Space.x14) {
      SoundPicture(recap: recap)
        .frame(height: 162)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("The meeting as sound: your voice above the line, others below")
      // Two people sit at the two ends; more wrap onto their own rows.
      if people.count <= 2 {
        HStack {
          ForEach(people) { person in
            if person.id != people.first?.id { Spacer() }
            talk(person)
          }
        }
      } else {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), alignment: .leading)], alignment: .leading) {
          ForEach(people) { talk($0) }
        }
      }
      if !recap.promises.isEmpty {
        VStack(spacing: Theme.Space.x12) {
          ForEach(recap.promises) { promise in
            PromiseCard(
              promise: promise, speaker: recap.speaker(of: promise) ?? RecapSpeaker(id: 1),
              due: due(promise), reminder: reminder(promise), onTap: { onPromise(promise) }
            )
            .contextMenu {
              Button { onChangeTime(promise) } label: { Label("Change the time", systemImage: "clock") }
              Button(role: .destructive) { onRemove(promise) } label: {
                Label("Not a promise", systemImage: "xmark")
              }
            }
          }
        }
        .padding(.top, Theme.Space.x18)
      }
    }
  }

  private func talk(_ person: RecapPerson) -> some View {
    Text(person.speaker.label + ", " + minutes(person.seconds))
      .textRole(.name)
      .foregroundStyle(color(of: person.speaker))
      .lineLimit(1)
  }
}

/// One line of time: your voice goes up from it, everyone else's goes down.
private struct SoundPicture: View {
  let recap: Recap
  @State private var shown = false
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    let bars = recap.sound
    Canvas { context, size in
      let step = size.width / CGFloat(max(1, bars.count))
      let middle = size.height / 2
      for (index, bar) in bars.enumerated() {
        let x = step * (CGFloat(index) + 0.5)
        guard let id = bar.speaker else {
          let dot = CGRect(x: x - 2, y: middle - 2, width: 4, height: 4)
          context.fill(Path(ellipseIn: dot), with: .color(.white.opacity(0.28)))
          continue
        }
        let speaker = recap.speaker(id)
        let height = 8 + (middle - 14) * CGFloat(bar.level)
        let top = speaker.isMe ? middle - 3 - height : middle + 3
        let shape = Path(
          roundedRect: CGRect(x: x - 2, y: top, width: 4, height: height), cornerRadius: 2)
        context.fill(shape, with: .color(color(of: speaker)))
      }
    }
    .mask(alignment: .leading) {
      Rectangle().scaleEffect(x: shown || reduceMotion ? 1 : 0, anchor: .leading)
    }
    .onAppear {
      withAnimation(Theme.Motion.easeOut(1.1).delay(0.15)) { shown = true }
    }
  }
}

private struct PromiseCard: View {
  let promise: RecapPromise
  let speaker: RecapSpeaker
  let due: Date
  let reminder: Date?
  let onTap: () -> Void

  private var tint: Color { speaker.isMe ? Theme.Voice.mineSoft : Theme.Voice.person(speaker.id) }

  var body: some View {
    Button(action: onTap) {
      HStack(spacing: Theme.Space.x14) {
        PersonFace(speaker: speaker, size: 52)
        VStack(alignment: .leading, spacing: 2) {
          Text(speaker.label + " promised")
            .textRole(.rowTitle)
            .foregroundStyle(tint)
          Text(promise.text)
            .textRole(.promise)
            .foregroundStyle(Theme.text)
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        VStack(alignment: .trailing, spacing: Theme.Space.x4) {
          if promise.when != nil || reminder != nil {
            Text((reminder ?? due).formatted(.dateTime.weekday(.abbreviated)))
              .textRole(.promise)
          }
          Image(systemName: reminder == nil ? "bell" : "bell.fill")
            .font(.system(size: Theme.Size.controlIcon, weight: .semibold))
            .contentTransition(.symbolEffect(.replace))
        }
        .foregroundStyle(tint)
      }
      .multilineTextAlignment(.leading)
      .padding(Theme.Space.x18)
      .background(
        RoundedRectangle(cornerRadius: 28, style: .continuous)
          .fill(speaker.isMe ? Theme.Voice.mine : Theme.Voice.theirs))
      .contentShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
    }
    .buttonStyle(PressStyle())
    .accessibilityHint(reminder == nil ? "Sets a reminder. Hold for more." : "Removes the reminder. Hold for more.")
  }
}

// MARK: - Who said what

struct TalkScreen: View {
  @ObservedObject var store: RecapStore
  let recapID: UUID

  @Environment(\.dismiss) private var dismiss
  @State private var asking: NameQuestion?
  @State private var fixingLine: Int?
  @State private var fixing: TappedWord?

  var body: some View {
    ScrollView {
      if let recap = store.recap(recapID) {
        LazyVStack(spacing: Theme.Space.x18) {
          ForEach(recap.lines) { line in
            bubble(line, in: recap)
          }
        }
        .padding(.horizontal, Theme.Space.x18)
        .padding(.top, Theme.Space.x16)
        .padding(.bottom, Theme.Space.x32)
      }
    }
    .background(Backdrop(layout: .notes))
    .navigationTitle("Who said what")
    .navigationBarTitleDisplayMode(.inline)
    .sheet(item: $asking) { question in
      if let recap = store.recap(recapID) {
        NameSheet(question: question, recap: recap) { who in
          withAnimation(Theme.Motion.easeOut(Theme.Motion.move)) {
            if question.oneLine {
              store.name(recapID, line: question.line.id, as: who)
            } else {
              store.name(recapID, speaker: question.line.speaker, as: who)
            }
          }
          TickCue.done()
        }
      }
    }
    .sheet(item: $fixing) { tapped in
      FixWordSheet(word: tapped.word, saveTitle: "Save") { meant, remember in
        if remember { WordFixStore.shared.learn(tapped.word, meant: meant) }
        store.fix(recapID, heard: tapped.word, meant: meant)
        fixingLine = nil
      }
    }
  }

  private func bubble(_ line: RecapLine, in recap: Recap) -> some View {
    let speaker = recap.speaker(line.speaker)
    return TalkBubble(
      line: line, speaker: speaker, promise: recap.promises.first { $0.line == line.id },
      isFixing: fixingLine == line.id,
      onAsk: { asking = NameQuestion(line: line, oneLine: speaker.isKnown) },
      onWord: { fixing = TappedWord(word: $0) }
    )
    .contextMenu {
      if speaker.isKnown {
        Button { asking = NameQuestion(line: line, oneLine: false) } label: {
          Label("\(speaker.label) is someone else", systemImage: "person.2")
        }
      }
      Button { asking = NameQuestion(line: line, oneLine: true) } label: {
        Label("Change this line only", systemImage: "text.bubble")
      }
      Button { fixingLine = fixingLine == line.id ? nil : line.id } label: {
        Label(fixingLine == line.id ? "Done fixing" : "Fix a word", systemImage: "character.cursor.ibeam")
      }
    }
  }
}

private struct TalkBubble: View {
  let line: RecapLine
  let speaker: RecapSpeaker
  let promise: RecapPromise?
  let isFixing: Bool
  let onAsk: () -> Void
  let onWord: (String) -> Void

  /// Jarvis does not know the voice, or is not sure of this line.
  private var open: Bool { !line.sure || !speaker.isKnown }
  private var mine: Bool { speaker.isMe && !open }

  private var shape: UnevenRoundedRectangle {
    UnevenRoundedRectangle(
      topLeadingRadius: 24, bottomLeadingRadius: mine ? 24 : 8,
      bottomTrailingRadius: mine ? 8 : 24, topTrailingRadius: 24, style: .continuous)
  }

  var body: some View {
    HStack(alignment: .bottom, spacing: Theme.Space.x10) {
      if mine { Spacer(minLength: 44) }
      if !mine { face }
      words
        .padding(.horizontal, Theme.Space.x16)
        .padding(.vertical, Theme.Space.x13)
        .background(shape.fill(mine ? Theme.Voice.mine : Theme.Voice.theirs).opacity(open ? 0 : 1))
        .overlay {
          shape.strokeBorder(Theme.Voice.dash, style: StrokeStyle(lineWidth: 2, dash: [7, 5]))
            .opacity(open ? 1 : 0)
        }
        .contentShape(shape)
      if mine { face }
      if !mine { Spacer(minLength: 44) }
    }
  }

  private var face: some View { PersonFace(speaker: speaker, size: 36, sure: line.sure) }

  private var words: some View {
    VStack(alignment: .leading, spacing: Theme.Space.x4) {
      if open {
        Button(action: onAsk) {
          HStack(spacing: Theme.Space.x4) {
            Text("Who is this?")
            Image(systemName: "chevron.right")
              .imageScale(.small)
          }
          .textRole(.name)
          .foregroundStyle(Theme.text)
          .frame(minHeight: Theme.Size.touch)
          .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .padding(.vertical, -Theme.Space.x10)
      }
      Group {
        if isFixing {
          TappableWords(text: line.text, onTap: onWord)
        } else {
          Text(line.text)
        }
      }
      .textRole(.speech)
      .foregroundStyle(Theme.text)
      .fixedSize(horizontal: false, vertical: true)
      if let promise {
        Text("Promise" + day(promise))
          .textRole(.label)
          .fontWeight(.bold)
          .foregroundStyle(Theme.onAccent)
          .padding(.horizontal, Theme.Space.x12)
          .padding(.vertical, Theme.Space.x4)
          .background(Capsule().fill(mine ? Color.white : Theme.Voice.person(speaker.id)))
          .padding(.top, Theme.Space.x4)
      }
    }
    .accessibilityElement(children: .combine)
    .accessibilityLabel((open ? "Unknown speaker" : speaker.label) + ": " + line.text)
    .accessibilityAction(named: "Who is this?", onAsk)
  }

  /// ", on Friday" as it was said; nothing when no day was.
  private func day(_ promise: RecapPromise) -> String {
    promise.when.map { ", " + $0.replacingOccurrences(of: "on ", with: "") } ?? ""
  }
}

// MARK: - Naming a voice

/// The line that was tapped, and whether the answer is for it alone or the whole voice.
struct NameQuestion: Identifiable {
  let line: RecapLine
  let oneLine: Bool
  var id: Int { line.id }
}

struct NameSheet: View {
  let question: NameQuestion
  let recap: Recap
  let onPick: (RecapWho) -> Void

  @Environment(\.dismiss) private var dismiss
  @State private var typing = false
  @State private var name = ""
  @FocusState private var focused: Bool

  /// People already named here, then clients the meeting mentions, then the rest.
  private var names: [String] {
    let here = recap.people.filter { !$0.speaker.isMe }.compactMap { $0.speaker.name }
    let clients = AppRuntime.shared.clients.sortedClients.map(\.name)
    let title = recap.title.lowercased()
    let mentioned = clients.filter { title.contains($0.lowercased()) }
    var seen = Set<String>()
    return (mentioned + here + clients).filter { seen.insert($0.lowercased()).inserted }
  }

  var body: some View {
    let names = self.names
    ScrollView {
      VStack(spacing: Theme.Space.x12) {
        Text("Who is this?")
          .textRole(.title)
          .foregroundStyle(Theme.text)
          .accessibilityAddTraits(.isHeader)
        Text("\u{201C}\(question.line.text)\u{201D}")
          .textRole(.speech)
          .foregroundStyle(Theme.soft)
          .multilineTextAlignment(.center)
          .lineLimit(3)
        if typing {
          someoneElse(names)
        } else {
          tiles(Array(names.prefix(2)))
          Text(question.oneLine ? "Only this line gets this name" : "All their lines get this name")
            .textRole(.name)
            .fontWeight(.regular)
            .foregroundStyle(Theme.soft)
            .padding(.top, Theme.Space.x10)
        }
      }
      .padding(.horizontal, Theme.Space.x22)
      .padding(.top, Theme.Space.x32)
      .padding(.bottom, Theme.Space.x20)
    }
    .scrollBounceBehavior(.basedOnSize)
    .presentationDetents(typing ? [.large] : [.height(540), .large])
    .presentationDragIndicator(.visible)
    .presentationCornerRadius(40)
    .presentationBackground(Theme.Voice.sheet)
    .preferredColorScheme(.dark)
  }

  private func tiles(_ names: [String]) -> some View {
    LazyVGrid(columns: [GridItem(.flexible(), spacing: Theme.Space.x12), GridItem(.flexible())], spacing: Theme.Space.x12) {
      ForEach(names, id: \.self) { name in
        tile(name, face: PersonFace(speaker: speaker(named: name), size: 60)) { pick(.named(name)) }
      }
      tile("Me", face: MascotView(mood: .calm, size: 60)) { pick(.me) }
      tile(
        "Someone else",
        face: Image(systemName: "plus")
          .font(.system(size: 24, weight: .bold))
          .foregroundStyle(Theme.text)
          .frame(width: 60, height: 60)
          .overlay(Circle().strokeBorder(Theme.Voice.dash, style: StrokeStyle(lineWidth: 2, dash: [5, 4])))
      ) {
        typing = true
        focused = true
      }
    }
    .padding(.top, Theme.Space.x14)
  }

  private func tile<Face: View>(_ title: String, face: Face, action: @escaping () -> Void) -> some View {
    Button(action: action) {
      VStack(spacing: Theme.Space.x12) {
        face
        Text(title)
          .textRole(.speech)
          .fontWeight(.bold)
          .foregroundStyle(Theme.text)
          .lineLimit(1)
          .minimumScaleFactor(0.7)
      }
      .padding(.horizontal, Theme.Space.x8)
      .frame(maxWidth: .infinity, minHeight: 132)
      .background(RoundedRectangle(cornerRadius: 28, style: .continuous).fill(Theme.Voice.tile))
      .contentShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
    }
    .buttonStyle(PressStyle())
  }

  /// A name to type, with every client below it for one tap.
  private func someoneElse(_ names: [String]) -> some View {
    VStack(spacing: Theme.Space.x10) {
      TextField("Name", text: $name)
        .textRole(.spoken)
        .foregroundStyle(Theme.text)
        .focused($focused)
        .autocorrectionDisabled()
        .textInputAutocapitalization(.words)
        .submitLabel(.done)
        .onSubmit {
          if !name.trimmingCharacters(in: .whitespaces).isEmpty { pick(.named(name)) }
        }
        .padding(.horizontal, Theme.Space.x18)
        .frame(minHeight: 56)
        .background(Capsule().fill(Theme.Voice.tile))
        .onAppear { focused = true }
      ForEach(names.filter { name.isEmpty || $0.localizedCaseInsensitiveContains(name) }, id: \.self) { client in
        Button { pick(.named(client)) } label: {
          HStack(spacing: Theme.Space.x12) {
            PersonFace(speaker: speaker(named: client), size: 36)
            Text(client)
              .textRole(.speech)
              .foregroundStyle(Theme.text)
            Spacer()
          }
          .frame(minHeight: Theme.Size.tab)
          .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
      }
    }
    .padding(.top, Theme.Space.x14)
  }

  /// Someone already in this meeting keeps their colour.
  private func speaker(named name: String) -> RecapSpeaker {
    recap.speakers.first { !$0.isMe && $0.name?.lowercased() == name.lowercased() }
      ?? RecapSpeaker(id: question.line.speaker, name: name)
  }

  private func pick(_ who: RecapWho) {
    onPick(who)
    dismiss()
  }
}
