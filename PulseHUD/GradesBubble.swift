#if os(macOS)
import SwiftUI

/// "3 new · Synced 5 min ago", or the problem.
struct GradesSyncLine: View {
    let grades: GradesStore

    var body: some View {
        TimelineView(.everyMinute) { _ in
            if grades.isSyncing {
                Text("Syncing…")
            } else if let last = grades.lastSyncedAt {
                Text("\(grades.recentCount()) new · Synced \(last.formatted(.relative(presentation: .named)))")
            } else {
                Text(grades.message == nil ? "Not synced yet" : "Not synced")
            }
        }
        .lineLimit(1)
    }
}

/// The School view's grades: one summary row per class, with its marks folded away until opened.
struct GradesPanel: View {
    let controller: PanelController

    @State private var isAdding = false
    @State private var expanded: Set<String> = []
    @State private var editing: String?

    var body: some View {
        let grades = controller.grades
        let summary = grades.ibSummary

        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Label("Grades", systemImage: "graduationcap").font(.headline)
                    GradesSyncLine(grades: grades).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                headerPill(summary, mode: controller.extras.gradeMode)
                Button("ManageBac", systemImage: "globe") { controller.openManageBac() }
                    .controlSize(.small)
                    .help("Sign in to ManageBac in a side window and read your grades from it")
                Button("Add Grade", systemImage: "plus") { isAdding.toggle() }
                    .labelStyle(.iconOnly)
                    .controlSize(.small)
                    .help("Add a mark by hand")
                    .popover(isPresented: $isAdding, arrowEdge: .bottom) { AddGradeForm(grades: grades) { isAdding = false } }
                if grades.isSyncing {
                    ProgressView().controlSize(.small)
                } else if controller.canvas.isConfigured {
                    Button("Refresh", systemImage: "arrow.clockwise") { Task { await grades.refresh() } }
                        .labelStyle(.iconOnly)
                        .controlSize(.small)
                        .help("Fetch Pamoja grades now")
                }
            }
            ForEach([grades.message, grades.manageBacMessage].compactMap(\.self), id: \.self) { message in
                Text(message).font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
            if grades.classes.isEmpty {
                Text("Grades from Pamoja appear here. For ManageBac, use the ManageBac button or add marks by hand.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    ForEach(grades.classes) { group in
                        classBlock(group, grades: grades)
                    }
                }
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    @ViewBuilder
    private func headerPill(_ summary: IBSummary, mode: GradeDisplay) -> some View {
        let percent = summary.percent.map { "Average \(Int($0.rounded()))%" }
        let ib = summary.average.map { "IB average \($0.formatted(.number.precision(.fractionLength(1)))) /7" }
        switch mode {
        case .percentages: if let percent { Pill(percent, color: .teal) }
        case .ib: if let ib { Pill(ib, color: .teal) }
        case .both: if let percent, let ib { Pill("\(percent) · \(ib)", color: .teal) } else if let text = percent ?? ib { Pill(text, color: .teal) }
        }
    }

    private func classBlock(_ group: ClassGrades, grades: GradesStore) -> some View {
        let isOpen = expanded.contains(group.course)
        let result = grades.ibResult(for: group)
        let isTOK = GradeMath.isTOK(group.course)
        let letter = isTOK ? GradeMath.tokLetter(group.entries)?.letter : nil
        let grade = isTOK ? nil : result?.grade
        let mode = controller.extras.gradeMode
        let source = group.entries.contains { $0.isManageBac == true } ? "ManageBac" : "Pamoja"
        let percent = group.average.map { "\($0.formatted(.number.precision(.fractionLength(0...1))))%" }
        let mean = result.flatMap { $0.usesIBGrades ? "\($0.mean.formatted(.number.precision(.fractionLength(0...2)))) avg" : nil }
        // Percentages by default. TOK shows its letter wherever a /7 grade would be.
        let summary: String = switch mode {
        case .percentages: percent ?? letter ?? "–"
        case .ib: isTOK ? "" : (mean ?? percent ?? "–")
        case .both: [percent, isTOK ? nil : mean].compactMap(\.self).joined(separator: " · ")
        }
        let pill: String? = mode == .percentages ? nil : (isTOK ? letter : grade.map { "\($0)/7" })

        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Button {
                    if isOpen { expanded.remove(group.course) } else { expanded.insert(group.course) }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(.secondary)
                            .rotationEffect(.degrees(isOpen ? 90 : 0)).frame(width: 12)
                        Text(group.course).font(.callout.weight(.semibold)).lineLimit(1)
                        Pill(source, color: .gray)
                        Spacer(minLength: 6)
                        Text(summary.isEmpty ? "–" : summary)
                            .font(.callout).monospacedDigit().foregroundStyle(.secondary)
                        if let pill {
                            Text(pill)
                                .font(.callout.weight(.bold))
                                .frame(minWidth: 42, minHeight: 24)
                                .background(.tint.opacity(0.35), in: .rect(cornerRadius: 7))
                        }
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(group.course), \(group.average.map { "\(Int($0.rounded())) percent" } ?? "no average")")
                .accessibilityHint(isOpen ? "Hides the assessments" : "Shows the assessments")

                Button("Boundaries", systemImage: "slider.horizontal.3") { editing = group.course }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.plain)
                    .help(grades.usesCustomBoundaries(group.course) ? "Your grade boundaries" : "Grade boundaries")
                    .popover(isPresented: Binding(get: { editing == group.course }, set: { if !$0 { editing = nil } }), arrowEdge: .bottom) {
                        BoundaryEditor(grades: grades, course: group.course) { editing = nil }
                    }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(.primary.opacity(0.06), in: .rect(cornerRadius: 12, style: .continuous))

            if isOpen {
                VStack(spacing: 3) {
                    ForEach(group.entries) { entry in
                        HStack(spacing: 6) {
                            Text(entry.title).lineLimit(1)
                            if entry.weightValue != 1 { Pill("×\(entry.weightValue.formatted())", color: .gray) }
                            Spacer(minLength: 6)
                            Text(entry.display).foregroundStyle(.secondary).monospacedDigit()
                            Text(entry.percent.map { "\($0.formatted(.number.precision(.fractionLength(0...1))))%" } ?? "")
                                .monospacedDigit().frame(width: 52, alignment: .trailing)
                        }
                        .font(.caption)
                        .help(entry.title)
                        .contextMenu {
                            if entry.id.hasPrefix("manual-") || entry.id.hasPrefix("mb2-") {
                                Button("Delete", role: .destructive) { grades.removeManual(entry.id) }
                            }
                        }
                    }
                }
                .padding(.leading, 30)
                .padding(.trailing, 10)
                .padding(.bottom, 4)
            }
        }
    }
}

