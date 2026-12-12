// Grand Line - native macOS app.
//
// D-03 of full review 4: key and certificate expiry reminders.
// Run with `FM_RUN_EXPIRY_REMINDER_TESTS=1 .build/debug/GrandLine`.
//
// Headless, with no network: the TLS probe is replaced by a fake.
//
// What it pins:
//
//  - **The OpenSSH certificate reader agrees with `ssh-keygen`.** The two
//    fixtures below were produced by `ssh-keygen -s` (user and host, one with
//    `-V ...:forever`), and the expected fields are what `ssh-keygen -L` and
//    `ssh-keygen -lf` printed for them - not values this file's own writer
//    produced.
//  - **The filing rule**: a task inside the lead window, none outside it,
//    once per certificate, closed when the certificate is renewed, and never
//    for an unknown reading (GL-14).
//  - **The schedule**: due once a day after 06:00.
//  - **The monitor end to end** against a scratch `ShiftStore`: a filed task
//    with its due date and project, the bell entry, a renewal completing it,
//    an unreachable host reading "Unknown, not OK" with no task, and the TLS
//    switch keeping the probe from running at all.
//  - **Source guards** on the Keys tab's wiring, because a check of the
//    monitor passes with the grid's TLS section deleted.
//  - **Which hosts, and from where** (FR5-S-05 of full review 5): the daily
//    check probes only marked hosts; Check now also probes undecided ones and
//    a host that answers with a certificate is offered, filing nothing until
//    it is marked; a host turned down is never probed again; TLS is skipped
//    off a trusted network or without a required VPN, says why, keeps the
//    last readings and is tried again; the network's id prefers the router's
//    hardware address; the panel's switches reach the state.

#if FM_SELFTESTS

import AppKit

enum ExpiryReminderSelfTest {

    static func run() -> Bool {
        var ok = true
        // FR5-UI-03: dates follow the user's locale now, and this suite's
        // words are written day-first ("12 Nov"); a runner is en_US.
        let savedLocale = ShiftDateFormatting.debugLocale
        ShiftDateFormatting.debugLocale = Locale(identifier: "en_GB")
        defer { ShiftDateFormatting.debugLocale = savedLocale }
        let cases: [(String, () -> String?)] = [
            ("user certificate matches ssh-keygen", test_userCertificate),
            ("host certificate that never expires", test_hostCertificate),
            ("garbage is not a certificate", test_garbage),
            ("filing rule", test_policy),
            ("daily schedule", test_schedule),
            ("status words", test_words),
            ("monitor files, closes and bells", test_monitorFilesAndCloses),
            ("unreachable host is unknown, never OK", test_unreachableHost),
            ("TLS switch off skips the probe", test_tlsOff),
            ("Keys tab wiring", test_keysTabWiring),
            ("an offline check is not today's check", test_offlineCheckIsRetried),
            ("at most eight probes at once", test_probeLimit),
            ("only marked hosts are probed every day", test_onlyMarkedHosts),
            ("a host that answers is offered, and marking it files", test_offerAndMark),
            ("TLS waits for a trusted network and the VPN", test_networkGate),
            ("a network is named by its router", test_networkIdentity),
            ("the panel trusts this network and asks for a VPN", test_panelSwitches),
            ("FR5-UI-11: three days without an answer is not serving TLS", test_notServingTLS),
        ]
        let savedLead = AppSettings.shared.expiryLeadDays
        let savedTLS = AppSettings.shared.expiryChecksTLS
        let savedProject = AppSettings.shared.expiryProjectID
        let savedVPN = AppSettings.shared.expiryRequiresVPN
        defer {
            AppSettings.shared.expiryLeadDays = savedLead
            AppSettings.shared.expiryChecksTLS = savedTLS
            AppSettings.shared.expiryProjectID = savedProject
            AppSettings.shared.expiryRequiresVPN = savedVPN
        }
        for (name, body) in cases {
            if let failure = body() { fail("[expiry] \(name): \(failure)", &ok) } else { print("[expiry] PASS \(name)") }
        }
        print(ok ? "[expiry] ALL PASS" : "[expiry] FAILED")
        return ok
    }

    // MARK: Fixtures (ssh-keygen output, see the header)

