#if os(macOS)
import Carbon
import SwiftUI

@Observable
final class PanelController {
    private(set) var isVisible = false { didSet { applyPace() } }
    /// Whether Option + Space was registered, so the HUD can say so.
    var isHotKeyActive = false
    /// Space taken by the menu bar and Dock, which the overlay extends behind.
    private(set) var screenInsets = EdgeInsets()

    @ObservationIgnored private var panel: HUDPanel?
    @ObservationIgnored private var previousApp: NSRunningApplication?

    var isStudyMode = false
    var isSettingsOpen = false
    var hudMode = HUDMode(rawValue: UserDefaults.standard.string(forKey: "hudMode") ?? "") ?? .home {
        didSet { UserDefaults.standard.set(hudMode.rawValue, forKey: "hudMode") }
    }
    let schoolCalendar = SchoolCalendar()
    /// The page open in the in-app lesson browser.
    var lessonPage: LessonPage?
    /// Reading minutes learned from lesson pages the student opened, by address.
    private(set) var readingMinutes = UserDefaults.standard.dictionary(forKey: "readingMinutes") as? [String: Int] ?? [:]
    var isSetupOpen = false
    /// True until the first-launch setup has been finished or skipped.
    var isOnboarding: Bool { FirstLaunch.isNeeded() }
    var preferences = TaskPreferences.load() {
        didSet { preferences.save() }
    }
    var extras = ExtraPreferences.load() {
        didSet { extras.save() }
    }

