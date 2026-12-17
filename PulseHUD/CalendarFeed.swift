#if os(macOS)
import Foundation
import Observation

/// Syncs one private school calendar feed and tracks what has been finished.
///
/// The feed address works like a password, so it is never logged or shown once saved.
@Observable
final class CalendarFeed {
    enum Problem: LocalizedError {
        case address, response(Int), notCalendar

        var errorDescription: String? {
            switch self {
            case .address: "Paste a link that starts with webcal:// or https://."
            case .response(let code): "The server answered with error \(code). Check the link."
            case .notCalendar: "That link did not return a calendar."
            }
        }
    }

    let source: FeedSource
    /// Longer while saving power.
    @ObservationIgnored var syncInterval = Duration.seconds(20 * 60)
    private var urlKey: String { "\(source.rawValue)_ical_url" }
    private var completedKey: String { "\(source.rawValue)_completed_uids" }
    private var splitKey: String { "\(source.rawValue)_split_uids" }
    private var subTaskKey: String { "\(source.rawValue)_subtask_ids" }

    private(set) var events: [CourseEvent] = []
    private(set) var lastSynced: Date?
    private(set) var isSyncing = false
    private(set) var message: String?
    private(set) var savedAddress: String
    private(set) var completedIDs: Set<String>
    /// Deadlines already broken into reminders.
    private(set) var splitIDs: Set<String>
    /// The reminders each of those became, for weekly progress.
    private(set) var subTasks: [String: [String]]

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let fetch: (URL) async throws -> Data
    @ObservationIgnored private var syncLoop: Task<Void, Never>?
    /// Asked before each background sync. "Sync Now" always works.
    @ObservationIgnored var mayAutoSync: () -> Bool = { true }

    init(source: FeedSource = .managebac, defaults: UserDefaults = .standard, fetch: @escaping (URL) async throws -> Data = CalendarFeed.download) {
        self.source = source
        self.defaults = defaults
        self.fetch = fetch
        savedAddress = defaults.string(forKey: "\(source.rawValue)_ical_url") ?? ""
        completedIDs = Set(defaults.stringArray(forKey: "\(source.rawValue)_completed_uids") ?? [])
        splitIDs = Set(defaults.stringArray(forKey: "\(source.rawValue)_split_uids") ?? [])
        subTasks = defaults.dictionary(forKey: "\(source.rawValue)_subtask_ids") as? [String: [String]] ?? [:]
    }

    var isConnected: Bool { !savedAddress.isEmpty }
    var host: String? { Self.feedURL(savedAddress)?.host() }

    /// Uncompleted assessments and deadlines.
    var active: [CourseEvent] {
        // Older entries of this week only count towards progress.
        let calendar = Calendar.current
        let cutoff = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: .now)) ?? .now
        return events.filter { $0.kind == .deadline && !completedIDs.contains($0.id) && $0.due >= cutoff }
    }

    var completed: [CourseEvent] {
        events.filter { $0.kind == .deadline && completedIDs.contains($0.id) }
    }

    /// Active deadlines still ahead within the given number of days.
    func dueSoon(days: Int, now: Date = .now) -> [CourseEvent] {
        let limit = now.addingTimeInterval(Double(days) * 24 * 60 * 60)
        return active.filter { $0.deadline() >= now && $0.due <= limit }
    }


    func setCompleted(_ event: CourseEvent, _ isDone: Bool) {
        if isDone {
            completedIDs.insert(event.id)
        } else {
            completedIDs.remove(event.id)
        }
        defaults.set(completedIDs.sorted(), forKey: completedKey)
    }

    func markSplit(_ event: CourseEvent, reminders: [String] = []) {
        splitIDs.insert(event.id)
        subTasks[event.id] = reminders
        defaults.set(splitIDs.sorted(), forKey: splitKey)
        defaults.set(subTasks, forKey: subTaskKey)
    }

    /// Syncs now and then periodically, for as long as the app runs.
    func start() {
        syncLoop?.cancel()
        syncLoop = Task { [weak self] in
            while !Task.isCancelled {
                if self?.mayAutoSync() == true { await self?.sync() }
                try? await Task.sleep(for: self?.syncInterval ?? .seconds(20 * 60))
            }
        }
    }

    func sync() async {
        guard isConnected, !isSyncing else { return }
        await load(savedAddress)
    }

    /// Tests a new link, and keeps it only if it returns a calendar.
    func connect(_ address: String) async {
        let address = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !isSyncing else { return }
        if await load(address) {
            savedAddress = address
            defaults.set(address, forKey: urlKey)
        }
    }

    func disconnect() {
        savedAddress = ""
        defaults.removeObject(forKey: urlKey)
        events = []
        lastSynced = nil
        message = nil
    }

    @discardableResult
    private func load(_ address: String) async -> Bool {
        let previous = savedAddress
        isSyncing = true
        defer { isSyncing = false }
        do {
            guard let url = Self.feedURL(address) else { throw Problem.address }
            let data = try await fetch(url)
            // Disconnected while waiting.
            guard savedAddress == previous else { return false }
            guard data.range(of: Data("BEGIN:VCALENDAR".utf8)) != nil else { throw Problem.notCalendar }
            events = CourseEvent.upcoming(ICalParser.parse(data), now: .now, source: source)
            lastSynced = .now
            message = nil
            return true
        } catch {
            message = error.localizedDescription
            return false
        }
    }

    /// `webcal://` is the same feed over `https://`. Plain `http` would expose the private link.
    static func feedURL(_ address: String) -> URL? {
        guard var components = URLComponents(string: address.trimmingCharacters(in: .whitespacesAndNewlines)),
              let scheme = components.scheme?.lowercased(), ["webcal", "webcals", "https"].contains(scheme),
              components.host?.isEmpty == false else { return nil }
        components.scheme = "https"
        return components.url
    }

    private static func download(_ url: URL) async throws -> Data {
        // Ephemeral, so the private feed is never cached to disk.
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: URLRequest(url: url, timeoutInterval: 30))
        if let code = (response as? HTTPURLResponse)?.statusCode, code != 200 {
            throw Problem.response(code)
        }
        return data
    }
}
#endif
