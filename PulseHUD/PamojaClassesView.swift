#if os(macOS)
import SwiftUI

/// Pamoja courses with this week's completion and the next thing to do.
struct PamojaClassesView: View {
    let controller: PanelController
    let now: Date

    @Environment(\.openURL) private var openURL
    @State private var expanded: [Int: Bool] = [:]

    var body: some View {
        let feed = controller.pamoja
        let canvas = controller.canvas
        let courses = CourseProgress.make(
            events: feed.events.filter {
                CourseFilter.isShown(feedCourse: $0.course, hidden: controller.preferences.hiddenCourses, courses: canvas.courses.map(\.course))
            },
            completed: feed.completedIDs,
            partial: { event in
                let ids = feed.subTasks[event.id] ?? []
                return ids.isEmpty ? 0 : Double(controller.reminders.completedCount(of: ids)) / Double(ids.count)
            },
            now: now
        )

        return VStack(alignment: .leading, spacing: 10) {
            BubbleHeader(title: "Pamoja Classes", symbol: "globe")
            if let message = canvas.message {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if canvas.isConfigured {
                if canvas.isSyncing, canvas.courses.isEmpty {
                    ProgressView("Reading modules…").controlSize(.small)
                }
                if canvas.tokenRejected {
                    Button("Replace Token") { controller.isSetupOpen = true }
                }
            } else if !feed.isConnected {
                Text("Add your Pamoja Canvas calendar feed or access token to see your classes.")
                    .foregroundStyle(.secondary)
                Button("Connect Pamoja") { controller.isSetupOpen = true }
            } else if courses.isEmpty {
                Text("No courses in the feed yet.").foregroundStyle(.secondary)
            }
            ScrollView {
                VStack(spacing: 10) {
                    if canvas.isConfigured, !canvas.courses.isEmpty {
                        ForEach(controller.tasks.classWeeks) { week in
                            moduleCard(week)
                        }
                    } else {
                        ForEach(courses) { card($0) }
                    }
                }
            }
        }
    }

    private func moduleCard(_ week: ClassWeek) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(week.course).font(.callout.weight(.semibold)).lineLimit(2)
                if controller.extras.levels, let level = CourseLabel.level(week.course) {
                    Pill(level, color: level == "HL" ? .orange : .gray)
                }
            }
            if let heading = week.heading {
                Text(heading).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            if let fraction = week.fraction {
                ProgressView(value: fraction)
                    .accessibilityLabel("Viewed this week")
                Text("\(Int((fraction * 100).rounded()))% this week • \(week.done) of \(week.total) viewed")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text(week.lessons.isEmpty ? "No lessons this week" : "Canvas does not track completion here")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if !week.lessons.isEmpty {
                // Finished weeks start closed.
                DisclosureGroup(isExpanded: Binding(
                    get: { expanded[week.id] ?? (week.fraction != 1) },
                    set: { expanded[week.id] = $0 }
                )) {
                    VStack(spacing: 4) {
                        ForEach(week.lessons) { lessonRow($0) }
                    }
                } label: {
                    Text("\(week.lessons.count) \(week.lessons.count == 1 ? "lesson" : "lessons")").font(.caption)
                }
            }
            if let next = week.next {
                nextButton(next)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.primary.opacity(0.06), in: .rect(cornerRadius: 16, style: .continuous))
    }

    /// One button: it opens the lesson, and its arrow also offers a sprint.
    @ViewBuilder private func nextButton(_ next: Lesson) -> some View {
        let event = CourseEvent(lesson: next)
        if let url = next.url, url.scheme == "https" {
            Menu("Open Next") {
                if let event {
                    Button("Start Sprint") { controller.startSprint(on: event) }
                }
            } primaryAction: {
                openURL(url)
            }
            .fixedSize()
            .controlSize(.small)
            .help(next.title)
        } else if let event {
            Button("Start Sprint") { controller.startSprint(on: event) }
                .controlSize(.small)
                .help(next.title)
        }
    }

    private func lessonRow(_ lesson: Lesson) -> some View {
        let viewed = lesson.viewed == true || controller.doneLessons.contains(lesson.id)

        return HStack(spacing: 6) {
            Image(systemName: viewed ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(viewed ? Color.green : .secondary)
                .accessibilityLabel(viewed ? "Viewed" : "Not viewed")
            if let url = lesson.url, url.scheme == "https" {
                Button(lesson.title) { openURL(url) }
                    .buttonStyle(.plain)
                    .help(viewed ? "Viewed. Open again" : "View")
            } else {
                Text(lesson.title)
            }
            Spacer(minLength: 0)
        }
        .font(.caption)
        .lineLimit(1)
    }

    private func card(_ progress: CourseProgress) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(progress.course).font(.callout.weight(.semibold)).lineLimit(2)
            if let fraction = progress.fraction {
                ProgressView(value: fraction)
                    .accessibilityLabel("Completed this week")
                Text("\(Int((fraction * 100).rounded()))% this week · \(progress.done) of \(progress.total) done")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("Nothing due this week").font(.caption).foregroundStyle(.secondary)
            }
            if let next = progress.next {
                Text("Next: \(next.title) · \(next.due.formatted(date: .abbreviated, time: .omitted))")
                    .font(.caption)
                    .lineLimit(2)
                HStack {
                    if let url = next.url, url.scheme == "https" {
                        Button("Open Next") { openURL(url) }
                    }
                    Button("Start Sprint") { controller.startSprint(on: next) }
                }
                .controlSize(.small)
            }
            Button("Practice Exam", systemImage: "doc.richtext") {
                controller.assistant.openGenerator(subject: progress.course, topic: progress.next?.title ?? "")
            }
            .controlSize(.small)
            .help("Generate an HTML practice exam for this subject")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.primary.opacity(0.06), in: .rect(cornerRadius: 16, style: .continuous))
    }
}
#endif