    func runFirstTimeSetup() {
        // The HUD gives way to the setup at once, because the root view watches this setting.
        isSettingsOpen = false
        isSetupOpen = false
        isStudyMode = false
        isPlannerOpen = false
        UserDefaults.standard.set(false, forKey: FirstLaunch.key)
    }
    var isPlannerOpen = false
    var weeksAhead = min(max(UserDefaults.standard.integer(forKey: Horizon.key), Horizon.range.lowerBound), Horizon.range.upperBound) {
        didSet { UserDefaults.standard.set(weeksAhead, forKey: Horizon.key) }
    }
    var warningLeadHours = UserDefaults.standard.object(forKey: PreWarning.leadKey) as? Int ?? 48 {
        didSet { UserDefaults.standard.set(warningLeadHours, forKey: PreWarning.leadKey) }
    }
    /// Places the user chose instead of the suggestion, by task.
    private var spots = UserDefaults.standard.dictionary(forKey: StudySpot.key) as? [String: String] ?? [:] {
        didSet { UserDefaults.standard.set(spots, forKey: StudySpot.key) }
    }
    /// Set by the HUD from the battery saver setting and the power source.
    @ObservationIgnored var isSavingPower = false { didSet { applyPace() } }
    var keepsDisplayAwake = UserDefaults.standard.object(forKey: "keepDisplayAwake") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(keepsDisplayAwake, forKey: "keepDisplayAwake")
            updateDisplayAwake()
        }
    }
    /// The deadline the current study sprint is for. Finishing it clears the pill.
    var focusTargetID = UserDefaults.standard.string(forKey: "focusTargetID") {
        didSet { UserDefaults.standard.set(focusTargetID, forKey: "focusTargetID") }
    }
    /// Bumped by ⌘P to move the cursor to the Brain Parking Lot.
    private(set) var parkingLotRequest = 0
    /// How much Study Mode darkens what is behind it.
    var focusDim = 0.25
    /// Dims the surroundings during a focus sprint until turned off.
    var isFocusDimOn = true
    var showsFocusDim: Bool {
        isFocusDimOn && isStudyMode && pomodoro.isRunning && pomodoro.phase == .focus
    }
    var plannerTab = PlannerTab.plan
    var feedbackNotes = FeedbackItem.loadNotes() {
        didSet { FeedbackItem.saveNotes(feedbackNotes) }
    }
    var teacherFeedback: [FeedbackItem] {
        FeedbackItem.newest((extras.pamoja ? canvas.feedback : []) + feedbackNotes)
    }
    /// What existed when the sprint began, for the break's catch-up.
    private var knownWork: Set<String>?
    private var knownFeedback: Set<String> = []
    private var dismissedCards: Set<String> = []
    private var tokenDismissedOn = UserDefaults.standard.object(forKey: "tokenWarningDismissed") as? Date

    var tokenWarning: String? {
        guard extras.pamoja, canvas.hasToken,
              tokenDismissedOn.map({ !Calendar.current.isDateInToday($0) }) ?? true else { return nil }
        return TokenExpiry.warning(savedAt: canvas.tokenSavedAt, rejected: canvas.tokenRejected, now: .now)
    }

    func dismissTokenWarning() {
        tokenDismissedOn = .now
        UserDefaults.standard.set(tokenDismissedOn, forKey: "tokenWarningDismissed")
    }

    var isSyncPaused: Bool {
        extras.shouldPauseSync(
            onBattery: power.isOnBattery, percent: power.status.batteryPercent, lowPower: power.isLowPowerMode
        )
    }

    private func markBaseline() {
        knownWork = Set(coursework.map(\.planID))
        knownFeedback = Set(canvas.feedback.map(\.id))
        dismissedCards = []
    }

    func dismissCard(_ id: String) {
        dismissedCards.insert(id)
    }

    /// Makes a reminder from feedback or a catch-up card, and can start revising it.
    func followUp(_ title: String, startingSprint: Bool) async -> Bool {
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: .now) ?? .now
        guard let id = await reminders.add([(title: title, due: tomorrow)], notes: nil)?.first else { return false }
        if startingSprint {
            focusTargetID = "reminder-\(id)"
            isPlannerOpen = false
            isStudyMode = true
            if !pomodoro.hasSession {
                pomodoro.select(.review)
                startFocusSession()
            }
        }
        return true
    }

    /// Fetches what is new while the student rests.
    private func syncForBreak() {
        guard !isSyncPaused else { return }
        for feed in feeds where feed.source == .managebac || extras.pamoja {
            Task { await feed.sync() }
        }
        if extras.pamoja {
            Task { await canvas.syncIfStale(maxAge: 10 * 60) }
        }
    }

    /// Providers, the Study Vault and the exam and flashcard jobs.
    let assistant = StudyAssistant()
    var knownSubjects: [String] { tasks.subjects }

    /// The subject of the chosen task, for pre-filling practice material.
    var focusSubject: String {
        if case .course(let event) = focusTarget { return event.course ?? event.subject ?? "" }
        return ""
    }

    /// A Study Vault deck or exam chosen as the sprint's target.
    var focusVaultEntry: VaultEntry? {
        guard let id = focusTargetID, id.hasPrefix("vault-") else { return nil }
        return assistant.vault.entry(String(id.dropFirst(6)))
    }

    func chooseVaultTarget(_ entry: VaultEntry) {
        focusTargetID = "vault-\(entry.id)"
        // A deck suits a flashcard pass, an exam suits exam conditions, unless a sprint is running.
        if !pomodoro.hasSession {
            pomodoro.select(entry.kind == .flashcards ? .review : .recall)
            UserDefaults.standard.set(pomodoro.preset.rawValue, forKey: "studyPreset")
        }
    }

    let power = PowerMonitor()
    let weather = WeatherModel()
    let music = MusicController()
    let bluetooth = BluetoothMonitor()
    let reminders = RemindersManager()
    let pomodoro = PomodoroTimer(
        preset: StudyPreset(rawValue: UserDefaults.standard.string(forKey: "studyPreset") ?? "") ?? .classic
    )
    let launcher = AILauncher()
    let manageBac = CalendarFeed(source: .managebac)
    let pamoja = CalendarFeed(source: .pamoja)
    let scheduler = StudyScheduler()
    let canvas = CanvasManager()
    @ObservationIgnored private(set) lazy var grades: GradesStore = {
        let store = GradesStore(source: { [canvas] in
            guard canvas.isConfigured, !canvas.tokenRejected, let base = URL(string: canvas.baseAddress),
                  let token = await canvas.accessToken() else { return nil }
            return (base, token)
        }, fetch: GradesStore.canvasFetch())
        store.onUnauthorized = { [canvas] in canvas.tokenWasRejected() }
        return store
    }()
    let firefox = FirefoxBridgeManager()
    let displayAwake = DisplayAwake()

    var feeds: [CalendarFeed] { [manageBac, pamoja] }

    func feed(_ source: FeedSource) -> CalendarFeed {
        source == .managebac ? manageBac : pamoja
    }

    /// The cached lists every screen reads. See `rebuild()`.
    private(set) var tasks = TaskSnapshot()
    var coursework: [CourseEvent] { tasks.coursework }
    var doneLessons: Set<Int> { tasks.doneLessons }
    var deadlines: [Deadline] { tasks.deadlines }
    @ObservationIgnored private var minuteLoop: Task<Void, Never>?
    @ObservationIgnored private var generation = 0

    /// Ticks off coursework, wherever it came from.
    func setDone(_ event: CourseEvent, _ done: Bool) {
        if event.id.hasPrefix("module-item-") {
            canvas.markDone(event, done)
        } else {
            feed(event.source).setCompleted(event, done)
        }
    }

    /// Reminders that are neither low priority nor undated, unless everything is shown.
    var shownReminders: [ReminderItem] {
        preferences.tucksLowPriority ? reminders.items.filter { !$0.isTuckable } : reminders.items
    }

    var tuckedReminders: [ReminderItem] {
        preferences.tucksLowPriority ? reminders.items.filter(\.isTuckable) : []
    }

    /// Works the lists out again, and watches what they were built from.
    private func rebuild() {
        // Only the newest watcher counts, or each refresh would add another rebuild per change.
        generation += 1
        let current = generation
        let snapshot = withObservationTracking {
            makeSnapshot(now: .now)
        } onChange: { [weak self] in
            // Called just before the change lands, so read it on the next turn.
            Task { @MainActor [weak self] in
                guard let self, self.generation == current else { return }
                self.rebuild()
            }
        }
        if snapshot != tasks { tasks = snapshot }
    }

    private func makeSnapshot(now: Date) -> TaskSnapshot {
        let hidden = preferences.hiddenCourses
        let courses = canvas.courses.map(\.course)
        func isShown(_ event: CourseEvent) -> Bool {
            event.source != .pamoja || CourseFilter.isShown(feedCourse: event.course, hidden: hidden, courses: courses)
        }
        let takesPamoja = extras.pamoja
        let shownFeeds = takesPamoja ? feeds : [manageBac]
        let shownCourses = takesPamoja ? canvas.courses.filter { CourseFilter.isShown($0.course, hidden: hidden) } : []
        let shownIDs = Set(shownCourses.map(\.course.id))
        let lessons = canvas.lessons.filter { shownIDs.contains($0.courseID) }
        let shownItems = Set(lessons.map { "module-item-\($0.id)" })

        var snapshot = TaskSnapshot()
        snapshot.coursework = CourseworkMerge.merge(
            open: shownFeeds.flatMap(\.active).filter(isShown),
            done: shownFeeds.flatMap(\.completed),
            modules: canvas.openItems.filter { shownItems.contains($0.id) },
            lessons: lessons,
            doneHere: canvas.doneHere,
            courses: courses
        )
        snapshot.doneLessons = canvas.doneHere.union(CourseworkMerge.twins(of: pamoja.completed, in: lessons, courses: courses))

        let milestones = extras.tracksCore ? extras.milestones : []
        let upcoming = Horizon.filter(snapshot.coursework, weeks: weeksAhead, now: now)
        let limit = now.addingTimeInterval(Double(weeksAhead) * 7 * 24 * 60 * 60)
        let own = milestones.filter { !$0.isDone && $0.due <= limit }.map(Deadline.milestone)
        // Lessons stay in the Planner, where there is room for them.
        snapshot.deadlines = preferences.order.sorted(
            shownReminders.map(Deadline.reminder) + upcoming.filter { $0.kind == .deadline }.map(Deadline.course) + own,
            now: now
        )

        let work = snapshot.coursework
        snapshot.warnings = PreWarning.make(
            deadlines: work.filter { $0.kind == .deadline },
            classes: shownFeeds.flatMap(\.events).filter { $0.kind == .general && isShown($0) },
            lessons: work.filter { $0.kind == .lesson },
            now: now,
            leadHours: warningLeadHours,
            heavyDay: preferences.heavyDay,
            otherDue: reminders.items.compactMap(\.due)
        )
        let nextWeek = now.addingTimeInterval(7 * 24 * 60 * 60)
        snapshot.isCrunchWeek = work.count { $0.kind == .deadline && $0.due <= nextWeek } >= PreWarning.heavyDay

        let planned = preferences.order.sorted(
            upcoming.map(Deadline.course) + shownReminders.filter { ($0.due ?? now) <= limit }.map(Deadline.reminder) + own,
            now: now
        )
        snapshot.suggestions = suggestions(for: planned, now: now)
        snapshot.targets = StudyTarget.make(
            upNext: planned.filter { $0.due != nil },
            coursework: work,
            lessons: lessons,
            done: snapshot.doneLessons,
            codes: Dictionary(courses.compactMap { course in course.course_code.map { (course.id, $0) } }) { first, _ in first },
            reminders: shownReminders,
            milestones: milestones,
            now: now,
            pairs: CourseworkMerge.pairs(of: work.filter { !$0.id.hasPrefix("module-item-") }, in: lessons, courses: courses)
        )
        snapshot.classWeeks = ClassWeek.make(courses: shownCourses, lessons: lessons, doneHere: snapshot.doneLessons, now: now)
        snapshot.subjects = Set(work.compactMap(\.course) + shownCourses.compactMap { $0.course.name })
            .filter { !CourseFilter.isOrientation($0) }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        snapshot.rings = SubjectRing.make(events: work, completed: Set(shownFeeds.flatMap(\.completedIDs)), now: now)
        snapshot.countdowns = Countdown.upcoming(events: work, milestones: milestones, now: now, limit: 3)
        // A sprint's baseline says what counts as new at the break.
        if let knownWork {
            snapshot.catchUp = CatchUpItem.make(
                coursework: work,
                feedback: takesPamoja ? canvas.feedback : [],
                warnings: snapshot.warnings,
                nextLessons: snapshot.classWeeks.compactMap(\.next),
                knownWork: knownWork,
                knownFeedback: knownFeedback,
                dismissed: dismissedCards
            )
        }
        // A lesson that is also in the calendar feed is selected as that entry,
        // and the task already in hand is not offered again.
        let pairs = CourseworkMerge.pairs(of: work.filter { !$0.id.hasPrefix("module-item-") }, in: lessons, courses: courses)
        for index in snapshot.catchUp.indices where snapshot.catchUp[index].kind == .lesson {
            if let pair = pairs.first(where: { "lesson-\($0.value.id)" == snapshot.catchUp[index].id }) {
                snapshot.catchUp[index].targetID = pair.key
            }
        }
        let current = focusTargetID
        snapshot.catchUp.removeAll { current != nil && $0.targetID == current }
        if extras.countdown {
            snapshot.countdown = Countdown.next(events: work, milestones: milestones, now: now)
        }
        if extras.levels {
            let subjects = Dictionary(grouping: upcoming.filter { CourseLabel.level($0.course) != nil }) {
                "\($0.subject ?? $0.course ?? "") \(CourseLabel.level($0.course) ?? "")"
            }
            snapshot.load = subjects.sorted { ($0.value.count, $1.key) > ($1.value.count, $0.key) }
                .prefix(4).map { "\($0.key) · \($0.value.count)" }
        }
        return snapshot
    }

    /// A time for each of the next dated tasks that has no accepted slot yet.
    private func suggestions(for entries: [Deadline], now: Date) -> [String: DateInterval] {
        guard scheduler.access == .granted else { return [:] }
        let calendar = Calendar.current
        let open = entries.compactMap { entry -> SlotFinder.Task? in
            guard let due = entry.due, scheduler.accepted[entry.id] == nil else { return nil }
            let deadline = if case .course(let event) = entry { event.deadline() } else { due }
            return deadline > now ? .init(id: entry.id, due: deadline, minutes: preferences.blockMinutes) : nil
        }
        let heavy = Dictionary(grouping: entries.compactMap(\.due)) { calendar.startOfDay(for: $0) }
            .filter { preferences.spreadsHeavyDays && $0.value.count >= preferences.heavyDay }
        return SlotFinder.suggest(
            // Two weeks of slots cannot hold more than this.
            for: Array(open.sorted { $0.due < $1.due }.prefix(56)),
            busy: scheduler.busy,
            taken: scheduler.accepted.values.map(\.interval),
            perDay: preferences.slotsPerDay,
            breakMinutes: preferences.breakMinutes,
            heavyDays: Set(heavy.keys),
            now: now
        )
    }

    func setMilestone(_ id: String, done: Bool) {
        guard let index = extras.milestones.firstIndex(where: { $0.id == id }) else { return }
        extras.milestones[index].isDone = done
    }

    /// Ticks off whatever an entry is.
    func complete(_ entry: Deadline) {
        scheduler.remove(entry.id)
        switch entry {
        case .reminder(let item): reminders.complete(item)
        case .course(let event): setDone(event, true)
        case .milestone(let milestone): setMilestone(milestone.id, done: true)
        }
    }

    /// Pamoja course names that can be switched on and off.
    var pamojaCourses: [String] {
        let known = canvas.courses.map(\.course)
        let fromFeed = pamoja.events.compactMap(\.course).filter { name in
            !known.contains { $0.name == name || $0.course_code == name }
        }
        return Set(known.filter { !CourseFilter.isOrientation($0.name, code: $0.course_code) }.compactMap(\.name) + fromFeed)
            .filter { !CourseFilter.isOrientation($0) }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    var focusTarget: Deadline? {
        tasks.targets.first { $0.id == focusTargetID }?.entry
    }

    func spot(for event: CourseEvent) -> String {
        spots[event.planID] ?? StudySpot.suggestion(for: event, preferences: preferences)
    }

    func setSpot(_ spot: String?, for event: CourseEvent) {
        let spot = spot?.trimmingCharacters(in: .whitespacesAndNewlines)
        spots[event.planID] = spot?.isEmpty == false ? spot : nil
    }

    /// Opens Study Mode on a task, starting a sprint of a fitting length if none is running.
    func startSprint(on event: CourseEvent) {
        focusTargetID = event.planID
        isPlannerOpen = false
        isStudyMode = true
        guard !pomodoro.hasSession else { return }
        pomodoro.select(TaskEstimate.preset(for: event))
        startFocusSession()
    }

    /// Starts a sprint on a reminder or a deadline from the Planner.
    func startSprint(on entry: Deadline) {
        if case .course(let event) = entry {
            startSprint(on: event)
            return
        }
        focusTargetID = entry.id
        isPlannerOpen = false
        isStudyMode = true
        if !pomodoro.hasSession { startFocusSession() }
    }

    func openPlanner() {
        isStudyMode = false
        isPlannerOpen = true
    }

    func finishSetup() {
        UserDefaults.standard.set(true, forKey: FirstLaunch.key)
        isSetupOpen = false
        startServices()
    }

    @ObservationIgnored private var hasStartedServices = false

    /// Calendar syncing, the Firefox bridge and the minute refresh begin only once setup is over.
    func startServices() {
        guard !isOnboarding else { return }
        if !hasStartedServices {
            hasStartedServices = true
            feeds.forEach { $0.start() }
            firefox.start()
            grades.start()
        }
        if isVisible { startMinuteLoop() }
    }

    /// Starts the timer, and the chosen soundtrack if there is one.
    func startFocusSession() {
        markBaseline()
        isFocusDimOn = true
        pomodoro.start()
        let defaults = UserDefaults.standard
        let shelf = defaults.string(forKey: "studyPlaylists").flatMap(PlaylistShelf.init(rawValue:)) ?? .defaults
        if let index = defaults.object(forKey: "selectedPlaylist") as? Int, shelf.playlists.indices.contains(index) {
            Task { _ = await music.play(shelf.playlists[index], fadingIn: true) }
        }
    }

    func endFocusSession() {
        if let minutes = pomodoro.endSession() {
            FocusStreak.log(minutes: minutes, note: "")
        }
    }

    /// Esc steps back from Study Mode first, then hides the HUD.
    func handleEscape() {
        if isOnboarding {
            hide()
        } else if lessonPage != nil {
            lessonPage = nil
        } else if assistant.reviewDeck != nil {
            assistant.reviewDeck = nil
        } else if assistant.request != nil {
            assistant.request = nil
        } else if showsFocusDim, !isSettingsOpen, !isSetupOpen {
            isFocusDimOn = false
        } else if isSettingsOpen {
            isSettingsOpen = false
        } else if isSetupOpen {
            finishSetup()
        } else if isPlannerOpen {
            isPlannerOpen = false
        } else if isStudyMode {
            isStudyMode = false
        } else {
            hide()
        }
    }

    /// Space, when no text field or control has used it.
    func handleSpace() -> Bool {
        guard isStudyMode, !pomodoro.isAwaitingWrapUp else { return false }
        if pomodoro.hasSession {
            pomodoro.toggle()
        } else {
            startFocusSession()
        }
        return true
    }

    func focusParkingLot() -> Bool {
        guard isStudyMode, pomodoro.hasSession else { return false }
        parkingLotRequest += 1
        return true
    }

    init() {
        pomodoro.onEvent = { [weak self] event in
            self?.handle(event)
        }
        pomodoro.onRunStateChange = { [weak self] in
            self?.updateDisplayAwake()
        }
        for feed in feeds {
            feed.mayAutoSync = { [weak self, source = feed.source] in
                guard let self else { return false }
                return !isOnboarding && !isSyncPaused && (source == .managebac || extras.pamoja)
            }
        }
        applyPace()
        rebuild()
    }

    private func updateDisplayAwake() {
        displayAwake.set(DisplayAwake.shouldHold(
            isEnabled: keepsDisplayAwake,
            isRunning: pomodoro.isRunning,
            isFocus: pomodoro.phase == .focus
        ))
    }

    /// Slows polling while hidden or saving power.
    private func applyPace() {
        let pace = Pace(isVisible: isVisible, isSaving: isSavingPower)
        music.pollInterval = pace.music
        bluetooth.pollInterval = pace.bluetooth
        weather.refreshInterval = pace.weather
        pomodoro.tickInterval = pace.timer
        power.setSampleInterval(pace.battery)
        feeds.forEach { $0.syncInterval = pace.feeds }
    }

    private func handle(_ event: PomodoroTimer.Event) {
        switch event {
        case .twoMinuteWarning:
            chime("Tink", volume: 0.25)
        case .focusComplete:
            chime("Glass", volume: 0.35)
            Task { await music.fadeOutAndPause(duration: 4.0) }
            syncForBreak()
        case .breakComplete:
            markBaseline()
            isFocusDimOn = true
            chime("Tink", volume: 0.35)
        }
    }

    private func chime(_ name: String, volume: Float) {
        let sound = NSSound(named: name)
        sound?.volume = volume
        sound?.play()
    }

    func toggle() {
        isVisible ? hide() : show()
    }

    /// Covers the active screen and takes keyboard focus.
    func show() {
        let frontmost = NSWorkspace.shared.frontmostApplication
        if frontmost != .current {
            previousApp = frontmost
        }

        let panel = panel ?? makePanel()
        self.panel = panel
        fit(panel)
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        isVisible = true
        // Nothing refreshes behind the first-launch setup.
        if !isOnboarding { startMinuteLoop() }
    }

    /// Times move on, so the lists are refreshed on opening and each minute after.
    private func startMinuteLoop() {
        minuteLoop?.cancel()
        minuteLoop = Task { [weak self] in
            while !Task.isCancelled {
                self?.rebuild()
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }

    /// - Parameter restoringFocus: Pass `false` when another app is about to take focus.
    func openLesson(title: String, url: URL) {
        guard url.scheme == "https" else { return }
        lessonPage = LessonPage(title: title, url: url)
    }

    /// Opens ManageBac in the side panel, at the school address taken from the ManageBac calendar link.
    func openManageBac() {
        guard let host = manageBac.host, host.contains("managebac"), let url = URL(string: "https://\(host)/") else {
            grades.noteManageBac("Save your ManageBac calendar link under Setup / Sources first, so PulseHUD knows your school's address.")
            return
        }
        lessonPage = LessonPage(title: "ManageBac", url: url, isManageBac: true)
    }

    func recordReading(url: URL, words: Int) {
        guard let minutes = ReadingEstimate.minutes(words: words), readingMinutes[url.absoluteString] != minutes else { return }
        readingMinutes[url.absoluteString] = minutes
        // Kept short: the oldest guesses are not worth the space.
        if readingMinutes.count > 400 { readingMinutes = Dictionary(uniqueKeysWithValues: Array(readingMinutes.prefix(300))) }
        UserDefaults.standard.set(readingMinutes, forKey: "readingMinutes")
    }

    /// Reading time for a task: from its description if it has one, else from the lesson page once opened.
    func readingMinutes(for target: StudyTarget) -> Int? {
        if let event = target.pamojaEvent ?? { if case .course(let event) = target.entry { event } else { nil } }(),
           let minutes = ReadingEstimate.minutes(words: event.words) { return minutes }
        return target.url.flatMap { readingMinutes[$0.absoluteString] }
    }

    func hide(restoringFocus: Bool = true) {
        minuteLoop?.cancel()
        panel?.orderOut(nil)
        isVisible = false
        isSettingsOpen = false
        lessonPage = nil

        // Give the keyboard back to the app that had it before the HUD opened.
        if restoringFocus, NSApp.isActive, let previousApp {
            NSApp.yieldActivation(to: previousApp)
            previousApp.activate()
        }
        previousApp = nil
    }

    func screenDidChange() {
        if isVisible, let panel {
            fit(panel)
        }
    }

    private func fit(_ panel: HUDPanel) {
        guard let screen = NSScreen.main else { return }
        let frame = screen.frame
        let visible = screen.visibleFrame
        screenInsets = EdgeInsets(
            top: frame.maxY - visible.maxY,
            leading: visible.minX - frame.minX,
            bottom: visible.minY - frame.minY,
            trailing: frame.maxX - visible.maxX
        )
        panel.setFrame(frame, display: true)
    }

    private func makePanel() -> HUDPanel {
        let panel = HUDPanel(rootView: ContentView(controller: self))
        panel.onDismiss = { [weak self] in self?.handleEscape() }
        panel.onSpace = { [weak self] in self?.handleSpace() ?? false }
        panel.onCommandP = { [weak self] in self?.focusParkingLot() ?? false }
        return panel
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let panelController = PanelController()
    private var hotKeyManager: GlobalHotKeyManager?
    private var captureHotKey: GlobalHotKeyManager?
    private lazy var capture = QuickCaptureController(controller: panelController)
    private var statusItem: NSStatusItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Menu bar utility: no Dock icon or app menu.
        NSApp.setActivationPolicy(.accessory)
        addStatusItem()

        let hotKeyManager = GlobalHotKeyManager { [weak self] in
            self?.panelController.toggle()
        }
        self.hotKeyManager = hotKeyManager
        panelController.isHotKeyActive = hotKeyManager.isRegistered

        // Option + Shift + Space opens the quick capture window, with or without the HUD.
        captureHotKey = GlobalHotKeyManager(modifiers: UInt32(optionKey | shiftKey), id: 2) { [weak self] in
            // Capture would ask for Reminders before the student has been asked anything else.
            guard let self, !panelController.isOnboarding else { return }
            capture.toggle()
        }

        panelController.assistant.onOpenWindow = { [weak panelController] in
            panelController?.hide(restoringFocus: false)
        }
        Task { await panelController.assistant.start() }
        // Syncing and the Firefox bridge wait until first-launch setup is finished.
        panelController.startServices()
        panelController.show()
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        panelController.screenDidChange()
    }

    /// Opening the app again (from Finder or Spotlight) brings the HUD back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        panelController.show()
        return false
    }

    private func addStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "waveform.path.ecg", accessibilityDescription: "PulseHUD")

        let menu = NSMenu()

        // The key equivalent makes the menu list ⌥Space next to the title.
        let toggle = NSMenuItem(title: "Toggle PulseHUD", action: #selector(toggleHUD), keyEquivalent: " ")
        toggle.keyEquivalentModifierMask = .option
        toggle.target = self
        menu.addItem(toggle)

        let quick = NSMenuItem(title: "Quick Capture", action: #selector(quickCapture), keyEquivalent: " ")
        quick.keyEquivalentModifierMask = [.option, .shift]
        quick.target = self
        menu.addItem(quick)

        menu.addItem(.separator())

        let quit = NSMenuItem(title: "Quit PulseHUD", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.target = NSApp
        menu.addItem(quit)

        item.menu = menu
        statusItem = item
    }

    @objc private func quickCapture() {
        guard !panelController.isOnboarding else { return }
        capture.open()
    }

    @objc private func toggleHUD() {
        panelController.toggle()
    }
}
#endif
