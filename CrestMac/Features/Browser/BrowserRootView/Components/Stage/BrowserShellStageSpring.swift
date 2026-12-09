import Foundation
import SwiftUI

/// One length the shell's stage moves along a spring: where it is at any
/// moment of the move, and where it settles.
///
/// A new target taken in the middle of a move starts from where the length
/// is then and keeps its speed, as SwiftUI carries a spring into the next.
struct BrowserShellStageSpring {
    // MARK: - Types

    /// A move under way: where it began, how fast, when, and on what spring.
    private struct Move {
        let origin: Double
        let velocity: Double
        let start: TimeInterval
        let spring: Spring
        let settlingDuration: TimeInterval
    }

    // MARK: - Static Variables

    /// How close to its target, in points, a length counts as settled.
    private static let settledDistance = 0.25

    // MARK: - Variables

    /// Where the length settles.
    private(set) var target: Double
    private var move: Move?

    /// Whether the length is still on its way to its target.
    var isMoving: Bool { move != nil }
    /// When the length settles on its target, for a length on its way.
    var settlesAt: TimeInterval? { move.map { $0.start + $0.settlingDuration } }

    // MARK: - Initializers

    init(_ value: Double) {
        target = value
    }

    // MARK: - Actions - Reading

    /// Where the length stands at `time`.
    func value(at time: TimeInterval) -> Double {
        guard let move else { return target }
        let elapsed = time - move.start
        guard elapsed < move.settlingDuration else { return target }
        return move.spring.value(
            fromValue: move.origin, toValue: target, initialVelocity: move.velocity, time: max(0, elapsed))
    }

    private func velocity(at time: TimeInterval) -> Double {
        guard let move else { return 0 }
        let elapsed = time - move.start
        guard elapsed < move.settlingDuration else { return 0 }
        return move.spring.velocity(
            fromValue: move.origin, toValue: target, initialVelocity: move.velocity, time: max(0, elapsed))
    }

    // MARK: - Mutators

    /// Sends the length to `newTarget` from where it stands at `time`, along
    /// `spring`, or puts it there at once without one. A length already
    /// headed there keeps its move: SwiftUI often updates the stage again
    /// just after a change, with no animation, as a hover that brings the
    /// sidebar out marks who brought it.
    mutating func move(to newTarget: Double, at time: TimeInterval, along spring: Spring?) {
        guard newTarget != target else { return }
        let origin = value(at: time)
        let speed = velocity(at: time)
        target = newTarget
        guard let spring, abs(origin - newTarget) > Self.settledDistance || abs(speed) > 1 else {
            move = nil
            return
        }
        move = Move(
            origin: origin, velocity: speed, start: time, spring: spring,
            settlingDuration: spring.settlingDuration(
                fromValue: origin, toValue: newTarget, initialVelocity: speed, epsilon: Self.settledDistance))
    }

    /// Ends a move that has settled by `time`.
    mutating func settle(at time: TimeInterval) {
        guard let move, time - move.start >= move.settlingDuration else { return }
        self.move = nil
    }
}
