#if os(macOS)
import SwiftUI

/// A small floating window for jotting a task or a teacher's comment without opening the HUD.
final class QuickCapturePanel: NSPanel {
    var onDismiss: () -> Void = {}

    init(rootView: some View) {
        super.init(
            contentRect: CGRect(x: 0, y: 0, width: 560, height: 190),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        // Above the HUD, which floats, so it can be used with the HUD open.
        level = .modalPanel
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        let hosting = NSHostingView(rootView: rootView)
        hosting.sizingOptions = []
        contentView = hosting
    }

    override var canBecomeKey: Bool { true }

    override func cancelOperation(_ sender: Any?) { onDismiss() }
}

/// Owns the capture window and gives the keyboard back afterwards.
@MainActor
final class QuickCaptureController {
    private var panel: QuickCapturePanel?
    private var previousApp: NSRunningApplication?
    private let controller: PanelController

    init(controller: PanelController) {
        self.controller = controller
    }

    var isOpen: Bool { panel?.isVisible == true }

    func toggle() {
        isOpen ? close() : open()
    }

    func open() {
        let frontmost = NSWorkspace.shared.frontmostApplication
        if frontmost != .current { previousApp = frontmost }

        let panel = panel ?? makePanel()
        self.panel = panel
        // On the screen the pointer is on, a third of the way down.
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        if let frame = screen?.visibleFrame {
            let size = panel.frame.size
            panel.setFrameOrigin(CGPoint(x: frame.midX - size.width / 2, y: frame.maxY - frame.height / 3 - size.height / 2))
        }
        // A fresh view each time, so the field is empty and focused.
        panel.contentView = NSHostingView(rootView: view())
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    func close() {
        panel?.orderOut(nil)
        if controller.isVisible {
            // Back to the HUD, which keeps its own focus handling.
            NSApp.activate(ignoringOtherApps: true)
        } else if NSApp.isActive, let previousApp {
            NSApp.yieldActivation(to: previousApp)
            previousApp.activate()
        }
        previousApp = nil
    }

    private func makePanel() -> QuickCapturePanel {
        let panel = QuickCapturePanel(rootView: view())
        panel.onDismiss = { [weak self] in self?.close() }
        return panel
    }

    private func view() -> some View {
        QuickCaptureView(controller: controller) { [weak self] in self?.close() }
    }
}

/// The capture card: one line, a kind, and Return to save.
struct QuickCaptureView: View {
    let controller: PanelController
    let finish: () -> Void

    @State private var kind = CaptureKind.task
    @State private var text = ""
    @State private var subject = ""
    @State private var assignment = ""
    @State private var ignoresDate = false
    @State private var problem: String?
    @State private var isSaved = false
    @State private var isSaving = false
    @FocusState private var isFocused: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let parsed = kind == .task && !ignoresDate ? CaptureParser.parse(text) : CaptureParser.Result(title: text)

        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Picker("Kind", selection: $kind) {
                    ForEach(CaptureKind.allCases) { Label($0.rawValue, systemImage: $0.symbol).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                Spacer()
                Text("Return to save · Esc to close").font(.caption).foregroundStyle(.secondary)
            }

            TextField(kind == .task ? "Add a task, such as “Essay outline friday 5pm”" : "What did the teacher say?", text: $text)
                .textFieldStyle(.plain)
                .font(.title3)
                .focused($isFocused)
                .onSubmit(save)
                .onChange(of: text) { problem = nil }
                .accessibilityLabel(kind == .task ? "New task" : "Teacher feedback")

            if kind == .feedback {
                HStack {
                    TextField("Subject", text: $subject).frame(width: 130)
                    TextField("Assignment (optional)", text: $assignment)
                }
                .textFieldStyle(.roundedBorder)
                .onSubmit(save)
            }

            HStack(spacing: 8) {
                if let due = parsed.due {
                    Button {
                        ignoresDate = true
                    } label: {
                        Label("Due \(due.formatted(date: .abbreviated, time: parsed.hasTime ? .shortened : .omitted))", systemImage: "xmark.circle.fill")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(.tint.opacity(0.4), in: .capsule)
                    }
                    .buttonStyle(.plain)
                    .help("Not a date? Click to leave it in the title")
                }
                if let problem {
                    Text(problem).font(.caption).foregroundStyle(.orange).lineLimit(2)
                }
                Spacer()
                if isSaved {
                    Label("Saved", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                } else {
                    Button("Save", action: save)
                        .buttonStyle(.borderedProminent)
                        .disabled(isSaving || text.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .padding(18)
        .frame(width: 560, height: 190, alignment: .topLeading)
        .background {
            let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
            if controller.isSavingPower || reduceTransparency {
                shape.fill(Color(nsColor: .windowBackgroundColor))
            } else {
                shape.fill(.regularMaterial)
            }
        }
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.white.opacity(0.3), lineWidth: 1))
        .tint(controller.isSavingPower ? .accentColor : .indigo)
        .onAppear { isFocused = true }
        .onChange(of: kind) {
            isFocused = true
            problem = nil
        }
    }

    private func save() {
        let entry = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !entry.isEmpty, !isSaving else { return }
        isSaving = true
        switch kind {
        case .feedback:
            let subject = subject.trimmingCharacters(in: .whitespaces)
            let title = assignment.trimmingCharacters(in: .whitespaces)
            controller.feedbackNotes.append(FeedbackItem(
                id: "note-\(UUID().uuidString)", subject: subject.isEmpty ? "Note" : subject,
                title: title.isEmpty ? "Quick note" : title, comment: entry, date: .now, isOwnNote: true
            ))
            confirm()
        case .task:
            let parsed = ignoresDate ? CaptureParser.Result(title: entry) : CaptureParser.parse(entry)
            Task {
                if await controller.reminders.add(parsed.title, due: parsed.due, hasTime: parsed.hasTime) {
                    confirm()
                } else {
                    // The text stays, so nothing typed is lost.
                    problem = controller.reminders.message ?? "Could not save the reminder."
                    isSaving = false
                }
            }
        }
    }

    private func confirm() {
        isSaved = true
        Task {
            try? await Task.sleep(for: .milliseconds(500))
            finish()
        }
    }
}
#endif
