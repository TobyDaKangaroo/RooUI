#if os(macOS)
import Foundation
import Observation

/// A school's web calendar (.ics link), listed in the School view. Read-only.
///
/// The link works like a password, so it lives in the Keychain and is never shown once saved.
@Observable
final class SchoolCalendar {
    static let secret = KeychainSecret(service: (Bundle.main.bundleIdentifier ?? "PulseHUD") + ".schoolcalendar", account: "link")
    /// Old data is refreshed when the School view opens.
    nonisolated static let maxAge: TimeInterval = 30 * 60

    private(set) var events: [ICalEvent] = []
    private(set) var lastSynced: Date?
    private(set) var isSyncing = false
    private(set) var message: String?
    private(set) var isConnected: Bool
    private(set) var host: String?

    @ObservationIgnored private var link: String?
    @ObservationIgnored private let fetch: (URL) async throws -> Data

    init(fetch: @escaping (URL) async throws -> Data = CalendarFeed.download) {
        self.fetch = fetch
        link = Self.secret.read()
        isConnected = link != nil
        host = link.flatMap(CalendarFeed.feedURL)?.host()
    }

    /// The next few weeks, soonest first.
    func upcoming(now: Date = .now, limit: Int = 12) -> [ICalEvent] {
        let today = Calendar.current.startOfDay(for: now)
        return Array(events.filter { ($0.end ?? $0.start) >= today }.sorted { $0.start < $1.start }.prefix(limit))
    }

    func connect(_ address: String) async {
        guard CalendarFeed.feedURL(address) != nil else {
            message = CalendarFeed.Problem.address.errorDescription
            return
        }
        guard Self.secret.save(address.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            message = "The link could not be saved in the Keychain."
            return
        }
        link = Self.secret.read()
        isConnected = true
        host = link.flatMap(CalendarFeed.feedURL)?.host()
        await sync()
    }

    func disconnect() {
        Self.secret.delete()
        link = nil
        isConnected = false
        host = nil
        events = []
        lastSynced = nil
        message = nil
    }

    func syncIfStale() async {
        if let lastSynced, Date.now.timeIntervalSince(lastSynced) < Self.maxAge { return }
        await sync()
    }

    func sync() async {
        guard !isSyncing, let link, let url = CalendarFeed.feedURL(link) else { return }
        isSyncing = true
        defer { isSyncing = false }
        do {
            let data = try await fetch(url)
            let parsed = ICalParser.parse(data)
            guard !parsed.isEmpty || String(decoding: data.prefix(40), as: UTF8.self).contains("BEGIN:VCALENDAR") else {
                throw CalendarFeed.Problem.notCalendar
            }
            events = parsed
            lastSynced = .now
            message = nil
        } catch {
            // The list from the last good sync stays.
            message = (error as? LocalizedError)?.errorDescription ?? "The calendar could not be loaded."
        }
    }
}
#endif
