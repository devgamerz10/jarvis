/// Measures how fast samples really arrive, from their device timestamps.
///
/// The glasses treat the requested sampling rate as a target, so the app must
/// measure the real one. Timestamps are nanoseconds on the glasses' own clock.
public struct RateMeter {
  private let windowNs: Int64
  private let gapNs: Int64

  /// Timestamps inside the sliding window, oldest first.
  private var window: [Int64] = []
  /// First timestamp of the current unbroken run.
  private var runStartNs: Int64?
  private var lastNs: Int64?

  /// All samples accepted since the last reset.
  public private(set) var sampleCount = 0

  /// - Parameters:
  ///   - windowSeconds: how much recent history the rate is averaged over.
  ///   - gapSeconds: a pause longer than this restarts the "stable" timer.
  public init(windowSeconds: Double = 2.0, gapSeconds: Double = 0.5) {
    windowNs = Int64(windowSeconds * 1e9)
    gapNs = Int64(gapSeconds * 1e9)
  }

  public mutating func reset() {
    window.removeAll()
    runStartNs = nil
    lastNs = nil
    sampleCount = 0
  }

  public mutating func add(timestampNs t: Int64) {
    if let last = lastNs {
      if t == last { return }  // duplicate, carries no timing information
      if t < last {
        // The clock went backwards, so this is a new stream. Start over.
        reset()
      } else if t - last > gapNs {
        // The stream paused. Old samples no longer describe the current rate.
        window.removeAll()
        runStartNs = t
      }
    }
    if runStartNs == nil { runStartNs = t }
    lastNs = t
    sampleCount += 1

    window.append(t)
    let cutoff = t - windowNs
    if let firstKept = window.firstIndex(where: { $0 >= cutoff }), firstKept > 0 {
      window.removeFirst(firstKept)
    }
  }

  /// Samples per second over the window. 0 until two samples have arrived.
  public var rateHz: Double {
    guard let first = window.first, let last = window.last, last > first else { return 0 }
    return Double(window.count - 1) / (Double(last - first) / 1e9)
  }

  /// Seconds of unbroken streaming since the last gap or reset.
  public var stableSeconds: Double {
    guard let start = runStartNs, let last = lastNs else { return 0 }
    return Double(last - start) / 1e9
  }
}
