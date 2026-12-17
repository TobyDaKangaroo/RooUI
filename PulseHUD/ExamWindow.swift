#if os(macOS)
import SwiftUI
import WebKit

/// One open exam: the page, the answers once sent, and the grading report.
@Observable
final class ExamSession {
    enum Phase { case taking, grading, graded }

    let exam: PracticeExam
    let html: String
    var phase = Phase.taking
    var result: ExamResult?
    var previous: ExamResult?
    var message: String?
    var isMakingCards = false
    @ObservationIgnored var onGrade: (String) -> Void = { _ in }
    @ObservationIgnored var onMistakes: () -> Void = {}
    @ObservationIgnored weak var webView: WKWebView?

    init(exam: PracticeExam, html: String) {
        self.exam = exam
        self.html = html
    }

    /// The native "Grade Exam" button: asks the page for the answers, then hands them on.
    func gradeNow() {
        webView?.evaluateJavaScript("pulseCollect()") { [weak self] value, _ in
            if let json = value as? String { self?.onGrade(json) }
        }
    }

    /// Lets go of the page so the web content process can end.
    func teardown() {
        guard let webView else { return }
        webView.configuration.userContentController.removeAllScriptMessageHandlers()
        webView.navigationDelegate = nil
        webView.stopLoading()
        webView.loadHTMLString("", baseURL: nil)
        self.webView = nil
        onGrade = { _ in }
        onMistakes = {}
    }
}

/// Keeps the script handler from holding the session alive.
private final class ScriptProxy: NSObject, WKScriptMessageHandler {
    weak var session: ExamSession?

    init(_ session: ExamSession) { self.session = session }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let json = message.body as? String else { return }
        session?.onGrade(json)
    }
}

private struct ExamWebView: NSViewRepresentable {
    let session: ExamSession

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.userContentController.add(ScriptProxy(session), name: "pulse")
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.navigationDelegate = context.coordinator
        session.webView = view
        view.loadHTMLString(session.html, baseURL: nil)
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {}

    static func dismantleNSView(_ view: WKWebView, coordinator: Coordinator) {
        view.configuration.userContentController.removeAllScriptMessageHandlers()
        view.navigationDelegate = nil
        view.stopLoading()
    }

    /// The exam is a closed page: links go nowhere.
    final class Coordinator: NSObject, WKNavigationDelegate {
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
            action.navigationType == .other ? .allow : .cancel
        }
    }
}

struct ExamWindowView: View {
    let session: ExamSession

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                ExamWebView(session: session)
                Divider()
                HStack(spacing: 10) {
                    if session.phase == .grading {
                        ProgressView().controlSize(.small)
                        Text("Grading…").foregroundStyle(.secondary)
                    } else if let message = session.message, session.result == nil {
                        Text(message).foregroundStyle(.orange).font(.callout).lineLimit(2)
                    } else if let previous = session.previous, session.result == nil {
                        Text("Last attempt: \(previous.headline)").foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Grade Exam", systemImage: "checkmark.seal") { session.gradeNow() }
                        .buttonStyle(.borderedProminent)
                        .disabled(session.phase == .grading)
                }
                .padding(12)
            }
            if let result = session.result {
                Divider()
                ExamReport(session: session, result: result)
                    .frame(width: 400)
            }
        }
        .frame(minWidth: 820, minHeight: 560)
    }
}

private struct ExamReport: View {
    let session: ExamSession
    let result: ExamResult

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(result.headline).font(.system(size: 44, weight: .bold, design: .rounded))
                Text("\(result.awarded) of \(result.max) marks").foregroundStyle(.secondary)

                ForEach(result.questions) { item in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Question \(item.number)").font(.headline)
                            Text(item.band)
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 8).padding(.vertical, 2)
                                .background(.tint.opacity(0.25), in: .capsule)
                            Spacer()
                            Text("\(item.awarded)/\(item.max)").monospacedDigit().font(.headline)
                        }
                        if !item.feedback.isEmpty { Text(item.feedback).font(.callout) }
                        if !item.missed.isEmpty {
                            Text("Missed mark-scheme points").font(.caption.weight(.bold)).foregroundStyle(.secondary).padding(.top, 2)
                            ForEach(item.missed, id: \.self) { point in
                                Label(point, systemImage: "minus.circle").font(.callout).foregroundStyle(.orange)
                            }
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.primary.opacity(0.06), in: .rect(cornerRadius: 12))
                }

                let hasMistakes = result.questions.contains { !$0.missed.isEmpty }
                Button {
                    session.onMistakes()
                } label: {
                    HStack {
                        if session.isMakingCards { ProgressView().controlSize(.small) }
                        Text("Generate Flashcards from Mistakes")
                    }
                }
                .disabled(!hasMistakes || session.isMakingCards)
                .buttonStyle(.borderedProminent)
                if let message = session.message { Text(message).font(.callout).foregroundStyle(.secondary) }
            }
            .padding(18)
        }
    }
}

/// Owns an exam's window. Closing it releases the page, the session and the window itself.
@MainActor
final class ExamWindowController: NSObject, NSWindowDelegate {
    private var session: ExamSession?
    private var window: NSWindow?
    var onClose: () -> Void = {}

    init(session: ExamSession) {
        self.session = session
    }

    func show() {
        if window == nil, let session {
            let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 1180, height: 800),
                                  styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
            window.title = "\(session.exam.subject) · \(session.exam.title)"
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.contentView = NSHostingView(rootView: ExamWindowView(session: session))
            window.center()
            self.window = window
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        session?.teardown()
        window?.contentView = nil
        window?.delegate = nil
        window = nil
        session = nil
        onClose()
    }
}
#endif
