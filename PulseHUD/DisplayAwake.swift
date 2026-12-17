#if os(macOS)
import IOKit.pwr_mgt
import Observation

/// Holds off display sleep, like `caffeinate -d`, while a focus sprint runs.
@Observable
final class DisplayAwake {
    private(set) var isHeld = false

    @ObservationIgnored private var assertion = IOPMAssertionID(0)

    nonisolated static func shouldHold(isEnabled: Bool, isRunning: Bool, isFocus: Bool) -> Bool {
        isEnabled && isRunning && isFocus
    }

    func set(_ hold: Bool) {
        guard hold != isHeld else { return }
        if hold {
            let result = IOPMAssertionCreateWithName(
                kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                IOPMAssertionLevel(kIOPMAssertionLevelOn),
                "PulseHUD focus sprint" as CFString,
                &assertion
            )
            isHeld = result == kIOReturnSuccess
        } else {
            IOPMAssertionRelease(assertion)
            isHeld = false
        }
    }
}
#endif
