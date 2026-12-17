#if os(macOS)
import SwiftUI
import WebKit

/// A page shown in the in-app lesson browser.
nonisolated struct LessonPage: Equatable, Identifiable, Sendable {
    var title: String
    var url: URL
    /// A ManageBac page: grades on it can be read into the Grades view.
    var isManageBac = false
    var id: URL { url }
}

extension StudyTarget {
    /// The Pamoja item behind this target, if it is one.
    var pamojaEvent: CourseEvent? {
        if case .course(let event) = entry, event.source == .pamoja { return event }
        return nil
    }
}

/// The two ways into a Pamoja task. A task with no separate submission page only offers the lesson.
struct PamojaOpenButtons: View {
    let controller: PanelController
    let title: String
    let url: URL
    /// False when Canvas gives no submission page apart from the lesson itself.
    let hasSubmission: Bool

    @Environment(\.openURL) private var openURL

    var body: some View {
        if hasSubmission {
            Button("Open Submission in Pamoja", systemImage: "arrow.up.right.square") { openURL(url) }
        }
        Button("Open Lesson Content in App", systemImage: "book") { controller.openLesson(title: title, url: url) }
    }
}

/// A button for a Pamoja task: a menu where there are two choices, a single button where there is one.
struct PamojaOpenMenu: View {
    let controller: PanelController
    let event: CourseEvent
    let url: URL
    var label = "Open in Pamoja"

    var body: some View {
        if event.kind == .deadline {
            Menu(label, systemImage: "arrow.up.right.square") {
                PamojaOpenButtons(controller: controller, title: event.title, url: url, hasSubmission: true)
            }
            .menuStyle(.button)
            .fixedSize()
        } else {
            Button("Open Lesson Content in App", systemImage: "book") { controller.openLesson(title: event.title, url: url) }
        }
    }
}

/// Loads pages for the browser and reports what it knows about them.
@Observable
final class LessonWebModel: NSObject, WKNavigationDelegate {
    let webView: WKWebView
    private(set) var title: String
    private(set) var address: String
    private(set) var canGoBack = false
    private(set) var isLoading = true
    private(set) var minutes: Int?
    /// What reading ManageBac grades from this page found.
    private(set) var importStatus: String?
    let page: LessonPage
    @ObservationIgnored var onGrades: (ManageBacScrape.Outcome) -> Void = { _ in }
    @ObservationIgnored var onWords: (URL, Int) -> Void = { _, _ in }
    @ObservationIgnored private var watcher: NSKeyValueObservation?

