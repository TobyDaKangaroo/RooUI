#if os(macOS)
import SwiftUI

/// The first thing a new student sees, and the only thing until it is finished:
/// a name, the Pamoja question, then connections, AI and permissions on one calm page.
struct OnboardingView: View {
    let controller: PanelController

    @AppStorage("userDisplayName") private var name = ""
    @State private var step = 0
    @State private var isGoingForward = true
    @State private var addresses: [FeedSource: String] = [:]
    @State private var canvasAddress = ""
    @State private var canvasToken = ""
    @State private var problem: String?
    @State private var isSaving = false
    @FocusState private var isNaming: Bool
    @Environment(\.glass) private var glass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let lastStep = 2

    var body: some View {
        VStack(spacing: 26) {
            dots

            Group {
                switch step {
                case 0: welcome
                case 1: pamoja
                default: connections
                }
            }
            .id(step)
            .transition(reduceMotion || glass.isSaving ? .opacity : .asymmetric(
                insertion: .move(edge: isGoingForward ? .trailing : .leading).combined(with: .opacity),
                removal: .move(edge: isGoingForward ? .leading : .trailing).combined(with: .opacity)
            ))
            .frame(maxWidth: .infinity, alignment: .leading)

            if let problem {
                Text(problem).font(.callout).foregroundStyle(.orange).frame(maxWidth: .infinity, alignment: .leading)
            }
            footer
        }
        .padding(40)
        .frame(width: 680)
        .background {
            let shape = RoundedRectangle(cornerRadius: 36, style: .continuous)
            if glass.isSaving || glass.reduceTransparency {
                shape.fill(Color(nsColor: .windowBackgroundColor))
            } else {
                shape.fill(.ultraThinMaterial)
            }
        }
        .overlay {
            RoundedRectangle(cornerRadius: 36, style: .continuous)
                .strokeBorder(LinearGradient(colors: [.white.opacity(0.55), .white.opacity(0.08), .white.opacity(0.28)],
                                             startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.35), radius: 40, y: 18)
        .animation(reduceMotion || glass.isSaving ? nil : .spring(response: 0.5, dampingFraction: 0.85), value: step)
        .onAppear {
            canvasAddress = controller.canvas.baseAddress
            isNaming = true
        }
    }

    // MARK: Chrome

    private var dots: some View {
        HStack(spacing: 8) {
            ForEach(0...Self.lastStep, id: \.self) { index in
                Capsule()
                    .fill(index <= step ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary.opacity(0.18)))
                    .frame(width: index == step ? 28 : 8, height: 8)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Step \(step + 1) of \(Self.lastStep + 1)")
    }

    private var footer: some View {
        HStack(spacing: 14) {
            Button("Skip & Configure Later") { controller.finishSetup() }
                .buttonStyle(.plain)
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer()
            if isSaving { ProgressView().controlSize(.small) }
            if step > 0 {
                Button("Back") { go(step - 1) }
                    .buttonStyle(.plain)
                    .font(.callout.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            if step < Self.lastStep {
                Button("Continue") { go(step + 1) }
                    .buttonStyle(GlowPillStyle())
                    .disabled(step == 1 && controller.extras.takesPamoja == nil)
                    .keyboardShortcut(.defaultAction)
            } else {
                Button("Complete Setup", action: complete)
                    .buttonStyle(GlowPillStyle())
                    .disabled(isSaving)
                    .keyboardShortcut(.defaultAction)
            }
        }
    }

    private func go(_ next: Int) {
        isGoingForward = next > step
        problem = nil
        step = next
        isNaming = next == 0
    }

    // MARK: Step 1

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 22) {
            Text("Hello there… what can we call you?")
                .font(.system(size: 38, weight: .bold, design: .rounded))
                .fixedSize(horizontal: false, vertical: true)
            TextField("Your name", text: $name)
                .textFieldStyle(.plain)
                .font(.system(size: 24, weight: .medium, design: .rounded))
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
                .background(.primary.opacity(0.07), in: .rect(cornerRadius: 18, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(isNaming ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary.opacity(0.12)), lineWidth: isNaming ? 2 : 1)
                }
                .shadow(color: isNaming ? glass.accent.color.opacity(0.35) : .clear, radius: 12)
                .focused($isNaming)
                .onSubmit { go(1) }
                .animation(.easeOut(duration: 0.2), value: isNaming)
            Text("It stays on this Mac, and is only used to say hello.").font(.callout).foregroundStyle(.secondary)
        }
        .padding(.vertical, 18)
    }

    // MARK: Step 2

    private var pamoja: some View {
        let answer = controller.extras.takesPamoja

        return VStack(alignment: .leading, spacing: 22) {
            Text("Do you take Pamoja subjects?")
                .font(.system(size: 34, weight: .bold, design: .rounded))
            HStack(spacing: 16) {
                ChoiceBubble(title: "Yes, I take Pamoja classes", symbol: "globe", isSelected: answer == true) { choose(true) }
                ChoiceBubble(title: "No, ManageBac & Reminders only", symbol: "graduationcap.fill", isSelected: answer == false) { choose(false) }
            }
            Text(answer == false ? "Pamoja stays hidden everywhere. You can switch it on later in Settings."
                 : answer == true ? "Pamoja classes, lessons and Canvas modules are on. The next page asks for your links."
                 : "Pick one to continue.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 18)
    }

    private func choose(_ value: Bool) {
        withAnimation(reduceMotion || glass.isSaving ? nil : .spring(response: 0.4, dampingFraction: 0.75)) {
            controller.extras.takesPamoja = value
        }
    }

    // MARK: Step 3

    private var connections: some View {
        let assistant = controller.assistant
        let manageBac = controller.feeds.first { $0.source == .managebac }
        let pamojaFeed = controller.feeds.first { $0.source == .pamoja }

        return VStack(alignment: .leading, spacing: 14) {
            Text("Connections, AI & permissions")
                .font(.system(size: 30, weight: .bold, design: .rounded))
            Text("All optional. Add what you have now, the rest can wait.").foregroundStyle(.secondary)

            ScrollView {
                VStack(spacing: 14) {
                    if let manageBac {
                        OnboardingCard(status: manageBac.isConnected ? ("Connected", .green) : ("Optional", .secondary)) {
                            FeedSetup(feed: manageBac, address: address(for: manageBac))
                        }
                    }
                    if controller.extras.takesPamoja == true, let pamojaFeed {
                        OnboardingCard(status: pamojaFeed.isConnected || controller.canvas.isConfigured ? ("Connected", .green) : ("Optional", .secondary)) {
                            VStack(alignment: .leading, spacing: 14) {
                                FeedSetup(feed: pamojaFeed, address: address(for: pamojaFeed))
                                Divider()
                                CanvasConnectionFields(controller: controller, address: $canvasAddress, token: $canvasToken)
                            }
                        }
                    }
                    OnboardingCard(title: "AI Study Assistant", symbol: "sparkles", status: aiStatus(assistant)) {
                        AssistantSettings(assistant: assistant, compact: true)
                    }
                    OnboardingCard(title: "Weather", symbol: "cloud.sun", status: ("Optional", .secondary)) {
                        Toggle("Advanced Weather Metrics", isOn: Binding(
                            get: { controller.extras.showsAdvancedWeather },
                            set: { controller.extras.advancedWeather = $0 }
                        ))
                        .toggleStyle(.switch)
                        Text("Adds atmospheric pressure (QNH, hPa) and wind speed (kts) to the weather card.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    OnboardingCard(title: "Daily Load", symbol: "gauge.with.dots.needle.33percent", status: ("Optional", .secondary)) {
                        VStack(alignment: .leading, spacing: 6) {
                            let heavy = Binding(
                                get: { Double(controller.preferences.heavyDay) },
                                set: { controller.preferences.heavyDay = Int($0.rounded()) }
                            )
                            Slider(value: heavy, in: Double(TaskPreferences.heavyRange.lowerBound)...Double(TaskPreferences.heavyRange.upperBound), step: 1)
                            Text("A heavy day is **\(controller.preferences.heavyDay)** or more tasks. PulseHUD warns you ahead of those days.")
                                .font(.callout)
                        }
                    }
                    OnboardingCard(title: "Permissions", symbol: "hand.raised", status: ("Optional", .secondary)) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Press a button when you want it. macOS asks one question at a time.").font(.caption).foregroundStyle(.secondary)
                            SetupPermissions(controller: controller)
                        }
                    }
                }
                .padding(.horizontal, 2)
                .padding(.bottom, 6)
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(height: 380)
        }
    }

    private func address(for feed: CalendarFeed) -> Binding<String> {
        Binding(get: { addresses[feed.source] ?? "" }, set: { addresses[feed.source] = $0 })
    }

    private func aiStatus(_ assistant: StudyAssistant) -> (String, Color) {
        if case .running(let models) = assistant.ollama.install, !models.isEmpty { return ("Local Ready", .green) }
        if !assistant.config.savedKeys.isEmpty { return ("Connected", .green) }
        return ("Optional", .secondary)
    }

    private func complete() {
        problem = nil
        isSaving = true
        Task {
            let outcome = await SetupSaving.connect(controller: controller, addresses: addresses, canvasAddress: canvasAddress, canvasToken: canvasToken)
            isSaving = false
            if outcome.failed {
                problem = "A link or token could not be read. Fix it, or choose Skip & Configure Later."
            } else {
                controller.finishSetup()
            }
        }
    }
}

/// A grouped card with a small status pill in its corner.
private struct OnboardingCard<Content: View>: View {
    var title: String?
    var symbol: String?
    let status: (text: String, color: Color)
    @ViewBuilder var content: Content

    init(title: String? = nil, symbol: String? = nil, status: (String, Color), @ViewBuilder content: () -> Content) {
        self.title = title
        self.symbol = symbol
        self.status = status
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title, let symbol {
                Label(title, systemImage: symbol).font(.headline).padding(.trailing, 110)
            }
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.primary.opacity(0.06), in: .rect(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(.white.opacity(0.12), lineWidth: 1))
        .overlay(alignment: .topTrailing) {
            Text(status.text)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 3)
                .background(status.color.opacity(0.22), in: .capsule)
                .foregroundStyle(status.color == .secondary ? Color.secondary : status.color)
                .padding(14)
                .accessibilityLabel("Status: \(status.text)")
        }
    }
}

/// A big, tactile choice that lifts when pointed at and glows when picked.
private struct ChoiceBubble: View {
    let title: String
    let symbol: String
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovering = false
    @Environment(\.glass) private var glass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            VStack(spacing: 10) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : symbol).font(.system(size: 30))
                Text(title).font(.callout.weight(.semibold)).multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, minHeight: 118)
            .padding(.horizontal, 12)
            .background(isSelected ? AnyShapeStyle(.tint.opacity(0.5)) : AnyShapeStyle(.primary.opacity(0.08)), in: .rect(cornerRadius: 28, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.white.opacity(0.14)), lineWidth: isSelected ? 2 : 1))
            .scaleEffect(isHovering || isSelected ? 1.03 : 1)
            .shadow(color: isSelected ? glass.accent.color.opacity(0.45) : .black.opacity(isHovering ? 0.3 : 0.12), radius: isSelected ? 18 : isHovering ? 14 : 5, y: isHovering || isSelected ? 8 : 2)
            .contentShape(.rect(cornerRadius: 28))
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.7), value: isHovering)
        .animation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.7), value: isSelected)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// The glowing pill used for Continue and Complete Setup.
struct GlowPillStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.glass) private var glass

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.title3.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 30)
            .padding(.vertical, 11)
            .background(Capsule().fill(.tint))
            .shadow(color: glass.accent.color.opacity(isEnabled ? 0.6 : 0), radius: configuration.isPressed ? 6 : 16)
            .opacity(isEnabled ? 1 : 0.4)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .contentShape(.capsule)
    }
}
#endif