    static let userCert = "ssh-ed25519-cert-v01@openssh.com AAAAIHNzaC1lZDI1NTE5LWNlcnQtdjAxQG9wZW5zc2guY29tAAAAICayonupWbjgAZmbCJwVonnT05PFx8clAl+q+T/PugY2AAAAIEtdywQtYtLWlD7N2ogKUXdJmMOnBdgryWj9bp8ZU1nYAAAAAAAAAAAAAAABAAAAC29wcy1lZDI1NTE5AAAAEQAAAANvcHMAAAAGZGVwbG95AAAAAGrmgQAAAAAAaxICgAAAAAAAAACCAAAAFXBlcm1pdC1YMTEtZm9yd2FyZGluZwAAAAAAAAAXcGVybWl0LWFnZW50LWZvcndhcmRpbmcAAAAAAAAAFnBlcm1pdC1wb3J0LWZvcndhcmRpbmcAAAAAAAAACnBlcm1pdC1wdHkAAAAAAAAADnBlcm1pdC11c2VyLXJjAAAAAAAAAAAAAAAzAAAAC3NzaC1lZDI1NTE5AAAAINbRLEvXQsanigQzUXKhztZh11CxWx/5brkT2LjM3nJaAAAAUwAAAAtzc2gtZWQyNTUxOQAAAEA5UmUmubFMt02/POecRfiqrtVPCdoOIG0duTVXL32+op8PUot99fERaJtLOW7rG3EeIhbGytzxVr5xz1efqkcO ops"
    static let hostCert = "ssh-ed25519-cert-v01@openssh.com AAAAIHNzaC1lZDI1NTE5LWNlcnQtdjAxQG9wZW5zc2guY29tAAAAILwYNWKrbZxLfQUN+KdUr+TV0qkfcRbNBbHaouE6lmzvAAAAIEtdywQtYtLWlD7N2ogKUXdJmMOnBdgryWj9bp8ZU1nYAAAAAAAAAAAAAAACAAAAB2Jhc3Rpb24AAAAcAAAAGGJhc3Rpb24uc3RnLmV4YW1wbGUudGVzdAAAAABq5oEA//////////8AAAAAAAAAAAAAAAAAAAAzAAAAC3NzaC1lZDI1NTE5AAAAINbRLEvXQsanigQzUXKhztZh11CxWx/5brkT2LjM3nJaAAAAUwAAAAtzc2gtZWQyNTUxOQAAAEDYTtYkfkVtY5OiZqOrb9IJXboqKpRadJJF1tcxglHEDc0N8fi/6HB1vaYdUATIfHPwlFonCPZA2vygO0ztBHcN ops"
    static let caFingerprint = "SHA256:hCOkAf/heRnCIfm1kxhI1603DGGwcvO1qRdFM+gXPGo"

