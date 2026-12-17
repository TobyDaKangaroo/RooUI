#if os(macOS)
import SwiftUI

/// The root of the HUD window. Until first-launch setup is finished it shows only the setup,
/// and nothing of the HUD behind it exists: no views, no syncing, no polling.
struct ContentView: View {
    let controller: PanelController
    var isLive = true

    @AppStorage(FirstLaunch.key) private var hasCompletedSetup = false
    @AppStorage("glassIntensity") private var intensity = GlassIntensity.balanced
    @AppStorage("accentTint") private var accent = AccentTint.indigo
    @AppStorage("batterySaver") private var saver = SaverMode.automatic
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if hasCompletedSetup {
                MainHUDView(controller: controller, isLive: isLive)
                    .transition(.opacity)
            } else {
                let appearance = GlassAppearance(
                    intensity: intensity, accent: accent,
                    isSaving: saver.isActive(onBattery: controller.power.isOnBattery, lowPower: controller.power.isLowPowerMode),
                    reduceTransparency: reduceTransparency
                )
                ZStack {
                    // A blurred, slightly dimmed desktop, and one card in the middle.
                    Backdrop().overlay(.black.opacity(0.25))
                    OnboardingView(controller: controller)
                }
                .environment(\.glass, appearance)
                .tint(appearance.accent.color)
                .materialActiveAppearance(.active)
                .ignoresSafeArea()
                .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.6), value: hasCompletedSetup)
    }
}

/// The full-screen overlay: a blurred backdrop, the dashboard or study workspace,
/// a dismiss button and the shortcut indicator.
struct MainHUDView: View {
    let controller: PanelController
    /// Previews pass false so they never touch location, Bluetooth, Reminders or music.
    var isLive = true

    @State private var hasAppeared = false
    @AppStorage("glassIntensity") private var intensity = GlassIntensity.balanced
    @AppStorage("accentTint") private var accent = AccentTint.indigo
    @AppStorage("batterySaver") private var saver = SaverMode.automatic
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var appearance: GlassAppearance {
        GlassAppearance(
            intensity: intensity,
            accent: accent,
            isSaving: saver.isActive(onBattery: controller.power.isOnBattery, lowPower: controller.power.isLowPowerMode),
            reduceTransparency: reduceTransparency
        )
    }

