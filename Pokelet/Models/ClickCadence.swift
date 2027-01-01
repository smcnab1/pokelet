// Adapted from Quiet Pointer's ClickMonitor. MIT, see QuietPointer-MIT.txt.
import Foundation

struct ClickCadence {
    private static let window: TimeInterval = 0.65
    private var times = Array(repeating: -Double.infinity, count: 8)
    private var next = 0
    private var last = -Double.infinity

    mutating func record(at time: TimeInterval) -> Int {
        if time < last { self = ClickCadence() }
        last = time
        times[next] = time
        next = (next + 1) % times.count

        var count = 0
        for earlier in times where time - earlier <= Self.window { count += 1 }
        return count
    }
}

struct ClickResponse {
    static let revealDuration: TimeInterval = 0.43

    let energy: Double
    let effects: Bool
    let celebration: Bool

    static func supportsCelebration(prefs: Preferences, reduced: Bool) -> Bool {
        prefs.animate && prefs.effects && prefs.intensity != .barelyThere && !reduced
    }

    init(prefs: Preferences, count: Int, reduced: Bool) {
        energy = prefs.intensity.energy(clicks: count, reactive: prefs.reactive)
        effects = prefs.effects && (prefs.intensity != .barelyThere || reduced)
        celebration = Self.supportsCelebration(prefs: prefs, reduced: reduced) &&
            prefs.celebration && count >= 6 && count.isMultiple(of: 2)
    }
}
