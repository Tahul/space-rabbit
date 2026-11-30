import Foundation

private var gChecks = 0

func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    gChecks += 1
    guard condition() else {
        fputs("FAIL: \(message)\n", stderr)
        exit(1)
    }
}

// MARK: - Phases of one gesture

// An instant switch carries one space of travel before it commits (issue #84).
check(legacySwitchPhases(isRight: true, velocity: 400, isLastStep: true)
          == [.began, .changed(progress: 1), .ended(progress: 2, velocity: 400)],
      "instant switch to the right carries travel")
check(legacySwitchPhases(isRight: false, velocity: 400, isLastStep: true)
          == [.began, .changed(progress: -1), .ended(progress: -2, velocity: -400)],
      "instant switch to the left mirrors every sign")

// The travel stays one space however far the jump goes: at the commit
// magnitude the Dock bounces back to where it started.
check(legacySwitchPhases(isRight: true, velocity: 1200, isLastStep: true)
          == [.began, .changed(progress: 1), .ended(progress: 2, velocity: 1200)],
      "scaled velocity does not scale the travel")

// Animated speeds keep the two-phase gesture, or the animation is lost.
for animatedVelocity in [50.0, 60.0, 70.0] {
    check(legacySwitchPhases(isRight: true, velocity: animatedVelocity, isLastStep: true)
              == [.began, .ended(progress: 2, velocity: animatedVelocity)],
          "animated speed \(animatedVelocity) posts no travel")
}

// Earlier steps of a jump are posted while the Dock is busy: no travel there.
check(legacySwitchPhases(isRight: false, velocity: 800, isLastStep: false)
          == [.began, .ended(progress: -2, velocity: -800)],
      "an earlier step of a jump posts no travel")

// MARK: - Holding the last gesture of a jump

check(!finalStepWaitsForLanding(steps: 1, isInstant: true, augmented: false),
      "a single step has nothing to wait for")
check(finalStepWaitsForLanding(steps: 2, isInstant: true, augmented: false),
      "an instant jump holds its last gesture")
check(finalStepWaitsForLanding(steps: 4, isInstant: true, augmented: false),
      "so does a longer one")
check(!finalStepWaitsForLanding(steps: 3, isInstant: false, augmented: false),
      "an animated jump stays back to back")
check(!finalStepWaitsForLanding(steps: 3, isInstant: true, augmented: true),
      "the macOS 27 recipe stays back to back")

// MARK: - When the held gesture goes out

let watch = FinalStepLandingWatch(penultimateSpace: 7, startedAt: 10)
check(!watch.isDue(now: 10.004, currentSpaces: [5]), "wait while the jump is under way")
check(!watch.isDue(now: 10.012, currentSpaces: [6]), "an earlier space is not the landing")
check(watch.isDue(now: 10.016, currentSpaces: [7]), "post once the penultimate space is current")
check(watch.isDue(now: 10.016, currentSpaces: [3, 7]), "on whichever display it is")
check(!watch.isDue(now: 10.2, currentSpaces: []), "an unreadable layout keeps waiting")
check(watch.isDue(now: 10 + FinalStepLandingWatch.kTimeout, currentSpaces: [5]),
      "post anyway once the wait has run out")
check(watch.isDue(now: 11, currentSpaces: []), "even with an unreadable layout")

print("Space switch gesture plan: \(gChecks) checks passed")
