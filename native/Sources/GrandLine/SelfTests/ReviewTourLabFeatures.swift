// Grand Line - native macOS app.
//
// The review lab's verbs for the surfaces full review 4's feature build
// added (F-01 to F-15, D-01 to D-05). Same contract as
// `ReviewTourLabSurfaces.swift`: each verb builds the real view, renders it in
// an `OffScreenProbe` window (never on a display) and writes `<name>.png` into
// the tour's directory.
//
//     ux incident <name> [export]     D-05: the incident card, or its export panel
//     ux expiry seed                  D-03: certificates on the demo keys and a check
//                                     against fake TLS answers (run `demo hosts` first)
//     ux expiry panel <name>          D-03: the reminder settings popover
//     ux spotlight <name>             F-04: Settings' "Show in Spotlight" section, alone
//     ux readinglist <name>           FR5-S-04: Settings' "Reading list" section, alone
//     ux grabtext <copied|nothing|locked> <name>   F-06: the result card
//     ux sendto <open|locked> <name>  F-10: the Services filing panel
//     ux devservers seed              D-02: a static site, a running dev server and a
//                                     crash-looped one (real `sh` children, gone at exit)
//     ux devservers open <id>         D-02: show one project's page
//     ux devservers logtab            D-02: the shown dev server's Log tab
//     ux devservers sheet <name>      D-02: the Add sheet on Dev server
//     ux runmode <captured|failed|finished>   D-01: Runbooks in run mode (goto runbooks first)
//     ux memohud <recording|saved|mic> <name>  F-05: the voice memo HUD
//     ux memopage seed                F-05: a memo page open in the Notebook (goto notebook first)
//     ux reader <article|highlights|notext>   F-03: the Reading list's reader (goto readingList first)
//     ux pagewindow <notebook|stickyBoard|console> <name>  F-15: pop the page out and render its window
//     ux timerwindow <name>           F-15: the focus timer in its own window
//     ux meetings seed                F-01: a week of meetings, as if the Mac's calendars were allowed
//
// GL-27: debug builds only.

#if FM_SELFTESTS

import AppKit

extension ReviewTourLab {

    static let featureVerbs: Set<String> = ["incident", "expiry", "spotlight", "readinglist", "grabtext", "sendto", "devservers", "runmode", "memohud", "memopage", "reader", "pagewindow", "timerwindow", "meetings", "dayplan"]

