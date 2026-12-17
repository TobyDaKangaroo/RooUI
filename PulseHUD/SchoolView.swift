#if os(macOS)
import SwiftUI

/// The School side of the HUD: the Study Vault, the school calendar, and grades.
struct SchoolView: View {
    let controller: PanelController
    let hasAppeared: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(spacing: 14) {
                VaultQuickResume(controller: controller)
                    .solidCard(glow: .teal, padding: 16)
                    .frame(maxHeight: 190)
                    .appear(hasAppeared, order: 1)
                SchoolCalendarCard(calendar: controller.schoolCalendar)
                    .solidCard(glow: .blue, padding: 16)
                    .appear(hasAppeared, order: 2)
                    .frame(maxHeight: .infinity)
            }
            .frame(width: 360)

            GradesPanel(controller: controller)
                .solidCard(glow: .green, padding: 18)
                .appear(hasAppeared, order: 3)
        }
        .task(id: controller.isVisible) {
            guard controller.isVisible else { return }
            await controller.schoolCalendar.syncIfStale()
        }
    }
}

private struct SchoolCalendarCard: View {
    let calendar: SchoolCalendar

    @State private var address = ""
    @State private var showsLink = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("School Calendar", systemImage: "calendar").font(.headline)
                Spacer()
                if calendar.isSyncing { ProgressView().controlSize(.small) }
                Button("Calendar link", systemImage: "link") { showsLink.toggle() }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .help(calendar.isConnected ? "Change or remove the calendar link" : "Add a web calendar (.ics) link")
                    .popover(isPresented: $showsLink, arrowEdge: .bottom) { linkForm }
            }
            if let message = calendar.message {
                Text(message).font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            if !calendar.isConnected {
                Text("Add your school's web calendar link to see what is on.").font(.callout).foregroundStyle(.secondary)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    ForEach(calendar.upcoming(), id: \.uid) { event in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Text(event.start.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
                                .font(.caption).foregroundStyle(.secondary).frame(width: 74, alignment: .leading)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(event.summary).lineLimit(2).font(.callout)
                                if event.hasTime {
                                    Text(event.start.formatted(date: .omitted, time: .shortened)).font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private var linkForm: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("School calendar link").font(.headline)
            SecureField(calendar.isConnected ? "Link saved. Paste a new one to replace it." : "webcal:// or https:// link", text: $address)
                .textFieldStyle(.roundedBorder)
            Text("Kept in the Keychain and only used to read the calendar.").font(.caption).foregroundStyle(.secondary)
            HStack {
                if calendar.isConnected {
                    Button("Remove", role: .destructive) { calendar.disconnect(); showsLink = false }
                }
                Spacer()
                Button("Save") {
                    Task { await calendar.connect(address); address = ""; if calendar.message == nil { showsLink = false } }
                }
                .disabled(address.isEmpty)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: 320)
    }
}

/// Home or School, at the top of the HUD.
struct ModeSwitcher: View {
    @Bindable var controller: PanelController

    var body: some View {
        HStack(spacing: 10) {
            tabs
            BatteryChip(monitor: controller.power)
        }
    }

    private var tabs: some View {
        HStack(spacing: 2) {
            ForEach(HUDMode.allCases) { mode in
                Button { controller.hudMode = mode } label: {
                    Label(mode.title, systemImage: mode.symbol)
                        .font(.callout.weight(.semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background(controller.hudMode == mode ? AnyShapeStyle(.tint.opacity(0.5)) : AnyShapeStyle(.clear), in: .capsule)
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(controller.hudMode == mode ? .isSelected : [])
            }
            // Study Mode opens full screen, so this tab is never the selected one.
            Button { controller.isStudyMode = true } label: {
                Label("Study", systemImage: "timer")
                    .font(.callout.weight(.semibold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .contentShape(.capsule)
            }
            .buttonStyle(.plain)
            .help("Open Study Mode")
        }
        .padding(3)
        .glassCapsule()
        .animation(.snappy, value: controller.hudMode)
    }
}

/// A small battery symbol and percentage for the top bar.
struct BatteryChip: View {
    let monitor: PowerMonitor

    var body: some View {
        let status = monitor.status

        if let percent = status.batteryPercent {
            HStack(spacing: 5) {
                Image(systemName: symbol(percent: percent, charging: status.isPluggedIn))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(percent <= 20 && !status.isPluggedIn ? .red : .primary)
                Text("\(percent)%").font(.callout.weight(.semibold)).monospacedDigit()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .glassCapsule()
            .help(status.isPluggedIn ? (status.isCharging ? "Charging" : "Plugged in") : "On battery")
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Battery \(percent) percent\(status.isPluggedIn ? ", plugged in" : "")")
        }
    }

    private func symbol(percent: Int, charging: Bool) -> String {
        if charging { return "battery.100.bolt" }
        switch percent {
        case ..<13: return "battery.0"
        case ..<38: return "battery.25"
        case ..<63: return "battery.50"
        case ..<88: return "battery.75"
        default: return "battery.100"
        }
    }
}

enum HUDMode: String, CaseIterable, Identifiable {
    case home, school

    var id: Self { self }
    var title: String { self == .home ? "Home" : "School" }
    var symbol: String { self == .home ? "house" : "graduationcap" }
}

extension View {
    /// A card with a solid backing, for lists that must stay readable over whatever is behind the HUD.
    func solidCard(glow: Color, padding: CGFloat = 18) -> some View {
        modifier(SolidCard(glow: glow, padding: padding))
    }
}

private struct SolidCard: ViewModifier {
    let glow: Color
    let padding: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)

        content
            .padding(padding)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background {
                ZStack {
                    Color(nsColor: .windowBackgroundColor)
                    RadialGradient(colors: [glow.opacity(0.14), .clear], center: .topLeading, startRadius: 0, endRadius: 380)
                }
            }
            .clipShape(shape)
            .overlay { shape.strokeBorder(.white.opacity(0.25), lineWidth: 1) }
            .shadow(color: .black.opacity(0.18), radius: 14, y: 8)
    }
}
#endif
