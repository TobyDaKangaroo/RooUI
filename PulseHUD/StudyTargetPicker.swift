#if os(macOS)
import SwiftUI

/// An inline, searchable list of everything a sprint could be for.
struct StudyTargetPicker: View {
    let controller: PanelController
    let choose: (StudyTarget) -> Void
    var chooseVault: (VaultEntry) -> Void = { _ in }

    @State private var query = ""
    @State private var collapsed: Set<StudyTarget.Group> = []
    @FocusState private var isSearching: Bool
    @Environment(\.openURL) private var openURL

    /// Long groups are cut short until searched.
    private static let groupLimit = 25

    var body: some View {
        let matches = controller.tasks.targets.filter { $0.matches(query) }

        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search lessons, deadlines and reminders", text: $query)
                    .textFieldStyle(.plain)
                    .focused($isSearching)
                    .onSubmit {
                        if let first = matches.first { choose(first) }
                    }
                    .onExitCommand {
                        if query.isEmpty { controller.handleEscape() } else { query = "" }
                    }
                if !query.isEmpty {
                    Button("Clear", systemImage: "xmark.circle.fill") { query = "" }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(.primary.opacity(0.08), in: .capsule)

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    if matches.isEmpty {
                        Text(query.isEmpty ? "Nothing to study yet. Add your feeds under Setup / Sources." : "No matches.")
                            .foregroundStyle(.secondary)
                            .padding(.top, 8)
                    }
                    vaultSection
                    ForEach(StudyTarget.Group.allCases, id: \.self) { group in
                        let items = matches.filter { $0.group == group }
                        if !items.isEmpty {
                            section(group, items)
                        }
                    }
                }
            }
        }
        // Space should start the timer until the search field is clicked.
        .onAppear { isSearching = false }
    }

    /// Decks and exams from the Study Vault, cached by the assistant.
    @ViewBuilder private var vaultSection: some View {
        let items = controller.assistant.vault.entries.filter {
            $0.kind != .notes && (query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) || $0.subject.localizedCaseInsensitiveContains(query))
        }
        if !items.isEmpty {
            HStack(spacing: 6) {
                Image(systemName: "archivebox").frame(width: 12)
                Text("Study Vault")
                Text("\(items.count)").foregroundStyle(.secondary)
                Spacer()
            }
            .font(.caption.weight(.bold))
            .padding(.top, 8)
            ForEach(query.isEmpty ? Array(items.prefix(8)) : items) { entry in
                Button { chooseVault(entry) } label: {
                    HStack(spacing: 6) {
                        Image(systemName: controller.focusTargetID == "vault-\(entry.id)" ? "largecircle.fill.circle" : "circle")
                            .foregroundStyle(controller.focusTargetID == "vault-\(entry.id)" ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                        Text(entry.title).lineLimit(1)
                        Spacer(minLength: 4)
                        if entry.kind == .flashcards, entry.dueCount() > 0 { Pill("\(entry.dueCount()) due", color: .teal) }
                        Pill(entry.kind == .flashcards ? "Deck" : "Exam", color: .gray)
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
    }

    @ViewBuilder private func section(_ group: StudyTarget.Group, _ items: [StudyTarget]) -> some View {
        let isCollapsed = collapsed.contains(group) && query.isEmpty

        Button {
            if collapsed.contains(group) { collapsed.remove(group) } else { collapsed.insert(group) }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: isCollapsed ? "chevron.right" : "chevron.down").frame(width: 12)
                Text(group.rawValue)
                Text("\(items.count)").foregroundStyle(.secondary)
                Spacer()
            }
            .font(.caption.weight(.bold))
            .padding(.top, 8)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)

        if !isCollapsed {
            ForEach(query.isEmpty ? Array(items.prefix(Self.groupLimit)) : items) { row($0) }
            if query.isEmpty, items.count > Self.groupLimit {
                Text("\(items.count - Self.groupLimit) more. Search to find them.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func row(_ target: StudyTarget) -> some View {
        let isSelected = controller.focusTargetID == target.id

        return HStack(spacing: 6) {
            Button {
                choose(target)
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: isSelected ? "largecircle.fill.circle" : "circle")
                        .foregroundStyle(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                    Text(target.entry.title).lineLimit(1)
                    Spacer(minLength: 4)
                    if let week = target.week {
                        Text(week).font(.caption2).foregroundStyle(.secondary).fixedSize()
                    }
                    if let tag = target.tag {
                        Pill(tag)
                    }
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help(target.entry.title)
            .accessibilityAddTraits(isSelected ? .isSelected : [])

            if let viewed = target.viewed, let url = target.url, url.scheme == "https" {
                if let event = target.pamojaEvent {
                    Menu(viewed ? "Viewed" : "View") {
                        PamojaOpenButtons(controller: controller, title: event.title, url: url, hasSubmission: event.kind == .deadline)
                    }
                    .menuStyle(.button)
                    .controlSize(.mini)
                    .frame(width: 66, alignment: .trailing)
                } else {
                    Button(viewed ? "Viewed" : "View") { openURL(url) }
                        .controlSize(.mini)
                        .frame(width: 56, alignment: .trailing)
                }
            }
        }
        .font(.callout)
        .padding(.horizontal, 8)
        .frame(height: 28)
        .background(.primary.opacity(isSelected ? 0.14 : 0.04), in: .rect(cornerRadius: 8, style: .continuous))
    }
}

/// A small rounded tag.
struct Pill: View {
    let text: String
    var color = Color.indigo

    init(_ text: String, color: Color = .indigo) {
        self.text = text
        self.color = color
    }

    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .lineLimit(1)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(color.opacity(0.35), in: .capsule)
            .fixedSize()
    }
}

/// The nearest mock, exam or core deadline, when countdowns are switched on.
struct CountdownBadge: View {
    let controller: PanelController

    var body: some View {
        if controller.extras.countdown, let countdown = controller.tasks.countdown {
            let days = countdown.days(from: .now)
            Label("\(countdown.title) · \(days == 0 ? "today" : days == 1 ? "tomorrow" : "\(days) days")", systemImage: "hourglass")
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(.pink.opacity(0.28), in: .capsule)
                .frame(maxWidth: 240, alignment: .leading)
                .help(countdown.due.formatted(date: .long, time: .omitted))
        }
    }
}
#endif
