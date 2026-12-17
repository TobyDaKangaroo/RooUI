#if os(macOS)
import Foundation

/// One HTML table as the page script reports it.
nonisolated struct RawTable: Codable, Equatable, Sendable {
    var headers: [String]
    var rows: [[String]]
}

/// One task card on a class's Tasks page.
nonisolated struct TaskCard: Codable, Equatable, Sendable {
    /// "Completed" or "Upcoming", from the heading above the card.
    var section: String?
    var title: String
    /// The IB grade shown on the right of the card: "1" to "7", or "N/A".
    var grade: String?
    /// Underneath the grade, such as "25 / 28 pts".
    var points: String?
}

nonisolated struct PageDiagnostics: Codable, Equatable, Sendable {
    var isClassPage = false
    var cards = 0
    var tables = 0
}

nonisolated struct ManageBacPage: Codable, Equatable, Sendable {
    var path: String
    /// The class's name from the page header. Never taken from a task.
    var classTitle: String?
    var hasPassword: Bool
    var tables: [RawTable]
    var taskCards: [TaskCard]? = nil
    var diagnostics: PageDiagnostics? = nil
}

/// Reads grades from ManageBac class Tasks pages the student has opened and signed in to themselves.
///
/// PulseHUD never sees the password: the student signs in inside the web view. Only the marks on the page
/// leave it. The class always comes from the page header, never from a task's title.
nonisolated enum ManageBacScrape {
    enum Outcome: Equatable, Sendable {
        case loginNeeded
        /// Nothing readable. The text says what to do or what the page had.
        case noRows(String)
        case entries([GradeEntry])
    }

    static let homeHint = "Open a class, then its Tasks tab, to import its grades cleanly. Or press Import All Classes."

    /// Runs in the page and answers with JSON text for `ManageBacPage`.
    static let script = """
    (function () {
      const clean = t => (t || '').replace(/\\s+/g, ' ').trim();
      const text = el => clean(el && (el.innerText || el.textContent));
      const path = location.pathname;
      const isClassPage = /^\\/student\\/classes\\/\\d+/.test(path);

      // The class name is in the page header, such as "IB DP Business Management".
      let classTitle = null;
      if (isClassPage) {
        const candidates = ['h1', '.page-title', '[class*="class-name" i]', '[class*="course-name" i]', '[class*="page-header" i] h2', '.breadcrumb li:last-child', '.breadcrumbs li:last-child'];
        for (const sel of candidates) {
          const t = text(document.querySelector(sel));
          if (t && t.length < 90 && !/^(tasks|overview|calendar|assignments|grades|completed|upcoming)$/i.test(t)) { classTitle = t; break; }
        }
        if (!classTitle) classTitle = clean(document.title.replace(/\\s*[|\\-–—]\\s*(ManageBac|Tasks).*$/i, '')) || null;
      }

      const tables = isClassPage ? [...document.querySelectorAll('table')].map(table => ({
        headers: [...table.querySelectorAll('thead th, tr:first-child th')].map(h => text(h)),
        rows: [...table.querySelectorAll('tr')].map(r => [...r.querySelectorAll('td')].map(c => text(c))).filter(r => r.length)
      })).filter(t => t.rows.length).slice(0, 6) : [];

      // Task cards: found from the grade on their right and the "X / Y pts" under it.
      const headings = [...document.querySelectorAll('h1, h2, h3, h4, h5, h6, [class*="heading" i], [class*="title" i], summary, legend')]
        .map(h => ({ el: h, name: (/^\\s*(completed|upcoming)\\b/i.exec(text(h)) || [])[1] }))
        .filter(h => h.name);
      const sectionOf = el => {
        let name = null;
        for (const h of headings) { if (h.el.compareDocumentPosition(el) & Node.DOCUMENT_POSITION_FOLLOWING) name = h.name; }
        return name ? name[0].toUpperCase() + name.slice(1).toLowerCase() : null;
      };
      const pointsRx = /^\\s*(\\S+)\\s*\\/\\s*(\\S+)\\s*pts?\\s*$/i;
      // TOK is graded A to E; every other class 1 to 7.
      const isTok = /\\btok\\b|theory of knowledge/i.test(classTitle || '');
      const gradeRx = isTok ? /^\\s*([A-E]|N\\/A)\\s*$/i : /^\\s*([1-7]|N\\/A)\\s*$/i;
      // The smallest elements that read "X / Y pts", even if the numbers sit in their own spans.
      const everything = [...document.querySelectorAll('body *')];
      const pointsEls = everything.filter(e => pointsRx.test(e.textContent) && ![...e.children].some(c => pointsRx.test(c.textContent)));
      const inPoints = e => pointsEls.some(p => p.contains(e));
      // A grade is a lone 1-7 or N/A, never part of a link (a title), never part of the points text.
      const gradeLeaves = everything.filter(e => e.children.length === 0 && gradeRx.test(e.textContent) && !e.closest('a') && !inPoints(e));
      const seen = new Set();
      const taskCards = [];
      const cardOf = el => {
        let card = el.parentElement;
        for (let i = 0; i < 6 && card; i++, card = card.parentElement) {
          if (card.querySelector('a') && !/^(body|main|html)$/i.test(card.tagName)) return card;
        }
        return null;
      };
      // Only the right-hand side of a card holds its score. The date badge on the left is ignored.
      const isRight = (el, card) => {
        const c = card.getBoundingClientRect(), r = el.getBoundingClientRect();
        if (c.width < 50 || r.width === 0) return true;
        return (r.left + r.width / 2) >= c.left + c.width * 0.55;
      };
      const starts = [...pointsEls, ...gradeLeaves];
      if (isClassPage) starts.forEach(a => {
        const card = cardOf(a);
        if (!card || seen.has(card)) return;
        const pts = pointsEls.filter(x => card.contains(x) && isRight(x, card));
        const grades = gradeLeaves.filter(x => card.contains(x) && isRight(x, card));
        // A container of several cards is skipped.
        if (grades.length > 1 || pts.length > 1) return;
        if (!grades.length && !pts.length) return;
        seen.add(card);
        const title = text(card.querySelector('a')) || text(card.querySelector('h3, h4, h5, strong'));
        if (title) taskCards.push({ section: sectionOf(card), title: title, grade: grades[0] ? clean(grades[0].textContent) : null, points: pts[0] ? clean(pts[0].textContent) : null });
      });

      return JSON.stringify({
        path: path,
        classTitle: classTitle,
        hasPassword: !!document.querySelector('input[type=password]'),
        tables: tables,
        taskCards: taskCards.slice(0, 300),
        diagnostics: { isClassPage: isClassPage, cards: taskCards.length, tables: tables.length }
      });
    })()
    """

    /// Answers with the class links in the page, for reading every class in turn.
    static let classLinksScript = """
    (function () {
      const found = new Map();
      document.querySelectorAll('a[href*="/student/classes/"]').forEach(a => {
        const m = /\\/student\\/classes\\/(\\d+)/.exec(a.getAttribute('href') || '');
        if (m && !found.has(m[1])) found.set(m[1], '/student/classes/' + m[1]);
      });
      return JSON.stringify([...found.values()]);
    })()
    """

    /// Answers with the link to a class page's Tasks tab, or an empty string.
    static let tasksLinkScript = """
    (function () {
      const link = [...document.querySelectorAll('a')].find(a => /^\\s*tasks\\s*$/i.test(a.textContent) && a.getAttribute('href'));
      return link ? link.href : '';
    })()
    """

    /// Injected into ManageBac pages. It tells the app when the page's content changes, such as when the task list
    /// finishes loading or the term dropdown is changed, so the grades can be read again.
    static let watcher = """
    (function () {
      if (window.__pulseGradesWatch || !document.body) return;
      window.__pulseGradesWatch = true;
      let timer;
      const ping = () => { clearTimeout(timer); timer = setTimeout(() => window.webkit.messageHandlers.pulsehudGrades.postMessage('changed'), 900); };
      new MutationObserver(ping).observe(document.body, { childList: true, subtree: true });
      document.addEventListener('change', e => { if (e.target && e.target.tagName === 'SELECT') ping(); }, true);
    })();
    """

    // MARK: Interpreting a page

    static func interpret(_ page: ManageBacPage) -> Outcome {
        let path = page.path.lowercased()
        if page.hasPassword || ["login", "sign_in", "signin", "session", "password"].contains(where: path.contains) { return .loginNeeded }

        guard page.diagnostics?.isClassPage ?? path.hasPrefix("/student/classes/") else { return .noRows(homeHint) }
        guard let course = cleanedClassName(page.classTitle) else {
            return .noRows("This looks like a class page, but its name could not be found in the header.")
        }
        var found = cardEntries(page, course: course)
        if found.isEmpty { found = tableEntries(page, course: course) }
        var seen = Set<String>()
        found = found.filter { seen.insert($0.id).inserted }
        if found.isEmpty {
            return .noRows((page.taskCards ?? []).isEmpty
                ? "No task cards were found on this page. Open the class's Tasks tab and wait for the list to load."
                : "Task cards were found but none could be read.")
        }
        return .entries(found)
    }

    /// The class name as the header gives it, without ManageBac's own wording.
    static func cleanedClassName(_ title: String?) -> String? {
        guard let title else { return nil }
        let name = title.replacing(/(?i)\s*[|\-–—:]\s*(tasks|overview|manage?bac)\s*$/, with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? nil : name
    }

    /// An IB grade, points, both, or neither (which is ungraded).
    static func cardEntries(_ page: ManageBacPage, course: String) -> [GradeEntry] {
        (page.taskCards ?? []).compactMap { card in
            let title = card.title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty, !GradeEntry.isSummary(title) else { return nil }
            var entry = GradeEntry(id: "mb2-\(course)|\(title)", course: course, title: title, isManageBac: true)
            if GradeMath.isTOK(course) {
                if let letter = card.grade?.trimmingCharacters(in: .whitespaces).uppercased(), letter.count == 1, "ABCDE".contains(letter) {
                    entry.letter = letter
                }
            } else if let grade = card.grade.flatMap({ Int($0.trimmingCharacters(in: .whitespaces)) }), (1...7).contains(grade) {
                entry.ibGrade = grade
            }
            if let (score, possible) = points(card.points) {
                entry.score = score
                entry.possible = possible
            } else if let grade = entry.ibGrade {
                // No points shown, so the grade itself is the mark, out of 7.
                entry.score = Double(grade)
                entry.possible = 7
            }
            // N/A, or nothing: ungraded, so it never counts as zero.
            if entry.score == nil, entry.letter == nil { entry.grade = "N/A" }
            return entry
        }
    }

    /// "25 / 28 pts" as 25 and 28. Anything else, such as "– / 28 pts", is not a mark.
    static func points(_ text: String?) -> (Double, Double)? {
        guard let text, let match = text.firstMatch(of: /(\d+(?:[.,]\d+)?)\s*\/\s*(\d+(?:[.,]\d+)?)\s*pts?/.ignoresCase()),
              let score = Double(match.1.replacing(",", with: ".")), let possible = Double(match.2.replacing(",", with: ".")),
              possible > 0 else { return nil }
        return (score, possible)
    }

    static func tableEntries(_ page: ManageBacPage, course: String) -> [GradeEntry] {
        var found: [GradeEntry] = []
        for table in page.tables {
            guard let scoreColumn = table.headers.firstIndex(where: { $0.firstMatch(of: /(?i)score|grade|mark|result|points|%/) != nil }),
                  let titleColumn = table.headers.indices.first(where: {
                      $0 != scoreColumn && table.headers[$0].firstMatch(of: /(?i)task|assess|title|name|assignment/) != nil
                  }) else { continue }
            for row in table.rows where row.indices.contains(scoreColumn) && row.indices.contains(titleColumn) {
                let title = row[titleColumn]
                guard !title.isEmpty, !GradeEntry.isSummary(title) else { continue }
                var entry = GradeEntry(id: "mb2-\(course)|\(title)", course: course, title: title, isManageBac: true)
                let cell = row[scoreColumn]
                if let (score, possible) = points(cell) {
                    entry.score = score
                    entry.possible = possible
                } else if let grade = Int(cell.trimmingCharacters(in: .whitespaces)), (1...7).contains(grade) {
                    entry.ibGrade = grade
                    entry.score = Double(grade)
                    entry.possible = 7
                } else {
                    entry.grade = "N/A"
                }
                found.append(entry)
            }
        }
        return found
    }
}
#endif
