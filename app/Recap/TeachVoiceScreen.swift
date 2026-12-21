// Teaching Jarvis the owner's voice, once: four short Gujarati sentences read aloud.
// The bars around him are the real sound of the voice, and stay as it goes along.

import JarvisCore
import SwiftUI

@MainActor
final class VoiceTeacher: ObservableObject {
  enum Phase: Equatable {
    case listening, learning, done
    case failed(String)
  }

  static let sentences = [
    "હું રોજ ગ્રાહકો સાથે વાત કરું છું.",
    "ભાવ નક્કી કરું છું અને ઓર્ડર લખું છું.",
    "આજે સવારે બે મીટિંગ છે અને સાંજે માલ મોકલવાનો છે.",
    "કાલે નવા સેમ્પલ જોવાના છે, પછી હિસાબ કરીશું.",
  ]
  static let barCount = 84
  /// True while this screen has the microphone, so nothing else touches the audio session.
  private(set) static var isListening = false

  @Published private(set) var phase = Phase.listening
  @Published private(set) var sentence = 0
  /// How many words of the sentence have been read.
  @Published private(set) var lit = 0
  /// How loud the voice was at each bar that is filled, 0 to 1.
  @Published private(set) var bars: [Double] = []

  private var run: GujaratiRun?
  private var loop: Task<Void, Never>?
  private var reading: Task<Void, Never>?

  static func words(_ index: Int) -> [String] {
    sentences[index].split(separator: " ").map(String.init)
  }

  func start() {
    guard loop == nil else { return }
    loop = Task { [weak self] in
      await self?.listen()
      self?.loop = nil
    }
  }

  func stop() {
    loop?.cancel()
    closeMicrophone()
  }

  private func listen() async {
    phase = .listening
    sentence = 0
    lit = 0
    bars = []
    let runtime = AppRuntime.shared
    guard runtime.conversation.phase == .idle, !runtime.recaps.isRecording, !runtime.recaps.isStarting else {
      phase = .failed("Jarvis is using the microphone. Try again when that is finished.")
      return
    }
    guard await VoiceSession.permissionsGranted() else {
      phase = .failed("Jarvis needs the microphone. Allow it in Settings.")
      return
    }
    guard !Task.isCancelled else { return }
    let run = GujaratiRun()
    self.run = run
    Self.isListening = true
    let onGlasses: Bool
    do {
      onGlasses = try run.open(preferGlasses: true).isBluetooth
    } catch {
      closeMicrophone()
      phase = .failed(RecapPhrases.noMicrophone)
      return
    }
    IndicHearing.shared.warm()

    let total = Self.sentences.indices.reduce(0) { $0 + Self.words($1).count }
    var before = 0  // words in the sentences already read
    for index in Self.sentences.indices {
      sentence = index
      lit = 0
      guard await follow(run, words: Self.words(index).count, before: before, total: total) else {
        closeMicrophone()
        if !Task.isCancelled { phase = .failed("The microphone was lost. Try once more.") }
        return
      }
      before += Self.words(index).count
      Haptic.select()
      try? await Task.sleep(nanoseconds: 350_000_000)
    }

    phase = .learning
    let everything = run.heard.samples(from: 0)
    closeMicrophone()
    let numbers = await VoiceEngine.shared.owner(from: everything)
    VoiceEngine.shared.release()
    guard !Task.isCancelled else { return }
    guard let numbers else {
      phase = .failed("I heard too little. Read a bit louder, or closer to the iPhone.")
      return
    }
    OwnerVoiceStore.shared.learn(numbers, glasses: onGlasses)
    phase = .done
    TickCue.done()
  }

  /// Follows one sentence until it has been read. False when the microphone went away.
  private func follow(_ run: GujaratiRun, words: Int, before: Int, total: Int) async -> Bool {
    let from = run.heard.now.count
    var quietest: Float = 1
    var spoken = 0.0  // seconds of voice in this sentence
    var quiet = 0.0  // seconds since the last voice
    var readUpTo = from
    let hears = IndicHearing.shared.filesPresent

    while !Task.isCancelled {
      try? await Task.sleep(nanoseconds: 100_000_000)
      if run.isInterrupted { return false }
      let now = run.heard.now
      quietest = min(quietest, max(0.0005, now.level))
      let speaking = now.level > max(0.003, quietest * 4)
      if speaking {
        spoken += 0.1
        quiet = 0
      } else {
        quiet += 0.1
      }

      if !hears {
        // Without the Gujarati model the words follow the time spent speaking.
        lit = max(lit, min(words, Int(spoken / 0.45)))
      } else if reading == nil, speaking || quiet < 1, now.count - readUpTo > 8_000 {
        readUpTo = now.count
        let samples = run.heard.samples(from: from)
        let index = sentence
        reading = Task { [weak self] in
          let heard = await IndicHearing.shared.transcribe(samples).split(separator: " ").count
          guard let self else { return }
          self.reading = nil
          if self.sentence == index { self.lit = max(self.lit, min(words, heard)) }
        }
      }

      let filled = Self.barCount * (before + lit) / max(1, total)
      let height = min(1, Double(now.level / 0.12).squareRoot())
      while bars.count < filled { bars.append(speaking ? height : 0.35) }

      // A word or two is easily heard as one, so a pause near the end also counts,
      // and so does speaking for as long as the sentence takes.
      let nearlyAll = lit >= words - 2 && quiet >= 0.7
      let longEnough = spoken >= Double(words) * 0.45 && quiet >= 0.7
      if lit >= words || nearlyAll || longEnough {
        lit = words
        while bars.count < Self.barCount * (before + words) / max(1, total) { bars.append(0.35) }
        return true
      }
    }
    return false
  }

