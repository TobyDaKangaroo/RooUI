#if os(macOS)
import SwiftUI

/// The task and its picker on the left, the timer on the right, music and Firefox underneath.
struct StudyModeView: View {
    let controller: PanelController

    /// Mid-session the list stays out of the way until asked for.
    @State private var isChangingTask = false

    var body: some View {
        let hasSession = controller.pomodoro.hasSession
        let isBreak = hasSession && controller.pomodoro.phase == .rest
        let showsPicker = !hasSession || isChangingTask
        let isDimmed = controller.showsFocusDim

        VStack(spacing: 12) {
            StudyHeader(controller: controller)

            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 12) {
                    ActiveTaskCard(controller: controller, canChange: hasSession, isChanging: $isChangingTask)
                    if isBreak, !isChangingTask {
                        BreakCatchUp(controller: controller)
                    } else if showsPicker {
                        StudyTargetPicker(controller: controller, choose: { target in
                            controller.focusTargetID = target.id
                            // A Pamoja task opens its lesson in the app.
                            if let event = target.pamojaEvent, let url = target.url, url.scheme == "https" {
                                controller.openLesson(title: event.title, url: url)
                            }
                            isChangingTask = false
                        }, chooseVault: { entry in
                            controller.chooseVaultTarget(entry)
                            isChangingTask = false
                        })
                    } else {
                        Spacer(minLength: 0)
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                .surface(in: RoundedRectangle(cornerRadius: 26, style: .continuous))

                TimerColumn(controller: controller)
                    .frame(width: 370)
                    .frame(maxHeight: .infinity)
                    .padding(16)
                    .surface(in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            }

            VStack(spacing: 12) {
                SoundtrackChips(controller: controller)
                FirefoxStrip(controller: controller)
            }
            .opacity(isDimmed ? 0.45 : 1)
        }
        .frame(maxWidth: 1040, maxHeight: .infinity)
        .onChange(of: hasSession) { isChangingTask = false }
    }
}

private struct StudyHeader: View {
    @Bindable var controller: PanelController

    @State private var showsTools = false
    @State private var showsDim = false

    var body: some View {
        HStack(spacing: 12) {
            Label("Study Mode", systemImage: "graduationcap.fill")
                .font(.system(size: 24, weight: .bold, design: .rounded))
                .fixedSize()
            if controller.tasks.isCrunchWeek, !controller.extras.isCompact {
                Label("Crunch Week", systemImage: "exclamationmark.circle")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(.orange.opacity(0.25), in: .capsule)
                    .help("Three or more coursework deadlines in the next 7 days")
            }
            CountdownBadge(controller: controller)
            Spacer()
            if !controller.extras.isCompact {
                FocusStreakPill()
                button("AI Tools", "sparkles") { showsTools.toggle() }
                    .popover(isPresented: $showsTools) {
                        LauncherStrip(launcher: controller.launcher, hide: { controller.hide(restoringFocus: false) })
                            .padding(14)
                            .frame(width: 520)
                    }
                button(controller.isFocusDimOn ? "Stop dimming during sprints (Esc)" : "Dim during sprints",
                       controller.isFocusDimOn ? "moon.fill" : "sun.max") { controller.isFocusDimOn.toggle() }
                button("Background darkness", "circle.lefthalf.filled") { showsDim.toggle() }
                    .popover(isPresented: $showsDim) {
                        Slider(value: $controller.focusDim, in: 0...0.7) { Text("Dim background") }
                            .labelsHidden()
                            .frame(width: 160)
                            .padding(14)
                    }
            }
            button("Back to the HUD (Esc)", "arrow.down.right.and.arrow.up.left") { controller.isStudyMode = false }
        }
    }

    private func button(_ label: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.headline)
                .frame(width: 34, height: 34)
                .glassCapsule()
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }
}

/// What this sprint is for, with the two things to do about it.
private struct ActiveTaskCard: View {
    let controller: PanelController
    let canChange: Bool
    @Binding var isChanging: Bool

    @Environment(\.openURL) private var openURL

