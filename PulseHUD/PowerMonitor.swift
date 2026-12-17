#if os(macOS)
import Foundation
import IOKit.ps
import Observation

/// Publishes power changes as IOKit reports them (plug, unplug, charge level, estimates).
///
/// The run loop source holds an unretained pointer to the monitor, so create one
/// and keep it for the life of the app.
@Observable
final class PowerMonitor {
    private(set) var status = PowerStatus.current()
    /// Five-minute average draw, only while on battery.
    private(set) var drain: DrainRate?
    /// The latest registry reading, for the Energy Inspector.
    private(set) var reading: DrainTracker.Sample?

    private(set) var isLowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled

    @ObservationIgnored private var tracker = DrainTracker()
    @ObservationIgnored private var interval = Duration.seconds(10)
    @ObservationIgnored private var sampling: Task<Void, Never>?

    var isOnBattery: Bool { !status.isPluggedIn }

    /// Samples at the new pace, starting with a fresh reading now.
    func setSampleInterval(_ newInterval: Duration) {
        guard newInterval != interval else { return }
        interval = newInterval
        startSampling()
    }

    // Draw changes far more often than IOKit posts notifications.
    private func startSampling() {
        sampling?.cancel()
        sampling = Task { [weak self] in
            while !Task.isCancelled, let self {
                self.sampleDrain()
                try? await Task.sleep(for: self.interval, tolerance: .seconds(2))
            }
        }
    }

    /// A heads-up for the selected study sprint, or nil if the battery will last.
    func sprintWarning(for timer: PomodoroTimer) -> String? {
        let sprint = timer.preset.focusMinutes
        return PlugInAdvisor.sprintWarning(
            percent: status.batteryPercent,
            isPluggedIn: status.isPluggedIn,
            drain: drain,
            sprintMinutes: sprint,
            minutesLeft: timer.phase == .focus ? timer.remaining / 60 : Double(sprint)
        )
    }

    func sampleDrain() {
        reading = DrainTracker.readSample()
        if let sample = reading {
            tracker.add(sample, isPluggedIn: status.isPluggedIn)
        }
        drain = status.isPluggedIn ? nil : tracker.average
    }

    init() {
        let context = Unmanaged.passUnretained(self).toOpaque()
        let source = IOPSNotificationCreateRunLoopSource({ context in
            guard let context else { return }
            let monitor = Unmanaged<PowerMonitor>.fromOpaque(context).takeUnretainedValue()
            // The source is scheduled on the main run loop below.
            MainActor.assumeIsolated {
                monitor.status = PowerStatus.current()
                monitor.sampleDrain()
            }
        }, context)?.takeRetainedValue()

        if let source {
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        }

        startSampling()

        Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: .NSProcessInfoPowerStateDidChange).map({ _ in () }) {
                self?.isLowPowerMode = ProcessInfo.processInfo.isLowPowerModeEnabled
            }
        }
    }
}
#endif