/// Where each IB grade starts for one class.
private struct BoundaryEditor: View {
    let grades: GradesStore
    let course: String
    let done: () -> Void

    @State private var cutoffs: [Double] = []
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(course) boundaries").font(.headline)
            Text("The lowest percentage that earns each grade.").font(.caption).foregroundStyle(.secondary)
            Text(grades.boundarySource(for: course)).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            ForEach((1...6).reversed(), id: \.self) { index in
                // Grade 1 always starts at 0.
                Stepper(value: Binding(get: { cutoffs.indices.contains(index) ? cutoffs[index] : 0 }, set: { cutoffs[index] = $0 }), in: 1...100, step: 1) {
                    Text("Grade \(index + 1) from \(Int(cutoffs.indices.contains(index) ? cutoffs[index] : 0))%").monospacedDigit()
                }
            }
            if let problem { Text(problem).font(.caption).foregroundStyle(.orange) }
            HStack {
                Button("Use Default") {
                    grades.setBoundaries(nil, for: course)
                    done()
                }
                .help("Back to the school's scale, or the usual IB one")
                Spacer()
                Button("Save") {
                    guard let boundaries = GradeBoundaries(valid: cutoffs) else {
                        problem = "Each grade must start at or above the one below."
                        return
                    }
                    grades.setBoundaries(boundaries, for: course)
                    done()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: 300)
        .onAppear { cutoffs = grades.boundaries(for: course).cutoffs }
    }
}

/// Adds one ManageBac mark by hand.
private struct AddGradeForm: View {
    let grades: GradesStore
    let done: () -> Void

    @State private var course = ""
    @State private var title = ""
    @State private var score = ""
    @State private var possible = "100"
    @State private var weight = ""

    private var values: (Double, Double)? {
        guard let score = Double(score.replacing(",", with: ".")), let possible = Double(possible.replacing(",", with: ".")), possible > 0, score >= 0 else { return nil }
        return (score, possible)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Add a ManageBac grade").font(.headline)
            TextField("Class, such as Physics HL", text: $course)
            TextField("Assessment", text: $title)
            HStack {
                TextField("Score", text: $score)
                Text("out of")
                TextField("Total", text: $possible)
            }
            TextField("Weight (optional, default 1)", text: $weight)
            HStack {
                Spacer()
                Button("Add") {
                    guard let (score, possible) = values else { return }
                    grades.addManual(
                        course: course.trimmingCharacters(in: .whitespaces), title: title.trimmingCharacters(in: .whitespaces),
                        score: score, possible: possible, weight: Double(weight.replacing(",", with: "."))
                    )
                    done()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(values == nil || course.isEmpty || title.isEmpty)
            }
        }
        .textFieldStyle(.roundedBorder)
        .padding(16)
        .frame(width: 300)
    }
}
#endif