  private func closeMicrophone() {
    guard let run else { return }
    run.stopAudio()
    self.run = nil
    Self.isListening = false
    VoiceSession.close()
  }
}

struct TeachVoiceScreen: View {
  @StateObject private var teacher = VoiceTeacher()
  @Environment(\.dismiss) private var dismiss
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    VStack(spacing: 0) {
      HStack {
        Button { dismiss() } label: {
          Image(systemName: "xmark")
            .font(.system(size: Theme.Size.controlIcon, weight: .bold))
            .foregroundStyle(Theme.text)
            .frame(width: Theme.Size.touch, height: Theme.Size.touch)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel("Close")
        Spacer()
      }
      ZStack {
        VoiceRing(bars: teacher.bars)
          .animation(reduceMotion ? nil : Theme.Motion.easeOut(Theme.Motion.move), value: teacher.bars.count)
        MascotView(mood: mood, size: 228)
      }
      .frame(width: 334, height: 334)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel("Jarvis, listening")

      Text(heading)
        .textRole(.cardTitle)
        .foregroundStyle(Theme.soft)
        .multilineTextAlignment(.center)
        .padding(.top, Theme.Space.x20)

      switch teacher.phase {
      case .listening:
        reading
      case .failed:
        Button { teacher.start() } label: { WhiteButtonLabel(title: "Try again") }
          .buttonStyle(PressStyle())
          .padding(.top, Theme.Space.x32)
      case .learning, .done:
        EmptyView()
      }
      Spacer(minLength: Theme.Space.x16)
      Text("Your voice stays on this iPhone")
        .textRole(.body)
        .foregroundStyle(Theme.soft)
    }
    .padding(.horizontal, Theme.Space.x22)
    .padding(.vertical, Theme.Space.x12)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Backdrop(layout: .status))
    .preferredColorScheme(.dark)
    .onAppear {
      UIApplication.shared.isIdleTimerDisabled = true
      teacher.start()
    }
    .onDisappear {
      UIApplication.shared.isIdleTimerDisabled = false
      teacher.stop()
    }
    .onChange(of: teacher.phase) { _, phase in
      guard phase == .done else { return }
      Task {
        try? await Task.sleep(nanoseconds: 1_600_000_000)
        dismiss()
      }
    }
  }

  private var reading: some View {
    VStack(spacing: Theme.Space.x32) {
      Text(words)
        .textRole(.reading)
        .multilineTextAlignment(.center)
        .minimumScaleFactor(0.7)
        .id(teacher.sentence)
        .transition(.opacity)
        .animation(Theme.Motion.easeOut(Theme.Motion.quick), value: teacher.lit)
      HStack(spacing: Theme.Space.x8) {
        ForEach(VoiceTeacher.sentences.indices, id: \.self) { index in
          Capsule()
            .fill(index <= teacher.sentence ? Theme.accent : Color.white.opacity(0.28))
            .frame(width: index == teacher.sentence ? 28 : 8, height: 8)
        }
      }
      .accessibilityElement(children: .ignore)
      .accessibilityLabel("Sentence \(teacher.sentence + 1) of \(VoiceTeacher.sentences.count)")
    }
    .padding(.top, Theme.Space.x12)
    .animation(Theme.Motion.easeOut(Theme.Motion.move), value: teacher.sentence)
  }

  /// The sentence, with the words read so far in white.
  private var words: AttributedString {
    var whole = AttributedString()
    for (index, word) in VoiceTeacher.words(teacher.sentence).enumerated() {
      var part = AttributedString((index == 0 ? "" : " ") + word)
      part.foregroundColor = index < teacher.lit ? Theme.text : Theme.Voice.unread
      whole += part
    }
    return whole
  }

  private var heading: String {
    switch teacher.phase {
    case .listening: return "Read this aloud"
    case .learning: return "Learning your voice"
    case .done: return "I know your voice now"
    case .failed(let why): return why
    }
  }

  private var mood: MascotMood {
    switch teacher.phase {
    case .listening: return .calm
    case .learning: return .think
    case .done: return .happy
    case .failed: return .oops
    }
  }
}

/// Bars of sound in a circle: as tall as the voice was, dots where it has yet to come.
private struct VoiceRing: View {
  let bars: [Double]

  var body: some View {
    ZStack {
      ForEach(0..<VoiceTeacher.barCount, id: \.self) { index in
        let level: Double? = index < bars.count ? bars[index] : nil
        Capsule()
          .fill(level == nil ? Color.white.opacity(0.28) : Theme.accent)
          .frame(width: 4, height: level.map { 10 + 31 * $0 } ?? 6)
          .frame(height: 41, alignment: .bottom)
          .offset(y: -144.5)
          .rotationEffect(.degrees(Double(index) * 360 / Double(VoiceTeacher.barCount)))
      }
    }
    .accessibilityHidden(true)
  }
}

/// The one white button at the foot of a screen.
struct WhiteButtonLabel: View {
  let title: String

  var body: some View {
    Text(title)
      .textRole(.speech)
      .fontWeight(.bold)
      .foregroundStyle(Theme.onAccent)
      .frame(maxWidth: .infinity, minHeight: 56)
      .background(Capsule().fill(Color.white))
      .contentShape(Capsule())
  }
}