    init(page: LessonPage) {
        // The default store keeps the Pamoja sign-in between visits.
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        if page.isManageBac {
            // Charts draw late and the term dropdown redraws them, so the page says when it changes.
            configuration.userContentController.addUserScript(WKUserScript(source: ManageBacScrape.watcher, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        }
        webView = WKWebView(frame: .zero, configuration: configuration)
        self.page = page
        title = page.title
        address = page.url.absoluteString
        super.init()
        if page.isManageBac {
            webView.configuration.userContentController.add(ScriptProxy(owner: self), name: "pulsehudGrades")
        }
        webView.navigationDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        watcher = webView.observe(\.canGoBack) { [weak self] view, _ in
            MainActor.assumeIsolated { self?.canGoBack = view.canGoBack }
        }
        webView.load(URLRequest(url: page.url))
    }

    /// The page said its content changed, which may be a finished chart or a new term.
    fileprivate func pageChanged() {
        guard page.isManageBac, !isCrawling, webView.url?.host() == page.url.host() else { return }
        importGrades()
    }

    /// Reads the grade tables on the page now showing.
    func importGrades(isFinalTry: Bool = false) {
        webView.evaluateJavaScript(ManageBacScrape.script) { [weak self] result, _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                guard let json = result as? String, let page = try? JSONDecoder().decode(ManageBacPage.self, from: Data(json.utf8)) else {
                    self.importStatus = "This page could not be read."
                    return
                }
                let outcome = ManageBacScrape.interpret(page)
                switch outcome {
                case .loginNeeded:
                    self.importStatus = "Sign in to continue"
                    self.isCrawling = false
                case .noRows:
                    let isClass = self.webView.url?.path().hasPrefix("/student/classes/") == true
                    self.importStatus = isClass ? (isFinalTry || self.isManualImport ? "No tasks found" : "Looking for tasks…") : "Open a class > Tasks tab"
                case .entries(let entries):
                    self.foundGrades = true
                    self.importStatus = "\(entries.count) tasks read"
                }
                // Reading again must not rewrite what is saved, nor repeat a message. An empty page is
                // reported when asked for, or once the retries have run out.
                let signature = "\(outcome)"
                if case .noRows = outcome, !self.isManualImport, !isFinalTry { return }
                // While reading every class, a class with nothing on it is skipped without a message.
                if case .noRows = outcome, self.isCrawling { return }
                if signature == self.lastSignature, !self.isManualImport { return }
                self.lastSignature = signature
                self.isManualImport = false
                self.onGrades(outcome)
            }
        }
    }

    // MARK: Reading every class

    @ObservationIgnored private var isCrawling = false
    @ObservationIgnored private var crawlQueue: [URL] = []
    @ObservationIgnored private var crawlTotal = 0
    @ObservationIgnored private var crawlOnTasks = false

    /// Follows each class in the ManageBac sidebar to its Tasks tab and reads it, one after another.
    func importAllClasses() {
        guard !isCrawling else { return }
        webView.evaluateJavaScript(ManageBacScrape.classLinksScript) { [weak self] result, _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                guard let json = result as? String, let paths = try? JSONDecoder().decode([String].self, from: Data(json.utf8)) else {
                    self.importStatus = "Could not list your classes"
                    return
                }
                let host = self.page.url.host()
                self.crawlQueue = paths.compactMap { URL(string: $0, relativeTo: self.page.url)?.absoluteURL }.filter { $0.host() == host }
                guard !self.crawlQueue.isEmpty else {
                    self.importStatus = "No classes found here. Open ManageBac's home page first."
                    return
                }
                self.crawlTotal = self.crawlQueue.count
                self.isCrawling = true
                self.retry?.cancel()
                self.crawlNext()
            }
        }
    }

    private func crawlNext() {
        guard isCrawling else { return }
        guard !crawlQueue.isEmpty else {
            isCrawling = false
            importStatus = "All classes read"
            return
        }
        crawlOnTasks = false
        foundGrades = false
        importStatus = "Reading class \(crawlTotal - crawlQueue.count + 1) of \(crawlTotal)…"
        webView.load(URLRequest(url: crawlQueue.removeFirst()))
    }

    /// A class's front page leads to its Tasks tab, which is where the cards are read.
    private func handleCrawlPage() {
        if crawlOnTasks {
            Task { [weak self] in
                for (index, delay) in [1.0, 1.5, 2.5].enumerated() {
                    try? await Task.sleep(for: .seconds(delay))
                    guard let self, isCrawling else { return }
                    importGrades(isFinalTry: index == 2)
                    try? await Task.sleep(for: .seconds(0.6))
                    if foundGrades { break }
                }
                self?.crawlNext()
            }
            return
        }
        webView.evaluateJavaScript(ManageBacScrape.tasksLinkScript) { [weak self] result, _ in
            MainActor.assumeIsolated {
                guard let self, self.isCrawling else { return }
                if let link = (result as? String).flatMap({ URL(string: $0) }), link.host() == self.page.url.host() {
                    self.crawlOnTasks = true
                    self.webView.load(URLRequest(url: link))
                } else {
                    self.crawlNext()
                }
            }
        }
    }

    /// Set by the Import button, so an empty result is reported then.
    @ObservationIgnored var isManualImport = false
    @ObservationIgnored private var foundGrades = false
    @ObservationIgnored private var lastSignature: String?
    @ObservationIgnored private var retry: Task<Void, Never>?

