import Foundation

// Silent mode: recognising a mouthed or murmured word from head motion.
//
// The method follows Subvox (github.com/joeblau/subvox): record a few examples
// of each word, turn each into a sequence of motion features, and label a new
// recording with the word of the closest example, where "closest" is measured
// with dynamic time warping (DTW). No neural network and no language model.

/// One reading from the glasses' motion sensors.
public struct MotionReading: Codable, Equatable, Sendable {
  /// Seconds, on the glasses' own clock.
  public var t: Double
  /// Acceleration in m/s², gravity included.
  public var ax, ay, az: Double
  /// Turn rate in rad/s.
  public var gx, gy, gz: Double

  public init(t: Double, ax: Double, ay: Double, az: Double, gx: Double, gy: Double, gz: Double) {
    self.t = t
    self.ax = ax
    self.ay = ay
    self.az = az
    self.gx = gx
    self.gy = gy
    self.gz = gz
  }
}

/// One recorded example of one word.
public struct Recording: Codable, Identifiable, Equatable, Sendable {
  public var id: UUID
  public var word: String
  /// How it was said: "normal", "whisper" or "silent".
  public var condition: String
  public var date: Date
  public var samples: [MotionReading]

  public init(id: UUID = UUID(), word: String, condition: String, date: Date = Date(), samples: [MotionReading]) {
    self.id = id
    self.word = word
    self.condition = condition
    self.date = date
    self.samples = samples
  }
}

/// Which sensor signals take part in the comparison.
public struct FeatureSet: OptionSet, Codable, Hashable, Sendable {
  public let rawValue: Int
  public init(rawValue: Int) { self.rawValue = rawValue }

  public static let accel = FeatureSet(rawValue: 1 << 0)
  public static let gyro = FeatureSet(rawValue: 1 << 1)
  /// Angle turned since the start of the recording. These glasses send no
  /// orientation, so it is worked out by adding up the gyroscope.
  public static let orientation = FeatureSet(rawValue: 1 << 2)
  public static let all: FeatureSet = [.accel, .gyro, .orientation]
}

public enum MotionFeatures {
  /// How much the head is moving at one reading. Gravity is removed by the
  /// caller, so acceleration here is already centred.
  static func energy(_ frame: [Double]) -> Double {
    let accel = (frame[0] * frame[0] + frame[1] * frame[1] + frame[2] * frame[2]).squareRoot()
    let turn = (frame[3] * frame[3] + frame[4] * frame[4] + frame[5] * frame[5]).squareRoot()
    return turn + 5 * accel
  }

  /// Cuts the still parts off both ends, keeping `padding` readings around
  /// the movement. Returns the input unchanged when no clear movement stands out.
  public static func trim(_ samples: [MotionReading], padding: Int = 3) -> [MotionReading] {
    guard samples.count > 6 else { return samples }
    let n = Double(samples.count)
    let mx = samples.reduce(0) { $0 + $1.ax } / n
    let my = samples.reduce(0) { $0 + $1.ay } / n
    let mz = samples.reduce(0) { $0 + $1.az } / n
    let energies = samples.map { energy([$0.ax - mx, $0.ay - my, $0.az - mz, $0.gx, $0.gy, $0.gz]) }
    let sorted = energies.sorted()
    let floor = sorted[sorted.count / 5]
    let peak = sorted[sorted.count - 1]
    guard peak > floor * 1.5 else { return samples }
    let threshold = floor + 0.15 * (peak - floor)
    guard
      let first = energies.firstIndex(where: { $0 > threshold }),
      let last = energies.lastIndex(where: { $0 > threshold })
    else { return samples }
    let low = max(0, first - padding)
    let high = min(samples.count - 1, last + padding)
    guard high - low + 1 >= 5 else { return samples }
    return Array(samples[low...high])
  }

