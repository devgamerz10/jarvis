import XCTest

@testable import JarvisCore

final class RateMeterTests: XCTestCase {
  /// Feeds `seconds` of evenly spaced samples at `hz`, starting at `startNs`.
  /// Returns the last timestamp fed.
  @discardableResult
  private func feed(_ meter: inout RateMeter, hz: Double, seconds: Double, startNs: Int64 = 1_000_000_000)
    -> Int64
  {
    let count = Int(hz * seconds)
    var last = startNs
    for i in 0...count {
      last = startNs + Int64(Double(i) / hz * 1e9)
      meter.add(timestampNs: last)
    }
    return last
  }

  func testMeasures60Hz() {
    var meter = RateMeter()
    feed(&meter, hz: 60, seconds: 3)
    XCTAssertEqual(meter.rateHz, 60, accuracy: 0.5)
    XCTAssertEqual(meter.stableSeconds, 3, accuracy: 0.05)
    XCTAssertEqual(meter.sampleCount, 181)
  }

  func testMeasures30Hz() {
    var meter = RateMeter()
    feed(&meter, hz: 30, seconds: 3)
    XCTAssertEqual(meter.rateHz, 30, accuracy: 0.5)
  }

  func testRateFollowsTheRecentWindowOnly() {
    var meter = RateMeter()
    let last = feed(&meter, hz: 60, seconds: 3)
    // Continue without a gap at 10 Hz for longer than the 2 s window.
    feed(&meter, hz: 10, seconds: 3, startNs: last + 100_000_000)
    XCTAssertEqual(meter.rateHz, 10, accuracy: 0.5)
  }

  func testFewerThanTwoSamplesGivesZero() {
    var meter = RateMeter()
    XCTAssertEqual(meter.rateHz, 0)
    XCTAssertEqual(meter.stableSeconds, 0)
    meter.add(timestampNs: 5)
    XCTAssertEqual(meter.rateHz, 0)
    XCTAssertEqual(meter.stableSeconds, 0)
  }

  func testGapRestartsStableTimer() {
    var meter = RateMeter()
    let last = feed(&meter, hz: 60, seconds: 3)
    // One second of silence, then one more second of samples.
    feed(&meter, hz: 60, seconds: 1, startNs: last + 1_000_000_000)
    XCTAssertEqual(meter.stableSeconds, 1, accuracy: 0.05)
    XCTAssertEqual(meter.rateHz, 60, accuracy: 0.5)
  }

  func testDuplicateTimestampIsIgnored() {
    var meter = RateMeter()
    meter.add(timestampNs: 1_000)
    meter.add(timestampNs: 1_000)
    XCTAssertEqual(meter.sampleCount, 1)
    XCTAssertEqual(meter.rateHz, 0)
  }

  func testBackwardsTimestampStartsOver() {
    var meter = RateMeter()
    feed(&meter, hz: 60, seconds: 3)
    meter.add(timestampNs: 10)
    XCTAssertEqual(meter.sampleCount, 1)
    XCTAssertEqual(meter.rateHz, 0)
    XCTAssertEqual(meter.stableSeconds, 0)
    XCTAssertFalse(meter.rateHz.isNaN)
  }
}
