import Foundation
import XCTest

@testable import JarvisCore

final class SilentTests: XCTestCase {
  private var random = SplitMix64(seed: 7)

  private func noise(_ size: Double) -> Double {
    Double.random(in: -size...size, using: &random)
  }

  /// A fake word: a still lead-in, then a wobble whose axis and speed depend
  /// on the word, then stillness. Gravity sits on the z axis throughout.
  private func word(_ index: Int, seconds: Double = 1.0, noise size: Double = 0.02) -> [MotionReading] {
    let rate = 60.0
    let lead = 12
    let body = Int(seconds * rate)
    return (0..<(lead + body + lead)).map { i in
      let moving = i >= lead && i < lead + body
      let phase = Double(i - lead) / Double(body)
      let wave = moving ? sin(2 * Double.pi * Double(index + 1) * phase) : 0
      var g = [noise(size), noise(size), noise(size)]
      g[index % 3] += 0.5 * wave
      return MotionReading(
        t: Double(i) / rate,
        ax: 0.3 * wave * (index % 2 == 0 ? 1 : -1) + noise(size), ay: noise(size), az: 9.81 + noise(size),
        gx: g[0], gy: g[1], gz: g[2])
    }
  }

  private func recordings(words: Int, each: Int) -> [Recording] {
    var all: [Recording] = []
    for w in 0..<words {
      for r in 0..<each {
        // Each repeat is spoken at a slightly different speed.
        all.append(Recording(word: "w\(w)", condition: "silent", samples: word(w, seconds: 0.8 + 0.1 * Double(r % 5))))
      }
    }
    return all
  }

  // MARK: DTW

  func testDistanceToItselfIsZero() {
    let a = MotionFeatures.frames(word(0), set: .all)
    XCTAssertEqual(DTW.distance(a, a), 0, accuracy: 1e-12)
  }

  func testDistanceIsSymmetric() {
    let a = MotionFeatures.frames(word(0), set: .all)
    let b = MotionFeatures.frames(word(1, seconds: 1.3), set: .all)
    XCTAssertEqual(DTW.distance(a, b, band: 1), DTW.distance(b, a, band: 1), accuracy: 1e-9)
  }

  func testSameShapeAtAnotherSpeedIsCloserThanAnotherShape() {
    let slow = MotionFeatures.frames(word(0, seconds: 1.3, noise: 0), set: .gyro)
    let fast = MotionFeatures.frames(word(0, seconds: 0.9, noise: 0), set: .gyro)
    let other = MotionFeatures.frames(word(1, seconds: 0.9, noise: 0), set: .gyro)
    XCTAssertLessThan(DTW.distance(slow, fast), DTW.distance(slow, other))
  }

  func testEmptySequencesAreInfinitelyFar() {
    XCTAssertEqual(DTW.distance([], [[1]]), .infinity)
    XCTAssertEqual(DTW.distance([[1]], []), .infinity)
  }

  func testVeryDifferentLengthsStillCompare() {
    let short = [[Double]](repeating: [1, 0], count: 3)
    let long = [[Double]](repeating: [1, 0], count: 200)
    XCTAssertEqual(DTW.distance(short, long), 0, accuracy: 1e-12)
  }

  // MARK: Features

  func testFramesRemoveGravityAndHaveThreeColumnsPerSignal() {
    let samples = word(0)
    XCTAssertEqual(MotionFeatures.frames(samples, set: .accel).first?.count, 3)
    XCTAssertEqual(MotionFeatures.frames(samples, set: [.accel, .gyro]).first?.count, 6)
    let frames = MotionFeatures.frames(samples, set: .all)
    XCTAssertEqual(frames.first?.count, 9)
    for d in 0..<9 {
      XCTAssertEqual(frames.reduce(0) { $0 + $1[d] } / Double(frames.count), 0, accuracy: 1e-9)
    }
  }

  func testOrientationIsTheGyroAddedUpAndIgnoresClockGaps() {
    // Turning at 1 rad/s for one second, then a 5 s gap in the timestamps.
    var samples = (0...60).map { MotionReading(t: Double($0) / 60, ax: 0, ay: 0, az: 9.8, gx: 1, gy: 0, gz: 0) }
    samples.append(MotionReading(t: 6, ax: 0, ay: 0, az: 9.8, gx: 1, gy: 0, gz: 0))
    let frames = MotionFeatures.frames(samples, set: .orientation)
    let turned = frames[60][0] - frames[0][0]
    XCTAssertEqual(turned, 1, accuracy: 1e-6)
    XCTAssertEqual(frames[61][0] - frames[60][0], 0.1, accuracy: 1e-9)  // gap capped at 0.1 s
  }