    static func applyFeatureUX(_ parts: [String], shell: WorkspaceShellController, outputDirectory: URL) -> String? {
        guard let verb = parts.first, featureVerbs.contains(verb) else { return nil }
        let rest = Array(parts.dropFirst())
        func url(_ name: String) -> URL { outputDirectory.appendingPathComponent("\(name).png") }
        func done(_ written: Bool, _ name: String) -> String {
            written ? "ux \(verb) -> \(url(name).path)" : "ux \(verb) FAILED - nothing to cache for \(name)"
        }
        guard let name = rest.first else { return "ux \(verb) FAILED - want a name" }
        switch verb {
        case "memohud":
            guard let file = rest.dropFirst().first else { return "ux memohud FAILED - want a state and a name" }
            let view = VoiceMemoHUDView()
            let tasks: [(id: String, title: String)] = [("t1", "Rotate the CI deploy key")]
            switch name {
            case "recording": view.render(.recording(elapsed: 42, needsAccessibility: false), theme: ThemeManager.shared.theme)
            case "saved": view.render(.saved(duration: 102, progress: 0.38, tasks: tasks), theme: ThemeManager.shared.theme)
            default: view.render(.message(VoiceMemoError.microphoneDenied.message, settings: VoiceMemoController.microphoneSettingsURL),
                                 theme: ThemeManager.shared.theme)
            }
            view.layoutSubtreeIfNeeded()
            return done(renderFixed(view, size: view.fittingSize, to: url(file)), file)
        case "memopage" where name == "seed" || true:
            let notebook = shell.workspace.notebook
            let store = shell.workspace.notebookStore
            let id = "memo-20261125-081200-demo"
            let audio = VoiceMemoFiles.url(for: id)
            try? FileManager.default.createDirectory(at: audio.deletingLastPathComponent(), withIntermediateDirectories: true)
            _ = VoiceMemoSelfTest.writeTone(to: audio.deletingPathExtension().appendingPathExtension("wav"), seconds: 2)
            let segments = [
                VoiceMemoSegment(start: 0, text: "Okay, three things for the 4.20 release. First, the notes need the breaking change about the config path, people will hit it on upgrade."),
                VoiceMemoSegment(start: 21, text: "Second, we should cut the branch Friday, not Saturday, because Priya is out on Saturday and she owns the changelog."),
                VoiceMemoSegment(start: 49, text: "Third, ask Nithin whether the SRE bot reviews can wait until after the release. Probably yes."),
                VoiceMemoSegment(start: 80, text: "Oh, and renew the staging cert before any of this."),
            ]
            let page = store.createPage(title: "Memo \u{00B7} 25 Nov, 08:12", folder: "memos",
                                        content: VoiceMemoPage.markdown(title: "Memo \u{00B7} 25 Nov, 08:12",
                                                                        marker: .init(id: id, duration: 102), segments: segments,
                                                                        source: "transcribed on this Mac with Whisper \u{00B7} audio 1.3 MB, kept on this Mac"))
            notebook.debugReload()
            notebook.debugOpen(pageID: page.id)
            RunLoop.main.run(until: Date().addingTimeInterval(0.4))
            return "ux memopage (\(page.id))"
        case "reader":
            return seedReader(shell, state: name)
        case "pagewindow":
            guard let target = PageWindowTarget(rawValue: name), let file = rest.dropFirst().first else {
                return "ux pagewindow FAILED - want a page and a name"
            }
            // A tour starts locked; the gate is the suite's to test.
            AppLockGate.shared.setLocked(false)
            guard let window = shell.workspace.pageWindows.open(target, keepOnTop: true), let view = window.contentView else {
                return "ux pagewindow FAILED - no window"
            }
            window.setContentSize(NSSize(width: 820, height: 640))
            view.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.4))
            return done(writePNG(of: view, to: url(file)), file)
        case "timerwindow":
            AppLockGate.shared.setLocked(false)
            guard let window = shell.workspace.pageWindows.openFocusTimer(), let view = window.contentView else {
                return "ux timerwindow FAILED - no window"
            }
            view.layoutSubtreeIfNeeded()
            return done(writePNG(of: view, to: url(name)), name)
        case "meetings":
            seedMeetings()
            return "ux meetings seed"
        case "dayplan":
            return dayPlanStage(shell, stage: name, file: rest.dropFirst().first, url: url)
        case "runmode":
            return seedRunMode(shell.workspace.runbooks, state: name)
        case "devservers" where name == "seed":
            return seedDevServers(shell)
        case "devservers" where name == "open":
            guard let id = rest.dropFirst().first else { return "ux devservers open FAILED - want an id" }
            shell.workspace.devopsHub.showProject(id)
            RunLoop.main.run(until: Date().addingTimeInterval(0.6))
            return "ux devservers open \(id)"
        case "devservers" where name == "logtab":
            shell.workspace.devopsHub.projectView.debugSelectLogTab()
            RunLoop.main.run(until: Date().addingTimeInterval(0.3))
            return "ux devservers logtab"
        case "devservers" where name == "sheet":
            guard let file = rest.dropFirst().first else { return "ux devservers sheet FAILED - want a name" }
            let sheet = DevOpsHubSettingsSheet.adding(port: 0, takenPorts: [])
            _ = sheet.view
            sheet.debugChooseKind(.devServer)
            sheet.debugSetName("checkout-web")
            sheet.debugSetFields(folder: "~/code/checkout-web", port: "", opensWhenReady: true, startsAtLaunch: false)
            sheet.debugSetCommand("npm run dev")
            sheet.view.layoutSubtreeIfNeeded()
            return done(renderFixed(sheet.view, size: sheet.view.fittingSize, to: url(file)), file)
        case "sendto":
            guard let file = rest.dropFirst().first else { return "ux sendto FAILED - want a state and a name" }
            let view = SendToGrandLineView()
            let selection = ServiceSelection(text: GrandLineServicesMenuSelfTest.hpa, url: GrandLineServicesMenuSelfTest.page,
                                             sourceApp: "Safari")
            view.configure(selection, locked: name == "locked", theme: ThemeManager.shared.theme)
            view.layoutSubtreeIfNeeded()
            return done(renderFixed(view, size: view.fittingSize, to: url(file)), file)
        case "grabtext":
            guard let file = rest.dropFirst().first else { return "ux grabtext FAILED - want a state and a name" }
            let states: [String: ScreenTextGrab.State] = [
                "copied": .copied(ScreenTextGrabSelfTest.commands + ["kubectl -n prod get pods -l app=checkout-worker -w"]),
                "nothing": .nothingFound, "locked": .locked,
            ]
            guard let state = states[name] else { return "ux grabtext FAILED - unknown state \(name)" }
            let view = ScreenTextResultView()
            view.render(state, theme: ThemeManager.shared.theme)
            view.layoutSubtreeIfNeeded()
            return done(renderFixed(view, size: view.fittingSize, to: url(file)), file)
        case "spotlight", "readinglist":
            guard let settings = shell.debugSlotController(.settings) as? SettingsController else {
                return "ux \(verb) FAILED - goto settings first"
            }
            // FR5-S-04: `readinglist` is Security's Reading list section.
            let section = verb == "spotlight" ? settings.buildSpotlightSection() : settings.buildReadingListSection()
            section.applyTheme(ThemeManager.shared.theme)
            let width: CGFloat = 720
            section.widthAnchor.constraint(equalToConstant: width).isActive = true
            section.layoutSubtreeIfNeeded()
            let size = NSSize(width: width + 48, height: section.fittingSize.height + 48)
            let host = NSView(frame: NSRect(origin: .zero, size: size))
            host.wantsLayer = true
            host.layer?.backgroundColor = HelmTheme.nsColor(ThemeManager.shared.theme.backgroundHex).cgColor
            host.addSubview(section)
            NSLayoutConstraint.activate([section.leadingAnchor.constraint(equalTo: host.leadingAnchor, constant: 24),
                                         section.topAnchor.constraint(equalTo: host.topAnchor, constant: 24)])
            return done(renderFixed(host, size: size, to: url(name)), name)
        case "expiry" where name == "seed":
            return seedExpiry(shell.workspace)
        // FR5-UI-11: the refused host has failed the two days before, so
        // today's check is its third and it folds into "Not serving TLS".
        // `ux expiry notserving open` opens the group.
        case "expiry" where name == "notserving":
            let monitor = shell.workspace.expiryMonitor
            let yesterday = Date().addingTimeInterval(-86_400)
            monitor.store.update { state in
                state.unreachable["192.0.2.41"] = ExpiryUnreachable(
                    since: Date().addingTimeInterval(-2 * 86_400),
                    lastDay: ShiftDateFormatting.components(from: yesterday).dateStr, days: 2)
            }
            var finished = false
            monitor.check(discover: true) { finished = true }
            let deadline = Date().addingTimeInterval(5)
            while !finished, Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
            if rest.dropFirst().contains("open") { shell.workspace.hostsPanel.setNotServingTLSOpen(true) }
            return "ux expiry notserving (\(monitor.store.state.unreachable["192.0.2.41"]?.days ?? 0) days)"
        case "expiry" where name == "panel":
            guard let file = rest.dropFirst().first else { return "ux expiry panel FAILED - want a name" }
            // FR5-S-05: the panel names the network its trust switch is about.
            let panel = ExpiryRemindersPanel(projects: [("p", "Infra hardening")], network: ExpiryReminderSelfTest.office,
                                             networkTrusted: true) {}
            panel.layoutSubtreeIfNeeded()
            return done(renderFixed(panel, size: panel.fittingSize, to: url(file)), file)
        case "incident":
            let card = IncidentCardView()
            card.render(IncidentExportSelfTest.fixture(ended: false), theme: ThemeManager.shared.theme)
            if rest.dropFirst().contains("export") { card.debugExportButton.performClick(nil) }
            let size = NSSize(width: IncidentCardView.cardWidth, height: IncidentCardView.cardHeight)
            return done(renderFixed(card, size: size, to: url(name)), name)
        default:
            return nil
        }
    }

    /// D-03's demo: the user certificate fixture on `ops-ed25519`, the host
    /// certificate on a third key, and a check where grafana's certificate
    /// is 9 days out, edge-01's is 84 days out and db-replica-eu refuses.
    static func seedExpiry(_ workspace: Workspace) -> String {
        let store = workspace.keyStore
        if var ops = store.keys.first(where: { $0.label == "ops-ed25519" }) {
            ops.certificate = ExpiryReminderSelfTest.userCert
            store.update(ops)
        }
        store.add(SSHKey(label: "deploy-rsa", type: .rsa, publicKey: "ssh-rsa AAAAB3NzaDemoOnly deploy@example.test",
                         fingerprint: "SHA256:demo0nlyrsa00000000000000000000000000000000"))
        store.add(SSHKey(label: "bastion-stg host certificate", type: .ed25519,
                         publicKey: "ssh-ed25519 AAAAC3NzaDemoOnlyHost host@example.test",
                         fingerprint: "SHA256:demo0nlyh0st0000000000000000000000000000000",
                         certificate: ExpiryReminderSelfTest.hostCert))
        let day: TimeInterval = 86_400
        let now = Date()
        let answers: [String: TLSExpiryProbe.Outcome] = [
            "grafana.example.test": .certificate(notAfter: now.addingTimeInterval(9 * day), subject: "CN=*.example.test",
                                                 issuer: "C=US, O=Let's Encrypt, CN=R11"),
            "edge-01.example.test": .certificate(notAfter: now.addingTimeInterval(84 * day), subject: "CN=edge.example.test",
                                                 issuer: "CN=Internal CA"),
            "edge-02.example.test": .certificate(notAfter: now.addingTimeInterval(84 * day), subject: "CN=edge.example.test",
                                                 issuer: "CN=Internal CA"),
            "192.0.2.41": .failed("connection refused"),
        ]
        let monitor = workspace.expiryMonitor
        monitor.probe = { address, done in if let answer = answers[address] { done(answer) } else { done(.failed("timed out")) } }
        // FR5-S-05: three hosts marked as having a web certificate, on a
        // trusted network. edge-02 is undecided, so Check now offers it.
        let office = ExpiryReminderSelfTest.office
        monitor.network = { office }
        monitor.vpnConnected = { true }
        monitor.store.update { state in
            for address in ["grafana.example.test", "edge-01.example.test", "192.0.2.41"] {
                state.webCertificateHosts[address] = true
            }
            state.trustedNetworks = [ExpiryTrustedNetwork(id: office.id, name: office.name)]
        }
        var finished = false
        monitor.check(discover: true) { finished = true }
        let deadline = Date().addingTimeInterval(5)
        while !finished, Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
        return "ux expiry seed (\(monitor.store.state.items.count) items, \(monitor.store.state.filed.count) filed)"
    }

    /// F-02's stages. The clock is pinned to today at 9:41 (18:05 for Close
    /// the day), so a render does not depend on when the tour runs.
    ///
    ///  - `pick <file>` / `place <file>`: the sheet's two steps, rendered.
    ///  - `save`: saves the default plan and starts the first focus session,
    ///    leaving the clock at 9:50 for a Home render.
    ///  - `close <file>`: Close the day with the first task ticked.
    ///  - `empty <file>`: step 1 on a day with nothing due.
    static func dayPlanStage(_ shell: WorkspaceShellController, stage: String, file: String?,
                             url: (String) -> URL) -> String {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        func at(_ h: Int, _ m: Int) -> Date { today.addingTimeInterval(TimeInterval(h * 3600 + m * 60)) }
        let store = shell.workspace.shiftStore
        let meetings = MacCalendarSource.shared.isShowing ? MacCalendarSource.shared.meetings(on: at(12, 0)) : []
        func render(_ view: NSView, _ file: String?) -> String {
            guard let file else { return "ux dayplan \(stage) FAILED - want a name" }
            view.layoutSubtreeIfNeeded()
            let written = renderFixed(view, size: view.fittingSize, to: url(file))
            return written ? "ux dayplan -> \(url(file).path)" : "ux dayplan FAILED - nothing to cache for \(file)"
        }
        switch stage {
        case "pick", "place":
            let sheet = PlanMyDaySheet(store: store, plans: .shared, meetings: meetings,
                                       timer: shell.workspace.focusTimer, clock: { at(9, 41) })
            sheet.loadView()
            if stage == "place" { sheet.debugNext() }
            return render(sheet.view, file)
        case "placekeys":
            // FR5-O-05: the same step, driven by the keyboard alone - the
            // first block two quarter hours later, the second half an hour
            // longer - through the timeline's own key handler.
            let sheet = PlanMyDaySheet(store: store, plans: .shared, meetings: meetings,
                                       timer: shell.workspace.focusTimer, clock: { at(9, 41) })
            sheet.loadView()
            sheet.debugNext()
            guard let timeline = sheet.debugTimeline else { return "ux dayplan placekeys FAILED - no timeline" }
            _ = timeline.becomeFirstResponder()
            for (code, shift) in [(UInt16(125), false), (125, false), (48, false), (125, true), (125, true)] {
                timeline.keyDown(with: DayPlanSelfTest.key(code, shift: shift))
            }
            return render(sheet.view, file)
        case "save":
            let sheet = PlanMyDaySheet(store: store, plans: .shared, meetings: meetings,
                                       timer: shell.workspace.focusTimer, clock: { at(9, 41) })
            sheet.loadView()
            sheet.debugNext()
            DayRollover.nowOverrideForTests = at(9, 50)
            shell.workspace.focusTimer.clock = { at(9, 50) }
            sheet.debugSave()
            shell.workspace.homeCanvas.setNeedsRender()
            RunLoop.main.run(until: Date().addingTimeInterval(0.4))
            return "ux dayplan save (\(DayPlanStore.shared.plan(on: at(9, 41))?.items.count ?? 0) planned)"
        case "close":
            guard let plan = DayPlanStore.shared.plan(on: at(9, 41)) else { return "ux dayplan close FAILED - no plan; run save first" }
            let sheet = CloseTheDaySheet(plan: plan, store: store, plans: .shared, meetingCount: meetings.count,
                                         clock: { at(18, 5) })
            sheet.loadView()
            sheet.debugRows.first?.debugClickBadge()
            sheet.debugSetNote("Waiting on the CA to sign the staging cert. Chase at 10.")
            return render(sheet.view, file)
        case "empty":
            let quiet = [DayPlanSelfTest.task("Book the quarterly DR drill", due: DayPlanRules.dayString(at(12, 0).addingTimeInterval(14 * 86400))),
                         DayPlanSelfTest.task("Review the on-call runbook", priority: .low)]
            return DayPlanSelfTest.withStores(quiet) { quietStore, plans, _ in
                let sheet = PlanMyDaySheet(store: quietStore, plans: plans, meetings: [], timer: nil, clock: { at(9, 41) })
                sheet.loadView()
                return render(sheet.view, file)
            }
        default:
            return "ux dayplan FAILED - unknown stage \(stage)"
        }
    }

    /// F-01's demo: the mock-up's week of meetings around today, from two
    /// calendars, with EventKit never asked.
    static func seedMeetings() {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        func at(_ day: Int, _ h: Int, _ m: Int = 0) -> Date {
            calendar.date(byAdding: .minute, value: h * 60 + m, to: calendar.date(byAdding: .day, value: day, to: today)!)!
        }
        func meeting(_ title: String, _ start: Date, _ minutes: Int, work: Bool = true) -> MacMeeting {
            MacMeeting(id: "demo-\(title.hashValue)-\(start.timeIntervalSince1970)", title: title, start: start,
                       end: start.addingTimeInterval(TimeInterval(minutes * 60)), isAllDay: false,
                       calendarID: work ? "work" : "personal", calendarTitle: work ? "Work" : "Personal",
                       calendarSource: work ? "Exchange" : "iCloud", colorHex: work ? "3D6BE8" : "189A6E",
                       location: work ? "https://zoom.us/j/9988774471" : nil, organizer: work ? "Priya Raman" : nil,
                       attendeeCount: work ? 6 : 0)
        }
        var all: [MacMeeting] = []
        for day in -2...3 { all.append(meeting("Platform stand-up", at(day, 9, 30), 15)) }
        all += [meeting("1:1 with Priya", at(-2, 14), 30), meeting("Incident review", at(-1, 10), 45),
                meeting("Dentist", at(-1, 16), 45, work: false),
                meeting("4.20 release review", at(0, 11), 45), meeting("Lunch with Arjun", at(0, 12, 30), 60, work: false),
                meeting("Vendor call: PagerDuty", at(0, 15, 30), 45),
                meeting("Quarterly planning", at(1, 10), 120), meeting("Hiring sync", at(1, 13), 45),
                meeting("Team lunch", at(2, 12, 30), 60, work: false)]
        MacCalendarSource.shared.accessProvider = { .granted }
        MacCalendarSource.shared.calendarsProvider = {
            [MacCalendarInfo(id: "work", title: "Work", source: "Exchange", colorHex: "3D6BE8"),
             MacCalendarInfo(id: "personal", title: "Personal", source: "iCloud", colorHex: "189A6E")]
        }
        MacCalendarSource.shared.meetingsProvider = { interval in all.filter { interval.contains($0.start) } }
        AppSettings.shared.macCalendarsShown = true
    }

    /// F-03's demo: a saved article with two highlights, opened in the reader;
    /// the Highlights slice; or a page whose text could not be kept.
    static func seedReader(_ shell: WorkspaceShellController, state: String) -> String {
        let page = shell.workspace.readingList
        _ = page.view
        let store = shell.workspace.readingListStore
        _ = store.add("https://blog.example.dev/how-we-cut-p99")
        _ = store.add("https://status.example.org/postmortem-culture")
        guard let link = store.links.first(where: { $0.url.contains("cut-p99") }),
              let spa = store.links.first(where: { $0.url.contains("postmortem") }) else { return "ux reader FAILED - no links" }
        let paragraphs = [
            "For a year our checkout API sat at a p99 of 820 ms, and every fix we tried moved the median instead. The tail was never the database. It was the connection pool waiting on a single slow upstream.",
            "We started by tracing only the slowest one percent of requests. Sampling the tail, not the average, showed that 70 percent of slow requests shared one span: a TLS handshake to the payments gateway.",
            "Keep-alive had been switched off two years earlier to fix a load-balancer bug nobody remembered. Turning keep-alive back on took p99 from 820 ms to 390 ms in one deploy.",
            "The rest of this post is about the three things that broke when we did.",
        ]
        var article = ReaderArticle(linkID: link.id, url: link.url, title: "How we cut our p99 latency in half",
                                    site: "blog.example.dev", byline: nil, savedAt: Date(), state: .saved,
                                    blocks: paragraphs.map { .init(kind: .paragraph, text: $0) }, highlights: [])
        func range(_ needle: String, in block: Int) -> NSRange { (paragraphs[block] as NSString).range(of: needle) }
        article.highlights = [
            ReaderHighlights.make(article: article, block: 1,
                                  range: range("Sampling the tail, not the average, showed that 70 percent of slow requests shared one span: a TLS handshake to the payments gateway.", in: 1)),
            ReaderHighlights.make(article: article, block: 2,
                                  range: range("Turning keep-alive back on took p99 from 820 ms to 390 ms in one deploy.", in: 2)),
        ].compactMap { $0 }
        page.articles.store.save(article)
        page.articles.store.save(ReaderArticle(linkID: spa.id, url: spa.url, title: "Postmortem culture: learning from failure",
                                               site: "status.example.org", byline: nil, savedAt: Date(), state: .noText,
                                               blocks: [], highlights: []))
        page.debugReload()
        switch state {
        case "highlights": page.debugSelectFilter(.highlights)
        case "notext": page.openReader(id: spa.id)
        default: page.openReader(id: link.id)
        }
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        return "ux reader \(state)"
    }

    /// D-01's demo: "Rotate a TLS certificate" in run mode, at step 3 with
    /// captured output, at step 4 failed, or finished with a retry and a skip.
    static func seedRunMode(_ page: RunbooksController, state: String) -> String {
        let store = DocsRunbookStore()
        let content = """
        # Rotate a TLS certificate

        1. Check the current expiry
        ```
        openssl x509 -enddate -noout -in /etc/ssl/edge.pem
        ```
        2. Generate the CSR and sign it
        ```
        openssl req -new -key edge.key -out edge.csr
        ```
        3. Deploy to edge-proxy-01
        ```
        scp edge.pem ops@edge-01.example.test:/etc/ssl/edge.pem
        ssh ops@edge-01.example.test 'sudo systemctl reload haproxy'
        ```
        4. Deploy to edge-proxy-02
        ```
        scp edge.pem ops@edge-02.example.test:/etc/ssl/edge.pem
        ```
        5. Verify from outside
        """
        let runbook = store.listRunbooks().first { $0.title == "Rotate a TLS certificate" }
            ?? store.createRunbook(title: "Rotate a TLS certificate", content: content)
        page.debugReloadRunbooks()
        page.debugSelect(runbook.id)
        let shell = RunbookRunModeSelfTest.FakeShell(output: ["notAfter=Nov 30 23:59:59 2026 GMT"], status: 0)
        page.stepTerminal = { (shell, "DEV Bastion") }
        page.debugStartRun()
        func capture(_ index: Int, _ command: String, _ output: [String], _ status: Int32) {
            shell.output = output
            shell.status = status
            let before = page.evidence?.steps[index].attempts.count ?? 0
            page.startCapture(command: command, index: index, terminal: shell)
            let deadline = Date().addingTimeInterval(3)
            while (page.evidence?.steps[index].attempts.count ?? 0) <= before, Date() < deadline {
                RunLoop.main.run(until: Date().addingTimeInterval(0.05))
            }
        }
        capture(0, "openssl x509 -enddate -noout -in /etc/ssl/edge.pem", ["notAfter=Nov 30 23:59:59 2026 GMT"], 0)
        page.debugDetail.stepPanel.debugPress("Mark done, next step")
        capture(1, "openssl req -new -key edge.key -out edge.csr", ["Signature ok", "subject=CN = edge.example.test"], 0)
        page.debugDetail.stepPanel.debugPress("Mark done, next step")
        capture(2, "scp edge.pem ops@edge-01.example.test:/etc/ssl/edge.pem\nssh ops@edge-01.example.test 'sudo systemctl reload haproxy'",
                ["edge.pem                100% 3.2KB   1.1MB/s   00:00", "\u{25CF} haproxy.service reloaded",
                 "notAfter=Feb 23 10:44:02 2027 GMT"], 0)
        if state == "captured" { return "ux runmode captured" }
        page.debugDetail.stepPanel.debugPress("Mark done, next step")
        capture(3, "scp edge.pem ops@edge-02.example.test:/etc/ssl/edge.pem",
                ["[ALERT] (1) : config : parsing [/etc/haproxy/haproxy.cfg:41] : unable to load SSL certificate '/etc/ssl/edge.pem'",
                 "Job for haproxy.service failed."], 1)
        if state == "failed" { return "ux runmode failed" }
        capture(3, "scp edge.pem ops@edge-02.example.test:/etc/ssl/edge.pem", ["edge.pem 100% 3.2KB", "reloaded"], 0)
        page.debugDetail.stepPanel.debugPress("Mark done, next step")
        page.skipCurrentStep(reason: "the outside probe host is down")
        return "ux runmode finished"
    }

    /// D-02's demo: devops-atlas as a running static site, checkout-web as a
    /// dev server that prints a Vite banner and stays up, and api-mock as one
    /// that crashes until it is left stopped.
    static func seedDevServers(_ shell: WorkspaceShellController) -> String {
        let registry = LocalProjectRegistry.shared
        let root = AppPaths.dataRoot().appendingPathComponent("dev-server-demo", isDirectory: true)
        let site = root.appendingPathComponent("devops-atlas/dist", isDirectory: true)
        try? FileManager.default.createDirectory(at: site, withIntermediateDirectories: true)
        try? Data("<p>demo</p>".utf8).write(to: site.appendingPathComponent("index.html"))
        var atlas = LocalProject.devopsAtlas
        atlas.folderOverride = site.deletingLastPathComponent().path
        func dev(_ id: String, _ command: String) -> LocalProject {
            let folder = root.appendingPathComponent(id, isDirectory: true)
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var p = LocalProject(id: id, name: id, kind: .devServer, folderOverride: folder.path, port: 0,
                                 opensWhenReady: true, startsAtLaunch: false, lastRun: nil)
            p.command = command
            return p
        }
        let vite = dev("checkout-web", "printf '\\n  VITE v6.0.3  ready in 412 ms\\n\\n  ➜  Local:   http://localhost:5173/\\n  ➜  Network: use --host to expose\\n'; sleep 1; printf '[vite] hmr update /src/pages/Checkout.tsx\\n[vite] page reload src/api/client.ts\\n'; sleep 600")
        let mock = dev("api-mock", "echo 'Traceback (most recent call last):'; echo \"ModuleNotFoundError: No module named 'fastapi'\"; exit 1")
        // FR5-S-03: a server that listens on every interface, so its card
        // carries "Reachable from your network".
        let next = dev("storefront", "printf '  ▲ Next.js 15.1.0\\n  - Local:        http://localhost:3000\\n  - Network:      http://0.0.0.0:3000\\n\\n ✓ Ready in 1.8s\\n'; sleep 600")
        LocalProjectStore.save([atlas, vite, mock, next], at: registry.debugStoreURL)
        registry.debugReload()
        registry.debugSetState(.running(since: registry.clock().addingTimeInterval(-42 * 60)), for: atlas.id)
        registry.start(vite.id)
        registry.start(mock.id)
        registry.start(next.id)
        let deadline = Date().addingTimeInterval(9)
        while Date() < deadline {
            RunLoop.main.run(until: Date().addingTimeInterval(0.1))
            if case .failed = registry.state(of: mock.id), registry.devServer(of: vite.id)?.detectedPort != nil,
               registry.devServer(of: next.id)?.reachableFromNetwork == true,
               registry.devServer(of: vite.id)?.log.lines.count ?? 0 > 6 { break }
        }
        shell.workspace.devopsHub.showCards()
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        return "ux devservers seed (vite \(registry.state(of: vite.id)), mock \(registry.state(of: mock.id)))"
    }

    /// Renders a fixed-size view (a popover's content) in its own off-screen
    /// window.
    static func renderFixed(_ view: NSView, size: NSSize, to url: URL) -> Bool {
        let window = OffScreenProbe.window(size: size)
        defer { window.contentView = nil; window.orderOut(nil) }
        window.contentView = view
        view.frame = NSRect(origin: .zero, size: size)
        for _ in 0..<2 { view.layoutSubtreeIfNeeded() }
        return writePNG(of: view, to: url)
    }
}

