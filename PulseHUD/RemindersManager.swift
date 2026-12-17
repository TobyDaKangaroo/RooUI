#if os(macOS)
import EventKit
import Observation

@Observable
final class RemindersManager {
    enum Access { case unknown, granted, denied }

    private(set) var access = Access.unknown
    private(set) var items: [ReminderItem] = []
    /// Ticked off today, for those who like to see what they finished.
    private(set) var completedToday: [ReminderItem] = []
    /// True once the first fetch has finished, so an empty list really is empty.
    private(set) var hasLoaded = false
    private(set) var message: String?
    /// Personal lists only; family, shared-account and subscribed lists never appear.
    private(set) var lists: [ReminderList] = []
    private(set) var selectedListIDs: Set<String> = []

    @ObservationIgnored private let store = EKEventStore()

    /// Loads reminders and follows changes until the surrounding task is cancelled.
    func run() async {
        let granted = (try? await store.requestFullAccessToReminders()) ?? false
        access = granted ? .granted : .denied
        guard granted else { return }

        // Subscribe before the first load so no change slips between them.
        let changes = NotificationCenter.default.notifications(named: .EKEventStoreChanged).map { _ in () }
        await reload()
        for await _ in changes {
            await reload()
        }
    }

    /// Asks for access now, for the setup wizard's button.
    func requestAccess() async -> Bool {
        let granted = (try? await store.requestFullAccessToReminders()) ?? false
        access = granted ? .granted : .denied
        return granted
    }

    /// Adds a reminder to the default list. Returns false if it could not be saved.
    func add(_ title: String) async -> Bool {
        await add(title, due: nil, hasTime: false)
    }

    /// With a date, the reminder is due that day, or at that time when `hasTime` is set.
    func add(_ title: String, due: Date?, hasTime: Bool) async -> Bool {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return false }
        guard (try? await store.requestFullAccessToReminders()) == true else {
            message = "Allow Reminders in System Settings > Privacy & Security."
            return false
        }
        guard let calendar = primaryList() else {
            message = "Tick a personal list in the Reminders filter first."
            return false
        }

        let reminder = EKReminder(eventStore: store)
        reminder.title = title
        reminder.calendar = calendar
        if let due {
            reminder.dueDateComponents = Calendar.current.dateComponents(
                hasTime ? [.year, .month, .day, .hour, .minute] : [.year, .month, .day], from: due
            )
            if hasTime { reminder.addAlarm(EKAlarm(absoluteDate: due)) }
        }
        do {
            try store.save(reminder, commit: true)
        } catch {
            message = "Could not save the reminder: \(error.localizedDescription)"
            return false
        }
        message = nil
        await reload()
        return true
    }

    /// How many of these reminders are ticked off.
    func completedCount(of ids: [String]) -> Int {
        // Reading `items` makes views refresh when reminders change.
        _ = items
        return ids.count { (store.calendarItem(withIdentifier: $0) as? EKReminder)?.isCompleted == true }
    }

    /// Adds several dated reminders in one go. Returns their IDs, or nil if none could be saved.
    func add(_ plan: [(title: String, due: Date)], notes: String?) async -> [String]? {
        guard (try? await store.requestFullAccessToReminders()) == true else {
            message = "Allow Reminders in System Settings > Privacy & Security."
            return nil
        }
        guard let calendar = primaryList() else {
            message = "Tick a personal list in the Reminders filter first."
            return nil
        }
        var ids: [String] = []
        do {
            for step in plan {
                let reminder = EKReminder(eventStore: store)
                reminder.title = step.title
                reminder.notes = notes
                reminder.calendar = calendar
                reminder.dueDateComponents = Calendar.current.dateComponents([.year, .month, .day], from: step.due)
                try store.save(reminder, commit: false)
                ids.append(reminder.calendarItemIdentifier)
            }
            try store.commit()
        } catch {
            store.reset()
            message = "Could not save the reminders: \(error.localizedDescription)"
            return nil
        }
        message = nil
        await reload()
        return ids
    }

    func complete(_ item: ReminderItem) {
        guard let reminder = store.calendarItem(withIdentifier: item.id) as? EKReminder else { return }
        reminder.isCompleted = true
        do {
            try store.save(reminder, commit: true)
            items.removeAll { $0.id == item.id }
            message = nil
        } catch {
            reminder.isCompleted = false
            message = "Could not complete the reminder: \(error.localizedDescription)"
        }
    }

    func setList(_ id: String, isIncluded: Bool) {
        var selection = selectedListIDs
        if isIncluded {
            selection.insert(id)
        } else {
            selection.remove(id)
        }
        UserDefaults.standard.set(selection.sorted(), forKey: ReminderListFilter.selectedKey)
        UserDefaults.standard.set(lists.map(\.id), forKey: ReminderListFilter.knownKey)
        Task { await reload() }
    }

    private func personalCalendars() -> [EKCalendar] {
        store.calendars(for: .reminder).filter {
            ReminderListFilter.isPersonal(
                title: $0.title,
                isSubscribed: $0.isSubscribed || $0.type == .subscription || $0.type == .birthday,
                isImmutable: $0.isImmutable,
                isDelegate: $0.source?.isDelegate == true
            )
        }
    }

    private func selection(of calendars: [EKCalendar]) -> Set<String> {
        ReminderListFilter.selection(
            personal: calendars.map(\.calendarIdentifier),
            stored: UserDefaults.standard.stringArray(forKey: ReminderListFilter.selectedKey),
            known: UserDefaults.standard.stringArray(forKey: ReminderListFilter.knownKey) ?? []
        )
    }

    /// Where new reminders go: the default list if it is a ticked personal one,
    /// otherwise the first ticked list. Never a family list.
    private func primaryList() -> EKCalendar? {
        let personal = personalCalendars()
        let selected = selection(of: personal)
        let usable = personal.filter { selected.contains($0.calendarIdentifier) && $0.allowsContentModifications }
        let preferred = store.defaultCalendarForNewReminders()?.calendarIdentifier
        return usable.first { $0.calendarIdentifier == preferred } ?? usable.first
    }

    private func reload() async {
        let personal = personalCalendars()
        lists = personal
            .map { ReminderList(id: $0.calendarIdentifier, title: $0.title) }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        selectedListIDs = selection(of: personal)
        let calendars = personal.filter { selectedListIDs.contains($0.calendarIdentifier) }
        // An empty array must not reach EventKit, where it could mean every list.
        guard !calendars.isEmpty else {
            items = []
            completedToday = []
            hasLoaded = true
            return
        }

        let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: calendars)
        items = await withCheckedContinuation { continuation in
            // EventKit calls back on its own queue.
            store.fetchReminders(matching: predicate) { @Sendable reminders in
                continuation.resume(returning: (reminders ?? []).map(Self.item(from:)))
            }
        }
        let done = store.predicateForCompletedReminders(
            withCompletionDateStarting: Calendar.current.startOfDay(for: .now), ending: nil, calendars: calendars
        )
        completedToday = await withCheckedContinuation { continuation in
            store.fetchReminders(matching: done) { @Sendable reminders in
                continuation.resume(returning: (reminders ?? []).map(Self.item(from:)))
            }
        }
        hasLoaded = true
    }

    private nonisolated static func item(from reminder: EKReminder) -> ReminderItem {
        let components = reminder.dueDateComponents
        return ReminderItem(
            id: reminder.calendarItemIdentifier,
            title: reminder.title ?? "Untitled",
            list: reminder.calendar?.title ?? "",
            due: components.flatMap { Calendar.current.date(from: $0) },
            dueHasTime: components?.hour != nil,
            priority: reminder.priority
        )
    }
}
#endif