  /// One row of numbers per reading, three per chosen signal, each column
  /// centred on zero (which removes gravity and any steady sensor offset).
  public static func frames(_ samples: [MotionReading], set: FeatureSet) -> [[Double]] {
    guard !samples.isEmpty else { return [] }
    var angle = [0.0, 0.0, 0.0]
    var previous = samples[0].t
    var frames: [[Double]] = []
    frames.reserveCapacity(samples.count)
    for s in samples {
      // A gap or a clock jump must not turn into a huge angle.
      let dt = min(max(s.t - previous, 0), 0.1)
      previous = s.t
      angle[0] += s.gx * dt
      angle[1] += s.gy * dt
      angle[2] += s.gz * dt
      var row: [Double] = []
      if set.contains(.accel) { row += [s.ax, s.ay, s.az] }
      if set.contains(.gyro) { row += [s.gx, s.gy, s.gz] }
      if set.contains(.orientation) { row += angle }
      frames.append(row)
    }
    let dims = frames[0].count
    guard dims > 0 else { return frames }
    for d in 0..<dims {
      let mean = frames.reduce(0) { $0 + $1[d] } / Double(frames.count)
      for i in frames.indices { frames[i][d] -= mean }
    }
    return frames
  }

  /// The spread of each column over all the given sequences. Dividing by it
  /// puts acceleration, turn rate and angle on the same footing.
  public static func channelScales(_ sequences: [[[Double]]]) -> [Double] {
    guard let dims = sequences.first(where: { !$0.isEmpty })?.first?.count else { return [] }
    var sum = [Double](repeating: 0, count: dims)
    var sumSquares = [Double](repeating: 0, count: dims)
    var n = 0.0
    for sequence in sequences {
      for frame in sequence {
        for d in 0..<dims {
          sum[d] += frame[d]
          sumSquares[d] += frame[d] * frame[d]
        }
        n += 1
      }
    }
    guard n > 1 else { return [Double](repeating: 1, count: dims) }
    return (0..<dims).map { d in
      let mean = sum[d] / n
      return max((sumSquares[d] / n - mean * mean).squareRoot(), 1e-6)
    }
  }

  public static func scaled(_ frames: [[Double]], by scales: [Double]) -> [[Double]] {
    frames.map { frame in zip(frame, scales).map { $0 / $1 } }
  }
}

public enum DTW {
  /// Distance between two sequences that may be spoken at different speeds:
  /// the cheapest way to line them up, divided by the combined length so long
  /// and short words compare fairly. `band` limits how far the alignment may
  /// stray from the diagonal, as a fraction of the longer sequence.
  /// Returns infinity when either sequence is empty.
  public static func distance(_ a: [[Double]], _ b: [[Double]], band: Double = 0.25) -> Double {
    let n = a.count
    let m = b.count
    guard n > 0, m > 0 else { return .infinity }
    let window = max(abs(n - m), Int((Double(max(n, m)) * band).rounded(.up)), 1)
    var previous = [Double](repeating: .infinity, count: m + 1)
    var current = [Double](repeating: .infinity, count: m + 1)
    previous[0] = 0
    for i in 1...n {
      current = [Double](repeating: .infinity, count: m + 1)
      // Row i is matched to the column at the same relative position.
      let centre = Int((Double(i) * Double(m) / Double(n)).rounded())
      let low = max(1, centre - window)
      let high = min(m, centre + window)
      if low <= high {
        for j in low...high {
          let best = min(previous[j], current[j - 1], previous[j - 1])
          if best.isFinite { current[j] = best + gap(a[i - 1], b[j - 1]) }
        }
      }
      previous = current
    }
    return previous[m] / Double(n + m)
  }

  private static func gap(_ x: [Double], _ y: [Double]) -> Double {
    var sum = 0.0
    for d in 0..<min(x.count, y.count) {
      let diff = x[d] - y[d]
      sum += diff * diff
    }
    return sum.squareRoot()
  }
}

/// Labels a new recording with the word of its closest example.
public struct TemplateClassifier: Sendable {
  public struct Guess: Equatable, Sendable {
    public var word: String
    /// 0 when the runner-up word is just as close, towards 1 when the best
    /// word is far closer than any other.
    public var confidence: Double
    public var distance: Double
  }

  let set: FeatureSet
  let scales: [Double]
  let templates: [(word: String, frames: [[Double]])]

  public init(recordings: [Recording], set: FeatureSet = .all) {
    self.set = set
    let raw = recordings.map { (word: $0.word, frames: MotionFeatures.frames(MotionFeatures.trim($0.samples), set: set)) }
    let scales = MotionFeatures.channelScales(raw.map(\.frames))
    self.scales = scales
    templates = raw.map { (word: $0.word, frames: MotionFeatures.scaled($0.frames, by: scales)) }
  }