    static func iso(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

    /// Local noon on a fixed day, so no runner's time zone moves "today".
    static func noon(_ day: String) -> Date {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        return Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))!
    }

    static func tlsItem(_ address: String, expires: Date?, state: ExpiryItem.State = .expires) -> ExpiryItem {
        ExpiryItem(id: "tls:\(address):443", kind: .tls, label: "\(address):443", detail: "x \u{00B7} y",
                   state: state, expiresAt: expires, reason: nil, ownerID: nil)
    }

    // MARK: Cases

    static func test_userCertificate() -> String? {
        guard let cert = SSHCertificateParser.parse(userCert) else { return "the fixture did not parse" }
        guard cert.kind == .user else { return "expected a user certificate" }
        guard cert.keyID == "ops-ed25519" else { return "key id \(cert.keyID)" }
        guard cert.principals == ["ops", "deploy"] else { return "principals \(cert.principals)" }
        guard cert.validAfter == iso("2026-11-01T00:00:00Z") else { return "valid after \(String(describing: cert.validAfter))" }
        guard cert.validBefore == iso("2026-12-04T00:00:00Z") else { return "valid before \(String(describing: cert.validBefore))" }
        guard cert.signingKeyFingerprint == caFingerprint else { return "CA fingerprint \(cert.signingKeyFingerprint)" }
        // A saved key with the CA's fingerprint names the signer.
        let ca = SSHKey(label: "ops-ca", type: .ed25519, publicKey: "ssh-ed25519 AAAA", fingerprint: caFingerprint)
        let user = SSHKey(label: "ops-ed25519", type: .ed25519, publicKey: "ssh-ed25519 BBBB", fingerprint: "SHA256:x",
                          certificate: userCert)
        let items = ExpirySources.items(for: [ca, user])
        guard let item = items.first(where: { $0.label == "ops-ed25519" }),
              item.detail == "SSH certificate \u{00B7} signed by ops-ca \u{00B7} principals: ops, deploy",
              item.state == .expires, item.kind == .sshCertificate else {
            return "the key's expiry item is wrong: \(items)"
        }
        guard items.first(where: { $0.label == "ops-ca" })?.state == .noExpiry else { return "a plain key should read No expiry" }
        return nil
    }

    static func test_hostCertificate() -> String? {
        guard let cert = SSHCertificateParser.parse(hostCert) else { return "the fixture did not parse" }
        guard cert.kind == .host, cert.principals == ["bastion.stg.example.test"] else { return "fields \(cert)" }
        guard cert.validBefore == nil else { return "a forever certificate should have no expiry" }
        return nil
    }

    static func test_garbage() -> String? {
        if SSHCertificateParser.parse("ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAINbRLEvXQsanigQzUXKhztZh11CxWx/5brkT2LjM3nJa") != nil {
            return "a plain public key parsed as a certificate"
        }
        let truncated = String(userCert.prefix(120))
        if SSHCertificateParser.parse(truncated) != nil { return "a truncated certificate parsed" }
        let key = SSHKey(label: "bad", type: .ed25519, publicKey: "", fingerprint: "", certificate: truncated)
        return ExpirySources.items(for: [key]).first?.state == .unknown ? nil : "an unreadable certificate should be unknown"
    }

    static func test_policy() -> String? {
        let now = noon("2026-11-22")
        let soon = tlsItem("grafana.example.test", expires: noon("2026-12-06"))   // 14 days
        let later = tlsItem("edge-01.example.test", expires: noon("2027-02-14"))
        let unknown = tlsItem("db", expires: nil, state: .unknown)
        let actions = ExpiryReminderPolicy.actions(items: [soon, later, unknown], filed: [:], now: now, leadDays: 14)
        guard actions == [.file(soon)] else { return "expected one filing, got \(actions)" }
        // The window edge has discriminating power: 15 days out files nothing.
        let fifteen = tlsItem("x", expires: noon("2026-12-07"))
        guard ExpiryReminderPolicy.actions(items: [fifteen], filed: [:], now: now, leadDays: 14).isEmpty else {
            return "15 days out should not file with a 14-day lead"
        }
        let filed = ["tls:grafana.example.test:443": ExpiryFiledTask(taskID: "t1", expiresAt: noon("2026-12-06"), filedAt: now)]
        guard ExpiryReminderPolicy.actions(items: [soon], filed: filed, now: now, leadDays: 14).isEmpty else {
            return "a filed certificate was filed again"
        }
        let renewed = tlsItem("grafana.example.test", expires: noon("2027-03-06"))
        guard ExpiryReminderPolicy.actions(items: [renewed], filed: filed, now: now, leadDays: 14)
                == [.close(itemID: renewed.id, taskID: "t1")] else {
            return "a renewed certificate should close its task"
        }
        let unknownNow = tlsItem("grafana.example.test", expires: nil, state: .unknown)
        guard ExpiryReminderPolicy.actions(items: [unknownNow], filed: filed, now: now, leadDays: 14).isEmpty else {
            return "an unknown reading closed a task"
        }
        return nil
    }

    static func test_schedule() -> String? {
        let cal = Calendar.current
        let today6 = cal.date(bySettingHour: 6, minute: 0, second: 0, of: noon("2026-11-22"))!
        let morning = today6.addingTimeInterval(3600)
        guard ExpiryReminderMonitor.isDue(lastCheckedAt: nil, now: morning) else { return "never checked should be due" }
        guard ExpiryReminderMonitor.isDue(lastCheckedAt: today6.addingTimeInterval(-600), now: morning) else {
            return "a check from before 06:00 should be due after it"
        }
        guard !ExpiryReminderMonitor.isDue(lastCheckedAt: today6.addingTimeInterval(60), now: morning) else {
            return "a check after 06:00 today should not run again"
        }
        let early = today6.addingTimeInterval(-3600)
        guard !ExpiryReminderMonitor.isDue(lastCheckedAt: today6.addingTimeInterval(-7200 - 3600 * 12), now: early) else {
            return "yesterday afternoon's check is still current before 06:00"
        }
        return nil
    }

    static func test_words() -> String? {
        let now = noon("2026-11-25")
        let s1 = ExpiryWords.status(for: tlsItem("a", expires: noon("2026-12-04")), now: now, leadDays: 14)
        guard s1.text == "Expires 4 Dec \u{00B7} 9 days", s1.tint == .warn else { return "soon: \(s1)" }
        let s2 = ExpiryWords.status(for: tlsItem("a", expires: noon("2027-01-26")), now: now, leadDays: 14)
        guard s2.text == "62 days", s2.tint == .good else { return "later: \(s2)" }
        let s3 = ExpiryWords.status(for: tlsItem("a", expires: nil, state: .unknown), now: now, leadDays: 14)
        guard s3.text == "Unknown, not OK", s3.tint != .good else { return "unknown: \(s3)" }
        let head = ExpiryWords.headline(items: [tlsItem("a", expires: noon("2026-12-04")),
                                                tlsItem("b", expires: noon("2026-12-06")),
                                                tlsItem("c", expires: noon("2027-01-26"))], now: now, leadDays: 14)
        return head == "2 expire within 14 days." ? nil : "headline: \(head)"
    }

    /// A monitor over a scratch `ShiftStore`, one key with the user cert and
    /// the given TLS answers.
    /// The network the suite's checks run on, trusted unless a case says not.
    static let office = ExpiryNetwork(id: "router-mac:a4:83:e7:10:20:30",
                                      name: "corp.example.test \u{00B7} router 10.20.0.1 on en0")

    /// `markAll` (FR5-S-05): every host is marked as having a web
    /// certificate and the office network is trusted, which is what the cases
    /// written before that change are about. They test filing and the
    /// schedule, not which hosts are probed.
    static func withMonitor(answers: [String: TLSExpiryProbe.Outcome], hosts: [Host], markAll: Bool = true,
                            _ body: (ExpiryReminderMonitor, ShiftStore, Probed) -> String?) -> String? {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("expiry-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let saved = ProcessInfo.processInfo.environment["FM_SHIFT_DIR"]
        setenv("FM_SHIFT_DIR", dir.appendingPathComponent("shift").path, 1)
        defer { if let saved { setenv("FM_SHIFT_DIR", saved, 1) } else { unsetenv("FM_SHIFT_DIR") } }
        let shift = ShiftStore()
        var project = ShiftProject.fresh()
        project.name = "Infra hardening"
        shift.addProject(project)
        AppSettings.shared.expiryProjectID = project.id
        AppSettings.shared.expiryLeadDays = 14
        let key = SSHKey(label: "ops-ed25519", type: .ed25519, publicKey: "ssh-ed25519 BBBB", fingerprint: "SHA256:x",
                         certificate: userCert)
        let monitor = ExpiryReminderMonitor(store: ExpiryReminderStore(directory: dir.appendingPathComponent("expiry")),
                                            keys: { [key] }, hosts: { hosts }, shiftStore: shift)
        let probed = Probed()
        monitor.probe = { address, done in
            probed.addresses.append(address)
            done(answers[address] ?? .failed("connection refused"))
        }
        monitor.network = { office }
        monitor.vpnConnected = { false }
        AppSettings.shared.expiryRequiresVPN = false
        if markAll {
            monitor.store.update { state in
                for host in hosts { state.webCertificateHosts[host.address.lowercased()] = true }
                state.trustedNetworks = [ExpiryTrustedNetwork(id: office.id, name: office.name)]
            }
        }
        return body(monitor, shift, probed)
    }

    final class Probed { var addresses: [String] = [] }

    static func runCheck(_ monitor: ExpiryReminderMonitor, discover: Bool = false) {
        var finished = false
        monitor.check(discover: discover) { finished = true }
        let deadline = Date().addingTimeInterval(5)
        while !finished, Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
    }

    static func test_monitorFilesAndCloses() -> String? {
        AppSettings.shared.expiryChecksTLS = true
        let grafana = Host(label: "grafana", address: "grafana.example.test", username: "ops")
        var answers: [String: TLSExpiryProbe.Outcome] = [
            "grafana.example.test": .certificate(notAfter: noon("2026-12-06"), subject: "CN=*.example.test",
                                                 issuer: "C=US, O=Let's Encrypt, CN=R11"),
        ]
        return withMonitor(answers: answers, hosts: [grafana]) { monitor, shift, _ in
            monitor.now = { noon("2026-11-22") }
            runCheck(monitor)
            let tasks = shift.activeTasks.filter { $0.tags.contains("expiry") }
            guard tasks.count == 2 else { return "expected 2 filed tasks (SSH cert and TLS), got \(tasks.map(\.title))" }
            guard let tls = tasks.first(where: { $0.title == "Renew the TLS certificate for grafana.example.test" }) else {
                return "the TLS task is missing: \(tasks.map(\.title))"
            }
            guard tls.dueDate == "2026-12-06", tls.projectID == AppSettings.shared.expiryProjectID else {
                return "the TLS task is due \(tls.dueDate ?? "nil") in \(tls.projectID ?? "nil")"
            }
            let item = monitor.store.state.items.first { $0.kind == .tls }
            guard item?.detail == "*.example.test \u{00B7} R11" else { return "TLS detail \(item?.detail ?? "nil")" }
            guard GrandLineNotificationCenter.shared.entries.contains(where: {
                $0.id == ExpiryReminderMonitor.bellID("tls:grafana.example.test:443")
            }) else { return "no bell entry for the filing" }
            // Again: nothing new is filed.
            runCheck(monitor)
            guard shift.activeTasks.filter({ $0.tags.contains("expiry") }).count == 2 else { return "a second check filed again" }
            // Renewed: the TLS task completes and its bell clears.
            answers["grafana.example.test"] = .certificate(notAfter: noon("2027-03-06"), subject: "CN=*.example.test", issuer: "CN=R11")
            monitor.probe = { address, done in done(answers[address] ?? .failed("x")) }
            runCheck(monitor)
            guard !shift.activeTasks.contains(where: { $0.id == tls.id && $0.status != .completed }) else {
                return "a renewed certificate did not close its task"
            }
            guard !GrandLineNotificationCenter.shared.entries.contains(where: {
                $0.id == ExpiryReminderMonitor.bellID("tls:grafana.example.test:443")
            }) else { return "the bell entry outlived the renewal" }
            return nil
        }
    }

    static func test_unreachableHost() -> String? {
        AppSettings.shared.expiryChecksTLS = true
        let db = Host(label: "db-replica-eu", address: "db-replica-eu", username: "ops")
        return withMonitor(answers: [:], hosts: [db]) { monitor, shift, _ in
            monitor.now = { noon("2026-10-01") } // the SSH cert is outside the window
            runCheck(monitor)
            guard let item = monitor.store.state.items.first(where: { $0.kind == .tls }) else { return "no TLS item" }
            guard item.state == .unknown, item.detail == "Could not connect: connection refused" else {
                return "unreachable reads \(item.state) / \(item.detail)"
            }
            return shift.activeTasks.contains(where: { $0.tags.contains("expiry") }) ? "an unknown host filed a task" : nil
        }
    }

    static func test_tlsOff() -> String? {
        AppSettings.shared.expiryChecksTLS = false
        defer { AppSettings.shared.expiryChecksTLS = true }
        let grafana = Host(label: "grafana", address: "grafana.example.test", username: "ops")
        return withMonitor(answers: [:], hosts: [grafana]) { monitor, _, probed in
            runCheck(monitor)
            return probed.addresses.isEmpty ? nil : "the probe ran with TLS checks off: \(probed.addresses)"
        }
    }

    static func test_keysTabWiring() -> String? {
        guard let dir = SelfTestSources.appSourceDirectory() else {
            print("[expiry] SKIP wiring guard: no app sources")
            return nil
        }
        func read(_ name: String) -> String { (try? String(contentsOf: dir.appendingPathComponent(name), encoding: .utf8)) ?? "" }
        let keys = read("HostsController+Keys.swift")
        guard keys.contains("sections.append(.init(title: \"TLS on saved hosts\", cards: tls.map(tlsExpiryCard)))") else {
            return "the Keys grid no longer draws the TLS section"
        }
        guard keys.contains("card.status = ExpiryWords.status(for: expiry") else { return "key cards no longer show expiry" }
        let workspace = read("Workspace.swift")
        guard workspace.contains("expiryMonitor.start()"), workspace.contains("hostsPanel.expiryMonitor = expiryMonitor") else {
            return "the workspace no longer starts the monitor or hands it to the Keys tab"
        }
        return nil
    }

    // MARK: FR5-UI-11

    /// Every saved host was probed on 443, and a bastion or a database
    /// replica that answers nothing there was a red "Unknown, not OK" card
    /// for good. Three days running of refusals or timeouts fold it into
    /// "Not serving TLS"; a day counts once, an answer clears it, and a
    /// failure that says nothing about the host (a TLS error) leaves it.
    static func test_notServingTLS() -> String? {
        AppSettings.shared.expiryChecksTLS = true
        let db = Host(label: "db-replica-eu", address: "db-replica-eu", username: "ops")
        let bad = Host(label: "legacy", address: "legacy.example.test", username: "ops")
        let answers: [String: TLSExpiryProbe.Outcome] = ["legacy.example.test": .failed("certificate is not trusted")]
        return withMonitor(answers: answers, hosts: [db, bad]) { monitor, _, _ in
            func streak() -> Int { monitor.store.state.unreachable["db-replica-eu"]?.days ?? 0 }
            func folded() -> Bool {
                monitor.store.state.items.first { $0.tlsAddress == "db-replica-eu" }.map(monitor.store.state.isNotServingTLS) ?? false
            }
            for (day, expected) in [("2026-12-08", 1), ("2026-12-08", 1), ("2026-12-09", 2)] {
                monitor.now = { noon(day) }
                runCheck(monitor)
                guard streak() == expected else { return "on \(day) the streak is \(streak()), want \(expected)" }
                guard !folded() else { return "folded after \(expected) days" }
            }
            monitor.now = { noon("2026-12-10") }
            runCheck(monitor)
            guard streak() == 3, folded() else { return "after three days the host is not folded (\(streak()) days)" }
            guard monitor.store.state.unreachable["legacy.example.test"] == nil else {
                return "a TLS error counted as not serving TLS"
            }
            // An answer clears it.
            monitor.probe = { address, done in
                done(address == "db-replica-eu" ? .certificate(notAfter: noon("2027-03-01"), subject: "CN=db", issuer: "CN=CA")
                     : .failed("certificate is not trusted"))
            }
            monitor.now = { noon("2026-12-11") }
            runCheck(monitor)
            guard streak() == 0, !folded() else { return "an answer kept the streak at \(streak())" }
            // GL-01: a state file from before the streaks still reads.
            let old = #"{"items":[],"filed":{},"webCertificateHosts":{"db-replica-eu":true}}"#
            guard let decoded = try? JSONDecoder().decode(ExpiryState.self, from: Data(old.utf8)),
                  decoded.unreachable.isEmpty, decoded.webCertificateHosts["db-replica-eu"] == true else {
                return "an older state file no longer decodes"
            }
            // The Keys tab folds them and the hero stops counting them.
            guard let dir = SelfTestSources.appSourceDirectory() else { return nil }
            let expiry = (try? String(contentsOf: dir.appendingPathComponent("HostsController+Expiry.swift"), encoding: .utf8)) ?? ""
            let keys = (try? String(contentsOf: dir.appendingPathComponent("HostsController+Keys.swift"), encoding: .utf8)) ?? ""
            guard expiry.contains("state.isMarked($0)) && !state.isNotServingTLS($0)"),
                  keys.contains("if let notServing { sections.append(notServing) }") else {
                return "the Keys tab no longer folds a host that is not serving TLS"
            }
            return nil
        }
    }

    // MARK: FR5-B-05

    /// Lets the schedule decide, then waits for any check it started.
    static func runIfDueAndWait(_ monitor: ExpiryReminderMonitor) {
        monitor.runIfDue()
        let deadline = Date().addingTimeInterval(5)
        repeat { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) } while monitor.isChecking && Date() < deadline
    }

    static func test_offlineCheckIsRetried() -> String? {
        AppSettings.shared.expiryChecksTLS = true
        let vpnOnly = Host(label: "vault", address: "vault.corp.example.test", username: "ops")
        return withMonitor(answers: [:], hosts: [vpnOnly]) { monitor, _, probed in
            var answer: TLSExpiryProbe.Outcome = .failed(TLSExpiryProbe.Reason.offline)
            monitor.probe = { address, done in probed.addresses.append(address); done(answer) }
            monitor.now = { noon("2026-10-01") }
            // The lid opens before Wi-Fi: the first check of the day fails.
            runIfDueAndWait(monitor)
            guard probed.addresses.count == 1, monitor.store.state.lastCheckedAt != nil else {
                return "fixture: the first check did not run (\(probed.addresses))"
            }
            guard monitor.store.state.lastCompleteCheckAt == nil else { return "a check the network spoiled counted as complete" }
            // The half-hour tick tries again, still offline.
            monitor.now = { noon("2026-10-01").addingTimeInterval(1800) }
            runIfDueAndWait(monitor)
            guard probed.addresses.count == 2 else { return "the next tick did not try again (\(probed.addresses.count) probes)" }
            // The VPN comes up: a new path tries again, and this one counts.
            answer = .certificate(notAfter: noon("2027-06-01"), subject: "CN=vault", issuer: "CN=Corp CA")
            monitor.networkPathChanged()
            let deadline = Date().addingTimeInterval(5)
            repeat { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) } while monitor.isChecking && Date() < deadline
            guard probed.addresses.count == 3, monitor.store.state.lastCompleteCheckAt != nil else {
                return "a new network path did not run the check again (\(probed.addresses.count) probes)"
            }
            runIfDueAndWait(monitor)
            guard probed.addresses.count == 3 else { return "a complete check was run again the same day" }
            // A server that answers without a certificate is not the network:
            // that check is complete.
            answer = .failed("no certificate was offered")
            monitor.now = { noon("2026-10-02") }
            runIfDueAndWait(monitor)
            guard probed.addresses.count == 4,
                  monitor.store.state.lastCompleteCheckAt.map({ $0 >= noon("2026-10-02") }) == true else {
                return "a check whose only failure was not the network did not count"
            }
            // The live half of "a new path tries again" is NWPathMonitor,
            // which a suite cannot drive, so its wiring is a source guard.
            if let dir = SelfTestSources.appSourceDirectory() {
                let text = (try? String(contentsOf: dir.appendingPathComponent("ExpiryReminders.swift"), encoding: .utf8)) ?? ""
                guard text.contains("paths.pathUpdateHandler = { path in monitor?.pathUpdated(satisfied:"),
                      text.contains("if satisfied { networkPathChanged() }") else {
                    return "the monitor no longer tries again when the network path changes"
                }
            }
            // An older state file has no complete check, and reads as due.
            let old = try? JSONDecoder().decode(ExpiryState.self, from: Data(#"{"items":[],"filed":{}}"#.utf8))
            guard let old, old.lastCompleteCheckAt == nil else { return "an older state file did not decode" }
            return TLSExpiryProbe.isNetworkFailure(TLSExpiryProbe.describe(URLError(.notConnectedToInternet)))
                && !TLSExpiryProbe.isNetworkFailure(TLSExpiryProbe.describe(URLError(.secureConnectionFailed)))
                ? nil : "the probe's own reasons are classified wrongly"
        }
    }

    static func test_probeLimit() -> String? {
        AppSettings.shared.expiryChecksTLS = true
        let hosts = (0..<20).map { Host(label: "h\($0)", address: "h\($0).example.test", username: "ops") }
        return withMonitor(answers: [:], hosts: hosts) { monitor, _, probed in
            var pending: [() -> Void] = []
            var inFlight = 0, most = 0
            monitor.probe = { address, done in
                probed.addresses.append(address)
                inFlight += 1
                most = max(most, inFlight)
                pending.append { inFlight -= 1; done(.certificate(notAfter: noon("2027-06-01"), subject: "CN=x", issuer: "CN=y")) }
            }
            monitor.now = { noon("2026-10-01") }
            var finished = false
            monitor.check { finished = true }
            guard probed.addresses.count == ExpiryReminderMonitor.maxConcurrentProbes else {
                return "\(probed.addresses.count) probes started at once, want \(ExpiryReminderMonitor.maxConcurrentProbes)"
            }
            while !pending.isEmpty { pending.removeFirst()() }
            let deadline = Date().addingTimeInterval(5)
            while !finished, Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
            guard finished, Set(probed.addresses).count == 20 else {
                return "the check did not probe every host (\(Set(probed.addresses).count)) or never finished"
            }
            guard most <= ExpiryReminderMonitor.maxConcurrentProbes else { return "\(most) probes ran at once" }
            return monitor.store.state.items.filter { $0.kind == .tls }.count == 20 ? nil : "not every host has an item"
        }
    }
    // MARK: FR5-S-05

    static func certificate(_ day: String) -> TLSExpiryProbe.Outcome {
        .certificate(notAfter: noon(day), subject: "CN=*.example.test", issuer: "CN=R11")
    }

    /// The report's case: every saved host was probed each morning, a
    /// production database included. Now only the marked ones are.
    static func test_onlyMarkedHosts() -> String? {
        AppSettings.shared.expiryChecksTLS = true
        let web = Host(label: "grafana", address: "grafana.example.test", username: "ops")
        let undecided = Host(label: "build", address: "build.example.test", username: "ops")
        let database = Host(label: "db-primary", address: "db-primary.prod.example.test", username: "ops")
        let answers = ["grafana.example.test": certificate("2027-06-01"), "build.example.test": certificate("2027-06-01")]
        return withMonitor(answers: answers, hosts: [web, undecided, database], markAll: false) { monitor, _, probed in
            monitor.now = { noon("2026-10-01") }
            monitor.store.update { state in
                state.webCertificateHosts = ["grafana.example.test": true, "db-primary.prod.example.test": false]
                state.trustedNetworks = [ExpiryTrustedNetwork(id: office.id, name: office.name)]
            }
            runIfDueAndWait(monitor)
            guard probed.addresses == ["grafana.example.test"] else {
                return "the daily check probed \(probed.addresses), not only the marked host"
            }
            // Check now looks at the undecided host too, never the declined one.
            probed.addresses.removeAll()
            runCheck(monitor, discover: true)
            guard Set(probed.addresses) == ["grafana.example.test", "build.example.test"] else {
                return "Check now probed \(probed.addresses)"
            }
            let pure = ExpiryReminderMonitor.tlsTargets(all: ExpirySources.tlsTargets(for: [web, undecided, database]),
                                                        marks: ["grafana.example.test": true,
                                                                "db-primary.prod.example.test": false],
                                                        discover: true).map(\.address)
            return pure == ["grafana.example.test", "build.example.test"] ? nil : "the target rule picked \(pure)"
        }
    }

    static func test_offerAndMark() -> String? {
        AppSettings.shared.expiryChecksTLS = true
        let build = Host(label: "build", address: "build.example.test", username: "ops")
        let db = Host(label: "db", address: "db.example.test", username: "ops")
        // Inside the lead window, so a marked host would file a task.
        let answers = ["build.example.test": certificate("2026-10-08"), "db.example.test": certificate("2026-10-09")]
        return withMonitor(answers: answers, hosts: [build, db], markAll: false) { monitor, shift, probed in
            monitor.now = { noon("2026-10-01") }
            monitor.store.update { $0.trustedNetworks = [ExpiryTrustedNetwork(id: office.id, name: office.name)] }
            runCheck(monitor, discover: true)
            let state = monitor.store.state
            guard let offer = state.items.first(where: { $0.tlsAddress == "build.example.test" }), state.isOffer(offer) else {
                return "a host that answered with a certificate was not offered: \(state.items.map(\.id))"
            }
            guard !shift.activeTasks.contains(where: { $0.title.contains("build.example.test") }) else {
                return "an offer filed a task before it was marked"
            }
            // Marked: it is checked now and its task is filed.
            monitor.setWebCertificate(true, address: "Build.Example.Test ")
            let deadline = Date().addingTimeInterval(5)
            repeat { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) } while monitor.isChecking && Date() < deadline
            guard monitor.store.state.webCertificateHosts["build.example.test"] == true,
                  shift.activeTasks.contains(where: { $0.title == "Renew the TLS certificate for build.example.test" }) else {
                return "marking a host did not check it and file its task"
            }
            // Turned down: its reading goes, and it is never probed again.
            monitor.setWebCertificate(false, address: "db.example.test")
            guard !monitor.store.state.items.contains(where: { $0.tlsAddress == "db.example.test" }) else {
                return "a host turned down still shows its reading"
            }
            probed.addresses.removeAll()
            runCheck(monitor, discover: true)
            guard !probed.addresses.contains("db.example.test") else { return "a host turned down was probed again" }
            // An older state file has no marks and no trusted networks.
            let old = try? JSONDecoder().decode(ExpiryState.self, from: Data(#"{"items":[],"filed":{}}"#.utf8))
            guard let old, old.webCertificateHosts.isEmpty, old.trustedNetworks.isEmpty, old.tlsSkipReason == nil else {
                return "an older state file did not decode"
            }
            return nil
        }
    }

    static func test_networkGate() -> String? {
        AppSettings.shared.expiryChecksTLS = true
        // The rule.
        let trusted = [ExpiryTrustedNetwork(id: office.id, name: office.name)]
        let cafe = ExpiryNetwork(id: "router-mac:00:11:22:33:44:55", name: "router 192.168.1.1 on en0")
        guard ExpiryTLSGate.verdict(network: office, trusted: trusted, requiresVPN: false, vpnConnected: false) == .run,
              ExpiryTLSGate.verdict(network: cafe, trusted: trusted, requiresVPN: false, vpnConnected: true)
                == .skip(ExpiryTLSGate.untrusted),
              ExpiryTLSGate.verdict(network: nil, trusted: trusted, requiresVPN: false, vpnConnected: false)
                == .skip(ExpiryTLSGate.noNetwork),
              ExpiryTLSGate.verdict(network: office, trusted: trusted, requiresVPN: true, vpnConnected: false)
                == .skip(ExpiryTLSGate.noVPN),
              ExpiryTLSGate.verdict(network: office, trusted: trusted, requiresVPN: true, vpnConnected: true) == .run,
              ExpiryTLSGate.verdict(network: office, trusted: [], requiresVPN: false, vpnConnected: false)
                == .skip(ExpiryTLSGate.untrusted) else {
            return "the gate's rule is wrong"
        }
        let grafana = Host(label: "grafana", address: "grafana.example.test", username: "ops")
        var answer = certificate("2027-06-01")
        return withMonitor(answers: [:], hosts: [grafana]) { monitor, _, probed in
            monitor.probe = { address, done in probed.addresses.append(address); done(answer) }
            monitor.now = { noon("2026-10-01") }
            runIfDueAndWait(monitor)
            guard probed.addresses.count == 1 else { return "fixture: the trusted network did not probe" }
            // The next morning, on a cafe's network.
            var here: ExpiryNetwork? = cafe
            monitor.network = { here }
            answer = certificate("2027-09-01")
            monitor.now = { noon("2026-10-02") }
            runIfDueAndWait(monitor)
            let state = monitor.store.state
            guard probed.addresses.count == 1 else { return "the check probed from a network nobody trusted" }
            guard state.tlsSkipReason == ExpiryTLSGate.untrusted else { return "the skip reason is \(state.tlsSkipReason ?? "nil")" }
            guard state.lastCompleteCheckAt.map({ $0 < noon("2026-10-02") }) == true else {
                return "a check that skipped TLS counted as the day's"
            }
            guard state.items.first(where: { $0.tlsAddress == "grafana.example.test" })?.expiresAt == noon("2027-06-01") else {
                return "the last reading was not kept through the skip"
            }
            // Back at the office: a new path runs it, and it counts.
            here = office
            monitor.networkPathChanged()
            let deadline = Date().addingTimeInterval(5)
            repeat { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) } while monitor.isChecking && Date() < deadline
            guard probed.addresses.count == 2, monitor.store.state.tlsSkipReason == nil,
                  monitor.store.state.items.first(where: { $0.kind == .tls })?.expiresAt == noon("2027-09-01") else {
                return "back on the trusted network the check did not run (\(probed.addresses.count) probes)"
            }
            // A VPN that is required and missing skips it too.
            AppSettings.shared.expiryRequiresVPN = true
            defer { AppSettings.shared.expiryRequiresVPN = false }
            monitor.now = { noon("2026-10-03") }
            runIfDueAndWait(monitor)
            guard probed.addresses.count == 2, monitor.store.state.tlsSkipReason == ExpiryTLSGate.noVPN else {
                return "a missing VPN did not skip the check (\(probed.addresses.count) probes)"
            }
            monitor.vpnConnected = { true }
            monitor.networkPathChanged()
            let deadline2 = Date().addingTimeInterval(5)
            repeat { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) } while monitor.isChecking && Date() < deadline2
            guard probed.addresses.count == 3 else { return "with the VPN up the check did not run" }
            // The words the hero uses.
            return ExpiryWords.tlsSkipped(ExpiryTLSGate.untrusted) == "TLS was not checked: this network is not one you trust."
                ? nil : "the hero's words: \(ExpiryWords.tlsSkipped(ExpiryTLSGate.untrusted))"
        }
    }

    static func test_networkIdentity() -> String? {
        let home = ExpiryNetwork.make(router: "192.168.1.1", interface: "en0", routerMAC: "A4:83:E7:10:20:30", domain: "Home.LAN")
        let cafe = ExpiryNetwork.make(router: "192.168.1.1", interface: "en0", routerMAC: "00:11:22:33:44:55", domain: nil)
        guard home.id == "router-mac:a4:83:e7:10:20:30", home.name == "home.lan \u{00B7} router 192.168.1.1 on en0" else {
            return "home reads \(home)"
        }
        guard home.id != cafe.id else { return "two routers at 192.168.1.1 read as one network" }
        let unknown = ExpiryNetwork.make(router: "10.0.0.1", interface: "en7", routerMAC: nil, domain: " ")
        guard unknown.id == "router:10.0.0.1|domain:", unknown.name == "router 10.0.0.1 on en7" else {
            return "without a hardware address: \(unknown)"
        }
        // The live reader sends nothing; whatever this machine is on, its
        // answer has one of the two shapes.
        if let live = ExpiryNetworkReader.current() {
            guard live.id.hasPrefix("router-mac:") || live.id.hasPrefix("router:") else { return "the live id is \(live.id)" }
            print("[expiry] this machine: \(live.name), id \(live.id.hasPrefix("router-mac:") ? "by hardware address" : "by address"), VPN \(ExpiryNetworkReader.vpnConnected())")
        } else {
            print("[expiry] this machine is on no network")
        }
        return ExpiryNetworkReader.hardwareAddress(of: "not an address") == nil ? nil : "a bad address had a hardware address"
    }

    static func test_panelSwitches() -> String? {
        var trusted: [Bool] = []
        var changes = 0
        let panel = ExpiryRemindersPanel(projects: [], network: office, networkTrusted: false,
                                         onTrustChanged: { trusted.append($0) }, onChange: { changes += 1 })
        guard panel.debugNetworkLine == "This network: \(office.name).", !panel.debugTrustToggle.isOn else {
            return "the panel says \(panel.debugNetworkLine ?? "nil")"
        }
        _ = panel.debugTrustToggle.accessibilityPerformPress()
        guard trusted == [true], changes == 1 else { return "trusting the network reached \(trusted), \(changes) changes" }
        AppSettings.shared.expiryRequiresVPN = false
        _ = panel.debugVPNToggle.accessibilityPerformPress()
        guard AppSettings.shared.expiryRequiresVPN else { return "the VPN switch did not reach the setting" }
        AppSettings.shared.expiryRequiresVPN = false
        // Off any network there is nothing to trust.
        let offline = ExpiryRemindersPanel(projects: [], network: nil, onChange: {})
        guard !offline.debugTrustToggle.isEnabled, offline.debugNetworkLine?.hasPrefix("This Mac is not on a network") == true else {
            return "off any network the trust switch is live"
        }
        // The Keys tab's wiring: Check now discovers, and the cards mark.
        guard let dir = SelfTestSources.appSourceDirectory() else { print("[expiry] SKIP panel guards"); return nil }
        let text = (try? String(contentsOf: dir.appendingPathComponent("HostsController+Expiry.swift"), encoding: .utf8)) ?? ""
        guard text.contains("expiryMonitor?.check(discover: true)"),
              text.contains("if expiryState?.isOffer(item) == true { return tlsOfferCard(item) }"),
              text.contains("self?.expiryMonitor?.setWebCertificate(true, address: address)"),
              text.contains("monitor?.setTrusted(trusted, network: network)") else {
            return "the Keys tab no longer discovers on Check now, offers, marks or trusts"
        }
        return nil
    }
}

#endif
