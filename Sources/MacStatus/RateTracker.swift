import Foundation

/// Turns cumulative byte counters into rates, keeping a separate baseline per source (network interface,
/// disk driver). A source that appears, disappears or restarts its counter therefore contributes nothing for
/// that sample instead of showing its whole history as one huge spike.
struct RateTracker<Key: Hashable> {
    typealias Pair = (a: UInt64, b: UInt64)

    /// Samples closer together than this reuse the previous result: the window is too short to be meaningful
    /// (e.g. the menu is opened right after a regular refresh).
    static var minimumInterval: TimeInterval { 0.4 }

    private var previous: (counters: [Key: Pair], time: TimeInterval)?
    private var last: (a: Double, b: Double) = (0, 0)

    mutating func update(_ counters: [Key: Pair], now: TimeInterval) -> (a: Double, b: Double) {
        guard let p = previous else {
            previous = (counters, now)
            return last
        }
        let dt = now - p.time
        guard dt >= Self.minimumInterval else { return last }
        var da: UInt64 = 0, db: UInt64 = 0
        for (key, cur) in counters {
            guard let old = p.counters[key] else { continue }
            if cur.a >= old.a { da &+= cur.a - old.a }
            if cur.b >= old.b { db &+= cur.b - old.b }
        }
        previous = (counters, now)
        last = (Double(da) / dt, Double(db) / dt)
        return last
    }

    mutating func reset() {
        previous = nil
        last = (0, 0)
    }
}
