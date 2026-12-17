#if os(macOS)
import SwiftUI

/// Dashboard entry point to Study Mode.
struct StudyBubble: View {
    let timer: PomodoroTimer
    let start: () -> Void

    private var status: String {
        if timer.isAwaitingWrapUp { return "Sprint complete. Open to log it." }
        return timer.isRunning ? "\(timer.phase.title) · \(timer.clock)" : "Focus timer, deadlines and AI helpers"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            BubbleHeader(title: "Study Mode", symbol: "graduationcap")
            Text(status)
                .font(.callout)
                .monospacedDigit()
            Spacer(minLength: 0)
            Button(action: start) {
                Label("Launch Study Session", systemImage: "arrow.up.left.and.arrow.down.right")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .background(.tint.opacity(0.5), in: .capsule)
                    .contentShape(.capsule)
            }
            .buttonStyle(.plain)
        }
    }
}
#endif