    var body: some View {
        let appearance = appearance

        ZStack(alignment: .topTrailing) {
            // Blurs everything behind the HUD. Clicking it, outside any bubble, dismisses.
            Backdrop()
                .overlay(.black.opacity(controller.isStudyMode ? controller.focusDim : 0))
                .overlay {
                    // The surroundings fall away gently once a sprint is running.
                    RadialGradient(colors: [.black.opacity(0.25), .black.opacity(0.7)], center: .center, startRadius: 300, endRadius: 1100)
                        .opacity(controller.showsFocusDim ? 1 : 0)
                        .animation(appearance.isSaving || reduceMotion ? nil : .easeInOut(duration: 1.6), value: controller.showsFocusDim)
                        .allowsHitTesting(false)
                }
                .contentShape(.rect)
                .onTapGesture {
                    if controller.isSettingsOpen {
                        controller.isSettingsOpen = false
                    } else {
                        controller.hide()
                    }
                }
                .opacity(hasAppeared ? 1 : 0)
                .animation(.easeOut(duration: 0.2), value: hasAppeared)
                .accessibilityHidden(true)

            // The lesson browser sits beside the HUD, which stays usable.
            HStack(alignment: .top, spacing: 14) {
                Group {
                    if controller.isPlannerOpen {
                        PlannerView(controller: controller)
                            .transition(.scale(scale: 0.96).combined(with: .opacity))
                    } else if controller.isStudyMode {
                        StudyModeView(controller: controller)
                            .transition(.scale(scale: 0.94).combined(with: .opacity))
                    } else if controller.hudMode == .school {
                        SchoolView(controller: controller, hasAppeared: hasAppeared)
                            .padding(.top, 44)
                            .transition(.scale(scale: 1.04).combined(with: .opacity))
                    } else {
                        DashboardView(controller: controller, hasAppeared: hasAppeared)
                            .padding(.top, 44)
                            .transition(.scale(scale: 1.04).combined(with: .opacity))
                    }
                }
                .frame(maxWidth: 1260, maxHeight: controller.isStudyMode || controller.isPlannerOpen ? 780 : 696)
                if let page = controller.lessonPage {
                    LessonBrowserView(controller: controller, page: page)
                        .id(page.url)
                        .frame(width: 540)
                        .frame(maxHeight: 780)
                        .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            .animation(.spring(response: 0.4, dampingFraction: 0.85), value: controller.hudMode)
            .padding(.horizontal, 40)
            .padding(.vertical, 24)
            .padding(controller.screenInsets)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .animation(.spring(response: 0.45, dampingFraction: 0.82), value: controller.isStudyMode)

            HStack(spacing: 10) {
                compactButton
                settingsButton
                dismissButton
            }
            .padding(24)
            .padding(controller.screenInsets)
            .appear(hasAppeared, order: 3)

            if !controller.isStudyMode, !controller.isPlannerOpen {
                ModeSwitcher(controller: controller)
                    .padding(.top, 24)
                    .padding(controller.screenInsets)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .appear(hasAppeared, order: 0)
            }

            if !controller.isSetupOpen, let warning = controller.tokenWarning {
                TokenWarningPill(controller: controller, text: warning)
                    .padding(.top, 70)
                    .padding(controller.screenInsets)
                    .frame(maxWidth: .infinity)
            }

            if controller.isSetupOpen {
                // Dims the HUD and keeps stray clicks from reaching it.
                Color.black.opacity(0.3)
                    .contentShape(.rect)
                    .onTapGesture {}
                SetupView(controller: controller)
                    .padding(40)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .transition(.scale(scale: 0.95).combined(with: .opacity))
            }

            if controller.assistant.request != nil || controller.assistant.reviewDeck != nil {
                Color.black.opacity(0.3)
                    .contentShape(.rect)
                    .onTapGesture {}
                Group {
                    if let deck = controller.assistant.reviewDeck {
                        FlashcardReview(controller: controller, deck: deck).id(deck.id)
                    } else {
                        GenerateCard(controller: controller)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .transition(.scale(scale: 0.95).combined(with: .opacity))
            }

            if controller.isSettingsOpen {
                SettingsDrawer(controller: controller)
                    .padding(.top, 72)
                    .padding([.trailing, .bottom], 16)
                    .padding(controller.screenInsets)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: controller.isSettingsOpen)
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: controller.lessonPage)
        .overlay(alignment: .bottomTrailing) {
            shortcutPill
                .opacity(controller.isSettingsOpen ? 0 : 1)
                .padding(24)
                .padding(controller.screenInsets)
                .appear(hasAppeared, order: 3)
        }
        .environment(\.glass, appearance)
        .tint(appearance.accent.color)
        // Saving power or reducing motion turns implicit animation off.
        .transaction { transaction in
            if appearance.isSaving || reduceMotion { transaction.animation = nil }
        }
        .onChange(of: appearance.isSaving, initial: true) { _, isSaving in
            controller.isSavingPower = isSaving
        }
        // The insets above already account for the menu bar, notch and Dock.
        .ignoresSafeArea()
        // A clicked link opens in the browser, so get out of its way.
        .environment(\.openURL, OpenURLAction { _ in
            controller.hide(restoringFocus: false)
            return .systemAction
        })
        // Keep the blur when another app is frontmost.
        .materialActiveAppearance(.active)
        .onAppear { hasAppeared = controller.isVisible }
        .onChange(of: controller.isVisible) { _, isVisible in
            hasAppeared = isVisible
        }
        // These poll only while the HUD is on screen.
        .task(id: controller.isVisible) {
            // Canvas is only read while the HUD is open, and less often when saving power.
            while controller.isVisible, !Task.isCancelled {
                let maxAge = CanvasManager.maxAge * (controller.isSavingPower ? 2 : 1)
                if controller.extras.pamoja, !controller.isSyncPaused {
                    await controller.canvas.syncIfStale(maxAge: maxAge)
                    await controller.grades.syncIfDue()
                }
                try? await Task.sleep(for: .seconds(maxAge))
            }
        }
        // Hidden widgets are not polled either.
        .task(id: controller.isVisible && controller.extras.weather) {
            if isLive, controller.isVisible, controller.extras.weather { await controller.weather.run() }
        }
        .task(id: controller.isVisible && (controller.extras.music || controller.isStudyMode)) {
            if isLive, controller.isVisible, controller.extras.music || controller.isStudyMode { await controller.music.run() }
        }
        .task(id: controller.isVisible && controller.extras.bluetooth) {
            if isLive, controller.isVisible, controller.extras.bluetooth { await controller.bluetooth.run() }
        }
        .task(id: controller.isVisible) {
            if isLive, controller.isVisible { await controller.reminders.run() }
        }
    }

    private var shortcutPill: some View {
        Text(controller.isHotKeyActive ? "⌥ Space" : "⌥ Space unavailable")
            .font(.system(.callout, design: .rounded).weight(.medium))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .surface(in: Capsule())
    }

    private var compactButton: some View {
        let isCompact = controller.extras.isCompact

        return Button {
            controller.extras.isCompact.toggle()
        } label: {
            Image(systemName: isCompact ? "rectangle.expand.vertical" : "rectangle.compress.vertical")
                .font(.system(size: 14, weight: .semibold))
                .frame(width: 36, height: 36)
                .surface(in: Circle(), border: 0.4)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .help(isCompact ? "Leave Compact Mode" : "Compact Mode: hide the extras")
        .accessibilityLabel("Compact mode")
        .accessibilityAddTraits(isCompact ? .isSelected : [])
    }

    private var settingsButton: some View {
        Button {
            controller.isSettingsOpen.toggle()
        } label: {
            Image(systemName: "slider.horizontal.3")
                .font(.system(size: 14, weight: .semibold))
                .frame(width: 36, height: 36)
                .surface(in: Circle(), border: 0.4)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .help("Theme & Settings")
        .accessibilityLabel("Theme and settings")
    }

    private var dismissButton: some View {
        Button {
            controller.hide()
        } label: {
            Image(systemName: "xmark")
                .font(.system(size: 14, weight: .semibold))
                .frame(width: 36, height: 36)
                .surface(in: Circle(), border: 0.4)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .help("Hide HUD (Esc)")
        .accessibilityLabel("Hide HUD")
    }
}

#Preview {
    ContentView(controller: PanelController(), isLive: false)
        .frame(width: 1400, height: 900)
}
#endif
