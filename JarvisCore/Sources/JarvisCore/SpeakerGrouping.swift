import Foundation

/// A second or so of speech and what its voice is like. `voice` has length 1, so the
/// likeness of two windows is their product.
public struct VoiceWindow: Sendable {
    /// Windows with the same number come from one unbroken stretch of speech.
    public let piece: Int
    /// The part of the meeting this window decides, in seconds.
    public let start: Double
    public let end: Double
    public let loudness: Float
    public let voice: [Float]

    public init(piece: Int, start: Double, end: Double, loudness: Float, voice: [Float]) {
        self.piece = piece
        self.start = start
        self.end = end
        self.loudness = loudness
        self.voice = voice
    }
}

/// Finds the stretches of speech in 16 kHz audio. It learns how loud the meeting is as
/// passages arrive, so keep one for the whole meeting.
public struct SpeechFinder: Sendable {
    public static let rate = 16_000
    private static let hop = 160
    private static let window = 24_000
    private static let step = 12_000
    private static let buckets = 400
    private var seen = [Int](repeating: 0, count: SpeechFinder.buckets)
    private var total = 0

    public init() {}

    public mutating func pieces(in samples: [Float]) -> [Range<Int>] {
        let power = Self.power(samples)
        for value in power {
            seen[Self.bucket(value)] += 1
            total += 1
        }
        let threshold = max(level(0.05) * 3, level(0.9) * 0.004)
        var found: [Range<Int>] = []
        var index = 0
        while index < power.count {
            guard power[index] > threshold else {
                index += 1
                continue
            }
            // A hole under 0.15 seconds does not end the stretch.
            var last = index
            var next = index + 1
            while next < power.count, next - last <= 15 {
                if power[next] > threshold { last = next }
                next += 1
            }
            if last + 1 - index >= 25 {
                found.append((index * Self.hop)..<min(samples.count, (last + 1) * Self.hop))
            }
            index = last + 1
        }
        return found
    }

    /// The windows of one stretch: what to listen to, and the part each one decides.
    public static func windows(in piece: Range<Int>) -> [(hears: Range<Int>, owns: Range<Int>)] {
        let a = piece.lowerBound
        let b = piece.upperBound
        var starts = [a]
        if b - a > window { starts = Array(stride(from: a, to: b - window + step / 2, by: step)) }
        var result: [(hears: Range<Int>, owns: Range<Int>)] = []
        for (index, start) in starts.enumerated() {
            let low = index == 0 ? a : (start + starts[index - 1] + window) / 2
            let high = index == starts.count - 1 ? b : (starts[index + 1] + start + window) / 2
            result.append((hears: start..<min(b, start + window), owns: low..<max(low, min(b, high))))
        }
        return result
    }

    /// Mean power over 50 ms, every 10 ms.
    private static func power(_ samples: [Float]) -> [Double] {
        var sums = [Double](repeating: 0, count: samples.count + 1)
        for (index, sample) in samples.enumerated() { sums[index + 1] = sums[index] + Double(sample * sample) }
        return stride(from: 0, to: samples.count, by: hop).map { centre -> Double in
            let low = max(0, centre - 400)
            let high = min(samples.count, centre + 400)
            return max(0, sums[high] - sums[low]) / 800
        }
    }

    private static func bucket(_ power: Double) -> Int {
        let place = (log10(power + 1e-12) + 12) * Double(buckets) / 13
        return min(buckets - 1, max(0, Int(place)))
    }

    private func level(_ part: Double) -> Double {
        var left = part * Double(total)
        for (index, count) in seen.enumerated() where count > 0 {
            left -= Double(count)
            if left <= 0 { return pow(10, (Double(index) + 0.5) * 13 / Double(Self.buckets) - 12) }
        }
        return 0
    }
}

/// Decides which windows are the same person. The numbers were chosen on 16 made-up
/// Gujarati meetings and held on 16 new ones (87 to 92% of the speech right).
public enum SpeakerGrouping: Sendable {
    static let owner: Float = 0.45
    static let same: Float = 0.30
    static let shortest = 4.0
    static let switching: Float = 0.25

    public struct Answer: Equatable, Sendable {
        /// 0 is the owner of the phone, others count from 1.
        public let speaker: Int
        /// How much better this speaker fits than the next one.
        public let margin: Float
    }