// MARK: - Whiteboard
//
// The review lab's verbs for the Whiteboard's From image and its board list
// (`fm/grandline-whiteboard-from-image`), so a review can render both from
// the current build rather than from a throwaway probe:
//
//     ux whiteboard seed                       four saved boards, and the
//                                              sample diagram drawn on the
//                                              canvas as the open one
//     ux whiteboard image <name> [state]       From image's popover, where
//                                              state is empty, loaded,
//                                              running, drawn or nodiagram
//     ux whiteboard layout                     logs the canvas's width and
//                                              whether Excalidraw chose its
//                                              compact (mobile) layout
//
// `seed` draws the recorded model answer `WhiteboardImageSelfTest` holds; no
// model is called. The popover is rendered in its own off-screen window, at
// its own fitting size. A picture named `sample-diagram.png` in the tour's
// directory is what the popover loads; without one it draws its own.

extension ReviewTourLab {

    static func applyWhiteboardUX(_ parts: [String], shell: WorkspaceShellController, outputDirectory: URL) -> String? {
        guard parts.first == "whiteboard" else { return nil }
        let rest = Array(parts.dropFirst())
        return MainActor.assumeIsolated {
            switch rest.first ?? "" {
            case "seed":
                return seedWhiteboard(shell: shell)
            case "layout":
                return whiteboardLayout(shell: shell)
            case "image":
                guard rest.count >= 2 else { return "ux whiteboard image FAILED - usage: whiteboard image <name> [state]" }
                return renderImagePopover(name: rest[1], state: rest.count > 2 ? rest[2] : "empty",
                                          outputDirectory: outputDirectory)
            default:
                return "ux whiteboard FAILED - usage: whiteboard seed | whiteboard image <name> [state]"
            }
        }
    }

