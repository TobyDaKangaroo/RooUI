#if os(macOS)
import Foundation
import Observation

nonisolated enum CanvasError: LocalizedError, Equatable {
    case badAddress
    case unauthorized
    case forbidden
    case busy
    case response(Int)

    var errorDescription: String? {
        switch self {
        case .badAddress: "Enter your Canvas address, such as https://school.instructure.com"
        case .unauthorized: "Canvas rejected the token. It may have expired: create a new one and save it."
        case .forbidden: "Canvas does not allow this token to read your courses."
        case .busy: "Canvas is limiting requests. PulseHUD will try again later."
        case .response(let code): "Canvas answered with error \(code). Check the address."
        }
    }
}

/// Reads courses and modules from Canvas with a personal access token. It never changes anything there.
@Observable
final class CanvasManager {
    typealias Send = @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse)

    private static let baseKey = "canvas_base_url"
    private static let doneKey = "canvas_done_items"
    private static let rejectedKey = "canvas_token_rejected"
    private static let savedAtKey = "canvas_token_saved_at"
    private static let feedbackKey = "canvas_feedback"
    /// How old the data may get before opening the HUD fetches it again.
    nonisolated static let maxAge: TimeInterval = 30 * 60

    private(set) var courses: [CanvasCourseContent] = []
    private(set) var lessons: [Lesson] = []
    private(set) var feedback: [FeedbackItem] = []
    /// When the token in the Keychain was saved.
    private(set) var tokenSavedAt: Date?
    private(set) var isSyncing = false
    private(set) var lastSynced: Date?
    private(set) var message: String?
    private(set) var baseAddress: String
    private(set) var hasToken: Bool
    /// Stops automatic retries until a new token is saved.
    private(set) var tokenRejected: Bool
    /// Items ticked off in PulseHUD. Canvas itself is left unchanged.
    private(set) var doneHere: Set<Int>

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let secret: KeychainSecret
    @ObservationIgnored private let cache: URL?
    @ObservationIgnored private let send: Send
    @ObservationIgnored private var lastAttempt: Date?
    /// Read from the Keychain once, so hourly syncs do not ask it again.
    @ObservationIgnored private var cachedToken: String?

    init(
        defaults: UserDefaults = .standard,
        secret: KeychainSecret = .canvasToken,
        cache: URL? = CanvasManager.defaultCache,
        send: @escaping Send = CanvasManager.network
    ) {
        self.defaults = defaults
        self.secret = secret
        self.cache = cache
        self.send = send
        baseAddress = defaults.string(forKey: Self.baseKey) ?? ""
        cachedToken = secret.read()
        let hasSecret = cachedToken != nil
        hasToken = hasSecret
        // Tokens saved before this was recorded carry their date in the Keychain.
        tokenSavedAt = hasSecret ? defaults.object(forKey: Self.savedAtKey) as? Date ?? secret.savedDate() : nil
        feedback = defaults.data(forKey: Self.feedbackKey).flatMap { try? JSONDecoder().decode([FeedbackItem].self, from: $0) } ?? []
        tokenRejected = defaults.bool(forKey: Self.rejectedKey)
        doneHere = Set(defaults.array(forKey: Self.doneKey) as? [Int] ?? [])
        if tokenRejected {
            message = CanvasError.unauthorized.errorDescription
        }
        if isConfigured, let cache, let data = try? Data(contentsOf: cache),
           let saved = try? JSONDecoder().decode([CanvasCourseContent].self, from: data) {
            courses = saved
            lessons = Lesson.make(from: saved, now: .now)
        }
    }

    var isConfigured: Bool { !baseAddress.isEmpty && hasToken }

    /// Unfinished items of dated weeks, for the coursework stream.
    var openItems: [CourseEvent] {
        let cutoff = Calendar.current.dateInterval(of: .weekOfYear, for: .now)?.start ?? .now
        return lessons
            .filter { $0.viewed != true && !doneHere.contains($0.id) }
            .compactMap { CourseEvent(lesson: $0) }
            .filter { $0.due >= cutoff }
    }

    /// Assignments that Canvas's modules already count as done.
    var completedAssignmentIDs: Set<Int> {
        Set(lessons.filter { $0.type == "Assignment" && ($0.viewed == true || doneHere.contains($0.id)) }.compactMap(\.contentID))
    }

    func markDone(_ event: CourseEvent, _ done: Bool) {
        guard event.id.hasPrefix("module-item-"), let id = Int(event.id.dropFirst("module-item-".count)) else { return }
        if done { doneHere.insert(id) } else { doneHere.remove(id) }
        defaults.set(doneHere.sorted(), forKey: Self.doneKey)
    }

    /// The address as `https://host`, dropping any path pasted along with it.
    static func normalize(_ address: String) -> URL? {
        var text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        if !text.contains("://") { text = "https://" + text }
        guard let parts = URLComponents(string: text), parts.scheme?.lowercased() == "https",
              let host = parts.host, host.contains("."), parts.user == nil else { return nil }
        var base = URLComponents()
        base.scheme = "https"
        base.host = host.lowercased()
        base.port = parts.port
        return base.url
    }

    /// Saves the address and token, then fetches. An empty token keeps the saved one.
    func configure(address: String, token: String) async {
        guard let base = Self.normalize(address) else {
            message = CanvasError.badAddress.errorDescription
            return
        }
        let token = token.trimmingCharacters(in: .whitespacesAndNewlines)
        // A saved token is never sent to a different server.
        if base.absoluteString != baseAddress, token.isEmpty, hasToken {
            message = "Enter the token again to use it with a new address."
            return
        }
        if !token.isEmpty {
            guard secret.save(token) else {
                message = "The token could not be saved in the Keychain."
                return
            }
            cachedToken = token
            hasToken = true
            tokenSavedAt = .now
            defaults.set(tokenSavedAt, forKey: Self.savedAtKey)
            setRejected(false)
        }
        baseAddress = base.absoluteString
        defaults.set(baseAddress, forKey: Self.baseKey)
        lastAttempt = nil
        await sync(force: true)
    }

    func disconnect() {
        secret.delete()
        cachedToken = nil
        defaults.removeObject(forKey: Self.baseKey)
        baseAddress = ""
        hasToken = false
        setRejected(false)
        courses = []
        lessons = []
        feedback = []
        tokenSavedAt = nil
        defaults.removeObject(forKey: Self.savedAtKey)
        defaults.removeObject(forKey: Self.feedbackKey)
        lastSynced = nil
        message = nil
        if let cache { try? FileManager.default.removeItem(at: cache) }
    }

    /// Fetches if the data is old. Failures wait out the same interval, so nothing is retried in a loop.
    func syncIfStale(maxAge: TimeInterval = CanvasManager.maxAge) async {
        if let lastAttempt, Date.now.timeIntervalSince(lastAttempt) < maxAge { return }
        await sync()
    }

    func sync(force: Bool = false) async {
        guard isConfigured, !isSyncing, force || !tokenRejected,
              let base = URL(string: baseAddress) else { return }
        isSyncing = true
        lastAttempt = .now
        defer { isSyncing = false }
        // The Keychain can block, so it is read off the main thread.
        guard let token = await accessToken() else { return }
        do {
            let (fetched, listed) = try await Self.fetch(base: base, token: token, send: send)
            // Disconnected or changed while waiting.
            guard base.absoluteString == baseAddress, hasToken else { return }
            courses = fetched
            lessons = Lesson.make(from: fetched, now: .now)
            lastSynced = .now
            message = nil
            setRejected(false)
            let marks = await Self.fetchFeedback(listed, base: base, token: token, send: send)
            guard base.absoluteString == baseAddress, hasToken else { return }
            // A course that failed this time keeps nothing rather than stale marks.
            if let marks {
                feedback = marks
                defaults.set(try? JSONEncoder().encode(marks), forKey: Self.feedbackKey)
            }
            if let cache, let data = try? JSONEncoder().encode(fetched) {
                try? FileManager.default.createDirectory(at: cache.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? data.write(to: cache, options: .atomic)
            }
        } catch {
            if error as? CanvasError == .unauthorized { setRejected(true) }
            message = error.localizedDescription
        }
    }

    /// The token, from memory after the first read.
    func accessToken() async -> String? {
        if let cachedToken { return cachedToken }
        cachedToken = await Self.token(in: secret)
        return cachedToken
    }

    /// For other readers of Canvas that learn the token is refused.
    func tokenWasRejected() {
        setRejected(true)
        message = CanvasError.unauthorized.errorDescription
    }

    private func setRejected(_ rejected: Bool) {
        tokenRejected = rejected
        defaults.set(rejected, forKey: Self.rejectedKey)
    }

    // MARK: Requests

    private static func fetch(base: URL, token: String, send: Send) async throws -> ([CanvasCourseContent], [CanvasCourse]) {
        let courses: [CanvasCourse] = try await pages("api/v1/courses?per_page=50", base: base, token: token, send: send)
        var result: [CanvasCourseContent] = []
        // Courses closed by date come back without a name.
        for course in courses where course.name != nil && !CourseFilter.isOrientation(course.name, code: course.course_code) {
            do {
                var modules: [CanvasModule] = try await pages(
                    "api/v1/courses/\(course.id)/modules?include[]=items&include[]=content_details&per_page=50",
                    base: base, token: token, send: send
                )
                // Canvas leaves items out of large modules.
                for index in modules.indices where modules[index].items == nil || (modules[index].items?.count ?? 0) < (modules[index].items_count ?? 0) {
                    modules[index].items = try await pages(
                        "api/v1/courses/\(course.id)/modules/\(modules[index].id)/items?include[]=content_details&per_page=50",
                        base: base, token: token, send: send
                    )
                }
                if !modules.isEmpty {
                    result.append(CanvasCourseContent(course: course, modules: modules))
                }
            } catch CanvasError.forbidden, CanvasError.response(404) {
                // One closed course does not stop the others.
                continue
            }
        }
        return (result, courses.filter { $0.name != nil && !CourseFilter.isOrientation($0.name, code: $0.course_code) })
    }

    /// Recent marks and comments. Nil if Canvas could not be asked at all, so old ones are kept.
    private static func fetchFeedback(_ courses: [CanvasCourse], base: URL, token: String, send: Send) async -> [FeedbackItem]? {
        var items: [FeedbackItem] = []
        var answered = courses.isEmpty
        for course in courses {
            let path = "api/v1/courses/\(course.id)/students/submissions?student_ids[]=self&include[]=submission_comments&include[]=assignment&per_page=50"
            // One closed course does not hide the others' feedback.
            guard let submissions: [CanvasSubmission] = try? await pages(path, base: base, token: token, send: send) else { continue }
            answered = true
            items += submissions.compactMap { $0.feedback(course: course) }
        }
        return answered ? FeedbackItem.newest(items) : nil
    }

    /// Follows Canvas's `Link` header, but only on the same server.
    nonisolated static func pages<T: Decodable & Sendable>(_ path: String, base: URL, token: String, send: Send) async throws -> [T] {
        guard var url = URL(string: path, relativeTo: base)?.absoluteURL else { throw CanvasError.badAddress }
        var all: [T] = []
        for _ in 0..<20 {
            var request = URLRequest(url: url)
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            request.timeoutInterval = 30
            let (data, response) = try await send(request)
            switch response.statusCode {
            case 200: break
            case 401: throw CanvasError.unauthorized
            case 403:
                throw String(decoding: data, as: UTF8.self).contains("Rate Limit") ? CanvasError.busy : .forbidden
            case 429: throw CanvasError.busy
            default: throw CanvasError.response(response.statusCode)
            }
            all += try await decode(data)
            guard let next = nextPage(response.value(forHTTPHeaderField: "Link")),
                  next.scheme == "https", next.host() == base.host(), next.port == base.port else { break }
            url = next
        }
        return all
    }

    @concurrent private nonisolated static func decode<T: Decodable & Sendable>(_ data: Data) async throws -> [T] {
        try JSONDecoder().decode([T].self, from: data)
    }

    @concurrent private nonisolated static func token(in secret: KeychainSecret) async -> String? {
        secret.read()
    }

    nonisolated static func nextPage(_ header: String?) -> URL? {
        guard let header else { return nil }
        for part in header.split(separator: ",") where part.contains("rel=\"next\"") {
            if let start = part.firstIndex(of: "<"), let end = part.firstIndex(of: ">"), start < end {
                return URL(string: String(part[part.index(after: start)..<end]))
            }
        }
        return nil
    }

    static var defaultCache: URL? {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appending(path: "PulseHUD/canvas-modules.json")
    }

    static let network: Send = { request in
        let (data, response) = try await URLSession.shared.data(for: request, delegate: SameServerOnly())
        guard let response = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return (data, response)
    }
}

/// Refuses redirects elsewhere, so the token stays with the Canvas server.
private nonisolated final class SameServerOnly: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        let origin = task.originalRequest?.url
        completionHandler(request.url?.host() == origin?.host() && request.url?.scheme == "https" ? request : nil)
    }
}
#endif
