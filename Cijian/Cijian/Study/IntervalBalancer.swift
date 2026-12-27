import Foundation

/// Review interval fuzz and the optional load balancer.
enum IntervalBalancer {
    static func scheduledDays(
        store: CollectionStore,
        card: StudyCard,
        interval: Float,
        minimum: Int,
        maximum: Int
    ) -> Int {
        let seed = UInt64(bitPattern: card.id) &+ UInt64(max(card.reps, 0))
        let enabled = (try? store.configBool("loadBalancerEnabled")) == true
        if enabled, let balanced = balancedInterval(
            store: store,
            card: card,
            interval: interval,
            minimum: minimum,
            maximum: maximum,
            seed: seed
        ) {
            return balanced
        }
        return fuzzedInterval(interval: interval, minimum: minimum, maximum: maximum, seed: seed)
    }

    private static func balancedInterval(
        store: CollectionStore,
        card: StudyCard,
        interval: Float,
        minimum: Int,
        maximum: Int,
        seed: UInt64
    ) -> Int? {
        if Int(interval) > 90 || minimum > 90 { return nil }
        guard let timing = try? store.schedulerTiming() else { return nil }
        let (before, after) = constrainedFuzzBounds(interval: interval, minimum: minimum, maximum: maximum)
        let days = loadDays
        guard before >= 0, after < days, before <= after else { return nil }

        let configID = deckConfigID(store: store, deckID: card.deckID)
        var configByDeck: [Int64: Int64] = [:]
        for row in (try? store.db.query("select id, kind from decks")) ?? [] {
            configByDeck[row[0].int64] = CollectionSchema.deckConfigID(kind: row[1].data) ?? 1
        }
        var counts = Array(repeating: 0, count: days)
        var notesByDay = Array(repeating: Set<Int64>(), count: days)
        var presetHasCards = false
        let rows = (try? store.db.query(
            "select nid, did, due from cards where due >= ? and due < ?",
            [.int(Int64(timing.today)), .int(Int64(timing.today + days))]
        )) ?? []
        for row in rows {
            let due = Int(row[2].int64)
            let index = due - timing.today
            guard index >= 0, index < days else { continue }
            if (configByDeck[row[1].int64] ?? 1) == configID {
                counts[index] += 1
                presetHasCards = true
            }
            notesByDay[index].insert(row[0].int64)
        }
        if !presetHasCards { return nil }

        var sibling = Array(repeating: Float(1), count: after - before + 1)
        let steps = [-5, -4, -3, -2, -1, 0, 1, 2, 3, 4, 5]
        let modifiers: [Float] = [1, 0.8, 0.6, 0.4, 0.2, 0.000001, 0.2, 0.4, 0.6, 0.8, 1]
        for day in 0..<days where notesByDay[day].contains(card.noteID) {
            for (step, modifier) in zip(steps, modifiers) {
                let target = day + step - before
                if target >= 0, target < sibling.count {
                    sibling[target] *= modifier
                }
            }
        }

        var weighted: [(interval: Int, weight: Float)] = []
        for offset in 0..<(after - before + 1) {
            let target = before + offset
            let reviewCount = counts[target]
            let weight: Float
            if reviewCount == 0 {
                weight = 1
            } else {
                let countWeight = pow(1 / Float(reviewCount), 2.15)
                let intervalWeight = pow(1 / Float(target), 3)
                weight = countWeight * intervalWeight * sibling[offset]
            }
            weighted.append((target, weight))
        }
        return selectWeighted(weighted, seed: seed)
    }

    private static func deckConfigID(store: CollectionStore, deckID: Int64) -> Int64 {
        let kind = (try? store.db.query("select kind from decks where id = ?", [.int(deckID)]).first?.first?.data) ?? Data()
        return CollectionSchema.deckConfigID(kind: kind) ?? 1
    }

    private static let loadDays = Int(Float(90) * 1.1)

    private static func fuzzedInterval(interval: Float, minimum: Int, maximum: Int, seed: UInt64) -> Int {
        var rng = StdRng(seed: seed)
        let factor = rng.uniform(low: 0, high: 1)
        let (lower, upper) = constrainedFuzzBounds(interval: interval, minimum: minimum, maximum: maximum)
        return Int(floor(Float(lower) + factor * Float(1 + upper - lower)))
    }

    private static func constrainedFuzzBounds(interval: Float, minimum: Int, maximum: Int) -> (Int, Int) {
        let minimum = min(minimum, maximum)
        let clamped = min(max(interval, Float(minimum)), Float(maximum))
        let delta = fuzzDelta(clamped)
        var lower = Int((clamped - delta).rounded())
        var upper = Int((clamped + delta).rounded())
        lower = min(max(lower, minimum), maximum)
        upper = min(max(upper, minimum), maximum)
        if upper == lower, upper > 2, upper < maximum {
            upper = lower + 1
        }
        return (lower, upper)
    }