    /// One answer for each window. `me` is the owner's voice, nil when it was never taught.
    /// More than `most` windows are grouped from an even sample; the rest join the
    /// nearest group, so a long meeting stays quick.
    public static func answers(_ windows: [VoiceWindow], me taught: [Float]?, most: Int = 1_500) -> [Answer] {
        guard let first = windows.first else { return [] }
        var me: [Float]?
        if let taught, taught.count == first.voice.count { me = unit(taught) }
        let mine = windows.map { window -> Bool in
            guard let me else { return false }
            return dot(window.voice, me) > owner
        }

        let all = windows.indices.filter { !mine[$0] }
        var others = all
        if all.count > most {
            let every = Double(all.count) / Double(most)
            others = (0..<most).map { all[Int(Double($0) * every)] }
        }
        let scale = others.isEmpty ? 1 : Double(all.count) / Double(others.count)
        func length(_ group: [Int]) -> Double {
            group.reduce(0.0) { $0 + windows[$1].end - windows[$1].start } * scale
        }
        let groups = grouped(others.map { windows[$0].voice }).map { group in group.map { others[$0] } }
        var kept = groups.filter { length($0) > shortest }
        if kept.isEmpty, let longest = groups.max(by: { length($0) < length($1) }) { kept = [longest] }
        // Numbered in the order they first speak.
        kept.sort { ($0.min() ?? 0) < ($1.min() ?? 0) }

        var ids: [Int] = []
        var centres: [[Float]] = []
        if let me {
            let heard = windows.indices.filter { mine[$0] }.map { windows[$0].voice }
            ids.append(0)
            centres.append(heard.isEmpty ? me : unit(sum([me, unit(sum(heard))])))
        }
        for (index, group) in kept.enumerated() {
            ids.append(index + 1)
            centres.append(unit(sum(group.map { windows[$0].voice })))
        }

        var result: [Answer] = []
        var start = 0
        while start < windows.count {
            var end = start + 1
            while end < windows.count, windows[end].piece == windows[start].piece { end += 1 }
            let fits = windows[start..<end].map { window in centres.map { dot(window.voice, $0) } }
            for (row, choice) in zip(fits, path(fits)) {
                let next = row.indices.filter { $0 != choice }.map { row[$0] }.max()
                let margin = next.map { row[choice] - $0 } ?? 1
                result.append(Answer(speaker: ids[choice], margin: margin))
            }
            start = end
        }
        return result
    }

    /// The best run of speakers through one stretch, where each change has a price.
    private static func path(_ fits: [[Float]]) -> [Int] {
        guard var score = fits.first else { return [] }
        var back: [[Int]] = []
        for row in fits.dropFirst() {
            var from: [Int] = []
            var next: [Float] = []
            for to in row.indices {
                var best = 0
                var value = -Float.infinity
                for (index, old) in score.enumerated() {
                    let moved = old - (index == to ? 0 : switching)
                    if moved > value {
                        value = moved
                        best = index
                    }
                }
                from.append(best)
                next.append(value + row[to])
            }
            back.append(from)
            score = next
        }
        var at = score.indices.max { score[$0] < score[$1] } ?? 0
        var path = [at]
        for from in back.reversed() {
            at = from[at]
            path.append(at)
        }
        return path.reversed()
    }

    /// Joins the two most alike groups, by average likeness, until none are alike enough.
    static func grouped(_ voices: [[Float]]) -> [[Int]] {
        let n = voices.count
        guard n > 1 else { return voices.isEmpty ? [] : [[0]] }
        var alike = [Float](repeating: -2, count: n * n)
        for i in 0..<n {
            for j in (i + 1)..<n {
                let value = dot(voices[i], voices[j])
                alike[i * n + j] = value
                alike[j * n + i] = value
            }
        }
        var groups = (0..<n).map { [$0] }
        var living = [Bool](repeating: true, count: n)

        func nearest(_ i: Int) -> Int {
            var best = i
            for j in 0..<n where living[j] && j != i {
                if best == i || alike[i * n + j] > alike[i * n + best] { best = j }
            }
            return best
        }

        var near = [Int](repeating: 0, count: n)
        for i in 0..<n { near[i] = nearest(i) }
        for _ in 1..<n {
            var a = -1
            for i in 0..<n where living[i] && near[i] != i {
                if a < 0 || alike[i * n + near[i]] > alike[a * n + near[a]] { a = i }
            }
            guard a >= 0, alike[a * n + near[a]] >= same else { break }
            let b = near[a]
            let sizeA = Float(groups[a].count)
            let sizeB = Float(groups[b].count)
            groups[a] += groups[b]
            groups[b] = []
            living[b] = false
            for k in 0..<n where living[k] && k != a {
                let old = alike[k * n + near[k]]
                let value = (sizeA * alike[a * n + k] + sizeB * alike[b * n + k]) / (sizeA + sizeB)
                alike[a * n + k] = value
                alike[k * n + a] = value
                // An average is never above both its parts, so only these can change.
                if near[k] == a || near[k] == b { near[k] = value >= old ? a : nearest(k) }
            }
            near[a] = nearest(a)
        }
        return groups.filter { !$0.isEmpty }
    }

    public static func unit(_ voice: [Float]) -> [Float] {
        let length = dot(voice, voice).squareRoot()
        return length > 0 ? voice.map { $0 / length } : voice
    }

    static func dot(_ a: [Float], _ b: [Float]) -> Float {
        a.withUnsafeBufferPointer { left in
            b.withUnsafeBufferPointer { right in
                var total: Float = 0
                for index in 0..<min(left.count, right.count) { total += left[index] * right[index] }
                return total
            }
        }
    }

    private static func sum(_ voices: [[Float]]) -> [Float] {
        guard var total = voices.first else { return [] }
        for voice in voices.dropFirst() {
            for index in total.indices { total[index] += voice[index] }
        }
        return total
    }
}
