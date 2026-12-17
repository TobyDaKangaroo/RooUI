#if os(macOS)
import SwiftUI

/// Theme, battery saver and setup links, docked to the side until asked for.
struct SettingsDrawer: View {
    let controller: PanelController

    @AppStorage("glassIntensity") private var intensity = GlassIntensity.balanced
    @AppStorage("accentTint") private var accent = AccentTint.indigo
    @AppStorage("batterySaver") private var saver = SaverMode.automatic
    @State private var showsPermissions = false
    @State private var showsTasks = false
    @State private var showsIB = false
    @State private var showsClutter = false
    @State private var showsCourses = false
    @State private var showsAssistant = false

    @Environment(\.glass) private var glass

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    Text("Theme & Settings").font(.title3.weight(.semibold))
                    Spacer()
                    Button("Close", systemImage: "xmark") { controller.isSettingsOpen = false }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.plain)
                }

                section("Glass") {
                    Picker("Glass", selection: $intensity) {
                        ForEach(GlassIntensity.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                }

                section("Accent") {
                    HStack(spacing: 10) {
                        ForEach(AccentTint.allCases) { tint in
                            Button {
                                accent = tint
                            } label: {
                                Circle()
                                    .fill(tint.color)
                                    .frame(width: 24, height: 24)
                                    .overlay(Circle().strokeBorder(.white, lineWidth: accent == tint ? 2.5 : 0))
                                    .contentShape(.circle)
                            }
                            .buttonStyle(.plain)
                            .help(tint.rawValue.capitalized)
                            .accessibilityLabel(tint.rawValue.capitalized)
                            .accessibilityAddTraits(accent == tint ? .isSelected : [])
                        }
                    }
                }

                section("Battery saver visuals") {
                    Picker("Battery saver visuals", selection: $saver) {
                        ForEach(SaverMode.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    Text(saverStatus)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Divider()

                section("Pamoja") {
                    Toggle("I take Pamoja classes", isOn: Binding(
                        get: { controller.extras.pamoja },
                        set: { controller.extras.takesPamoja = $0 }
                    ))
                    .toggleStyle(.checkbox)
                    if controller.extras.pamoja, controller.canvas.hasToken {
                        Text(tokenStatus).font(.caption).foregroundStyle(.secondary)
                    }
                }

                section("Grades") {
                    Picker("Show class grades as", selection: Binding(
                        get: { controller.extras.gradeMode },
                        set: { controller.extras.gradeDisplay = $0.rawValue }
                    )) {
                        ForEach(GradeDisplay.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    Text("Percentages, the IB 1 to 7 average, or both. Theory of Knowledge always uses its A to E letters.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }

                DisclosureGroup("IB Diploma (optional)", isExpanded: $showsIB) {
                    IBControls(controller: controller).padding(.top, 8)
                }
                DisclosureGroup("Clutter", isExpanded: $showsClutter) {
                    ClutterControls(controller: controller).padding(.top, 8)
                }
                DisclosureGroup("Tasks & Reminders", isExpanded: $showsTasks) {
                    VStack(alignment: .leading, spacing: 18) {
                        TaskBehaviorControls(controller: controller)
                        SchedulingControls(controller: controller)
                    }
                    .padding(.top, 8)
                }
                if controller.extras.pamoja {
                    DisclosureGroup("Pamoja Courses", isExpanded: $showsCourses) {
                        CourseToggles(controller: controller).padding(.top, 8)
                    }
                }
                DisclosureGroup("AI Assistant & Study Vault", isExpanded: $showsAssistant) {
                    AssistantSettings(assistant: controller.assistant).padding(.top, 8)
                }
                DisclosureGroup("Permissions & Setup", isExpanded: $showsPermissions) {
                    PermissionsView(controller: controller).padding(.top, 8)
                }
                Button("Setup / Sources", systemImage: "link") {
                    controller.isSettingsOpen = false
                    controller.isSetupOpen = true
                }
                .help("Calendar feeds and default playlist")
                Button("Check for Updates…", systemImage: "arrow.down.circle") {
                    Updates.check()
                }
                Button("Re-run First-Time Setup", systemImage: "arrow.counterclockwise") {
                    controller.runFirstTimeSetup()
                }
            }
            .padding(18)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(width: 376)
        // Opaque, so the cards it covers do not show through and no second blur is needed.
        .background(Color(nsColor: .windowBackgroundColor), in: .rect(cornerRadius: 26, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(.white.opacity(0.3), lineWidth: 1))
    }

    private var tokenStatus: String {
        if controller.canvas.tokenRejected { return "Canvas token: rejected. Replace it under Setup / Sources." }
        guard let saved = controller.canvas.tokenSavedAt else { return "Canvas token: save it again to track its age." }
        let left = max(0, TokenExpiry.daysLeft(savedAt: saved, now: .now))
        return "Canvas token: \(left) \(left == 1 ? "day" : "days") left of 30."
    }

    private var saverStatus: String {
        if glass.isSaving {
            return "On now: live blur and most animation are off, and checks run less often."
        }
        return saver == .automatic ? "Off now. Turns on when on battery or in Low Power Mode." : "Off."
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            content()
        }
    }
}
#endif
