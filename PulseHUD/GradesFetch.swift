#if os(macOS)
import Foundation

extension GradesStore {
    /// Reads the student's own graded submissions from Canvas. Read-only.
    static func canvasFetch(send: @escaping CanvasManager.Send = CanvasManager.network) -> Fetch {
        { base, token in
            do {
                let courses: [CanvasCourse] = try await CanvasManager.pages("api/v1/courses?per_page=50", base: base, token: token, send: send)
                var result: [GradeEntry] = []
                var scales: [String: GradeBoundaries] = [:]
                var answered = false
                for course in courses where course.name != nil && !CourseFilter.isOrientation(course.name, code: course.course_code) {
                    let path = "api/v1/courses/\(course.id)/students/submissions?student_ids[]=self&include[]=assignment&per_page=50"
                    // A closed course does not hide the others.
                    guard let submissions: [CanvasSubmission] = try? await CanvasManager.pages(path, base: base, token: token, send: send) else { continue }
                    answered = true
                    result += submissions.compactMap { $0.gradeEntry(course: course) }
                    // Where the school publishes a 1 to 7 scale for the course, use it. Letter scales cannot be mapped.
                    if let standardID = course.grading_standard_id,
                       let standards: [CanvasGradingStandard] = try? await CanvasManager.pages(
                        "api/v1/courses/\(course.id)/grading_standards", base: base, token: token, send: send),
                       let scheme = standards.first(where: { $0.id == standardID })?.grading_scheme,
                       let boundaries = GradeBoundaries.fromCanvasScheme(scheme.compactMap { item in item.value.map { (item.name, $0) } }) {
                        scales[CourseLabel.short(name: course.name ?? "Pamoja", code: course.course_code)] = boundaries
                    }
                }
                if !answered, !courses.isEmpty { throw GradesError.other("Canvas did not return grades. The last saved ones are shown.") }
                return Fetched(entries: result, scales: scales)
            } catch CanvasError.unauthorized {
                throw GradesError.unauthorized
            } catch CanvasError.busy {
                throw GradesError.busy
            }
        }
    }
}

nonisolated struct CanvasGradingStandard: Codable, Sendable {
    struct Step: Codable, Sendable {
        var name: String
        var value: Double?
    }
    var id: Int
    var grading_scheme: [Step]?
}

extension CanvasSubmission {
    /// Nil while nothing has been marked.
    nonisolated func gradeEntry(course: CanvasCourse) -> GradeEntry? {
        guard let name = assignment?.name, score != nil || grade != nil else { return nil }
        return GradeEntry(
            id: "canvas-\(id)",
            course: CourseLabel.short(name: course.name ?? "Pamoja", code: course.course_code),
            title: name,
            score: score,
            possible: assignment?.points_possible,
            grade: grade,
            date: graded_at.flatMap { try? Date($0, strategy: .iso8601) },
            url: assignment?.html_url.flatMap { URL(string: $0) }
        )
    }
}
#endif