    var body: some View {
        let target = controller.tasks.targets.first { $0.id == controller.focusTargetID }
        let vaultEntry = controller.focusVaultEntry

        VStack(alignment: .leading, spacing: 8) {
            HStack {
                BubbleHeader(title: "Current Task", symbol: "target")
                Spacer()
                if canChange {
                    Button(isChanging ? "Done" : "Change Task") { isChanging.toggle() }
                        .controlSize(.small)
                }
            }
            if let vaultEntry {
                Text(vaultEntry.title).font(.title3.weight(.semibold)).lineLimit(2)
                HStack(spacing: 6) {
                    Pill(vaultEntry.subject)
                    Pill(vaultEntry.kind == .flashcards ? "Flashcards" : "Practice exam", color: .gray)
                }
                HStack {
                    if vaultEntry.kind == .flashcards {
                        Button("Review Cards (\(vaultEntry.dueCount()) due)", systemImage: "rectangle.stack") { controller.assistant.startReview(vaultEntry.id) }
                    } else if vaultEntry.kind == .exams {
                        Button("Open Exam", systemImage: "doc.richtext") { Task { await controller.assistant.openExam(vaultEntry.id) } }
                    }
                    Button("Clear", systemImage: "xmark") { controller.focusTargetID = nil }
                        .labelStyle(.iconOnly)
                }
            } else if let target {
                Text(target.entry.title)
                    .font(.title3.weight(.semibold))
                    .lineLimit(2)
                HStack(spacing: 6) {
                    if let tag = target.tag { Pill(tag) }
                    if let week = target.week { Pill(week, color: .gray) }
                    if let viewed = target.viewed {
                        Pill(viewed ? "Viewed" : "Not viewed", color: viewed ? .green : .gray)
                    }
                    if let minutes = controller.readingMinutes(for: target) {
                        Pill(ReadingEstimate.label(minutes: minutes), color: .teal)
                    }
                    if let due = target.entry.due, due < .distantFuture, target.week == nil {
                        Text("Due \(due.formatted(date: .abbreviated, time: .omitted))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                HStack {
                    if let url = target.url, url.scheme == "https" {
                        if let event = target.pamojaEvent {
                            PamojaOpenMenu(controller: controller, event: event, url: url)
                        } else {
                            Button(openTitle(target), systemImage: "arrow.up.right.square") { openURL(url) }
                        }
                    }
                    Button(doneTitle(target), systemImage: "checkmark.circle") {
                        controller.complete(target.entry)
                        controller.focusTargetID = nil
                    }
                    .help("Ticks it off in PulseHUD. Canvas and ManageBac are not changed.")
                    Button("Practice Exam", systemImage: "doc.richtext") {
                        controller.assistant.openGenerator(subject: controller.focusSubject, topic: target.entry.title)
                    }
                    .help("Generate an HTML practice exam for this task")
                    Button("Clear", systemImage: "xmark") { controller.focusTargetID = nil }
                        .labelStyle(.iconOnly)
                        .help("Study without a task")
                }
            } else {
                Text("Pick something below, or just start the timer.")
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func openTitle(_ target: StudyTarget) -> String {
        if case .course(let event) = target.entry {
            return event.source == .pamoja ? "Open in Canvas" : "Open in ManageBac"
        }
        return "Open"
    }

    private func doneTitle(_ target: StudyTarget) -> String {
        target.viewed == false ? "Mark Viewed" : "Mark Complete"
    }
}

/// The ring, the lengths and the controls. Only its leaves follow the ticking clock.
private struct TimerColumn: View {
    let controller: PanelController

    private static let methods: [(preset: StudyPreset, title: String)] = [
        (.classic, "Pomodoro"), (.deep, "Deep Focus"), (.recall, "HTML Practice Exam"), (.review, "Light Flashcard Review"),
    ]

    var body: some View {
        let timer = controller.pomodoro

        VStack(spacing: 12) {
            if timer.isAwaitingWrapUp {
                WrapUpCard(timer: timer)
            } else {
                CountdownRing(timer: timer)
                    .contextMenu {
                        Button("Skip to Next Phase") { timer.skip() }
                    }
            }

            // The logging card needs the room, and the method cannot change until it is done.
            if !timer.isAwaitingWrapUp {
                methods(timer)
                assistantRow(timer)
            }

            HStack(spacing: 10) {
                Button {
                    if timer.hasSession { timer.toggle() } else { controller.startFocusSession() }
                } label: {
                    Label(timer.isRunning ? "Pause" : "Play", systemImage: timer.isRunning ? "pause.fill" : "play.fill")
                        .font(.title3.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                        .background(.tint.opacity(0.65), in: .capsule)
                        .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .disabled(timer.isAwaitingWrapUp)
                .help("Play or pause (Space)")

                if timer.phase == .rest, !timer.isAwaitingWrapUp {
                    secondary("Skip Break", "forward.end.fill") { timer.skip() }
                }
                secondary("Reset", "arrow.counterclockwise") { timer.reset() }
                if timer.hasSession {
                    secondary("End Session", "stop.fill") { controller.endFocusSession() }
                }
            }

            if timer.hasSession {
                ParkingLotBar(controller: controller)
            }

            Spacer(minLength: 0)

            SprintWarning(controller: controller)
            if let message = controller.music.message ?? controller.reminders.message {
                Text(message).font(.caption).foregroundStyle(.orange)
            }
            HStack {
                KeepAwakeToggle(controller: controller)
                Spacer()
                DisplayAwakeBadge(controller: controller)
            }
        }
    }

    /// Each method sets its own sprint and break.
    private func methods(_ timer: PomodoroTimer) -> some View {
        VStack(spacing: 6) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible())], spacing: 6) {
                ForEach(Self.methods, id: \.preset) { method in
                    let isSelected = timer.preset == method.preset
                    Button {
                        select(method.preset)
                    } label: {
                        VStack(spacing: 1) {
                            Text(method.title).font(.callout.weight(.semibold)).minimumScaleFactor(0.8)
                            Text("\(method.preset.focusMinutes) / \(method.preset.breakMinutes) min")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .background(isSelected ? AnyShapeStyle(.tint.opacity(0.55)) : AnyShapeStyle(.primary.opacity(0.08)), in: .rect(cornerRadius: 12, style: .continuous))
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            HStack {
                Text(timer.preset.tip).font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 4)
                Menu("Other") {
                    ForEach([StudyPreset.ignition, .hour, .ultradian]) { preset in
                        Button("\(preset.focusMinutes)m · \(preset.title)") { select(preset) }
                    }
                }
                .controlSize(.small)
                .fixedSize()
            }
        }
        .disabled(timer.isRunning || timer.isAwaitingWrapUp)
        .help(timer.isRunning ? "Pause to change the method" : timer.preset.purpose)
    }

    /// The provider, and the action that suits the chosen method.
    private func assistantRow(_ timer: PomodoroTimer) -> some View {
        let assistant = controller.assistant
        let due = assistant.vault.dueTotal

        return HStack(spacing: 8) {
            AIProviderPicker(assistant: assistant).controlSize(.small)
            Spacer(minLength: 4)
            if timer.preset == .recall {
                Button("Generate Exam", systemImage: "doc.richtext") {
                    assistant.openGenerator(subject: controller.focusSubject, topic: controller.focusTarget?.title ?? "")
                }
                .controlSize(.small)
            } else if timer.preset == .review, let deck = assistant.vault.dueDecks.first {
                Button("Review \(due) Due", systemImage: "rectangle.stack") { assistant.startReview(deck.id) }
                    .controlSize(.small)
            }
        }
    }

    private func secondary(_ label: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .frame(width: 40, height: 40)
                .background(.primary.opacity(0.1), in: .circle)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
    }

    private func select(_ preset: StudyPreset) {
        controller.pomodoro.select(preset)
        UserDefaults.standard.set(preset.rawValue, forKey: "studyPreset")
    }
}

/// Reads the time left, so it is kept in its own view.
private struct SprintWarning: View {
    let controller: PanelController

    var body: some View {
        if let warning = controller.power.sprintWarning(for: controller.pomodoro) {
            PlugInPill(text: warning)
        }
    }
}

/// Saved playlists as one-click chips.
private struct SoundtrackChips: View {
    let controller: PanelController

    @AppStorage("studyPlaylists") private var shelf = PlaylistShelf.defaults
    @AppStorage("selectedPlaylist") private var selected = -1
    @State private var isManaging = false

    var body: some View {
        let music = controller.music

        HStack(spacing: 8) {
            Button {
                Task { await music.playPause() }
            } label: {
                Image(systemName: music.isPlaying ? "pause.fill" : "play.fill")
                    .frame(width: 28, height: 28)
                    .background(.primary.opacity(0.1), in: .circle)
                    .contentShape(.circle)
            }
            .buttonStyle(.plain)
            .help(music.nowPlaying.map { "\($0.track) — \($0.artist)" } ?? "Play music")
            .accessibilityLabel(music.isPlaying ? "Pause music" : "Play music")

            ScrollView(.horizontal) {
                HStack(spacing: 6) {
                    chip("No soundtrack", index: -1)
                    ForEach(Array(shelf.playlists.enumerated()), id: \.offset) { index, playlist in
                        chip(playlist.name, index: index)
                    }
                }
            }
            .scrollIndicators(.never)

            Button("Manage…") { isManaging = true }
                .controlSize(.small)
                .popover(isPresented: $isManaging) {
                    PlaylistPicker(music: music, selected: selected, allowsNone: true) { index in
                        selected = index
                        isManaging = false
                    }
                }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .surface(in: Capsule())
    }

    private func chip(_ title: String, index: Int) -> some View {
        Button(title) {
            selected = index
            // Mid-session the choice starts playing; before that it waits for Play.
            if controller.pomodoro.isRunning, shelf.playlists.indices.contains(index) {
                Task { _ = await controller.music.play(shelf.playlists[index]) }
            }
        }
        .buttonStyle(.plain)
        .font(.callout)
        .lineLimit(1)
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
        .background(selected == index ? AnyShapeStyle(.tint.opacity(0.55)) : AnyShapeStyle(.primary.opacity(0.08)), in: .capsule)
        .contentShape(.capsule)
    }
}
#endif
