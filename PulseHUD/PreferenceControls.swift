#if os(macOS)
import SwiftUI

/// How tasks and reminders are flagged, ordered and filtered. Used at first launch and in settings.
struct TaskBehaviorControls: View {
    @Bindable var controller: PanelController

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Stepper(value: $controller.preferences.heavyDay, in: TaskPreferences.heavyRange) {
                Text("A heavy day is **\(controller.preferences.heavyDay)** or more tasks")
            }
            Picker("Show first", selection: $controller.preferences.order) {
                ForEach(TaskOrder.allCases) { Text($0.title).tag($0) }
            }
            Picker("Warn me", selection: $controller.warningLeadHours) {
                ForEach(PreWarning.leadChoices, id: \.self) { Text("\($0) hours ahead").tag($0) }
            }
            Toggle("Mix Apple Reminders in with school deadlines", isOn: $controller.preferences.remindersInline)
            Toggle("Hide completed reminders straight away", isOn: $controller.preferences.hidesCompleted)
            Toggle("Tuck away low-priority and undated reminders", isOn: $controller.preferences.tucksLowPriority)
        }
        .toggleStyle(.checkbox)
    }
}

/// When and where study slots are suggested.
struct SchedulingControls: View {
    @Bindable var controller: PanelController

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("Study block", selection: $controller.preferences.blockMinutes) {
                ForEach(TaskPreferences.blockChoices, id: \.self) { Text("\($0) min").tag($0) }
            }
            .pickerStyle(.segmented)
            Toggle("Space out suggestions on heavy days", isOn: $controller.preferences.spreadsHeavyDays)
                .toggleStyle(.checkbox)
            spot("Problem sets and essays", $controller.preferences.deskSpot)
            spot("Online modules", $controller.preferences.onlineSpot)
            spot("Reading and review", $controller.preferences.lightSpot)
        }
    }

    private func spot(_ title: String, _ text: Binding<String>) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            TextField(title, text: text)
                .textFieldStyle(.roundedBorder)
                .labelsHidden()
        }
    }
}

/// Core tracking, HL/SL badges and the exam countdown.
struct IBControls: View {
    @Bindable var controller: PanelController

    @State private var title = ""
    @State private var kind = CoreKind.ee
    @State private var due = Date.now.addingTimeInterval(14 * 24 * 60 * 60)

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle("Track IA, EE and TOK", isOn: $controller.extras.tracksCore)
            Toggle("Show HL / SL badges and subject load", isOn: $controller.extras.showsLevels)
            Toggle("Count down to the next mock, exam or core deadline", isOn: $controller.extras.showsCountdown)

            if controller.extras.tracksCore {
                Text("Your own milestones").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                ForEach(controller.extras.milestones) { milestone in
                    HStack {
                        Pill(milestone.kind.rawValue, color: .pink)
                        Text(milestone.title).strikethrough(milestone.isDone).lineLimit(1)
                        Spacer()
                        Text(milestone.due.formatted(date: .abbreviated, time: .omitted)).font(.caption)
                        Button("Delete", systemImage: "trash") {
                            controller.extras.milestones.removeAll { $0.id == milestone.id }
                        }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.plain)
                    }
                }
                TextField("Milestone, such as EE first draft", text: $title)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(add)
                HStack {
                    Picker("Kind", selection: $kind) {
                        ForEach(CoreKind.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .labelsHidden()
                    .fixedSize()
                    DatePicker("Due", selection: $due, displayedComponents: .date)
                        .labelsHidden()
                    Spacer()
                    Button("Add", action: add)
                        .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .toggleStyle(.checkbox)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func add() {
        let name = title.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        controller.extras.milestones.append(Milestone(title: name, kind: kind, due: due))
        title = ""
    }
}

/// Compact mode, and which widgets the home screen shows.
struct ClutterControls: View {
    @Bindable var controller: PanelController

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("Compact / Minimal Mode", isOn: $controller.extras.isCompact)
            Text("Hides badges, countdowns and home widgets without changing your choices.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Group {
                Toggle("Weather", isOn: $controller.extras.showsWeather)
                Toggle("Advanced weather metrics (QNH hPa, wind kts)", isOn: Binding(
                    get: { controller.extras.showsAdvancedWeather },
                    set: { controller.extras.advancedWeather = $0 }
                ))
                Toggle("Battery and energy", isOn: $controller.extras.showsEnergy)
                Toggle("Music", isOn: $controller.extras.showsMusic)
                Toggle("Bluetooth devices", isOn: $controller.extras.showsBluetooth)
            }
            .disabled(controller.extras.isCompact)
        }
        .toggleStyle(.checkbox)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Switches Pamoja courses on and off. Orientation courses are never listed.
struct CourseToggles: View {
    @Bindable var controller: PanelController

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            let courses = controller.pamojaCourses
            if courses.isEmpty {
                Text("Courses appear once Pamoja is connected.").foregroundStyle(.secondary)
            }
            ForEach(courses, id: \.self) { course in
                Toggle(course, isOn: Binding(
                    get: { !controller.preferences.hiddenCourses.contains(course) },
                    set: { isShown in
                        if isShown {
                            controller.preferences.hiddenCourses.remove(course)
                        } else {
                            controller.preferences.hiddenCourses.insert(course)
                        }
                    }
                ))
                .toggleStyle(.checkbox)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
#endif
