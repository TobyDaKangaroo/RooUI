#if os(macOS)
import Foundation
import Observation

/// Focus and break timer for the selected preset.
///
/// It counts against an end date, so it stays accurate while the HUD is hidden.
/// Nothing starts by itself. A finished sprint stops and waits for the student to log
/// it and choose: take a break, carry on working, or just log it. A finished break
/// waits for them to press play.
@Observable
final class PomodoroTimer {
    enum Phase {
        case focus, rest

        var title: String { self == .focus ? "Focus Sprint" : "Break Phase" }
    }

    enum Event: Equatable {
        case twoMinuteWarning, focusComplete, breakComplete
    }

    static let warningTime: TimeInterval = 120

    private(set) var preset: StudyPreset
    private(set) var phase = Phase.focus { didSet { onRunStateChange() } }
    private(set) var remaining: TimeInterval
    private(set) var isRunning = false { didSet { onRunStateChange() } }
    /// True from the first start until the session is ended, pauses included.
    private(set) var hasSession = false
    /// Minutes of a finished sprint that still need logging.
    private(set) var unloggedMinutes: Int?

    var isAwaitingWrapUp: Bool { unloggedMinutes != nil }

    @ObservationIgnored var onEvent: (Event) -> Void = { _ in }
    /// Called when the timer starts or stops, or changes phase.
    @ObservationIgnored var onRunStateChange: () -> Void = {}
    /// How often the countdown updates. Accuracy comes from the end date, not this.
    @ObservationIgnored var tickInterval = Duration.milliseconds(250)
    @ObservationIgnored private var hasWarned = false
    @ObservationIgnored private var endDate = Date.now
    @ObservationIgnored private var ticker: Task<Void, Never>?

    init(preset: StudyPreset = .classic) {
        self.preset = preset
        remaining = TimeInterval(preset.focusMinutes * 60)
    }

    var duration: TimeInterval {
        TimeInterval((phase == .focus ? preset.focusMinutes : preset.breakMinutes) * 60)
    }

    /// How much of the current phase is left, from 1 down to 0.
    var fractionRemaining: Double { remaining / duration }

    var isInFinalStretch: Bool {
        phase == .focus && remaining > 0 && remaining <= Self.warningTime
    }

    var clock: String {
        let seconds = Int(remaining.rounded(.up))
        return String(format: "%02d:%02d", seconds / 60, seconds % 60)
    }

    func select(_ newPreset: StudyPreset) {
        guard newPreset != preset, !isAwaitingWrapUp else { return }
        preset = newPreset
        phase = .focus
        reset()
    }

    func toggle(now: Date = .now) {
        isRunning ? pause(now: now) : start(now: now)
    }

    func start(now: Date = .now) {
        guard !isRunning else { return }
        hasSession = true
        isRunning = true
        endDate = now.addingTimeInterval(remaining)
        ticker?.cancel()
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: self?.tickInterval ?? .seconds(1))
                self?.tick()
            }
        }
    }

    func reset() {
        stop()
        hasWarned = false
        remaining = duration
    }

    /// Back to setup. Returns minutes from a finished sprint that were never logged.
    func endSession() -> Int? {
        let minutes = unloggedMinutes
        unloggedMinutes = nil
        hasSession = false
        move(to: .focus)
        stop()
        return minutes
    }

    func skip(now: Date = .now) {
        move(to: phase == .focus ? .rest : .focus)
        endDate = now.addingTimeInterval(remaining)
    }

    enum WrapUpChoice { case startBreak, carryOn, logOnly }

    /// Closes the wrap-up as chosen. Returns the minutes to log.
    func completeWrapUp(_ choice: WrapUpChoice, now: Date = .now) -> Int? {
        guard let minutes = unloggedMinutes else { return nil }
        unloggedMinutes = nil
        stop()
        move(to: choice == .startBreak ? .rest : .focus)
        if choice != .logOnly { start(now: now) }
        return minutes
    }

    func tick(now: Date = .now) {
        guard isRunning else { return }
        let left = max(0, endDate.timeIntervalSince(now))
        // Views update only when the shown second changes.
        if left.rounded(.up) != remaining.rounded(.up) { remaining = left }

        if left == 0 {
            stop()
            if phase == .focus {
                unloggedMinutes = preset.focusMinutes
                onEvent(.focusComplete)
            } else {
                move(to: .focus)
                onEvent(.breakComplete)
            }
        } else if phase == .focus && left <= Self.warningTime && !hasWarned {
            hasWarned = true
            onEvent(.twoMinuteWarning)
        }
    }

    private func move(to newPhase: Phase) {
        phase = newPhase
        hasWarned = false
        remaining = duration
    }

    private func pause(now: Date) {
        remaining = max(0, endDate.timeIntervalSince(now))
        stop()
    }

    private func stop() {
        isRunning = false
        ticker?.cancel()
    }
}
#endif
