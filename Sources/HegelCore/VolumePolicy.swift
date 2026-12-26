// Volume safety rules, kept apart from the UI so they can be checked on their own.
//
// The amplifier will happily jump from 20 % to 100 % in one packet. A slipped slider or a
// click on the far end of the track should never do that to someone's speakers, so:
//   1. every level the app sends is capped at the user's volume limit, and
//   2. large increases are sent as a ramp of small steps. Decreases go straight through:
//      turning down quickly is always the safe direction.
// The amplifier's own knob and IR remote are not limited by any of this.

import Foundation

public enum VolumePolicy {
    /// Largest single increase sent at once while ramping up.
    public static let rampStep = 3

    /// Clamp a requested level to 0...limit, and never above the amplifier's 100.
    public static func clamp(_ level: Int, limit: Int) -> Int {
        let ceiling = min(max(limit, 0), HegelLimits.volume.upperBound)
        return min(max(level, 0), ceiling)
    }

    /// The levels to send, in order, to get from `current` to `target`.
    /// - Decrease or no change: just the target (or nothing if already there).
    /// - Increase: steps of at most `rampStep`, ending exactly on the target.
    /// - Unknown current level: just the target, clamped (there is nothing to ramp from).
    public static func steps(from current: Int?, to target: Int, limit: Int) -> [Int] {
        let goal = clamp(target, limit: limit)
        guard let current else { return [goal] }
        if goal == current { return [] }
        if goal < current { return [goal] }

        var levels: [Int] = []
        var level = current
        while level < goal {
            level = min(level + rampStep, goal)
            levels.append(level)
        }
        return levels
    }
}