    @MainActor
    private static func seedWhiteboard(shell: WorkspaceShellController) -> String {
        let controller = shell.debugWhiteboard
        _ = controller.view
        let web = controller.debugWebView
        let ready = Date().addingTimeInterval(30)
        while !web.isReady && Date() < ready { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        guard web.isReady else { return "ux whiteboard seed FAILED - the canvas never reported ready" }

        let history = controller.debugHistory
        let day: TimeInterval = 86_400
        let now = Date()
        // Shapes, so each board's picture in the list has something to show.
        for (index, (name, age, count)) in [("Login sequence", 34 * day, 6), ("Incident 4127 timeline", 4 * day, 14),
                                            ("Checkout flow", 1 * day, 9), ("Kafka retry design", 0.1 * day, 11),
                                            ("Q1 platform roadmap", 20 * day, 21)].enumerated() {
            let saved = history.store.save(id: nil, sceneJSON: seedScene(boxes: 2 + index % 3, label: name),
                                           elementCount: count, name: name, now: now.addingTimeInterval(-age))
            if name == "Q1 platform roadmap", let saved { history.store.setPinned(id: saved.id, true) }
        }
        guard case .success(let elements) = WhiteboardImageDiagram.parse(WhiteboardImageSelfTest.recordedReply) else {
            return "ux whiteboard seed FAILED - the recorded reply no longer parses"
        }
        history.nameNextSave("payments-architecture")
        var loaded = false
        controller.debugLoad(elements: elements, append: false) { _ in loaded = true }
        let deadline = Date().addingTimeInterval(10)
        while !loaded && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        var saved = false
        history.debugSaveNow { saved = true }
        while !saved && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        web.call("fitToContent")
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        // The pictures: the saved boards from their files, the open one from
        // the canvas.
        history.debugFlushThumbnail()
        let pictures = Date().addingTimeInterval(20)
        while !(history.debugIsIdle && history.debugThumbnailsSettled && history.store.boardsMissingThumbnails.isEmpty),
              Date() < pictures {
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        return "ux whiteboard seed (\(history.store.boards.count) boards, open: \(history.currentID.flatMap { history.store.board(id: $0)?.name } ?? "none"))"
    }

    /// A small `.excalidraw` scene: a row of labelled boxes joined by lines,
    /// with a title above them.
    private static func seedScene(boxes: Int, label: String) -> String {
        let colours = ["#1971c2", "#2f9e44", "#e8590c", "#9c36b5"]
        var elements: [[String: Any]] = [["type": "text", "id": "title", "x": 0, "y": -60, "width": 260, "height": 30,
                                          "text": label, "fontSize": 24, "fontFamily": 5, "strokeColor": "#1e1e1e"]]
        for i in 0..<boxes {
            elements.append(["type": "rectangle", "id": "box\(i)", "x": i * 200, "y": 0, "width": 140, "height": 80,
                             "strokeColor": colours[i % colours.count], "backgroundColor": "transparent",
                             "strokeWidth": 2, "roughness": 1])
            if i > 0 {
                elements.append(["type": "line", "id": "line\(i)", "x": i * 200 - 60, "y": 40, "width": 60, "height": 0,
                                 "points": [[0, 0], [60, 0]], "strokeColor": "#1e1e1e", "strokeWidth": 2])
            }
        }
        let object: [String: Any] = ["type": "excalidraw", "version": 2, "source": "grand-line", "elements": elements,
                                     "appState": ["viewBackgroundColor": "#ffffff"], "files": [:]]
        let data = (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data()
        return String(data: data, encoding: .utf8) ?? "{}"
    }

    /// Excalidraw picks its compact layout from its container's width
    /// (under 730pt) through a resize handler throttled to an animation
    /// frame, so a render taken straight after a resize can show the old
    /// layout. This asks the page which one it is really showing.
    @MainActor
    private static func whiteboardLayout(shell: WorkspaceShellController) -> String {
        let web = shell.debugWhiteboard.debugWebView
        // An off-screen web view is given animation frames rarely, so the
        // throttled handler can still be waiting on the last resize. Fire one
        // and give it time, so a render after this shows what a window on a
        // display would.
        web.evaluateJavaScript("window.dispatchEvent(new Event('resize'))", completionHandler: nil)
        RunLoop.main.run(until: Date().addingTimeInterval(1.5))
        var answer: String?
        web.evaluateJavaScript("""
            (() => { const e = document.querySelector('.excalidraw');
              return (e ? e.getBoundingClientRect().width.toFixed(0) : 'none') + 'pt, '
                + (e && e.classList.contains('excalidraw--mobile') ? 'compact' : 'desktop'); })()
            """) { value, error in answer = (value as? String) ?? "error \(String(describing: error))" }
        let deadline = Date().addingTimeInterval(5)
        while answer == nil && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        return "ux whiteboard layout: \(answer ?? "no answer") (web view \(Int(web.bounds.width))pt)"
    }

    @MainActor
    private static func renderImagePopover(name: String, state: String, outputDirectory: URL) -> String {
        let content = WhiteboardImageViewController()
        let board = NSPasteboard(name: NSPasteboard.Name("fm.tour.whiteboard-image.\(UUID().uuidString)"))
        defer { board.releaseGlobally() }
        content.pasteboard = board
        content.onGenerated = { _, _, _, done in done(nil) }
        _ = content.view

        let sample = outputDirectory.appendingPathComponent("sample-diagram.png")
        let script = FileManager.default.temporaryDirectory.appendingPathComponent("fm-tour-claude-\(UUID().uuidString).sh")
        defer {
            try? FileManager.default.removeItem(at: script)
            WhiteboardDiagram.claudePathOverrideForTests = nil
        }
        func fake(_ result: String, sleep: Int = 0) {
            let object: [String: Any] = ["type": "result", "is_error": false, "result": result]
            let line = String(data: (try? JSONSerialization.data(withJSONObject: object)) ?? Data(), encoding: .utf8) ?? "{}"
            let body = "#!/bin/sh\ncat >/dev/null\nsleep \(sleep)\nprintf '%s\\n' '\(line.replacingOccurrences(of: "'", with: "'\\''"))'\n"
            try? body.write(to: script, atomically: true, encoding: .utf8)
            try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
            WhiteboardDiagram.claudePathOverrideForTests = script.path
        }
        func wait(until condition: () -> Bool) {
            let deadline = Date().addingTimeInterval(10)
            while !condition() && Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        }

        if state != "empty" {
            board.clearContents()
            if FileManager.default.fileExists(atPath: sample.path) {
                board.writeObjects([sample as NSURL])
            } else {
                board.setData(WhiteboardImageSelfTest.pngData(WhiteboardImageSelfTest.diagramImage(width: 900, height: 520)),
                              forType: .png)
            }
            content.debugClickPaste()
        }
        switch state {
        case "running":
            fake(WhiteboardImageSelfTest.recordedReply, sleep: 20)
            content.debugClickDraw()
        case "drawn":
            fake(WhiteboardImageSelfTest.recordedReply)
            content.debugClickDraw()
            wait { !content.debugIsRunning }
        case "nodiagram":
            fake("NO_DIAGRAM")
            content.debugClickDraw()
            wait { !content.debugIsRunning }
        default:
            break
        }
        content.view.layoutSubtreeIfNeeded()
        let size = NSSize(width: WhiteboardImageViewController.width, height: max(content.view.fittingSize.height, 280))
        let url = outputDirectory.appendingPathComponent("\(name).png")
        let written = renderFixed(content.view, size: size, to: url)
        if state == "running" { content.debugClickCancel() }
        return written ? "ux whiteboard image \(state) -> \(url.path)" : "ux whiteboard image FAILED - nothing to cache for \(name)"
    }
}

#endif