    private static func fuzzDelta(_ interval: Float) -> Float {
        guard interval >= 2.5 else { return 0 }
        let ranges: [(Float, Float, Float)] = [(2.5, 7, 0.15), (7, 20, 0.1), (20, Float.greatestFiniteMagnitude, 0.05)]
        return ranges.reduce(Float(1)) { delta, range in
            delta + range.2 * max(0, min(interval, range.1) - range.0)
        }
    }

    private static func selectWeighted(_ items: [(interval: Int, weight: Float)], seed: UInt64) -> Int? {
        guard let first = items.first else { return nil }
        var cumulative: [Float] = []
        var total = first.weight
        for item in items.dropFirst() {
            cumulative.append(total)
            total += item.weight
        }
        var rng = StdRng(seed: seed)
        let chosen = rng.uniform(low: 0, high: total)
        let index = cumulative.firstIndex { $0 > chosen } ?? cumulative.count
        return items[min(index, items.count - 1)].interval
    }
}

private struct StdRng {
    private var seed: [UInt8]
    private var counter: UInt64 = 0
    private var buffer: [UInt32] = []
    private var index = 0

    init(seed: UInt64) {
        self.seed = Self.expand(seed)
    }

    mutating func uniform(low: Float, high: Float) -> Float {
        let bits = nextU32() >> 9
        let value12 = Float(bitPattern: (bits & 0x7fffff) | 0x3f800000)
        let value01 = value12 - 1
        return value01 * (high - low) + low
    }

    private mutating func nextU32() -> UInt32 {
        if index >= buffer.count {
            buffer.removeAll(keepingCapacity: true)
            for _ in 0..<4 {
                buffer.append(contentsOf: Self.chachaBlock(seed: seed, counter: counter))
                counter += 1
            }
            index = 0
        }
        let value = buffer[index]
        index += 1
        return value
    }

    private static func expand(_ seed: UInt64) -> [UInt8] {
        var state = seed
        var bytes: [UInt8] = []
        for _ in 0..<8 {
            state = state &* 6364136223846793005 &+ 11634580027462260723
            let xorshifted = UInt32(truncatingIfNeeded: ((state >> 18) ^ state) >> 27)
            let rot = UInt32(state >> 59)
            let rotated = rot == 0 ? xorshifted : (xorshifted >> rot) | (xorshifted << (32 - rot))
            bytes.append(UInt8(rotated & 0xff))
            bytes.append(UInt8((rotated >> 8) & 0xff))
            bytes.append(UInt8((rotated >> 16) & 0xff))
            bytes.append(UInt8((rotated >> 24) & 0xff))
        }
        return bytes
    }

    private static func chachaBlock(seed: [UInt8], counter: UInt64) -> [UInt32] {
        var key = [UInt32](repeating: 0, count: 8)
        for i in 0..<8 {
            let o = i * 4
            key[i] = UInt32(seed[o]) | UInt32(seed[o + 1]) << 8 | UInt32(seed[o + 2]) << 16 | UInt32(seed[o + 3]) << 24
        }
        let state: [UInt32] = [
            0x61707865, 0x3320646e, 0x79622d32, 0x6b206574
        ] + key + [
            UInt32(counter & 0xffffffff),
            UInt32(counter >> 32),
            0,
            0
        ]
        var working = state
        func quarter(_ a: Int, _ b: Int, _ c: Int, _ d: Int) {
            working[a] = working[a] &+ working[b]; working[d] ^= working[a]; working[d] = rotate(working[d], 16)
            working[c] = working[c] &+ working[d]; working[b] ^= working[c]; working[b] = rotate(working[b], 12)
            working[a] = working[a] &+ working[b]; working[d] ^= working[a]; working[d] = rotate(working[d], 8)
            working[c] = working[c] &+ working[d]; working[b] ^= working[c]; working[b] = rotate(working[b], 7)
        }
        for _ in 0..<6 {
            quarter(0, 4, 8, 12); quarter(1, 5, 9, 13); quarter(2, 6, 10, 14); quarter(3, 7, 11, 15)
            quarter(0, 5, 10, 15); quarter(1, 6, 11, 12); quarter(2, 7, 8, 13); quarter(3, 4, 9, 14)
        }
        return (0..<16).map { working[$0] &+ state[$0] }
    }

    private static func rotate(_ value: UInt32, _ amount: UInt32) -> UInt32 {
        (value << amount) | (value >> (32 - amount))
    }
}
