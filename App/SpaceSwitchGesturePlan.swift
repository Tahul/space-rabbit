/*
 * SpaceSwitchGesturePlan.swift — Decision logic for pre-27 synthetic switches
 *
 * Which phases one synthetic DockSwipe carries, and when the last gesture of
 * a multi-space jump may go out. Kept free of AppKit and CoreGraphics so the
 * rules can be replayed by `make test` without driving the user's desktop.
 */

import Foundation

// MARK: - Recipe Constants

/// Absolute swipe progress that tells the Dock the swipe is fully committed
/// (i.e. the user has dragged all the way through).
/// Positive = right, negative = left.
let kInstantSwitchProgress: Double = 2.0

/// Absolute swipe velocity that exceeds the Dock's threshold for triggering
/// an instant (non-animated) space switch.
/// Positive = right, negative = left.
let kInstantSwitchVelocity: Double = 400.0

/// Progress carried by the Changed phase of an instant switch: one space of
/// travel.
///
/// A gesture that goes straight from Began to Ended commits with no travel,
/// and a window that belongs both to the destination space and to an
/// always-shown system space is then left out of the picture: it stays in the
/// window list, onscreen and opaque, and is still the topmost window where it
/// sits, but is not drawn. Picture-in-Picture is exactly that window once the
/// user has dragged it, because the drag adds it to the space it was dropped
/// on (issue #84). The idea of carrying travel on Changed comes from PR #78.
///
/// Measured on macOS 26.7.3 with a dragged Safari PiP, comparing the display
/// against the PiP's own content after each landing on its space: Began+Ended
/// left it undrawn in 12 of 12 landings, and adding this phase in 0 of 16.
/// The switch is still instant (the new space is reported 30-55 ms after
/// posting either way).
///
/// It must stay one space, not the commit magnitude: with ±2.0 on Changed the
/// Dock rubber-bands back to the space it started from (8 of 8).
let kInstantSwitchTravel: Double = 1.0

// MARK: - Gesture Phases

/// One phase of a pre-27 synthetic horizontal DockSwipe.
enum SwitchGesturePhase: Equatable {
    /// The swipe starts. Carries no motion.
    case began
    /// Travel towards the destination, so the Dock composites it.
    case changed(progress: Double)
    /// The swipe ends. Progress and velocity decide between snapping and
    /// animating.
    case ended(progress: Double, velocity: Double)
}

/// Phases of one pre-27 switch gesture, in posting order.
///
/// The travel phase (see `kInstantSwitchTravel`) only goes out where it helps:
///
///   - Not at an animated speed. The Dock would already be on the destination
///     when Ended arrives, leaving nothing to animate: measured, the Fast tick
///     turned into an instant jump. Those speeds do not need it either — the
///     Dock's own animation supplies the travel (0 of 8 undrawn landings).
///   - Not on an earlier step of a multi-space jump. Only the landing on the
///     destination matters, and travel posted while the Dock is still busy
///     with the previous gesture brings the slide animation back (see
///     `finalStepWaitsForLanding`).
///
/// - Parameters:
///   - isRight: `true` to move to the next space (right).
///   - velocity: Unsigned Ended velocity.
///   - isLastStep: `false` for every gesture of a multi-space jump but the
///     one that lands on the destination.
/// - Returns: The phases to post, signed for the direction.
func legacySwitchPhases(isRight: Bool, velocity: Double,
                        isLastStep: Bool) -> [SwitchGesturePhase] {
    let sign = isRight ? 1.0 : -1.0
    let isInstant = velocity >= kInstantSwitchVelocity
    let carriesTravel = isInstant && isLastStep

    var phases: [SwitchGesturePhase] = [.began]
    if carriesTravel {
        phases.append(.changed(progress: sign * kInstantSwitchTravel))
    }
    phases.append(.ended(progress: sign * kInstantSwitchProgress,
                         velocity: sign * velocity))
    return phases
}

// MARK: - Multi-Space Jumps

/// Whether the last gesture of a jump has to wait until the Dock has landed
/// on the space before the destination.
///
/// A jump of N spaces is N gestures. Posted back to back, the later ones
/// reach the Dock while it is still finishing the earlier ones, and the
/// travel phase of the last gesture is then unreliable. Measured on macOS
/// 26.7.3, landing on the PiP's space from two spaces away: undrawn in 1 of 2
/// landings with travel on the last gesture, and with travel on every gesture
/// the slide animation came back as well (~0.4 s). Posting the last gesture
/// once the window server reports the penultimate space: 0 of 16, over jumps
/// of two and three spaces, with no animation.
///
/// - Parameters:
///   - steps: How many spaces the jump traverses.
///   - isInstant: Whether the gestures are posted at instant velocity.
///   - augmented: Whether the macOS 27+ recipe is in use. It has its own
///     constraints and was not measured, so it keeps its back-to-back jumps.
/// - Returns: `true` when the last gesture must be held.
func finalStepWaitsForLanding(steps: Int, isInstant: Bool, augmented: Bool) -> Bool {
    steps > 1 && isInstant && !augmented
}

/// Decides when the held last gesture of a multi-space jump goes out.
struct FinalStepLandingWatch {
    /// How long to wait for the landing before posting anyway. Landings were
    /// observed 10-36 ms after posting; a jump that has not reported one by
    /// now is not going to, and posting late is no worse than the back-to-back
    /// jump this replaces.
    static let kTimeout: TimeInterval = 0.25

    /// The space the jump reaches just before its destination.
    let penultimateSpace: UInt64
    /// Monotonic time at which the earlier gestures were posted.
    let startedAt: TimeInterval

    /// - Parameters:
    ///   - now: Monotonic time of this observation.
    ///   - currentSpaces: Current spaces across displays.
    /// - Returns: `true` once the last gesture should be posted.
    func isDue(now: TimeInterval, currentSpaces: [UInt64]) -> Bool {
        let landed = currentSpaces.contains(penultimateSpace)
        let timedOut = now - startedAt >= Self.kTimeout
        return landed || timedOut
    }
}
