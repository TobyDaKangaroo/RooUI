#if os(macOS)
import SwiftUI

struct CountdownRing: View {
    let timer: PomodoroTimer

    @Environment(\.glass) private var glass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let pulses = timer.isInFinalStretch && timer.isRunning && !glass.isSaving && !reduceMotion
        let color: Color = timer.isInFinalStretch ? .orange : (timer.phase == .focus ? glass.accent.color : .mint)

        ZStack {
            Circle().stroke(.primary.opacity(0.12), lineWidth: 16)
            Circle()
                .trim(from: 0, to: timer.fractionRemaining)
                .stroke(color, style: StrokeStyle(lineWidth: 16, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .shadow(color: color.opacity(glass.isSaving ? 0 : 0.8), radius: glass.isSaving ? 0 : 18)
                .phaseAnimator(pulses ? [1.0, 0.45] : [1.0]) { ring, opacity in
                    ring.opacity(opacity)
                } animation: { _ in .easeInOut(duration: 1) }
            VStack(spacing: 2) {
                Text(timer.clock)
                    .font(.system(size: 58, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                Text(timer.phase.title)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(color)
            }
        }
        .frame(width: 240, height: 240)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(timer.phase.title)
        .accessibilityValue("\(timer.clock) remaining")
    }
}

struct WrapUpCard: View {
    let timer: PomodoroTimer
    @State private var note = ""

    private var minutes: Int { timer.unloggedMinutes ?? 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Sprint complete — \(minutes) minutes", systemImage: "checkmark.seal.fill")
                .font(.title2.weight(.semibold))
            Text(Coaching.recoveryTip(afterMinutes: minutes))
                .foregroundStyle(.secondary)
            FocusStreakPill()
            TextField("What did you finish?", text: $note)
                .textFieldStyle(.plain)
                .padding(10)
                .background(.primary.opacity(0.08), in: .capsule)
                .onSubmit { finish(.startBreak) }
            HStack(spacing: 8) {
                choice("Log & Start Break", .startBreak, color: .mint, prominent: true)
                choice("Log & Carry On", .carryOn, color: .blue, prominent: false)
            }
            Button("Just log it, I'll decide later") { finish(.logOnly) }
                .buttonStyle(.plain)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.primary.opacity(0.06), in: .rect(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(.white.opacity(0.3), lineWidth: 1))
    }

    private func choice(_ title: String, _ choice: PomodoroTimer.WrapUpChoice, color: Color, prominent: Bool) -> some View {
        Button { finish(choice) } label: {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .background(color.opacity(prominent ? 0.45 : 0.28), in: .capsule)
                .contentShape(.capsule)
        }
        .buttonStyle(.plain)
    }

    private func finish(_ choice: PomodoroTimer.WrapUpChoice) {
        if let minutes = timer.completeWrapUp(choice) {
            FocusStreak.log(minutes: minutes, note: note)
        }
    }
}

/// Captures a stray thought as a reminder without leaving the session.
struct ParkingLotBar: View {
    let controller: PanelController
    @State private var thought = ""
    @State private var savedCount = 0
    @State private var showsSaved = false
    @FocusState private var isFocused: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "tray.and.arrow.down")
                .foregroundStyle(.secondary)
            TextField("Brain Parking Lot (⌘P)", text: $thought)
                .textFieldStyle(.plain)
                .focused($isFocused)
                .onSubmit(park)
                .onExitCommand { controller.handleEscape() }
            if showsSaved {
                Text("Saved ✓")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(.green.opacity(0.35), in: .capsule)
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity)
        .frame(height: 38)
        .background(.primary.opacity(0.08), in: .capsule)
        .overlay(Capsule().strokeBorder(.white.opacity(0.25), lineWidth: 1))
        .animation(.easeInOut, value: showsSaved)
        .onChange(of: controller.parkingLotRequest) { isFocused = true }
        .task(id: savedCount) {
            guard savedCount > 0 else { return }
            showsSaved = true
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { showsSaved = false }
        }
    }

    private func park() {
        let text = thought
        // Hand the keyboard back, so Space controls the timer again.
        isFocused = false
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        thought = ""
        Task {
            if await controller.reminders.add(text) {
                savedCount += 1
            } else {
                // Give the thought back; the reason shows above the bar.
                thought = text
            }
        }
    }
}

/// Today's logged focus time. Hovering lists what was finished.
struct FocusStreakPill: View {
    var body: some View {
        // Recreated at midnight, when the day's key changes.
        TimelineView(.everyMinute) { context in
            let key = FocusStreak.key(for: context.date)
            Count(key: key).id(key)
        }
        .fixedSize()
    }

    private struct Count: View {
        @AppStorage private var minutes: Int
        private let notesKey: String

        init(key: String) {
            _minutes = AppStorage(wrappedValue: 0, key)
            notesKey = key + "-notes"
        }

        var body: some View {
            Label("Today's Focus Streak: \(minutes) min", systemImage: "flame.fill")
                .font(.callout.weight(.semibold))
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .glassCapsule()
                .help((UserDefaults.standard.stringArray(forKey: notesKey) ?? []).joined(separator: "\n"))
        }
    }
}
#endif
