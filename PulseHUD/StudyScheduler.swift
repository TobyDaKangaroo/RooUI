#if os(macOS)
import EventKit
import Observation

/// Reads the calendar for busy times and keeps accepted study slots in PulseHUD's own calendar.
@Observable
final class StudyScheduler {
    struct Slot: Codable, Equatable {
        var start: Date
        var minutes: Int
        var eventID: String

        var interval: DateInterval { DateInterval(start: start, duration: TimeInterval(minutes * 60)) }
    }

    enum Access { case unknown, granted, denied }

    static let calendarName = "PulseHUD Study"
    private static let slotsKey = "accepted_study_slots"
    private static let calendarKey = "study_calendar_id"

    private(set) var access = Access.unknown
    private(set) var busy: [DateInterval] = []
    private(set) var accepted: [String: Slot] = [:]
    private(set) var message: String?

    @ObservationIgnored private let store = EKEventStore()
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.slotsKey),
           let saved = try? JSONDecoder().decode([String: Slot].self, from: data) {
            // Past slots are no longer of interest.
            accepted = saved.filter { $0.value.interval.end > .now }
        }
    }

    /// Asks for access if needed, then reads the next two weeks.
    func refresh() async {
        let granted = (try? await store.requestFullAccessToEvents()) ?? false
        access = granted ? .granted : .denied
        guard granted else { return }
        let now = Date.now
        let predicate = store.predicateForEvents(withStart: now, end: now.addingTimeInterval(15 * 24 * 60 * 60), calendars: nil)
        let ours = Set(accepted.values.map(\.eventID))
        busy = store.events(matching: predicate)
            // All-day entries such as birthdays do not block an afternoon.
            .filter { !$0.isAllDay && $0.availability != .free && !ours.contains($0.eventIdentifier) }
            .compactMap { event in
                event.endDate > event.startDate ? DateInterval(start: event.startDate, end: event.endDate) : nil
            }
    }

    func accept(_ interval: DateInterval, for id: String, title: String, location: String) {
        guard access == .granted, let calendar = studyCalendar() else {
            message = message ?? "Allow Calendars in System Settings to save study slots."
            return
        }
        let event = EKEvent(eventStore: store)
        event.title = "Study: \(title)"
        event.startDate = interval.start
        event.endDate = interval.end
        event.location = location
        event.calendar = calendar
        do {
            try store.save(event, span: .thisEvent)
            accepted[id] = Slot(start: interval.start, minutes: Int(interval.duration / 60), eventID: event.eventIdentifier)
            persist()
            message = nil
        } catch {
            message = "Could not save the study slot: \(error.localizedDescription)"
        }
    }

    func remove(_ id: String) {
        guard let slot = accepted.removeValue(forKey: id) else { return }
        if let event = store.event(withIdentifier: slot.eventID) {
            try? store.remove(event, span: .thisEvent)
        }
        persist()
    }

    /// A separate calendar, so study slots never land in a shared or family one.
    private func studyCalendar() -> EKCalendar? {
        if let id = defaults.string(forKey: Self.calendarKey), let existing = store.calendar(withIdentifier: id) {
            return existing
        }
        let calendar = EKCalendar(for: .event, eventStore: store)
        calendar.title = Self.calendarName
        let local = store.sources.first { $0.sourceType == .local }
        for source in [store.defaultCalendarForNewEvents?.source, local].compactMap(\.self) {
            calendar.source = source
            if (try? store.saveCalendar(calendar, commit: true)) != nil {
                defaults.set(calendar.calendarIdentifier, forKey: Self.calendarKey)
                return calendar
            }
        }
        message = "Could not create the \(Self.calendarName) calendar."
        return nil
    }

    private func persist() {
        defaults.set(try? JSONEncoder().encode(accepted), forKey: Self.slotsKey)
    }
}
#endif