  /// Nil when there are no examples or the recording is empty.
  public func classify(_ samples: [MotionReading]) -> Guess? {
    let frames = MotionFeatures.scaled(
      MotionFeatures.frames(MotionFeatures.trim(samples), set: set), by: scales)
    var best: [String: Double] = [:]
    for template in templates {
      let d = DTW.distance(frames, template.frames)
      if d < best[template.word, default: .infinity] { best[template.word] = d }
    }
    let ranked = best.filter { $0.value.isFinite }.sorted { $0.value < $1.value }
    guard let first = ranked.first else { return nil }
    let confidence = ranked.count > 1 && ranked[1].value > 0 ? 1 - first.value / ranked[1].value : 0
    return Guess(word: first.key, confidence: max(0, confidence), distance: first.value)
  }
}

/// Measures how well a set of recordings can be told apart, honestly: every
/// recording is guessed using all the others (leave-one-out), and a shuffle
/// test says whether the score could be luck.
public struct Evaluation: Equatable, Sendable {
  public var words: [String]
  public var count: Int
  /// Share of recordings guessed right, 0...1.
  public var accuracy: Double
  /// What guessing blindly would score: the share of the most common word.
  public var chance: Double
  /// Probability of a score this good if the words carried no signal. Small is good.
  public var pValue: Double
  /// `confusion[said][guessed]`, indexed like `words`.
  public var confusion: [[Int]]

  /// Needs at least two words with two recordings each; returns nil otherwise.
  public static func run(_ recordings: [Recording], set: FeatureSet = .all, shuffles: Int = 500, seed: UInt64 = 1) -> Evaluation? {
    let words = Array(Set(recordings.map(\.word))).sorted()
    let labels = recordings.map { words.firstIndex(of: $0.word) ?? 0 }
    let perWord = words.indices.map { w in labels.filter { $0 == w }.count }
    guard words.count >= 2, perWord.allSatisfy({ $0 >= 2 }) else { return nil }

    let raw = recordings.map { MotionFeatures.frames(MotionFeatures.trim($0.samples), set: set) }
    let scales = MotionFeatures.channelScales(raw)
    let frames = raw.map { MotionFeatures.scaled($0, by: scales) }
    let n = frames.count

    // Each recording's nearest other recording. The distances do not depend on
    // the labels, so the shuffle test reuses this and stays fast.
    var nearest = [Int](repeating: 0, count: n)
    var distances = [[Double]](repeating: [Double](repeating: .infinity, count: n), count: n)
    for i in 0..<n {
      for j in (i + 1)..<max(n, i + 1) {
        let d = DTW.distance(frames[i], frames[j])
        distances[i][j] = d
        distances[j][i] = d
      }
    }
    for i in 0..<n {
      var best = Double.infinity
      for j in 0..<n where j != i && distances[i][j] < best {
        best = distances[i][j]
        nearest[i] = j
      }
    }

    func score(_ labels: [Int]) -> Int {
      (0..<n).filter { labels[nearest[$0]] == labels[$0] }.count
    }

    let correct = score(labels)
    var confusion = [[Int]](repeating: [Int](repeating: 0, count: words.count), count: words.count)
    for i in 0..<n { confusion[labels[i]][labels[nearest[i]]] += 1 }

    var random = SplitMix64(seed: seed)
    var asGood = 0
    var shuffled = labels
    for _ in 0..<shuffles {
      shuffled.shuffle(using: &random)
      if score(shuffled) >= correct { asGood += 1 }
    }
    return Evaluation(
      words: words, count: n,
      accuracy: Double(correct) / Double(n),
      chance: Double(perWord.max() ?? 0) / Double(n),
      pValue: Double(asGood + 1) / Double(shuffles + 1),
      confusion: confusion)
  }
}

/// A small repeatable random generator, so the shuffle test gives the same
/// answer every time for the same recordings.
struct SplitMix64: RandomNumberGenerator {
  var state: UInt64
  init(seed: UInt64) { state = seed }

  mutating func next() -> UInt64 {
    state &+= 0x9E37_79B9_7F4A_7C15
    var z = state
    z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
    z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
    return z ^ (z >> 31)
  }
}