  func testTrimCutsTheStillEnds() {
    let samples = word(0, noise: 0.001)
    let trimmed = MotionFeatures.trim(samples)
    XCTAssertLessThan(trimmed.count, samples.count)
    XCTAssertGreaterThan(trimmed.count, 40)
  }

  func testTrimLeavesStillAndTinyRecordingsAlone() {
    let still = (0..<60).map { MotionReading(t: Double($0) / 60, ax: 0, ay: 0, az: 9.8, gx: 0, gy: 0, gz: 0) }
    XCTAssertEqual(MotionFeatures.trim(still), still)
    XCTAssertEqual(MotionFeatures.trim(Array(still.prefix(3))).count, 3)
    XCTAssertEqual(MotionFeatures.trim([]), [])
  }

  func testChannelScalesNeverDivideByZero() {
    let flat = [[[0.0, 0.0], [0.0, 0.0]]]
    let scales = MotionFeatures.channelScales(flat)
    XCTAssertEqual(scales.count, 2)
    XCTAssertTrue(MotionFeatures.scaled(flat[0], by: scales).allSatisfy { $0.allSatisfy(\.isFinite) })
    XCTAssertEqual(MotionFeatures.channelScales([]), [])
  }

  // MARK: Classifier

  func testClassifierPicksTheRightWord() {
    let classifier = TemplateClassifier(recordings: recordings(words: 3, each: 4))
    for w in 0..<3 {
      let guess = classifier.classify(word(w, seconds: 1.1))
      XCTAssertEqual(guess?.word, "w\(w)")
      XCTAssertGreaterThan(guess?.confidence ?? 0, 0.1)
    }
  }

  func testClassifierWithNothingToGoOnGivesNil() {
    XCTAssertNil(TemplateClassifier(recordings: []).classify(word(0)))
    XCTAssertNil(TemplateClassifier(recordings: recordings(words: 2, each: 2)).classify([]))
  }

  // MARK: Evaluation

  func testClearWordsScoreHighAndTheShuffleTestAgrees() throws {
    let result = try XCTUnwrap(Evaluation.run(recordings(words: 3, each: 6)))
    XCTAssertEqual(result.words, ["w0", "w1", "w2"])
    XCTAssertEqual(result.count, 18)
    XCTAssertGreaterThan(result.accuracy, 0.9)
    XCTAssertEqual(result.chance, 1.0 / 3, accuracy: 1e-9)
    XCTAssertLessThan(result.pValue, 0.01)
    XCTAssertEqual(result.confusion.flatMap { $0 }.reduce(0, +), 18)
  }

  func testPureNoiseDoesNotLookLikeSignal() throws {
    // Every "word" is the same motion, so the labels carry no information.
    var all: [Recording] = []
    for i in 0..<30 {
      all.append(Recording(word: "w\(i % 3)", condition: "silent", samples: word(0, noise: 0.2)))
    }
    let result = try XCTUnwrap(Evaluation.run(all))
    XCTAssertLessThan(result.accuracy, 0.7)
    XCTAssertGreaterThan(result.pValue, 0.01)
  }

  func testTooFewRecordingsGiveNil() {
    XCTAssertNil(Evaluation.run([]))
    XCTAssertNil(Evaluation.run(recordings(words: 1, each: 5)))
    XCTAssertNil(Evaluation.run(recordings(words: 2, each: 1)))
  }

  func testEvaluationIsRepeatable() {
    let all = recordings(words: 2, each: 4)
    XCTAssertEqual(Evaluation.run(all), Evaluation.run(all))
  }

  func testRecordingSurvivesSavingAndLoading() throws {
    let original = Recording(
      word: "aage", condition: "whisper", date: Date(timeIntervalSinceReferenceDate: 1000), samples: word(0))
    let data = try JSONEncoder().encode([original])
    XCTAssertEqual(try JSONDecoder().decode([Recording].self, from: data), [original])
  }
}