    func goBack() { webView.goBack() }
    func reload() { webView.reload() }
    func stop() {
        retry?.cancel()
        isCrawling = false
        webView.configuration.userContentController.removeScriptMessageHandler(forName: "pulsehudGrades")
        webView.stopLoading()
        webView.navigationDelegate = nil
        watcher = nil
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction) async -> WKNavigationActionPolicy {
        // Only web pages. Mail links and app schemes are not followed.
        navigationAction.request.url?.scheme == "https" ? .allow : .cancel
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        isLoading = true
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        isLoading = false
        if let current = webView.url { address = current.absoluteString }
        if let pageTitle = webView.title, !pageTitle.isEmpty { title = pageTitle }
        if page.isManageBac, webView.url?.host() == page.url.host() {
            // Charts draw after the page has loaded, so look again a few times until something turns up.
            let loaded = webView.url
            if isCrawling {
                handleCrawlPage()
            } else {
                foundGrades = false
                retry?.cancel()
                // Only a class page has anything to wait for.
                let delays = loaded?.path().hasPrefix("/student/classes/") == true ? [0.0, 0.8, 1.6, 3.0, 5.0, 8.0] : [0.5]
                retry = Task { [weak self] in
                    for (index, delay) in delays.enumerated() {
                        try? await Task.sleep(for: .seconds(delay))
                        guard let self, !Task.isCancelled, webView.url == loaded, !foundGrades else { return }
                        importGrades(isFinalTry: index == delays.count - 1)
                    }
                }
            }
        }
        guard let current = webView.url, !current.path().contains("login") else { return }
        let script = "((document.querySelector('#content') || document.body).innerText || '').trim().split(/\\s+/).length"
        webView.evaluateJavaScript(script) { [weak self] result, _ in
            MainActor.assumeIsolated {
                guard let self, let words = result as? Int else { return }
                self.minutes = ReadingEstimate.minutes(words: words)
                if self.minutes != nil { self.onWords(current, words) }
            }
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: any Error) { isLoading = false }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) { isLoading = false }
}

/// Holds the model weakly, so the web view's message handler does not keep it alive.
private final class ScriptProxy: NSObject, WKScriptMessageHandler {
    weak var owner: LessonWebModel?
    init(owner: LessonWebModel) { self.owner = owner }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        MainActor.assumeIsolated { owner?.pageChanged() }
    }
}

private struct LessonWebView: NSViewRepresentable {
    let model: LessonWebModel

    func makeNSView(context: Context) -> WKWebView { model.webView }
    func updateNSView(_ view: WKWebView, context: Context) {}
}

/// A compact in-app browser over the HUD, for lesson pages.
struct LessonBrowserView: View {
    let controller: PanelController
    let page: LessonPage

    @State private var model: LessonWebModel

    init(controller: PanelController, page: LessonPage) {
        self.controller = controller
        self.page = page
        _model = State(initialValue: LessonWebModel(page: page))
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                bar("chevron.left", "Back") { model.goBack() }.disabled(!model.canGoBack)
                bar("arrow.clockwise", "Reload") { model.reload() }
                VStack(alignment: .leading, spacing: 1) {
                    Text(model.title).font(.headline).lineLimit(1)
                    Text(model.address).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                }
                Spacer(minLength: 8)
                if model.isLoading { ProgressView().controlSize(.small) }
                if page.isManageBac {
                    if let status = model.importStatus { Text(status).font(.caption).foregroundStyle(.secondary).lineLimit(1) }
                    Button("Import Grades", systemImage: "square.and.arrow.down") {
                        model.isManualImport = true
                        model.importGrades()
                    }
                    .controlSize(.small)
                    .help("Read the tasks on this class's Tasks page into PulseHUD")
                    Button("All Classes", systemImage: "rectangle.stack") { model.importAllClasses() }
                        .controlSize(.small)
                        .help("Follow each class in your ManageBac sidebar to its Tasks tab and read it")
                }
                if let minutes = model.minutes { Pill(ReadingEstimate.label(minutes: minutes), color: .teal) }
                bar("safari", "Open in browser") {
                    if let url = URL(string: model.address) { NSWorkspace.shared.open(url) }
                }
                Button("Close", systemImage: "xmark") { controller.lessonPage = nil }
                    .labelStyle(.titleAndIcon)
                    .controlSize(.small)
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            Divider()
            LessonWebView(model: model)
        }
        .background(Color(nsColor: .windowBackgroundColor), in: .rect(cornerRadius: 22, style: .continuous))
        .clipShape(.rect(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.white.opacity(0.3), lineWidth: 1))
        .shadow(color: .black.opacity(0.35), radius: 30, y: 12)
        .onAppear {
            model.onWords = { url, words in controller.recordReading(url: url, words: words) }
            model.onGrades = { controller.grades.importManageBac($0) }
        }
        .onDisappear { model.stop() }
    }

    private func bar(_ symbol: String, _ help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.callout.weight(.semibold)).frame(width: 26, height: 26).contentShape(.rect)
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
    }
}
#endif
