// Grand Line - native macOS app.
//
// The Calendar's page half: a real `TaskCalendarController` (Tasks' Calendar
// view, mounted on its own here) over a scratch store, in a real window, with
// the real vendored Schedule-X page loaded in a real `WKWebView`.
//
// Everything here is read back from the page's own DOM, never from what the
// native side believes it sent:
//
//   - the page is not loaded until the calendar is first shown (a session
//     that never opens the calendar pays nothing);
//   - the captain's card is what is drawn: the period's title, the filled
//     pill for the showing view, the weekday row, the legend, dimmed days
//     outside the month, raised day cells and today as a pill;
//   - the store's tasks render as Schedule-X events, a projection is drawn
//     faint and a real task is not, and today is highlighted;
//   - **a real drag writes the real store**. The suite dispatches the same
//     mouse and drag events a pointer produces, on the event's own element,
//     so the drop goes through the vendored drag plugin, the 4.0.1 adapter,
//     `onEventUpdate`, the bridge, `ShiftController.rescheduleTask`, the
//     reschedule rule and `ShiftStore` - and then the task is read back from
//     the store. Done in the month grid and in the week view's time grid;
//   - a projection's drop asks which occurrences it moves, and Cancel writes
//     nothing; a repeating chip's drop asks too, and "Only this occurrence"
//     pins its slot;
//   - a click on an event reaches `onOpenTask` with the task's id, and a
//     follow-up's reaches `onOpenFollowUp`, and a drag moves its own date;
//   - a pill in the card and `show(scale:)` are one path: either moves the
//     other, and Agenda is the open-source list view;
//   - the Tasks page's filters reach the calendar (`taskFilter`), and
//     colouring by project paints each chip in its project's calendar;
//   - the card's own Next button pages, and paging re-reads the store;
//   - the page's CSS variables follow a live theme change, light and dark;
//   - hiding the page suspends it, and hiding it at zero width then showing
//     it again keeps the month on both sides (R4-BUG-01): a range report
//     moves the period and never the scale, and "+N more" opens its day
//     through the page's own view handler;
//   - **every open task has a place**: an undated-only store draws its tasks
//     in the Unscheduled tray, leaves every view's grid uncovered (no card
//     over it) and its caption never says "Nothing scheduled", a row's real Today button writes the date to
//     the store (read back from the store), the fold is remembered, and a
//     past month shows the task finished in it, read from `completed/`;
//   - **a check completes from the calendar** (the captain's decision 4A):
//     every real, open chip and Agenda row has one and no projection does,
//     a real press on a repeating task's check completes it and spawns the
//     next instance - read back from `active.yaml` and `completed/` through a
//     fresh store - without opening it or starting a drag, the toast's real
//     Undo puts the series back as it was, and a follow-up's check marks it
//     done.
//   - **drag and quick add** (tasks-calendar plan PR 7), each read back from
//     the store: a tray row dragged onto a month day is dated to it, and onto
//     a week view time slot is dated and timed to it; a chip dragged onto the
//     tray loses its date, in the month grid (HTML5, through the drag plugin)
//     and in the week view (mouse events), and is not also moved to the day
//     it crossed on the way; a repeating chip is refused; and a day's + opens
//     its quick add, the native parser's pills appear under it, and Return
//     adds the task with its time and repeat rule.
//   - **exceptions** (tasks-calendar plan PR 6), each read back from the
//     store: a projection dragged to another day through the dialog's "Only
//     this occurrence" skips its date and adds a one-off there, and Undo puts
//     both back; a right-click on a projection offers "Skip this occurrence",
//     which skips it and leaves a "Skipped" marker; a click on the marker
//     offers it back; and a projection dragged through "This and following"
//     ends the live rule and starts a new series on the drop.
//   - **Cal-8's heads** (the sidebar layout): the page hides its own header
//     and leaves each head's height at the top of its card, so the head and
//     the card share both edges and meet on a whole point, read from the
//     page's own rectangles in the month, week and folded states; the
//     weekday names stand over the grid's day numbers; the weekend is
//     shaded; the head's arrows and Today page the calendar; the head's fold
//     button folds the tray; and without the heads the page's header is back.
//
// The rule maths, the payload, the palette's contrast and the bundle's
// integrity are `ShiftCalendarSelfTest`, in CI's blocking lane.
//
// Run with `FM_RUN_SHIFT_CALENDAR_VIEW_TESTS=1 .build/debug/GrandLine`.

#if FM_SELFTESTS

import AppKit
import WebKit

enum ShiftCalendarViewSelfTest {

    static func run() -> Bool {
        NSApplication.shared.setActivationPolicy(.accessory)
        var failures: [String] = []

        func check(_ condition: Bool, _ message: String) {
            SelfTestAssertions.record(condition, message, into: &failures)
        }

        guard ShiftCalendarAssets.webDirectory() != nil else {
            print("[ShiftCalendarViewSelfTest] no Schedule-X bundle - run native/Scripts/build-schedule-x-web.sh")
            return false
        }

        let themeBefore = ThemeManager.shared.theme
        // AGENTS.md's hermeticity rule: this suite changes the theme, so it
        // captures and restores it.
        defer { ThemeManager.shared.setTheme(themeBefore) }
        ThemeManager.shared.setTheme(HelmTheme.daylight)

        // A real modal session would hang a headless run. A dialog no case
        // expected is cancelled and named, so it fails rather than blocks.
        HelmConfirm.responderForTests = { request in
            failures.append("an unexpected dialog asked \"\(request.title)\"")
            return .cancel
        }
        defer { HelmConfirm.responderForTests = nil }

        withScratchStore { store in
            let calendar = Calendar.current
            let today = calendar.startOfDay(for: Date())
            let todayDay = ShiftDateFormatting.components(from: today).0
            let repeating = seed(store, title: "Standup notes", due: todayDay, time: "09:30",
                                 rule: ShiftRecurrence(frequency: .daily))
            let single = seed(store, title: "Renew wildcard TLS", due: todayDay, time: nil, rule: nil,
                              priority: .high)
            var followUp = ShiftFollowUp.fresh()
            followUp.title = "Ping the registrar"
            followUp.followUpAt = todayDay
            store.addFollowUp(followUp)

            let (controller, window) = mount(store: store)
            defer { window.orderOut(nil) }
            let view = controller.debugCalendarView
            let web = view.debugWebView

            // MARK: Lazy until shown

            check(!web.hasLoaded, "the calendar page must not load until the page is first shown")

            controller.view.isHidden = false
            controller.view.layoutSubtreeIfNeeded()
            check(web.hasLoaded, "showing the page should load it")

            guard waitFor(timeout: 30, until: { web.isReady && view.debugIsConfigured }) else {
                failures.append("the Schedule-X page never reported ready and configured")
                return
            }
            check(web.frame.height > 600 && web.frame.width > 600,
                  "the calendar should fill its page, got \(web.frame.size)")

            // MARK: The store's tasks render

            _ = waitFor(timeout: 5) { (state(web)["renderedEvents"] as? Int ?? 0) >= 2 }
            let month = state(web)
            check(month["view"] as? String == "month-grid", "the calendar opens on the month, got \(month)")
            check((month["renderedEvents"] as? Int ?? 0) >= 2,
                  "both seeded tasks should render as events, got \(month["renderedEvents"] ?? "nothing")")
            check(month["todayCells"] as? Int == 1, "exactly one day is highlighted as today, got \(month)")
            check(month["dark"] as? Bool == false, "Daylight is a light register")

            check(eventIn(web, id: single, day: todayDay), "a one-off task should render on its own due day")
            check(eventIn(web, id: repeating, day: todayDay), "a repeating task's own instance renders on its day")
            let followUpEventID = "followup:\(followUp.id)"
            check(eventIn(web, id: followUpEventID, day: todayDay), "a pending follow-up renders on its day")

            // MARK: The captain's card

            let monthTitle = month["title"] as? String ?? ""
            let expectedMonth = DateFormatter.localizedString(from: today, dateStyle: .long, timeStyle: .none)
            check(!monthTitle.isEmpty && monthTitle.contains(String(calendar.component(.year, from: today))),
                  "the card's title should name the month and year, got \"\(monthTitle)\" (today is \(expectedMonth))")
            check(month["activePill"] as? String == "month-grid", "the Month pill is the filled one, got \(month)")
            check((month["weekdays"] as? [String])?.count == 7, "the weekday row has seven names, got \(month)")
            check(month["legend"] as? [String] == ShiftCalendarCategory.allCases.map(\.rawValue)
                    + [ShiftCalendarPalette.meetingLegendID],
                  "the legend names every category, got \(month["legend"] ?? "nothing")")
            // FR5-UI-10: with no meeting in the period, the meeting item stays out.
            check(month["legendShown"] as? [String] == ShiftCalendarCategory.allCases.map(\.rawValue),
                  "FR5-UI-10: with no meetings the legend shows \(month["legendShown"] ?? "nothing")")
            check(js(web, "getComputedStyle(document.querySelector('.sx__calendar-header')).display") as? String == "none",
                  "Schedule-X's own header must give way to the card's")
            if let start = month["start"] as? String,
               start < ShiftDateFormatting.components(from: calendar.date(from: calendar.dateComponents(
                   [.year, .month], from: today)) ?? today).0 {
                // Schedule-X sets the class in an effect, after its first paint.
                _ = waitFor(timeout: 3) { (state(web)["dimmedCells"] as? Int ?? 0) > 0 }
                let dimmed = state(web)["dimmedCells"] as? Int ?? 0
                check(dimmed > 0, "days outside the month should be dimmed, got \(dimmed) from \(month["start"] ?? "")")
            }
            let cellFill = js(web, "getComputedStyle(document.querySelector('.sx__month-grid-day:not(.is-leading-or-trailing)'),"
                              + " '::before').backgroundColor") as? String
            let dimFill = js(web, "(() => { const el = document.querySelector('.sx__month-grid-day.is-leading-or-trailing');"
                             + " return el ? getComputedStyle(el, '::before').backgroundColor : null })()") as? String
            check(cellFill != nil && cellFill != "rgba(0, 0, 0, 0)",
                  "each day should be its own filled cell, got \(cellFill ?? "nil")")
            if let dimFill { check(dimFill != cellFill, "a dimmed day should not look like a day of the month") }
            let todayPill = js(web, "(() => { const r = document.querySelector('.sx__month-grid-day__header-date.sx__is-today')"
                               + ".getBoundingClientRect(); return [r.width, r.height] })()") as? [Double] ?? []
            check(todayPill.count == 2 && todayPill[0] > todayPill[1],
                  "today should be a pill, wider than it is tall, got \(todayPill)")
            let edges = month["chipEdges"] as? [String] ?? []
            check(edges.contains { $0.contains(ShiftCalendarCategory.high.rawValue) }
                  && edges.contains { $0.contains(ShiftCalendarCategory.followUp.rawValue) },
                  "a high-priority task and a follow-up should be drawn in their own colours, got \(edges)")
            check(controller.newTaskDay == todayDay, "New task on this month is dated today, got \(controller.newTaskDay)")

            // A projection is drawn as one: faint, and not draggable.
            let tomorrowDay = ShiftDateFormatting.components(
                from: calendar.date(byAdding: .day, value: 1, to: today) ?? today).0
            let projectionID = "\(repeating)@\(tomorrowDay)"
            if let end = month["end"] as? String, tomorrowDay <= end {
                check(view.debugEventIDs.contains(projectionID), "a daily rule should project onto tomorrow")
                let projected = js(web, "(() => { const el = document.querySelector('[data-event-id=\"\(projectionID)\"]');"
                                   + " return el ? getComputedStyle(el).opacity : 'missing' })()") as? String
                let real = js(web, "getComputedStyle(document.querySelector('[data-event-id=\"\(single)\"]')).opacity")
                    as? String
                check(Double(projected ?? "") ?? 1 < 1, "a projection should be drawn faint, got \(projected ?? "nil")")
                check(real == "1", "a real task is fully opaque, got \(real ?? "nil")")
            }
            check(view.debugCaption.contains("upcoming repeats"),
                  "a period carrying projections should say so, got \"\(view.debugCaption)\"")

            // MARK: A click opens the When panel, or the task

            // A task's own chip opens the When panel beside it (plan PR 5),
            // with the chip's place; a projection still opens its task.
            let editSchedule = view.onEditSchedule
            var scheduled: (id: String, anchor: NSRect)?
            view.onEditSchedule = { id, anchor, _ in scheduled = (id, anchor) }
            _ = js(web, "document.querySelector('[data-event-id=\"\(single)\"]').click()")
            _ = waitFor(timeout: 2) { scheduled != nil }
            check(scheduled?.id == single, "clicking a task's chip should open its When panel, got \(scheduled?.id ?? "nothing")")
            if let anchor = scheduled?.anchor {
                check(anchor.width > 10 && anchor.height > 4 && view.bounds.contains(anchor),
                      "the panel's anchor is the chip, inside the calendar, got \(anchor) in \(view.bounds)")
            }
            view.onEditSchedule = editSchedule

            let openTask = view.onOpenTask
            var opened: String?
            view.onOpenTask = { opened = $0 }
            let projection = js(web, "(() => { const e = document.querySelector('[data-event-id^=\"\(repeating)@\"]');"
                                + " if (!e) return null; e.click(); return e.dataset.eventId })()") as? String
            _ = waitFor(timeout: 2) { opened != nil }
            check(projection != nil, "the daily task should draw a projection to click")
            check(opened == repeating, "clicking a projection should open its task, got \(opened ?? "nothing")")
            view.onOpenTask = openTask

            let openFollowUp = view.onOpenFollowUp
            var openedFollowUp: String?
            view.onOpenFollowUp = { openedFollowUp = $0 }
            _ = js(web, "document.querySelector('[data-event-id=\"\(followUpEventID)\"]').click()")
            _ = waitFor(timeout: 2) { openedFollowUp != nil }
            check(openedFollowUp == followUp.id, "clicking a follow-up should open the follow-up, got \(openedFollowUp ?? "nothing")")
            view.onOpenFollowUp = openFollowUp

            // MARK: A real month-grid drag writes the store

            let target = calendar.date(byAdding: .day, value: 2, to: today) ?? today
            var targetDay = ShiftDateFormatting.components(from: target).0
            if let end = month["end"] as? String, targetDay > end {
                targetDay = ShiftDateFormatting.components(
                    from: calendar.date(byAdding: .day, value: -2, to: today) ?? today).0
            }
            monthDrag(web, eventID: single, toDay: targetDay)
            _ = waitFor(timeout: 5) { store.activeTasks.first { $0.id == single }?.dueDate == targetDay }
            let moved = store.activeTasks.first { $0.id == single }
            check(moved?.dueDate == targetDay,
                  "dragging a task to \(targetDay) should move its due date in the store, got \(moved?.dueDate ?? "nil")")
            check(moved?.dueTime == nil, "an all-day task must stay all-day after a drag")
            _ = waitFor(timeout: 3) { eventIn(web, id: single, day: targetDay) }
            check(eventIn(web, id: single, day: targetDay), "the page should redraw the task on its new day")

            monthDrag(web, eventID: followUpEventID, toDay: targetDay)
            _ = waitFor(timeout: 5) { store.followUps.first { $0.id == followUp.id }?.followUpAt == targetDay }
            check(store.followUps.first { $0.id == followUp.id }?.followUpAt == targetDay,
                  "dragging a follow-up should move its date in the store")

            // MARK: A projection's drop asks, and Cancel writes nothing

            if view.debugEventIDs.contains(projectionID) {
                let before = store.activeTasks.first { $0.id == repeating }
                let countBefore = store.activeTasks.count
                var asked: HelmConfirm.Request?
                let fallback = HelmConfirm.responderForTests
                HelmConfirm.responderForTests = { request in
                    asked = request
                    return .cancel
                }
                monthDrag(web, eventID: projectionID, toDay: targetDay)
                _ = waitFor(timeout: 5) { asked != nil }
                drain(turns: 30)
                HelmConfirm.responderForTests = fallback
                check(asked?.title == "Move a repeating task?",
                      "dragging a projection should ask which occurrences move, asked \(asked?.title ?? "nothing")")
                let after = store.activeTasks.first { $0.id == repeating }
                check(after == before && store.activeTasks.count == countBefore,
                      "a cancelled drop of a projection must write nothing")
                _ = waitFor(timeout: 3) { eventIn(web, id: projectionID, day: tomorrowDay) }
                check(eventIn(web, id: projectionID, day: tomorrowDay) && !eventIn(web, id: projectionID, day: targetDay),
                      "a cancelled drop puts the projection back on its own day")
            }

            // MARK: A real week-view drag moves the time

            // The card's own Week pill: the native side follows it.
            _ = js(web, "document.querySelector('#gl-views [data-view=\"week\"]').click()")
            _ = waitFor(timeout: 5) { (state(web)["view"] as? String) == "week" && view.scale == .week }
            check(view.scale == .week, "the native side should follow the Week pill, got \(view.scale)")
            check(state(web)["activePill"] as? String == "week", "the Week pill should be the filled one")
            _ = waitFor(timeout: 3) {
                (js(web, "!!document.querySelector('.sx__time-grid-event[data-event-id=\"\(repeating)\"]')") as? Bool) == true
            }
            // A repeating task: the drop asks, and "Only this occurrence"
            // moves it while its slot stays on the rule.
            let fallback = HelmConfirm.responderForTests
            HelmConfirm.responderForTests = { _ in .confirm }
            timeGridDrag(web, eventID: repeating, minutesLater: 60)
            _ = waitFor(timeout: 5) { store.activeTasks.first { $0.id == repeating }?.dueTime == "10:30" }
            HelmConfirm.responderForTests = fallback
            let retimed = store.activeTasks.first { $0.id == repeating }
            check(retimed?.dueTime == "10:30" && retimed?.dueDate == todayDay,
                  "dragging a timed task an hour down should make it 10:30 on the same day, got "
                  + "\(retimed?.dueDate ?? "nil") \(retimed?.dueTime ?? "nil")")
            check(retimed?.occurrence == todayDay && retimed?.occurrenceTime == "09:30",
                  "moved only this time, the instance keeps its 09:30 slot, got "
                  + "\(retimed?.occurrence ?? "nil") \(retimed?.occurrenceTime ?? "nil")")

            // MARK: Paging re-reads the store

            let weekStart = state(web)["start"] as? String
            let weekTitle = state(web)["title"] as? String
            _ = js(web, "document.getElementById('gl-next').click()")
            _ = waitFor(timeout: 5) { (state(web)["start"] as? String) != weekStart }
            check(state(web)["start"] as? String != weekStart, "Next period should move the visible week")
            _ = waitFor(timeout: 3) { !view.debugEventIDs.contains(repeating) }
            check(!view.debugEventIDs.contains(repeating),
                  "next week's events should not include this week's real instance")
            check(view.debugEventIDs.contains { $0.hasPrefix("\(repeating)@") },
                  "next week should carry the daily rule's projections")
            check(state(web)["title"] as? String != weekTitle, "the card's title should follow the new week")

            // MARK: Agenda from the native side

            view.show(scale: .agenda)
            _ = waitFor(timeout: 5) { (state(web)["view"] as? String) == "list" }
            check(state(web)["view"] as? String == "list" && state(web)["activePill"] as? String == "list",
                  "Agenda should show Schedule-X's list view with its pill filled")
            _ = js(web, "document.getElementById('gl-today').click()")
            _ = waitFor(timeout: 3) {
                (js(web, "document.querySelectorAll('.sx__list-event').length") as? Int ?? 0) > 0
            }
            check((js(web, "document.querySelectorAll('.sx__list-event').length") as? Int ?? 0) > 0,
                  "the agenda should list this month's records")
            view.show(scale: .month)
            _ = waitFor(timeout: 5) { (state(web)["view"] as? String) == "month-grid" }
            _ = call(web, "showDate", ["date": todayDay])

            // MARK: The theme follows live

            let lightBackground = cssVariable(web, "--sx-color-background")
            ThemeManager.shared.setTheme(HelmTheme.dusk)
            let expectedDark = ShiftCalendarPalette.variables(for: HelmTheme.dusk)["--sx-color-background"]
            _ = waitFor(timeout: 3) { cssVariable(web, "--sx-color-background") == expectedDark }
            check(lightBackground == ShiftCalendarPalette.variables(for: HelmTheme.daylight)["--sx-color-background"],
                  "the page should have painted Daylight's surface first, got \(lightBackground ?? "nil")")
            check(cssVariable(web, "--sx-color-background") == expectedDark,
                  "a theme change should repaint the page, got \(cssVariable(web, "--sx-color-background") ?? "nil")")
            check(state(web)["dark"] as? Bool == true, "Dusk should put the page in its dark register")
            // Schedule-X re-renders its wrapper's class on its own schedule,
            // after the variables (which are written synchronously) land.
            _ = waitFor(timeout: 3) {
                js(web, "document.querySelector('.sx__calendar-wrapper').classList.contains('is-dark')") as? Bool == true
            }
            check(js(web, "document.querySelector('.sx__calendar-wrapper').classList.contains('is-dark')") as? Bool == true,
                  "Schedule-X's own dark class should follow the theme")

            // MARK: Hidden means suspended

            controller.view.isHidden = true
            controller.view.layoutSubtreeIfNeeded()
            _ = waitFor(timeout: 3) {
                (js(web, "document.documentElement.classList.contains('gl-suspended')") as? Bool) == true
            }
            check(web.isSuspended, "hiding the calendar should suspend it")
            check(js(web, "document.documentElement.classList.contains('gl-suspended')") as? Bool == true,
                  "the suspend should reach the page")

            // MARK: Hidden and shown again, the view survives (R4-BUG-01)

            // The shell hides a page by deactivating its pins
            // (`WorkspaceContent.setDestinationVisible`, gotcha (15)), so a
            // hidden calendar collapses and the page sees a resize at a tiny
            // width. Schedule-X's `isResponsive` used to answer that by
            // switching to Day, and the native side adopted the Day the
            // page reported. Leave Home, come back: Day, for good.
            let month950 = state(web)
            check(month950["view"] as? String == "month-grid" && view.scale == .month,
                  "the hide-and-show case should start on the month, got \(month950["view"] ?? "nil") / \(view.scale)")
            let pins = (controller.view.superview?.constraints ?? []).filter {
                $0.firstItem === controller.view || $0.secondItem === controller.view
            }
            NSLayoutConstraint.deactivate(pins)
            controller.view.superview?.layoutSubtreeIfNeeded()
            // The fixture's own discriminating power: the page really did see
            // a width under Schedule-X's 700pt small-screen breakpoint.
            let narrowed = waitFor(timeout: 5) { (js(web, "window.innerWidth") as? Double ?? 9999) < 700 }
            check(narrowed, "a hidden calendar should collapse below 700pt, the page saw "
                  + "\(js(web, "window.innerWidth") ?? "nothing")")
            drain(turns: 50)
            NSLayoutConstraint.activate(pins)
            controller.view.superview?.layoutSubtreeIfNeeded()
            controller.view.isHidden = false
            controller.view.layoutSubtreeIfNeeded()
            _ = waitFor(timeout: 5) { (js(web, "window.innerWidth") as? Double ?? 0) >= 700 && !web.isSuspended }
            // A range report after the round trip: the page pages on its own.
            let shownRange = view.visibleDays?.start
            _ = js(web, "document.getElementById('gl-next').click()")
            _ = waitFor(timeout: 5) { view.visibleDays?.start != shownRange }
            check(view.visibleDays?.start != shownRange, "paging after the round trip should report a range")
            let back = state(web)
            check(back["view"] as? String == "month-grid",
                  "hiding and showing the calendar should keep the month, the page shows \(back["view"] ?? "nil")")
            check(view.scale == .month,
                  "hiding and showing the calendar should keep the native scale on the month, got \(view.scale)")

            // The page reports, the native side decides: a range report naming
            // another view, through the page's real message handler, changes
            // the period and never the scale.
            let reportedDay = ShiftDateFormatting.components(
                from: calendar.date(byAdding: .day, value: 3, to: today) ?? today).0
            let droppedBefore = view.debugDroppedViewReports
            _ = js(web, "window.webkit.messageHandlers.\(ShiftCalendarWebView.messageHandlerName).postMessage("
                   + "{ type: 'range', view: 'day', date: '\(reportedDay)', start: '\(reportedDay)', end: '\(reportedDay)' })")
            _ = waitFor(timeout: 3) { view.visibleDays?.start == reportedDay }
            check(view.visibleDays?.start == reportedDay, "a range report should still move the period")
            check(view.scale == .month, "a range report must not change the native scale, got \(view.scale)")
            // R4-ARCH-01: and the view it named is logged as dropped, once.
            check(view.debugDroppedViewReports == droppedBefore + 1,
                  "the range report's own view should be logged and dropped once, counted "
                  + "\(view.debugDroppedViewReports - droppedBefore)")
            _ = call(web, "showDate", ["date": todayDay])
            _ = waitFor(timeout: 3) { view.visibleDays?.start != reportedDay }

            // Two tabs in quick succession: the page's `view` report for the
            // earlier one can land after the later request. Delivered through
            // the page's real message entry before the page has answered
            // the Agenda request, it must not pull the scale back to Week.
            // (Reached CI once as "Calendar > Agenda left the page on Week".)
            view.show(scale: .week)
            _ = waitFor(timeout: 5) { state(web)["view"] as? String == "week" }
            let staleBefore = view.debugDroppedViewReports
            view.show(scale: .agenda)
            web.debugHandle(message: ["type": "view", "view": "week"])
            // Read before the page's own confirmation arrives: that is the
            // window the toolbar check fell into, and the confirmation would
            // otherwise put the scale right again and hide the defect.
            check(view.scale == .agenda,
                  "a stale view report pulled the scale back to \(view.scale)")
            _ = waitFor(timeout: 5) { state(web)["view"] as? String == "list" }
            check(view.scale == .agenda, "after the page confirmed, the scale is \(view.scale)")
            check(state(web)["view"] as? String == "list",
                  "the page should show the agenda list, it shows \(state(web)["view"] ?? "nil")")
            check(view.debugDroppedViewReports == staleBefore + 1,
                  "the stale report should be logged and dropped once, counted "
                  + "\(view.debugDroppedViewReports - staleBefore)")
            view.show(scale: .month)
            _ = waitFor(timeout: 5) { state(web)["view"] as? String == "month-grid" }

            // The one view change Schedule-X makes inside the month grid on
            // the captain's click - "+N more" opens that day - goes through
            // the page's own pill handler, so the native side still follows.
            for index in 0..<5 {
                _ = seed(store, title: "Busy day \(index)", due: todayDay, time: nil, rule: nil)
            }
            controller.render()
            let moreButton = "document.querySelector('.sx__month-grid-day__events-more')"
            _ = waitFor(timeout: 5) { (js(web, "!!\(moreButton)") as? Bool) == true }
            check((js(web, "!!\(moreButton)") as? Bool) == true, "five tasks on one day should draw a \"+N more\" button")
            _ = js(web, "\(moreButton).click()")
            _ = waitFor(timeout: 5) { (state(web)["view"] as? String) == "day" && view.scale == .day }
            check(state(web)["view"] as? String == "day" && view.scale == .day,
                  "\"+N more\" should open the day on both sides, got \(state(web)["view"] ?? "nil") / \(view.scale)")

            _ = waitFor(timeout: 3) { web.debugPendingCallCount == 0 }
            check(web.debugPendingCallCount == 0, "\(web.debugPendingCallCount) bridge call(s) never got a reply")
        }

        withScratchStore { store in checkTray(store: store, check: check) }
        withScratchStore { store in checkComplete(store: store, check: check) }
        withScratchStore { store in checkWhenPanel(store: store, check: check) }
        withScratchStore { store in checkWhenPanelUndo(store: store, check: check) }
        withScratchStore { store in checkDragAndQuickAdd(store: store, check: check) }
        withScratchStore { store in checkExceptions(store: store, check: check) }
        withScratchStore { store in checkMonthChips(store: store, check: check) }
        withScratchStore { store in checkShortEventsAgendaAndLegend(store: store, check: check) }
        withScratchStore { store in checkHeroHeads(store: store, check: check) }

        return report(failures)
    }

    // MARK: Cal-8's heads

    /// The sidebar layout's calendar: the native heads over the page. Every
    /// geometry check reads the page's own rectangles back, so the seam
    /// between a head and its card is measured rather than assumed.
    private static func checkHeroHeads(store: ShiftStore, check: (Bool, String) -> Void) {
        let defaults = AppDefaults.store
        let foldBefore = defaults.object(forKey: ShiftCalendarView.trayCollapsedDefaultsKey)
        defer {
            if let foldBefore { defaults.set(foldBefore, forKey: ShiftCalendarView.trayCollapsedDefaultsKey) }
            else { defaults.removeObject(forKey: ShiftCalendarView.trayCollapsedDefaultsKey) }
        }
        defaults.set(false, forKey: ShiftCalendarView.trayCollapsedDefaultsKey)

        let todayDay = ShiftDateFormatting.components(from: Date()).0
        seed(store, title: "Renew wildcard TLS", due: todayDay, time: nil, rule: nil, priority: .high)
        seed(store, title: "Review the on-call runbook", due: nil, time: nil, rule: nil)
        seed(store, title: "Audit IAM keys", due: nil, time: nil, rule: nil)

        let (controller, window) = mount(store: store)
        defer { window.orderOut(nil) }
        let view = controller.debugCalendarView
        let web = view.debugWebView
        controller.setPeriodControlsInToolbar(true)
        controller.view.isHidden = false
        controller.view.layoutSubtreeIfNeeded()
        guard waitFor(timeout: 30, until: { web.isReady && view.debugIsConfigured }) else {
            check(false, "the heads case's page never reported ready and configured")
            return
        }
        _ = waitFor(timeout: 5) {
            state(web)["hero"] as? Bool == true && (state(web)["weekNumbers"] as? [Any] ?? []).count == 7
        }
        guard let head = view.debugHeroHead, let trayHead = view.debugTrayHead else {
            check(false, "the sidebar layout's calendar should draw both heads")
            return
        }

        // A head's rectangle in the page's own coordinates: CSS pixels from
        // the web view's top left.
        func pageRect(_ head: NSView) -> NSRect {
            let r = web.convert(head.bounds, from: head)
            return NSRect(x: r.minX, y: web.isFlipped ? r.minY : web.bounds.height - r.maxY,
                          width: r.width, height: r.height)
        }
        func rect(_ value: Any?) -> NSRect? {
            guard let d = value as? [String: Any], let x = (d["x"] as? NSNumber)?.doubleValue,
                  let y = (d["y"] as? NSNumber)?.doubleValue, let w = (d["width"] as? NSNumber)?.doubleValue,
                  let h = (d["height"] as? NSNumber)?.doubleValue else { return nil }
            return NSRect(x: x, y: y, width: w, height: h)
        }
        func near(_ a: CGFloat, _ b: CGFloat) -> Bool { abs(a - b) <= 0.5 }
        // Each head sits exactly on its card: the same left and right
        // edges, and the card starting where the head ends.
        func checkSeams(_ label: String) {
            controller.view.layoutSubtreeIfNeeded()
            let page = state(web)
            let headRect = pageRect(head)
            let trayHeadRect = pageRect(trayHead)
            guard let card = rect(page["cardRect"]), let tray = rect(page["trayRect"]) else {
                check(false, "\(label): the page did not report its card and tray")
                return
            }
            check(near(headRect.minX, card.minX) && near(headRect.maxX, card.maxX) && near(headRect.maxY, card.minY),
                  "\(label): the head \(headRect) should sit on the card \(card)")
            check(near(trayHeadRect.minX, tray.minX) && near(trayHeadRect.maxX, tray.maxX)
                    && near(trayHeadRect.maxY, tray.minY),
                  "\(label): the tray's head \(trayHeadRect) should sit on the tray \(tray)")
            check(headRect.minY == headRect.minY.rounded() && headRect.maxY == headRect.maxY.rounded(),
                  "\(label): the seam should be on a whole point, the head is \(headRect)")
        }

        // MARK: The page steps aside

        var page = state(web)
        check(page["headVisible"] as? Bool == false && page["weekdaysVisible"] as? Bool == false,
              "under the heads the page should hide its own header and weekday row")
        check(page["trayHeadVisible"] as? Bool == false && page["trayToggleVisible"] as? Bool == false,
              "under the tray's head the page should hide its own head and fold button")
        check(page["cardTopRadius"] as? String == "0px",
              "the card's top corners should be squared, got \(page["cardTopRadius"] ?? "nil")")
        checkSeams("month")

        // MARK: The words

        let expected = ShiftCalendarHeroWords.title(scale: .month, focusedDay: todayDay, range: nil)
        check(head.debugTitle == expected, "the head should name the month, \"\(head.debugTitle)\"")
        check(head.debugKicker.hasPrefix("CALENDAR \u{00B7} "), "the kicker should be the calendar's, \(head.debugKicker)")
        // UI-05 of full review 4: the period's repeats are the quiet line's,
        // in plain words, and the kicker stays the page and the date. It
        // read "... · 4 REPEAT DATES NOT YET CREATED" and wrapped.
        let savedRepeats = head.repeatDates
        let kickerAlone = head.debugKicker
        head.repeatDates = 4
        head.layoutSubtreeIfNeeded()
        check(head.debugKicker == kickerAlone && !head.debugKicker.contains("REPEAT"),
              "UI-05: the kicker carries the repeats: \"\(head.debugKicker)\"")
        check(head.debugRepeatsLine == "4 upcoming repeats",
              "UI-05: the quiet line reads \"\(head.debugRepeatsLine ?? "nothing")\", want 4 upcoming repeats")
        check(head.accessibilityLabel()?.contains("4 upcoming repeats") == true,
              "UI-05: VoiceOver's head does not say the repeats: \(head.accessibilityLabel() ?? "nil")")
        head.repeatDates = 1
        check(head.debugRepeatsLine == "1 upcoming repeat", "UI-05: one repeat reads \(head.debugRepeatsLine ?? "nothing")")
        head.repeatDates = 0
        check(head.debugRepeatsLine == nil, "UI-05: no repeats still draws \(head.debugRepeatsLine ?? "")")
        head.repeatDates = savedRepeats
        check(trayHead.debugBand.debugCount == "2", "the tray's head should count 2, \(trayHead.debugBand.debugCount)")

        // MARK: The weekday names stand over the grid's own columns

        // Schedule-X slides a month in, and an off-screen window is an
        // occluded one, where the page suspends and the slide stays paused
        // at its first frame (`html.gl-suspended`). The numbers are read
        // with the slide ended, where the captain sees them.
        _ = js(web, "(function(){var s=document.createElement('style');"
               + "s.textContent='*{animation:none !important;transition:none !important}';"
               + "document.head.appendChild(s);return true})()")
        func settledNumbers() -> [NSRect] {
            (state(web)["weekNumbers"] as? [Any] ?? []).compactMap(rect)
        }
        var numbers: [NSRect] = []
        _ = waitFor(timeout: 3) {
            let first = settledNumbers()
            drain(turns: 10)
            numbers = settledNumbers()
            return numbers.count == 7 && first.count == 7 && near(first[0].minX, numbers[0].minX)
        }
        // Today's number is a filled pill that starts `margin-inline-start`
        // left of its column's other numbers, by design (task-calendar.css),
        // so on a day when today falls in this week its column is read back
        // from that margin rather than from the pill's own edge. Before, the
        // check failed on every such day (2026-12-07: weekday 1 at 175.0, the
        // pill at 172.4), on main as on any branch.
        let todayMargins: [CGFloat] = (js(web, "(function(){var w=document.querySelectorAll('.sx__month-grid-week')[1];"
            + "if(!w){return []}return Array.from(w.children).map(function(el){"
            + "var d=el.querySelector('.sx__month-grid-day__header-date');"
            + "if(!d||!d.classList.contains('sx__is-today')){return 0}"
            + "return parseFloat(getComputedStyle(d).marginLeft)||0})})()") as? [Any] ?? [])
            .map { CGFloat(($0 as? NSNumber)?.doubleValue ?? 0) }
        if let row = head.debugWeekdayRow, numbers.count == 7, row.labels.count == 7 {
            let headX = pageRect(head).minX
            for (index, label) in row.labels.enumerated() {
                let x = headX + row.convert(label.frame, to: head).minX
                let column = numbers[index].minX - (index < todayMargins.count ? todayMargins[index] : 0)
                check(abs(x - column) <= 1,
                      "weekday \(index) sits at \(x), its column's day number at \(column)")
            }
        } else {
            check(false, "the month grid should draw seven weekday names over seven days, "
                  + "\(head.debugWeekdayRow?.labels.count ?? 0) over \(numbers.count)")
        }

        // MARK: The weekend is shaded

        let fills = page["weekFills"] as? [String] ?? []
        let firstDay = ShiftCalendarPayload.scheduleXFirstDayOfWeek(.current)
        let saturday = (6 - firstDay + 7) % 7
        let wednesday = (3 - firstDay + 7) % 7
        check(fills.count == 7 && fills[saturday] != fills[wednesday],
              "a weekend cell should be shaded apart from a weekday, got \(fills)")

        // MARK: The arrows and Today page the calendar

        let buttons = head.debugButtons
        buttons.next.performClick(nil)
        _ = waitFor(timeout: 5) { head.debugTitle != expected }
        check(head.debugTitle != expected && state(web)["date"] as? String != todayDay,
              "Next should page to another month, the head says \(head.debugTitle)")
        buttons.today.performClick(nil)
        _ = waitFor(timeout: 5) { head.debugTitle == expected }
        check(head.debugTitle == expected, "Today should come back to this month, \(head.debugTitle)")
        buttons.previous.performClick(nil)
        _ = waitFor(timeout: 5) { head.debugTitle != expected }
        check(head.debugTitle != expected, "Previous should page to another month")
        buttons.today.performClick(nil)
        _ = waitFor(timeout: 5) { head.debugTitle == expected }

        // MARK: Another view, its own title, the same seam

        view.show(scale: .week)
        _ = waitFor(timeout: 5) { state(web)["view"] as? String == "week" }
        _ = waitFor(timeout: 2) { head.debugWeekdayRow == nil }
        check(head.debugWeekdayRow == nil, "the week view draws its own date axis, so the head has no weekday row")
        check(head.debugTitle != expected, "the week view's head should name the week, \(head.debugTitle)")
        _ = waitFor(timeout: 3) {
            guard let card = rect(state(web)["cardRect"]) else { return false }
            return near(pageRect(head).maxY, card.minY)
        }
        checkSeams("week")
        view.show(scale: .month)
        _ = waitFor(timeout: 5) { state(web)["view"] as? String == "month-grid" }

        // MARK: The fold button is the head's

        if let fold = trayHead.debugToggleButton {
            fold.performClick(nil)
        }
        _ = waitFor(timeout: 5) { state(web)["trayCollapsed"] as? Bool == true }
        check(view.trayCollapsed && state(web)["trayCollapsed"] as? Bool == true,
              "the head's fold button should fold the tray on both sides")
        check(trayHead.debugCapCount == "2", "the folded cap should still count 2, \(trayHead.debugCapCount)")
        _ = waitFor(timeout: 3) {
            guard let tray = rect(state(web)["trayRect"]) else { return false }
            return near(pageRect(trayHead).maxY, tray.minY) && near(tray.width, ShiftCalendarTrayHead.collapsedWidth)
        }
        checkSeams("folded")
        trayHead.debugToggleButton?.performClick(nil)
        _ = waitFor(timeout: 5) { state(web)["trayCollapsed"] as? Bool == false }
        check(!view.trayCollapsed, "the cap's button should open the tray again")

        checkTheFiltersFold(controller: controller, window: window, head: head, check: check)

        // MARK: The floating bar's calendar keeps the page's own header

        controller.setPeriodControlsInToolbar(false)
        _ = waitFor(timeout: 5) { state(web)["hero"] as? Bool == false }
        page = state(web)
        check(page["hero"] as? Bool == false && page["headVisible"] as? Bool == true
                && view.debugHeroHead == nil && view.debugTrayHead == nil,
              "without the heads the page should draw its own header again")
        _ = waitFor(timeout: 3) { web.debugPendingCallCount == 0 }
    }

    /// FA-UI-04: at 1100x760 the head's four menus were wider than the head,
    /// and "Showing All tasks" was cut off its left edge. Every menu that
    /// shows sits inside the head at the page's full width and in a 1100pt
    /// window's, where they fold into one Filters menu that holds each of
    /// them under its own title.
    private static func checkTheFiltersFold(controller: TaskCalendarController, window: NSWindow,
                                            head: ShiftCalendarHeroHead, check: (Bool, String) -> Void) {
        let savedFrame = window.frame
        defer {
            window.setFrame(savedFrame, display: true)
            controller.view.superview?.layoutSubtreeIfNeeded()
        }
        controller.setHeroFilters(.init(scope: "All tasks", scopeNarrows: false, project: "All projects",
                                        projectNarrows: false, colour: "Priority"))
        controller.setHeroFilterHandlers(scope: { NSMenu(title: "scope") }, project: { NSMenu(title: "project") },
                                         colour: { NSMenu(title: "colour") })
        for width in [savedFrame.width, Self.narrowColumnWidth] {
            var frame = window.frame
            frame.size.width = width
            window.setFrame(frame, display: true)
            controller.view.superview?.layoutSubtreeIfNeeded()
            // The head folds its menus during the resize's own layout pass,
            // and lays its row out again after it.
            drain(turns: 5)
            controller.view.superview?.layoutSubtreeIfNeeded()
            let shown = head.debugShownMenuButtons
            let label = "FA-UI-04 at \(Int(width))pt"
            check(!shown.isEmpty, "\(label): the head shows no filter menu")
            for (title, frame) in shown {
                check(frame.minX >= ShiftCalendarHeroHead.insets.left - 0.5 && frame.maxX <= head.bounds.width + 0.5,
                      "\(label): the menu \"\(title)\" at \(frame) is cut by the head's edge (0 to \(head.bounds.width))")
            }
            if width == savedFrame.width {
                check(!head.foldsMenus && shown.count == 4,
                      "\(label): the menus are folded, or not four: \(shown.map(\.title))")
            } else {
                check(head.foldsMenus && shown.map(\.title) == ["Filters"],
                      "\(label): the menus did not fold into Filters: \(shown.map(\.title))")
                let folded = head.foldedFiltersMenu()
                let titles = folded.items.map(\.title)
                check(titles.count == 4 && titles.first == "Showing All tasks" && folded.items.allSatisfy { $0.submenu != nil },
                      "\(label): Filters holds \(titles), not the four menus as submenus")
            }
        }
    }

    // MARK: The Unscheduled tray

    /// The captain's report, reproduced: open tasks, none dated. Before the
    /// tray the grid was empty and the caption said "Nothing scheduled".
    private static func checkTray(store: ShiftStore, check: (Bool, String) -> Void) {
        let defaults = AppDefaults.store
        let foldBefore = defaults.object(forKey: ShiftCalendarView.trayCollapsedDefaultsKey)
        defer {
            if let foldBefore { defaults.set(foldBefore, forKey: ShiftCalendarView.trayCollapsedDefaultsKey) }
            else { defaults.removeObject(forKey: ShiftCalendarView.trayCollapsedDefaultsKey) }
        }
        defaults.set(false, forKey: ShiftCalendarView.trayCollapsedDefaultsKey)

        var infra = ShiftProject.fresh()
        infra.name = "Infra"
        store.addProject(infra)
        let audit = seed(store, title: "Audit IAM keys", due: nil, time: nil, rule: nil, priority: .high)
        if var task = store.activeTasks.first(where: { $0.id == audit }) {
            task.projectID = infra.id
            store.updateTask(task)
        }
        let runbook = seed(store, title: "Review the on-call runbook", due: nil, time: nil, rule: nil)
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let todayDay = ShiftDateFormatting.components(from: today).0

        let (controller, window) = mount(store: store)
        defer { window.orderOut(nil) }
        let view = controller.debugCalendarView
        let web = view.debugWebView
        controller.view.isHidden = false
        controller.view.layoutSubtreeIfNeeded()
        guard waitFor(timeout: 30, until: { web.isReady && view.debugIsConfigured }) else {
            check(false, "the tray case's page never reported ready and configured")
            return
        }
        _ = waitFor(timeout: 5) { (state(web)["trayRows"] as? [String] ?? []).count == 2 }

        // MARK: Undated only: the tray and the first-run state

        let first = state(web)
        check(first["trayVisible"] as? Bool == true, "the Unscheduled tray should be drawn beside the card, got \(first)")
        check(first["trayRows"] as? [String] == [audit, runbook],
              "the tray should list the store's undated tasks, grouped (Infra first), got \(first["trayRows"] ?? "nothing")")
        check(first["trayGroups"] as? [String] == ["Infra · 1", "No project · 1"],
              "the tray's groups should be read from the store's projects, got \(first["trayGroups"] ?? "nothing")")
        check(first["trayCount"] as? String == "2", "the tray's count should be 2, got \(first["trayCount"] ?? "nil")")
        // The captain's report: an undated-only store drew a centred "Nothing
        // has a date yet" card over a dimmed grid, with no close. The header
        // line and the tray already say it, so nothing covers the grid, in
        // any view.
        for scale in [ShiftCalendarScale.month, .week, .day, .agenda] {
            view.show(scale: scale)
            _ = waitFor(timeout: 5) { (state(web)["view"] as? String) == scale.rawValue }
            let shown = state(web)
            let dimmed = js(web, "document.getElementById('gl-card').classList.contains('is-empty')") as? Bool
            check(shown["view"] as? String == scale.rawValue && shown["emptyVisible"] as? Bool == false && dimmed == false,
                  "an undated-only store should leave the \(scale.title) grid uncovered and undimmed, got "
                  + "view \(shown["view"] ?? "nil"), card \(shown["emptyVisible"] ?? "nil"), dimmed \(dimmed.map(String.init) ?? "nil")")
        }
        view.show(scale: .month)
        _ = waitFor(timeout: 5) { (state(web)["view"] as? String) == ShiftCalendarScale.month.rawValue }
        check(!view.debugCaption.contains("Nothing scheduled") && view.debugCaption.contains("2 open tasks"),
              "the caption should count the open tasks, not say nothing is scheduled, got \"\(view.debugCaption)\"")
        check(controller.caption == view.debugCaption, "the controller states the same caption the Tasks header carries")
        // The tray takes room from the card rather than covering it.
        let geometry = js(web, "(() => { const c = document.getElementById('gl-card').getBoundingClientRect();"
                          + " const t = document.getElementById('gl-tray').getBoundingClientRect();"
                          + " return [c.right, t.left, t.width, t.right, window.innerWidth] })()") as? [Double] ?? []
        check(geometry.count == 5 && geometry[0] <= geometry[1] && geometry[2] > 200 && geometry[3] <= geometry[4],
              "the tray should sit beside the card, inside the page, got \(geometry)")

        // MARK: Today writes the date

        // The real button, through the page's real listener and the bridge.
        _ = js(web, "document.querySelector('.gl-tray-item[data-task-id=\"\(runbook)\"] .gl-quick[data-when=\"today\"]').click()")
        _ = waitFor(timeout: 5) { store.activeTasks.first { $0.id == runbook }?.dueDate == todayDay }
        let scheduled = store.activeTasks.first { $0.id == runbook }
        check(scheduled?.dueDate == todayDay && scheduled?.dueTime == nil,
              "Today on a tray row should date the task today in the store, got \(scheduled?.dueDate ?? "nil")")
        _ = waitFor(timeout: 5) { (state(web)["trayRows"] as? [String] ?? []) == [audit] }
        let after = state(web)
        check(after["trayRows"] as? [String] == [audit], "a dated task should leave the tray, got \(after["trayRows"] ?? "nil")")
        check(after["emptyVisible"] as? Bool == false, "with a dated task nothing should cover the grid either")
        _ = waitFor(timeout: 3) { eventIn(web, id: runbook, day: todayDay) }
        check(eventIn(web, id: runbook, day: todayDay), "the scheduled task should be drawn on today")
        check(view.debugCaption.hasPrefix("1 task this month") && view.debugCaption.contains("1 unscheduled"),
              "the caption should count the dated task and the one still unscheduled, got \"\(view.debugCaption)\"")

        // Tomorrow on a follow-up row that is overdue writes the follow-up.
        var lateFollowUp = ShiftFollowUp.fresh()
        lateFollowUp.title = "Ping the registrar"
        lateFollowUp.followUpAt = ShiftDateFormatting.components(
            from: calendar.date(byAdding: .day, value: -3, to: today) ?? today).0
        store.addFollowUp(lateFollowUp)
        controller.render()
        _ = waitFor(timeout: 5) { (state(web)["trayOverdueRows"] as? [String] ?? []) == [lateFollowUp.id] }
        check(state(web)["trayOverdueRows"] as? [String] == [lateFollowUp.id],
              "an overdue follow-up should be pinned in the tray, got \(state(web)["trayOverdueRows"] ?? "nil")")
        let tomorrowDay = ShiftDateFormatting.components(
            from: calendar.date(byAdding: .day, value: 1, to: today) ?? today).0
        _ = js(web, "document.querySelector('.gl-tray-item[data-task-id=\"\(lateFollowUp.id)\"] .gl-quick[data-when=\"tomorrow\"]').click()")
        _ = waitFor(timeout: 5) { store.followUps.first { $0.id == lateFollowUp.id }?.followUpAt == tomorrowDay }
        check(store.followUps.first { $0.id == lateFollowUp.id }?.followUpAt == tomorrowDay,
              "Tomorrow on an overdue follow-up should move its date to tomorrow in the store")

        // MARK: The fold is remembered

        _ = js(web, "document.getElementById('gl-tray-toggle').click()")
        _ = waitFor(timeout: 5) { state(web)["trayCollapsed"] as? Bool == true }
        check(state(web)["trayCollapsed"] as? Bool == true && view.trayCollapsed,
              "the fold button should fold the tray on both sides")
        check(AppDefaults.store.bool(forKey: ShiftCalendarView.trayCollapsedDefaultsKey),
              "the fold should be remembered across launches")
        let folded = js(web, "document.getElementById('gl-tray').getBoundingClientRect().width") as? Double ?? 0
        check(folded > 0 && folded < 60, "a folded tray is a strip, got \(folded)pt wide")
        _ = js(web, "document.getElementById('gl-tray-toggle').click()")
        _ = waitFor(timeout: 5) { state(web)["trayCollapsed"] as? Bool == false }
        check(state(web)["trayCollapsed"] as? Bool == false, "the fold button should open the tray again")

        // MARK: A past month shows what got done in it

        // Due and finished two months ago: outside the board's 7-day Done
        // window, so only the month's own `completed/` file can draw it.
        let pastDue = calendar.date(byAdding: .month, value: -2, to: today) ?? today
        let pastDay = ShiftDateFormatting.components(from: pastDue).0
        let done = seed(store, title: "Patch Tuesday review", due: pastDay, time: nil, rule: nil)
        store.setTaskCompleted(id: done, completed: true,
                               now: calendar.date(bySettingHour: 12, minute: 0, second: 0, of: pastDue) ?? pastDue)
        controller.render()
        _ = call(web, "showDate", ["date": pastDay])
        _ = waitFor(timeout: 5) { eventIn(web, id: done, day: pastDay) }
        check(eventIn(web, id: done, day: pastDay),
              "a task finished two months ago should be drawn on its day when that month is shown")
        let struck = js(web, "(() => { const el = document.querySelector('[data-event-id=\"\(done)\"]');"
                        + " return el ? el.classList.contains('gl-completed') : null })()") as? Bool
        check(struck == true, "a finished task is drawn as finished")
        _ = call(web, "showDate", ["date": todayDay])

        // MARK: Colour by project

        // The Tasks page's Colour by: the legend becomes the store's
        // projects, No project and Follow-up, and a chip with no project is
        // drawn in the neutral calendar rather than its priority's.
        let colouringBefore = defaults.object(forKey: ShiftCalendarColouring.defaultsKey)
        defer {
            if let colouringBefore { defaults.set(colouringBefore, forKey: ShiftCalendarColouring.defaultsKey) }
            else { defaults.removeObject(forKey: ShiftCalendarColouring.defaultsKey) }
        }
        let byProject = [ShiftCalendarPalette.projectCalendarID(infra.id), ShiftCalendarPalette.projectCalendarID(nil),
                         ShiftCalendarCategory.followUp.rawValue, ShiftCalendarPalette.meetingLegendID]
        controller.setColouring(.project)
        _ = waitFor(timeout: 5) { state(web)["legend"] as? [String] == byProject }
        check(state(web)["legend"] as? [String] == byProject,
              "coloured by project, the legend should name the projects, got \(state(web)["legend"] ?? "nothing")")
        _ = waitFor(timeout: 5) {
            (state(web)["chipEdges"] as? [String] ?? []).contains { $0.contains(ShiftCalendarPalette.projectCalendarID(nil)) }
        }
        let projectEdges = state(web)["chipEdges"] as? [String] ?? []
        check(projectEdges.contains { $0.contains(ShiftCalendarPalette.projectCalendarID(nil)) }
                && !projectEdges.contains { $0.contains(ShiftCalendarCategory.normal.rawValue) },
              "a task with no project should be drawn in the No project colour, got \(projectEdges)")
        check(ShiftCalendarColouring.saved == .project, "the colouring should be remembered across launches")
        controller.setColouring(.priority)
        let byPriority = ShiftCalendarCategory.allCases.map(\.rawValue) + [ShiftCalendarPalette.meetingLegendID]
        _ = waitFor(timeout: 5) { state(web)["legend"] as? [String] == byPriority }
        check(state(web)["legend"] as? [String] == byPriority,
              "back to priority, the legend names the categories again, got \(state(web)["legend"] ?? "nothing")")

        // MARK: The Tasks page's filters

        // `taskFilter` is how the page's scope and project reach the
        // calendar: a filter that keeps only Infra's tasks takes the dated
        // runbook off today and leaves Infra's undated task in the tray.
        controller.taskFilter = { $0.projectID == infra.id }
        controller.render()
        _ = waitFor(timeout: 5) { !eventIn(web, id: runbook, day: todayDay) }
        check(!eventIn(web, id: runbook, day: todayDay), "a task the filter drops should leave the grid")
        check(state(web)["trayRows"] as? [String] == [audit],
              "the tray should keep only what the filter keeps, got \(state(web)["trayRows"] ?? "nothing")")
        controller.taskFilter = { _ in true }
        controller.render()
        _ = waitFor(timeout: 5) { eventIn(web, id: runbook, day: todayDay) }

        _ = waitFor(timeout: 3) { web.debugPendingCallCount == 0 }
        check(web.debugPendingCallCount == 0, "\(web.debugPendingCallCount) tray bridge call(s) never got a reply")
    }

    // MARK: Completing from the calendar

    private static func checkComplete(store: ShiftStore, check: (Bool, String) -> Void) {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let todayDay = ShiftDateFormatting.components(from: today).0
        let tomorrowDay = ShiftDateFormatting.components(
            from: calendar.date(byAdding: .day, value: 1, to: today) ?? today).0
        let repeating = seed(store, title: "Rotate the on-call pager", due: todayDay, time: "09:30",
                             rule: ShiftRecurrence(frequency: .daily))
        let single = seed(store, title: "Renew wildcard TLS", due: todayDay, time: nil, rule: nil)
        var followUp = ShiftFollowUp.fresh()
        followUp.title = "Ping the registrar"
        followUp.followUpAt = todayDay
        store.addFollowUp(followUp)

        let (controller, window) = mount(store: store)
        defer { window.orderOut(nil) }
        let view = controller.debugCalendarView
        let web = view.debugWebView
        controller.view.isHidden = false
        controller.view.layoutSubtreeIfNeeded()
        guard waitFor(timeout: 30, until: { web.isReady && view.debugIsConfigured }) else {
            check(false, "the completion case's page never reported ready and configured")
            return
        }
        func checks() -> Set<String> { Set((state(web)["checks"] as? [Any] ?? []).compactMap { $0 as? String }) }
        _ = waitFor(timeout: 5) { checks().count >= 3 }

        // MARK: A check on every real chip, none on a projection

        check(checks() == [repeating, single, followUp.id],
              "every real, open chip should carry a check, got \(checks())")
        check(state(web)["projectedChecks"] as? Int == 0, "no projection may carry a check")
        let monthEnd = state(web)["end"] as? String ?? ""
        let projectionID = "\(repeating)@\(tomorrowDay)"
        if tomorrowDay <= monthEnd {
            // The fixture's own discriminating power: the projection really is
            // on the page, so "it has no check" is not vacuous.
            check(js(web, "!!document.querySelector('[data-event-id=\"\(projectionID)\"]')") as? Bool == true,
                  "a daily rule should draw tomorrow's projection")
            check(js(web, "!!document.querySelector('[data-event-id=\"\(projectionID)\"] .gl-check')") as? Bool == false,
                  "a projection must expose no check")
        }
        // A chip's check waits for the pointer; it is not a column of circles.
        let resting = js(web, "getComputedStyle(document.querySelector('[data-event-id=\"\(single)\"] > .gl-check')).opacity")
            as? String
        check(resting == "0", "a chip's check should be hidden until hover, got opacity \(resting ?? "nil")")

        // MARK: The check completes a repeating task, and does nothing else

        let openTask = view.onOpenTask
        let addTask = view.onAddTask
        var opened: String?
        var added: String?
        view.onOpenTask = { opened = $0 }
        view.onAddTask = { day, _ in added = day }
        // A real press, held past the core's 150ms drag timer, then a click.
        press(web, "[data-event-id=\"\(repeating)\"] > .gl-check")
        _ = waitFor(timeout: 5) { !store.activeTasks.contains { $0.id == repeating } }
        drain(turns: 20)
        check(opened == nil, "the check must not also open the task, it opened \(opened ?? "")")
        check(added == nil, "the check must not reach the day's new task, it added on \(added ?? "")")

        // Read back from both files, through a store that has only the disk.
        let disk = ShiftStore()
        let spawned = disk.activeTasks.first { $0.title == "Rotate the on-call pager" }
        check(!disk.activeTasks.contains { $0.id == repeating }, "the completed instance should leave active.yaml")
        check(disk.allCompletedTasks().first { $0.id == repeating }?.status == .completed,
              "the completed instance should be filed in completed/")
        check(spawned != nil && spawned?.id != repeating && spawned?.dueDate == tomorrowDay
                && spawned?.dueTime == "09:30" && spawned?.recurrence != nil,
              "the next instance should be in active.yaml for \(tomorrowDay) 09:30, got "
              + "\(spawned?.dueDate ?? "nil") \(spawned?.dueTime ?? "nil")")

        // The page is redrawn from the store: today's chip finished, with no
        // check, and tomorrow's date the real chip, with one.
        _ = waitFor(timeout: 5) {
            js(web, "(() => { const el = document.querySelector('[data-event-id=\"\(repeating)\"]');"
               + " return !!el && el.classList.contains('gl-completed') })()") as? Bool == true
        }
        check(eventIn(web, id: repeating, day: todayDay), "the finished instance should stay on its day")
        check(js(web, "(() => { const el = document.querySelector('[data-event-id=\"\(repeating)\"]');"
                 + " return !!el && el.classList.contains('gl-completed') && !el.querySelector('.gl-check') })()")
                as? Bool == true,
              "the finished instance should be drawn finished, with no check")
        if let spawned, tomorrowDay <= monthEnd {
            _ = waitFor(timeout: 5) { checks().contains(spawned.id) }
            check(eventIn(web, id: spawned.id, day: tomorrowDay) && checks().contains(spawned.id),
                  "the next instance should be a real chip with a check on \(tomorrowDay)")
        }

        // MARK: Undo puts the series back

        let undo = undoButton(in: controller.view)
        check(undo != nil, "completing from the calendar should offer Undo")
        undo?.performClick(nil)
        drain(turns: 10)
        let restored = ShiftStore()
        check(restored.activeTasks.first { $0.id == repeating }?.status == .todo,
              "Undo should reopen the instance in active.yaml")
        check(!restored.allCompletedTasks().contains { $0.id == repeating },
              "Undo should take the instance out of completed/")
        if let spawned {
            check(!restored.activeTasks.contains { $0.id == spawned.id },
                  "Undo should withdraw the untouched next instance, or the series has two live dates")
        }
        _ = waitFor(timeout: 5) { checks().contains(repeating) }
        check(checks().contains(repeating), "the reopened instance should carry its check again")

        // MARK: Agenda rows

        view.show(scale: .agenda)
        _ = waitFor(timeout: 5) { (state(web)["view"] as? String) == "list" }
        _ = waitFor(timeout: 5) {
            (js(web, "document.querySelectorAll('.sx__list-event > .gl-check').length") as? Int ?? 0) >= 3
        }
        check((js(web, "document.querySelectorAll('.sx__list-event > .gl-check').length") as? Int ?? 0) == 3,
              "every real, open Agenda row should carry a check")
        let projectedRows = js(web, "document.querySelectorAll('.sx__list-event.gl-projected').length") as? Int ?? 0
        if projectedRows > 0 {
            check(js(web, "document.querySelectorAll('.sx__list-event.gl-projected .gl-check').length") as? Int == 0,
                  "a projected Agenda row must expose no check")
        }
        let row = "Array.from(document.querySelectorAll('.sx__list-event'))"
            + ".find(r => r.querySelector('.sx__list-event-title').textContent === 'Renew wildcard TLS')"
        let rowOpacity = js(web, "getComputedStyle(\(row).querySelector('.gl-check')).opacity") as? String
        check(rowOpacity == "1", "an Agenda row's check is always shown, got opacity \(rowOpacity ?? "nil")")
        _ = js(web, "\(row).querySelector('.gl-check').click()")
        _ = waitFor(timeout: 5) { !store.activeTasks.contains { $0.id == single } }
        check(ShiftStore().allCompletedTasks().first { $0.id == single }?.status == .completed,
              "an Agenda row's check should complete the task into completed/")
        check(opened == nil, "an Agenda row's check must not also open the task")
        view.onOpenTask = openTask
        view.onAddTask = addTask
        view.show(scale: .month)
        _ = waitFor(timeout: 5) { (state(web)["view"] as? String) == "month-grid" }

        // MARK: A follow-up's check

        // The month grid's own chip, not a leftover Agenda row: those carry
        // no event id, so the press would find nothing.
        let followUpCheck = "[data-event-id=\"followup:\(followUp.id)\"] > .gl-check"
        _ = waitFor(timeout: 5) { js(web, "!!document.querySelector('\(followUpCheck)')") as? Bool == true }
        press(web, followUpCheck)
        _ = waitFor(timeout: 5) { store.followUps.first { $0.id == followUp.id }?.status == .done }
        check(ShiftStore().followUps.first { $0.id == followUp.id }?.status == .done,
              "a follow-up's check should mark it done in follow-ups.yaml")

        _ = waitFor(timeout: 3) { web.debugPendingCallCount == 0 }
        check(web.debugPendingCallCount == 0, "\(web.debugPendingCallCount) completion bridge call(s) never got a reply")
    }

    /// The toast's Undo, found in the view it was presented in.
    private static func undoButton(in root: NSView) -> NSButton? {
        if let button = root as? NSButton, button.title == "Undo" { return button }
        for sub in root.subviews {
            if let found = undoButton(in: sub) { return found }
        }
        return nil
    }

    // MARK: The When panel

    /// Plan PR 5: the When panel on the calendar and in the sheet. Every
    /// control is the real one, clicked through `performClick` (a popup
    /// through its own target/action, because `performClick` would track its
    /// menu modally), and every result is read back from the store.
    private static func checkWhenPanel(store: ShiftStore, check: (Bool, String) -> Void) {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let todayDay = ShiftDateFormatting.components(from: today).0
        let tomorrowDay = ShiftScheduleDraft.adding(days: 1, to: todayDay) ?? todayDay
        let todayWeekday = calendar.component(.weekday, from: today)
        let otherWeekday = todayWeekday % 7 + 1
        let chip = seed(store, title: "Rotate the deploy keys", due: todayDay, time: nil, rule: nil)
        let undated = seed(store, title: "Write the DR drill notes", due: nil, time: nil, rule: nil)
        let stored = { (id: String) in store.activeTasks.first { $0.id == id } }

        let (controller, window) = mount(store: store)
        defer { window.orderOut(nil) }
        let view = controller.debugCalendarView
        let web = view.debugWebView
        controller.view.isHidden = false
        controller.view.layoutSubtreeIfNeeded()
        guard waitFor(timeout: 30, until: { web.isReady && view.debugIsConfigured }),
              waitFor(timeout: 5, until: { eventIn(web, id: chip, day: todayDay) }) else {
            check(false, "the When panel case's page never drew its chip")
            return
        }

        // MARK: The page's rectangles land where the page drew them

        // Independent of `anchorRect`'s own arithmetic: the grid's first day
        // is above and left of its last on screen, whichever way the web
        // view's coordinates run.
        let cells = js(web, "(() => { const d = document.querySelectorAll('.sx__month-grid-day');"
                       + " const f = d[0].getBoundingClientRect(), l = d[d.length - 1].getBoundingClientRect();"
                       + " return [f.left, f.top, f.width, f.height, l.left, l.top, l.width, l.height] })()") as? [Double] ?? []
        if cells.count == 8,
           let first = web.anchorRect(["x": cells[0], "y": cells[1], "width": cells[2], "height": cells[3]]),
           let last = web.anchorRect(["x": cells[4], "y": cells[5], "width": cells[6], "height": cells[7]]) {
            let (top, bottom) = (web.convert(first, to: nil), web.convert(last, to: nil))
            check(top.midY > bottom.midY && top.midX < bottom.midX,
                  "the first day's anchor should sit above and left of the last day's on screen, got \(top) and \(bottom)")
        } else {
            check(false, "the grid's day cells could not be measured (\(cells))")
        }

        // MARK: A chip opens the panel beside it

        _ = js(web, "document.querySelector('[data-event-id=\"\(chip)\"]').click()")
        guard waitFor(timeout: 3, until: { controller.debugSchedulePopover?.isShown == true }),
              let popover = controller.debugSchedulePopover else {
            check(false, "clicking a task's chip should show the When panel")
            return
        }
        let editor = popover.editor
        check(popover.debugContent.debugTitle == "Rotate the deploy keys", "the panel names its task")
        check(view.bounds.contains(popover.debugPopover.positioningRect),
              "the panel is anchored inside the calendar, got \(popover.debugPopover.positioningRect)")
        check(editor.debugRowHidden.weekdays && editor.debugRowHidden.ends,
              "a task that happens once shows no repeat rows")
        // Measured in the tour lab: a row whose controls would not give way
        // beat the panel's own width tie, and the whole panel collapsed to
        // its weekday row's 337pt.
        popover.debugContent.view.layoutSubtreeIfNeeded()
        check(abs(popover.debugContent.view.frame.width - ShiftSchedulePopoverController.width) < 0.5,
              "the panel keeps its \(ShiftSchedulePopoverController.width)pt width, got "
              + "\(popover.debugContent.view.frame.width) (window on screen: \(window.screen != nil))")

        // Repeat, a second circle, the stepper, an end, a time, a reminder.
        ShiftScheduleEditor.debugChoose(editor.debugRepeatPopup, title: ShiftScheduleDraft.Repeat.weekly.title)
        check(!editor.debugRowHidden.weekdays, "Weekly on chosen days shows the circles")
        let lit = editor.debugWeekdayButtons.filter { $0.variant == .primary }.map(\.tag)
        check(lit == [todayWeekday], "the circles start on the date's own weekday, got \(lit)")
        editor.debugWeekdayButtons.first { $0.tag == otherWeekday }?.performClick(nil)
        editor.debugIntervalUp.performClick(nil)
        check(editor.debugIntervalText == "2" && editor.debugRepeatPopup.titleOfSelectedItem == ShiftScheduleDraft.Repeat.custom.title,
              "the stepper makes it every 2 weeks, Custom, got \(editor.debugIntervalText) / "
              + "\(editor.debugRepeatPopup.titleOfSelectedItem ?? "nil")")
        ShiftScheduleEditor.debugChoose(editor.debugEndPopup, title: ShiftScheduleDraft.End.afterCount.title)
        for _ in 0..<7 { editor.debugCountDown.performClick(nil) }
        editor.debugTimeTabs.debugClickTab(id: "atTime")
        check(!editor.debugTimeField.isHidden, "At a time shows the time field")
        ShiftScheduleEditor.debugChoose(editor.debugReminderPopup, title: ShiftReminderOffset.label(for: 15))
        // FA-UX-07: the Takes row, picked like the others.
        ShiftScheduleEditor.debugChoose(editor.debugEstimatePopup, title: ShiftEstimate.label(for: 90))
        check(editor.draft.estimateMinutes == 90 && editor.debugEstimatePopup.isEnabled,
              "FA-UX-07: Takes 1 h 30 min left the panel at \(String(describing: editor.draft.estimateMinutes))")
        let expected = ShiftRecurrence(frequency: .weekly, interval: 2, weekdays: [todayWeekday, otherWeekday],
                                       count: 3).ruleText
        check(editor.debugRuleLine == "recurrence: \(expected)",
              "the preview's rule line is the rule the controls make, got \(editor.debugRuleLine)")
        check(stored(chip)?.recurrence == nil, "nothing is written while the panel is open")

        popover.debugContent.debugDoneButton.performClick(nil)
        _ = waitFor(timeout: 3) { !popover.isShown && stored(chip)?.recurrence != nil }
        let written = stored(chip)
        check(!popover.isShown, "Done closes the panel")
        check(written?.recurrence?.ruleText == expected,
              "Done writes the rule to the store, got \(written?.recurrence?.ruleText ?? "no rule")")
        check(written?.dueDate == todayDay && written?.dueTime == ShiftScheduleEditor.defaultTime,
              "...the date and the time, got \(written?.dueDate ?? "nil") \(written?.dueTime ?? "nil")")
        check(written?.reminderMinutesBefore == 15 && written?.seriesID != nil,
              "...the reminder, and a series id for the new rule")
        check(written?.estimateMinutes == 90, "FA-UX-07: Done did not write the estimate, got \(String(describing: written?.estimateMinutes))")
        // The page draws the block that long: its end is in the payload the
        // page was handed.
        _ = waitFor(timeout: 3) { controller.debugCalendarView.lastEventsPayload.contains { $0["taskID"] as? String == chip && ($0["end"] as? String)?.hasSuffix("10:30") == true } }
        let drawn = controller.debugCalendarView.lastEventsPayload.first { $0["taskID"] as? String == chip && $0["projected"] as? Bool == false }
        check(ShiftScheduleEditor.defaultTime == "09:00", "FA-UX-07: the fixture assumes the panel's 09:00 default")
        check((drawn?["end"] as? String)?.hasSuffix(" 10:30") == true,
              "FA-UX-07: the page was handed \(drawn?["start"] ?? "-") to \(drawn?["end"] ?? "-") for a 90-minute task")

        // MARK: Escape changes nothing

        _ = js(web, "document.querySelector('[data-event-id=\"\(chip)\"]').click()")
        if waitFor(timeout: 3, until: { controller.debugSchedulePopover?.isShown == true }),
           let again = controller.debugSchedulePopover {
            again.editor.debugQuickButtons.last?.performClick(nil)
            check(again.editor.draft.day == nil, "No date clears the date in the panel")
            again.debugContent.cancelOperation(nil)
            _ = waitFor(timeout: 3) { !again.isShown }
            check(!again.isShown && stored(chip)?.dueDate == todayDay && stored(chip)?.recurrence?.ruleText == expected,
                  "Escape closes the panel and writes nothing")
        } else {
            check(false, "a second click on the chip should show the panel again")
        }

        // MARK: The tray's Pick… opens the panel on its row

        _ = js(web, "document.querySelector('.gl-tray-item[data-task-id=\"\(undated)\"] .gl-quick[data-when=\"pick\"]').click()")
        if waitFor(timeout: 3, until: { controller.debugSchedulePopover?.isShown == true }),
           let picked = controller.debugSchedulePopover {
            check(picked.debugPopover.positioningRect.minX > view.bounds.midX,
                  "Pick… anchors on the tray row, at the card's right, got \(picked.debugPopover.positioningRect)")
            check(picked.editor.debugDateField.debugValueText == "No date" && picked.editor.debugPreviewHidden,
                  "an undated task's panel says No date and previews nothing")
            picked.editor.debugQuickButtons.first { $0.tag == 1 }?.performClick(nil)
            check(picked.editor.draft.day == tomorrowDay, "Tomorrow picks tomorrow")
            picked.debugContent.debugDoneButton.performClick(nil)
            _ = waitFor(timeout: 3) { stored(undated)?.dueDate != nil }
            check(stored(undated)?.dueDate == tomorrowDay && stored(undated)?.dueTime == nil,
                  "Pick… then Tomorrow writes an all-day date, got \(stored(undated)?.dueDate ?? "nil") "
                  + "\(stored(undated)?.dueTime ?? "nil")")
        } else {
            check(false, "a tray row's Pick… should show the When panel")
        }

        // MARK: Open task… opens the sheet, and the sheet's panel writes too

        _ = waitFor(timeout: 3) { controller.debugSchedulePopover == nil }
        _ = js(web, "document.querySelector('[data-event-id=\"\(chip)\"]').click()")
        guard waitFor(timeout: 3, until: { controller.debugSchedulePopover?.isShown == true }),
              let opener = controller.debugSchedulePopover else {
            check(false, "the chip's panel should show for Open task…")
            return
        }
        opener.debugContent.debugOpenButton.performClick(nil)
        guard waitFor(timeout: 3, until: { controller.presentedViewControllers?.first is ShiftTaskEditorController }),
              let sheet = controller.presentedViewControllers?.first as? ShiftTaskEditorController else {
            check(false, "Open task… should open the task's editor sheet")
            return
        }
        let sheetEditor = sheet.debugScheduleEditor
        check(sheetEditor.draft == ShiftScheduleDraft(task: stored(chip) ?? ShiftTask.fresh()),
              "the sheet's panel opens on the task as stored")
        ShiftScheduleEditor.debugChoose(sheetEditor.debugRepeatPopup, title: ShiftScheduleDraft.Repeat.weekdays.title)
        ShiftScheduleEditor.debugChoose(sheetEditor.debugEndPopup, title: ShiftScheduleDraft.End.never.title)
        sheetEditor.debugTimeTabs.debugClickTab(id: "allDay")
        check(sheetEditor.debugTimeField.isHidden, "All day hides the time field")
        sheet.debugTriggerSave()
        _ = waitFor(timeout: 3) { stored(chip)?.recurrence?.ruleText != expected }
        check(stored(chip)?.recurrence?.ruleText == "FREQ=WEEKLY;INTERVAL=1;BYDAY=MO,TU,WE,TH,FR",
              "the sheet's Save writes the panel's rule, got \(stored(chip)?.recurrence?.ruleText ?? "no rule")")
        check(stored(chip)?.dueTime == nil && stored(chip)?.reminderMinutesBefore == 15,
              "...an all-day date with no time, and keeps the reminder")
    }

    // MARK: The When panel's Undo

    /// R5-BUG-12: the panel's Undo restored `occurrence` but not
    /// `occurrenceTime`, while applying a new time clears it. So an instance
    /// moved "only this" to another time, then edited in the panel and
    /// undone, came back anchored at the series' time rather than its own
    /// slot, and every later instance walked from the wrong time. Driven
    /// through a real chip click, the panel's own controls and Done, and the
    /// toast's real Undo button.
    private static func checkWhenPanelUndo(store: ShiftStore, check: (Bool, String) -> Void) {
        let todayDay = ShiftDateFormatting.components(from: Calendar.current.startOfDay(for: Date())).0
        // A daily 09:00 series whose instance today was moved to 14:00 for
        // this occurrence only.
        var moved = ShiftTask.fresh()
        moved.title = "Review the pager handoff"
        moved.dueDate = todayDay
        moved.dueTime = "14:00"
        moved.recurrence = ShiftRecurrence(frequency: .daily)
        moved.seriesID = "series-pager"
        moved.occurrence = todayDay
        moved.occurrenceTime = "09:00"
        store.addTask(moved)
        let stored = { store.activeTasks.first { $0.id == moved.id } }
        check(stored()?.slotTime == "09:00", "fixture: the moved instance's slot is 09:00, got \(stored()?.slotTime ?? "nil")")

        let (controller, window) = mount(store: store)
        defer { window.orderOut(nil) }
        let view = controller.debugCalendarView
        let web = view.debugWebView
        controller.view.isHidden = false
        controller.view.layoutSubtreeIfNeeded()
        guard waitFor(timeout: 30, until: { web.isReady && view.debugIsConfigured }),
              waitFor(timeout: 5, until: { eventIn(web, id: moved.id, day: todayDay) }) else {
            check(false, "the When panel Undo case's page never drew its chip")
            return
        }
        _ = js(web, "document.querySelector('[data-event-id=\"\(moved.id)\"]').click()")
        guard waitFor(timeout: 3, until: { controller.debugSchedulePopover?.isShown == true }),
              let popover = controller.debugSchedulePopover else {
            check(false, "clicking the moved instance's chip should show the When panel")
            return
        }
        popover.editor.debugTimeTabs.debugClickTab(id: "allDay")
        popover.debugContent.debugDoneButton.performClick(nil)
        _ = waitFor(timeout: 3) { !popover.isShown && stored()?.dueTime == nil }
        // The discriminating half: the panel really did clear the slot's
        // time, so restoring it is what Undo has to do.
        check(stored()?.dueTime == nil && stored()?.occurrenceTime == nil,
              "fixture: All day should clear the time and the slot's time, got \(stored()?.dueTime ?? "nil") / "
              + "\(stored()?.occurrenceTime ?? "nil")")

        let undo = undoButton(in: controller.view)
        check(undo != nil, "a When panel change should offer Undo")
        undo?.performClick(nil)
        drain(turns: 10)
        let undone = ShiftStore().activeTasks.first { $0.id == moved.id }
        check(undone?.dueTime == "14:00" && undone?.occurrence == todayDay,
              "Undo should restore the moved time and day, got \(undone?.dueTime ?? "nil") on \(undone?.occurrence ?? "nil")")
        check(undone?.occurrenceTime == "09:00" && undone?.slotTime == "09:00",
              "Undo should restore the instance's own 09:00 slot, not the series' moved time, got slot "
              + "\(undone?.slotTime ?? "nil") (occurrenceTime \(undone?.occurrenceTime ?? "nil"))")
    }

    // MARK: Drag and quick add

    private static func checkDragAndQuickAdd(store: ShiftStore, check: (Bool, String) -> Void) {
        let defaults = AppDefaults.store
        let foldBefore = defaults.object(forKey: ShiftCalendarView.trayCollapsedDefaultsKey)
        defer {
            if let foldBefore { defaults.set(foldBefore, forKey: ShiftCalendarView.trayCollapsedDefaultsKey) }
            else { defaults.removeObject(forKey: ShiftCalendarView.trayCollapsedDefaultsKey) }
        }
        defaults.set(false, forKey: ShiftCalendarView.trayCollapsedDefaultsKey)

        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let todayDay = ShiftDateFormatting.components(from: today).0
        // A day in the month on screen other than today: two days on, or two
        // back when that would leave the month.
        func dayInMonth(_ offset: Int) -> String {
            let forward = calendar.date(byAdding: .day, value: offset, to: today) ?? today
            if calendar.component(.month, from: forward) == calendar.component(.month, from: today) {
                return ShiftDateFormatting.components(from: forward).0
            }
            return ShiftDateFormatting.components(from: calendar.date(byAdding: .day, value: -offset, to: today) ?? today).0
        }
        // The drop target is ahead of today where the month has a day ahead:
        // a task placed on a past day is overdue, and the tray keeps overdue
        // records pinned (`ShiftCalendarTray.overdue`), so a past target
        // cannot leave it. Only on the month's last day is it behind.
        func dayAhead(_ offset: Int) -> String? {
            guard let ahead = calendar.date(byAdding: .day, value: offset, to: today),
                  calendar.component(.month, from: ahead) == calendar.component(.month, from: today) else { return nil }
            return ShiftDateFormatting.components(from: ahead).0
        }
        let targetDay = dayAhead(2) ?? dayAhead(1) ?? dayInMonth(2)
        let targetIsPast = targetDay < todayDay
        let crossedDay = dayInMonth(3)
        check(targetDay != todayDay && crossedDay != todayDay && crossedDay != targetDay,
              "fixture: the drop days \(targetDay) and \(crossedDay) are not two other days than today \(todayDay)")

        let rfc = seed(store, title: "Draft the RFC", due: nil, time: nil, rule: nil)
        let venue = seed(store, title: "Book the venue", due: nil, time: nil, rule: nil)
        let cert = seed(store, title: "Renew the cert", due: todayDay, time: nil, rule: nil)
        let standup = seed(store, title: "Standup", due: todayDay, time: nil, rule: ShiftRecurrence(frequency: .weekly))
        let deploy = seed(store, title: "Deploy window", due: todayDay, time: "14:00", rule: nil)

        let (controller, window) = mount(store: store)
        defer { window.orderOut(nil) }
        let view = controller.debugCalendarView
        let web = view.debugWebView
        controller.view.isHidden = false
        controller.view.layoutSubtreeIfNeeded()
        guard waitFor(timeout: 30, until: { web.isReady && view.debugIsConfigured }) else {
            check(false, "the drag case's page never reported ready and configured")
            return
        }
        _ = waitFor(timeout: 5) { (state(web)["trayRows"] as? [String] ?? []).count == 2 }
        let first = state(web)
        check(first["trayDraggableRows"] as? Int == 2, "every tray row should be draggable, got \(first["trayDraggableRows"] ?? "nil")")
        check(first["trayDropHint"] as? String == ShiftCalendarPayload.trayDropHint,
              "the tray should say a chip can be dropped on it, got \(first["trayDropHint"] ?? "nil")")

        // MARK: A tray row onto a month day

        _ = waitFor(timeout: 5) {
            (js(web, "!!document.querySelector('.sx__month-grid-day[data-date=\"\(targetDay)\"]')") as? Bool) == true
                && eventIn(web, id: cert, day: todayDay)
        }
        let monthDrop = trayRowDrag(web, taskID: rfc, toDay: targetDay, minutes: nil)
        check(monthDrop["shown"] as? Bool == true && (monthDrop["label"] as? String ?? "").hasPrefix("Drop to schedule"),
              "dragging a tray row over a day should draw the drop target with its day, got \(monthDrop)")
        _ = waitFor(timeout: 5) { store.activeTasks.first { $0.id == rfc }?.dueDate == targetDay }
        let placed = store.activeTasks.first { $0.id == rfc }
        check(placed?.dueDate == targetDay && placed?.dueTime == nil,
              "a tray row dropped on \(targetDay) should be due that day, all day, got "
              + "\(placed?.dueDate ?? "nil") \(placed?.dueTime ?? "nil")")
        _ = waitFor(timeout: 5) { (state(web)["trayRows"] as? [String] ?? []).contains(rfc) == targetIsPast }
        let afterPlace = state(web)
        if targetIsPast {
            check((afterPlace["trayRows"] as? [String] ?? []).contains(rfc),
                  "a row dated \(targetDay), before today, should stay in the tray as overdue")
        } else {
            check(!(afterPlace["trayRows"] as? [String] ?? []).contains(rfc), "the dated row should leave the tray")
        }
        check(afterPlace["dropVisible"] as? Bool == false, "the drop target should go away with the drag")
        _ = waitFor(timeout: 3) { eventIn(web, id: rfc, day: targetDay) }
        check(eventIn(web, id: rfc, day: targetDay), "the placed task should be drawn on its day")

        // MARK: A chip onto the tray, in the month grid

        // Over a day first, so the drag plugin has somewhere it would move
        // the chip to: the tray must win, and the day must not.
        let monthBack = monthChipToTray(web, eventID: cert, overDay: crossedDay)
        check(monthBack["highlighted"] as? Bool == true,
              "a chip held over the tray should light the tray as the target, got \(monthBack)")
        _ = waitFor(timeout: 5) { store.activeTasks.first { $0.id == cert }?.dueDate == nil }
        drain(turns: 30)
        let cleared = store.activeTasks.first { $0.id == cert }
        check(cleared != nil && cleared?.dueDate == nil && cleared?.dueTime == nil,
              "a chip dropped on the tray should lose its date in the store, got \(cleared?.dueDate ?? "nil")")
        _ = waitFor(timeout: 5) { (state(web)["trayRows"] as? [String] ?? []).contains(cert) }
        check((state(web)["trayRows"] as? [String] ?? []).contains(cert), "the chip should come back as a tray row")
        check(!eventIn(web, id: cert, day: crossedDay) && !eventIn(web, id: cert, day: todayDay),
              "the chip must not also be moved to the day it crossed")

        // A repeating chip keeps its date: its rule is anchored on it.
        _ = monthChipToTray(web, eventID: standup, overDay: crossedDay)
        drain(turns: 40)
        let kept = store.activeTasks.first { $0.id == standup }
        check(kept?.dueDate == todayDay && kept?.recurrence != nil,
              "a repeating chip dropped on the tray must keep its date and rule, got \(kept?.dueDate ?? "nil")")

        // MARK: The week view: a tray row onto a time, and a timed chip back

        _ = js(web, "document.querySelector('#gl-views [data-view=\"week\"]').click()")
        _ = waitFor(timeout: 5) { (state(web)["view"] as? String) == "week" && view.scale == .week }
        let weekStart = state(web)["start"] as? String ?? todayDay
        let slotDay = todayDay >= weekStart ? todayDay : weekStart
        // The view's pill answers before Schedule-X has drawn the new grid.
        _ = waitFor(timeout: 5) {
            (js(web, "!!document.querySelector('.sx__time-grid-day[data-time-grid-date=\"\(slotDay)\"]')") as? Bool) == true
        }
        let slot = trayRowDrag(web, taskID: venue, toDay: slotDay, minutes: 15 * 60)
        check(slot["shown"] as? Bool == true && (slot["label"] as? String ?? "").hasPrefix("15:00"),
              "dragging a tray row over 15:00 should draw the slot it lands on, got \(slot)")
        _ = waitFor(timeout: 5) { store.activeTasks.first { $0.id == venue }?.dueTime == "15:00" }
        let timed = store.activeTasks.first { $0.id == venue }
        check(timed?.dueDate == slotDay && timed?.dueTime == "15:00",
              "a tray row dropped on \(slotDay) at 15:00 should be due then, got "
              + "\(timed?.dueDate ?? "nil") \(timed?.dueTime ?? "nil")")

        _ = waitFor(timeout: 3) {
            (js(web, "!!document.querySelector('.sx__time-grid-event[data-event-id=\"\(deploy)\"]')") as? Bool) == true
        }
        let weekBack = timeGridChipToTray(web, eventID: deploy)
        check(weekBack["highlighted"] as? Bool == true,
              "a time grid chip held over the tray should light the tray, got \(weekBack)")
        _ = waitFor(timeout: 5) { store.activeTasks.first { $0.id == deploy }?.dueDate == nil }
        let unscheduled = store.activeTasks.first { $0.id == deploy }
        check(unscheduled?.dueDate == nil && unscheduled?.dueTime == nil,
              "a timed chip dragged onto the tray should lose its date and time, got "
              + "\(unscheduled?.dueDate ?? "nil") \(unscheduled?.dueTime ?? "nil")")

        // MARK: Quick add in a day

        view.show(scale: .month)
        _ = waitFor(timeout: 5) { state(web)["view"] as? String == "month-grid" }
        _ = waitFor(timeout: 5) {
            (js(web, "!!document.querySelector('.sx__month-grid-day[data-date=\"\(todayDay)\"]')") as? Bool) == true
        }
        let hover = """
        const cell = document.querySelector(`.sx__month-grid-day[data-date="${day}"]`);
        if (!cell) return 'missing';
        const r = cell.getBoundingClientRect();
        cell.dispatchEvent(new MouseEvent('mouseover', {bubbles: true, clientX: r.x + 20, clientY: r.y + 40}));
        return 'ok';
        """
        _ = asyncJS(web, hover, ["day": todayDay])
        let hovered = state(web)
        check(hovered["cellAddVisible"] as? Bool == true && hovered["cellAddDay"] as? String == todayDay,
              "hovering a day should show its + button, got \(hovered["cellAddVisible"] ?? "nil") / \(hovered["cellAddDay"] ?? "nil")")
        _ = js(web, "document.getElementById('gl-cell-add').click()")
        let opened = state(web)
        check(opened["quickAddOpen"] as? Bool == true && opened["quickAddDay"] as? String == todayDay
              && opened["quickAddFocused"] as? Bool == true,
              "the + should open a focused title field on its day, got \(opened)")

        let type = """
        const input = document.getElementById('gl-quick-add-input');
        input.value = text;
        input.dispatchEvent(new Event('input', {bubbles: true}));
        return 'ok';
        """
        _ = asyncJS(web, type, ["text": "Patch notes every tue 10am"])
        _ = waitFor(timeout: 5) { (state(web)["quickAddPills"] as? [String] ?? []).count == 3 }
        let pills = state(web)["quickAddPills"] as? [String] ?? []
        check(pills.count == 3 && pills.last?.contains("Every Tue") == true
              && pills.contains(ShiftDateFormatting.clock("10:00")),
              "the field should show the parsed day, time and rule as pills, got \(pills)")

        _ = js(web, "document.getElementById('gl-quick-add-input').dispatchEvent("
               + "new KeyboardEvent('keydown', {key: 'Enter', bubbles: true}))")
        _ = waitFor(timeout: 5) { store.activeTasks.contains { $0.title == "Patch notes" } }
        let added = store.activeTasks.first { $0.title == "Patch notes" }
        var firstTuesday = today
        while calendar.component(.weekday, from: firstTuesday) != 3 {
            firstTuesday = calendar.date(byAdding: .day, value: 1, to: firstTuesday) ?? firstTuesday
        }
        check(added?.dueDate == ShiftDateFormatting.components(from: firstTuesday).0 && added?.dueTime == "10:00"
              && added?.recurrence == ShiftRecurrence(frequency: .weekly, weekdays: [3]),
              "Return should add \"Patch notes\" on the first Tuesday from today at 10:00, every Tuesday, got "
              + "\(added?.dueDate ?? "nil") \(added?.dueTime ?? "nil") \(added?.recurrence?.ruleText ?? "no rule")")
        check(state(web)["quickAddOpen"] as? Bool == false, "Return should put the field away")

        // Escape puts it away and adds nothing.
        let countBefore = store.activeTasks.count
        _ = asyncJS(web, hover, ["day": targetDay])
        _ = js(web, "document.getElementById('gl-cell-add').click()")
        _ = asyncJS(web, type, ["text": "Never mind"])
        _ = js(web, "document.getElementById('gl-quick-add-input').dispatchEvent("
               + "new KeyboardEvent('keydown', {key: 'Escape', bubbles: true}))")
        drain(turns: 20)
        check(state(web)["quickAddOpen"] as? Bool == false && store.activeTasks.count == countBefore,
              "Escape should close the field and add nothing")

        _ = waitFor(timeout: 3) { web.debugPendingCallCount == 0 }
        check(web.debugPendingCallCount == 0, "\(web.debugPendingCallCount) drag bridge call(s) never got a reply")
    }

    // MARK: Driving the page

    /// A pointer's press on one element: down, held past the core's 150ms
    /// drag timer, up, then the click the browser would send.
    // MARK: Exceptions

    /// Plan PR 6: the drop dialog, the chip's menu and a skipped date, each
    /// through the real page and read back from the store.
    ///
    /// The fixture is a daily task in the middle of next month, so every date
    /// it touches is a day of the month on screen whatever today is.
    /// UI-03 of full review 4: a month chip's time is a short leading label
    /// ("9:30", never "9:30 AM"), a one-day chip is as wide as its day, and
    /// a day with more chips than it holds says "+N more" inside its cell.
    /// Measured before: "9:30 AM R...", chips about 30px short of the cell,
    /// and a fourth chip and the overflow line under the bottom of a day.
    private static func checkMonthChips(store: ShiftStore, check: (Bool, String) -> Void) {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let nextMonth = calendar.date(byAdding: .month, value: 1,
                                      to: calendar.date(from: calendar.dateComponents([.year, .month], from: today)) ?? today)
            ?? today
        let quiet = ShiftDateFormatting.components(from: calendar.date(byAdding: .day, value: 9, to: nextMonth) ?? nextMonth).0
        let busy = ShiftDateFormatting.components(from: calendar.date(byAdding: .day, value: 10, to: nextMonth) ?? nextMonth).0
        let timed = seed(store, title: "Rotate the CI deploy key", due: quiet, time: "09:30", rule: nil)
        for index in 1...7 { _ = seed(store, title: "Busy day task \(index)", due: busy, time: nil, rule: nil) }

        let (controller, window) = mount(store: store)
        defer { window.orderOut(nil) }
        let view = controller.debugCalendarView
        let web = view.debugWebView
        controller.view.isHidden = false
        controller.view.layoutSubtreeIfNeeded()
        guard waitFor(timeout: 30, until: { web.isReady && view.debugIsConfigured }) else {
            check(false, "UI-03: the month chips case's page never reported ready and configured")
            return
        }
        _ = call(web, "showDate", ["date": quiet])
        _ = waitFor(timeout: 5) { eventIn(web, id: timed, day: quiet) }
        drain(turns: 10)

        let time = js(web, "(() => { const t = document.querySelector('[data-event-id=\"\(timed)\"] .sx__month-grid-event-time');"
                      + " return t ? t.textContent : 'missing' })()") as? String ?? "nil"
        check(time.range(of: "^\\d{1,2}[:.]\\d{2}$", options: .regularExpression) != nil,
              "UI-03: a timed chip's time reads \"\(time)\", want a short \"9:30\"")
        let widths = js(web, "(() => { const c = document.querySelector('[data-event-id=\"\(timed)\"]');"
                        + " const e = c && c.closest('.sx__month-grid-day__events');"
                        + " return c && e ? [c.getBoundingClientRect().width, e.getBoundingClientRect().width] : [] })()")
            as? [Double] ?? []
        if widths.count == 2 {
            // The day's events column, less its 2px side padding.
            check(widths[0] >= widths[1] - 4 - 0.5,
                  "UI-03: a one-day chip is \(widths[0])px in a \(widths[1])px day column")
        } else {
            check(false, "UI-03: the timed chip or its day was not found")
        }

        let crowd = js(web, "(() => { const d = document.querySelector('.sx__month-grid-day[data-date=\"\(busy)\"]');"
                       + " if (!d) return null; const r = d.getBoundingClientRect();"
                       + " const more = d.querySelector('.sx__month-grid-day__events-more');"
                       + " const shown = Array.from(d.querySelectorAll('.sx__month-grid-event'))"
                       + "   .filter(e => getComputedStyle(e).display !== 'none');"
                       + " const bottoms = shown.map(e => e.getBoundingClientRect().bottom);"
                       + " if (more) bottoms.push(more.getBoundingClientRect().bottom);"
                       + " return { more: more ? more.textContent.trim() : '', shown: shown.length,"
                       + "   lowest: Math.max(...bottoms), bottom: r.bottom } })()") as? [String: Any]
        guard let crowd else {
            check(false, "UI-03: the busy day is not on the month grid")
            return
        }
        let more = crowd["more"] as? String ?? ""
        let shown = crowd["shown"] as? Int ?? 0
        check(more.range(of: "^\\+\\d+ more$", options: .regularExpression) != nil,
              "UI-03: a crowded day says \"\(more)\", want \"+N more\"")
        check(shown >= 1 && shown < 7, "UI-03: a crowded day shows \(shown) of its 7 chips")
        if let lowest = crowd["lowest"] as? Double, let bottom = crowd["bottom"] as? Double {
            check(lowest <= bottom + 0.5,
                  "UI-03: a crowded day's chips and \"+N more\" run to \(lowest), past its bottom at \(bottom)")
        }
    }

    // MARK: FR5-UI-01, FR5-UI-03 and FR5-UI-10

    /// A 15-minute meeting was a 12px strip with its line cut in half, a
    /// range was cut at the chip's edge, the Agenda opened days before today
    /// with times in a clock the Mac did not use, and the legend said nothing
    /// about the striped meetings.
    private static func checkShortEventsAgendaAndLegend(store: ShiftStore, check: (Bool, String) -> Void) {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let todayDay = ShiftDateFormatting.components(from: today).0
        func at(_ hour: Int, _ minute: Int = 0) -> Date {
            calendar.date(byAdding: .minute, value: hour * 60 + minute, to: today) ?? today
        }
        func meeting(_ title: String, _ start: Date, _ minutes: Int) -> MacMeeting {
            MacMeeting(id: "fr5-\(minutes)-\(start.timeIntervalSince1970)", title: title, start: start,
                       end: start.addingTimeInterval(TimeInterval(minutes * 60)), isAllDay: false,
                       calendarID: "work", calendarTitle: "Work", calendarSource: "Exchange", colorHex: "3D6BE8",
                       location: nil, organizer: nil, attendeeCount: 0)
        }
        let standUp = meeting("Platform stand-up", at(9, 30), 15)
        let review = meeting("Quarterly capacity and reliability review with the platform team", at(11), 45)
        let source = MacCalendarSource.shared
        let savedProvider = source.meetingsProvider
        source.meetingsProvider = { interval in [standUp, review].filter { interval.contains($0.start) } }
        defer { source.meetingsProvider = savedProvider }
        // An earlier day in the same month, so the Agenda has something to
        // fold. On the 1st there is none, and that half says so.
        let earlier = calendar.date(byAdding: .day, value: -2, to: today).flatMap { day in
            calendar.isDate(day, equalTo: today, toGranularity: .month) ? ShiftDateFormatting.components(from: day).0 : nil
        }
        if let earlier { seed(store, title: "Earlier this month", due: earlier, time: nil, rule: nil) }
        seed(store, title: "Today's task", due: todayDay, time: "14:00", rule: nil)

        let (controller, window) = mount(store: store)
        defer { window.orderOut(nil) }
        let view = controller.debugCalendarView
        let web = view.debugWebView
        controller.view.isHidden = false
        controller.view.layoutSubtreeIfNeeded()
        guard waitFor(timeout: 30, until: { web.isReady && view.debugIsConfigured }) else {
            check(false, "FR5-UI-01: the page never reported ready and configured")
            return
        }
        let standUpID = "meeting:\(standUp.id)", reviewID = "meeting:\(review.id)"
        // As the other cases do: the page draws once it is shown a date.
        _ = call(web, "showDate", ["date": todayDay])
        _ = waitFor(timeout: 8) { (state(web)["renderedEvents"] as? Int ?? 0) > 0 }
        let appClock = ShiftDateFormatting.clockTime(at(9, 30))

        // The Agenda opens at today, the earlier days folded into one row,
        // and its times are in the app's clock.
        view.show(scale: .agenda)
        _ = waitFor(timeout: 5) { (state(web)["view"] as? String) == "list" }
        // As the run's own Agenda check does: Today re-reads the period.
        _ = js(web, "document.getElementById('gl-today').click()")
        _ = waitFor(timeout: 8) { !((state(web)["agendaDays"] as? [String]) ?? []).isEmpty }
        drain(turns: 10)
        let agenda = state(web)
        let days = (agenda["agendaDays"] as? [String]) ?? []
        check(days.first == todayDay, "FR5-UI-10: the Agenda opens on \(days.first ?? "nothing"), not today \(todayDay)")
        if earlier != nil {
            let row = agenda["agendaEarlier"] as? String ?? ""
            check(row.hasPrefix("Earlier this"), "FR5-UI-10: the earlier days' row reads \"\(row)\"")
            _ = js(web, "document.querySelector('.gl-earlier').click()")
            _ = waitFor(timeout: 5) { ((state(web)["agendaDays"] as? [String]) ?? []).first == earlier }
            check(((state(web)["agendaDays"] as? [String]) ?? []).first == earlier,
                  "FR5-UI-10: opening the earlier row did not show \(earlier ?? "")")
        } else {
            print("[ShiftCalendarViewSelfTest] FR5-UI-10: today is the 1st, so the fold half is not exercised")
        }
        let times = ((agenda["agendaTimes"] as? [String]) ?? []).map { $0.replacingOccurrences(of: "\u{202F}", with: " ") }
        check(times.contains(appClock.replacingOccurrences(of: "\u{202F}", with: " ")),
              "FR5-UI-03: the Agenda's times \(times) do not include the app's \"\(appClock)\"")

        // Week: the stand-up is a whole line, its time whole; the long title
        // never pushes the review's time out of its chip.
        view.show(scale: .week)
        // Schedule-X picks its one-line chip from a resize observer, after
        // the chip first lays out.
        _ = waitFor(timeout: 8) {
            ((state(web)["timeChips"] as? [[String: Any]]) ?? []).contains {
                $0["id"] as? String == standUpID && $0["compact"] as? Bool == true
            }
        }
        drain(turns: 10)
        let week = state(web)
        let chips = (week["timeChips"] as? [[String: Any]]) ?? []
        guard let short = chips.first(where: { $0["id"] as? String == standUpID }),
              let long = chips.first(where: { $0["id"] as? String == reviewID }) else {
            check(false, "FR5-UI-01: the week view drew \(chips.count) time chips, not the two meetings")
            return
        }
        check((short["height"] as? Double ?? 0) >= 22 - 0.5,
              "FR5-UI-01: a 15-minute meeting is \(short["height"] ?? "?")px tall, under one line")
        check(short["compact"] as? Bool == true && short["timeCut"] as? Bool == false,
              "FR5-UI-01: the 15-minute chip's time is cut: \(short)")
        check(long["timeCut"] as? Bool == false && long["titleCut"] as? Bool == false,
              "FR5-UI-01: the 45-minute chip's title or time runs out of it: \(long)")
        // FR5-UI-03: the page's times are the app's.
        let shortTime = (short["time"] as? String ?? "").replacingOccurrences(of: "\u{202F}", with: " ")
        check(shortTime == appClock.replacingOccurrences(of: "\u{202F}", with: " ")
                || appClock.hasPrefix(shortTime),
              "FR5-UI-03: the chip says \"\(shortTime)\" where the app says \"\(appClock)\"")
        // FR5-UI-10: a period with a meeting names it in the legend.
        check((week["legendShown"] as? [String])?.last == ShiftCalendarPalette.meetingLegendID,
              "FR5-UI-10: with meetings on screen the legend shows \(week["legendShown"] ?? "nothing")")

        // FA-UI-04: the week in a 1100pt window, where the calendar's column
        // is about 836pt and a day about 57pt. The stand-up's time left its
        // title one letter ("P. 9:30"), and a long title broke a syllable a
        // line ("Quarte / rly / plannin / g").
        var frame = window.frame
        frame.size.width = Self.narrowColumnWidth
        window.setFrame(frame, display: true)
        controller.view.superview?.layoutSubtreeIfNeeded()
        // The page fits its chips again from a resize observer, which an
        // off-screen web view runs on its next rendering update - as it does
        // Schedule-X's own one-line chip above. So this waits for the refit,
        // and a page that never refits fails the checks below at the timeout.
        _ = waitFor(timeout: 8) {
            let chips = (state(web)["timeChips"] as? [[String: Any]]) ?? []
            return !chips.isEmpty && chips.allSatisfy {
                ($0["width"] as? Double ?? 999) < 80 && $0["timeCut"] as? Bool == false
            }
        }
        drain(turns: 10)
        let narrow = (state(web)["timeChips"] as? [[String: Any]]) ?? []
        guard let narrowShort = narrow.first(where: { $0["id"] as? String == standUpID }),
              let narrowLong = narrow.first(where: { $0["id"] as? String == reviewID }) else {
            check(false, "FA-UI-04: the narrow week drew \(narrow.count) time chips, not the two meetings")
            return
        }
        check((narrowShort["width"] as? Double ?? 999) < 80 && (narrowLong["width"] as? Double ?? 999) < 80,
              "fixture: at \(Int(Self.narrowColumnWidth))pt the chips are not narrow: \(narrowShort["width"] ?? "?"), "
                + "\(narrowLong["width"] ?? "?")")
        for chip in narrow {
            check(chip["titleBreaksWord"] as? Bool == false,
                  "FA-UI-04: a narrow chip's title breaks inside a word: \(chip)")
        }
        check(narrowLong["titleOneLine"] as? Bool == true && narrowLong["timeCut"] as? Bool == false,
              "FA-UI-04: the long title is not on one line with an ellipsis, or its time is cut: \(narrowLong)")
        check(narrowShort["timeHidden"] as? Bool == true || (narrowShort["titleWidth"] as? Double ?? 0) >= 20,
              "FA-UI-04: the stand-up's time leaves its title \(narrowShort["titleWidth"] ?? "?")px: \(narrowShort)")
    }

    /// FA-UI-04: the calendar's column in a 1100pt window with the sidebar
    /// out (1100, less the 264pt sidebar and its divider).
    static let narrowColumnWidth: CGFloat = 836

    private static func checkExceptions(store: ShiftStore, check: (Bool, String) -> Void) {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        let nextMonth = calendar.date(byAdding: .month, value: 1,
                                      to: calendar.date(from: calendar.dateComponents([.year, .month], from: today)) ?? today)
            ?? today
        let start = ShiftDateFormatting.components(from: calendar.date(byAdding: .day, value: 7, to: nextMonth) ?? nextMonth).0
        func day(_ offset: Int) -> String { ShiftScheduleDraft.adding(days: offset, to: start) ?? start }
        let ferns = seed(store, title: "Water the ferns", due: start, time: "09:00", rule: ShiftRecurrence(frequency: .daily))
        let live = { store.activeTasks.first { $0.id == ferns } }

        let (controller, window) = mount(store: store)
        defer { window.orderOut(nil) }
        let view = controller.debugCalendarView
        let web = view.debugWebView
        controller.view.isHidden = false
        controller.view.layoutSubtreeIfNeeded()
        guard waitFor(timeout: 30, until: { web.isReady && view.debugIsConfigured }) else {
            check(false, "the exceptions case's page never reported ready and configured")
            return
        }
        _ = call(web, "showDate", ["date": start])
        _ = waitFor(timeout: 5) { eventIn(web, id: "\(ferns)@\(day(1))", day: day(1)) }
        check(eventIn(web, id: ferns, day: start) && eventIn(web, id: "\(ferns)@\(day(1))", day: day(1)),
              "the fixture's live chip and its first projection should be on the page")
        check((state(web)["menuChips"] as? [String] ?? []).contains("\(ferns)@\(day(2))"),
              "a repeating task's projection should offer the occurrence menu")

        let fallback = HelmConfirm.responderForTests
        defer { HelmConfirm.responderForTests = fallback }

        // MARK: A projection, "Only this occurrence"

        var asked: HelmConfirm.Request?
        HelmConfirm.responderForTests = { request in
            asked = request
            return .confirm
        }
        monthDrag(web, eventID: "\(ferns)@\(day(1))", toDay: day(4))
        _ = waitFor(timeout: 5) { store.activeTasks.count == 2 }
        if let asked {
            check(asked.confirmTitle == TaskCalendarController.scopeOnlyThisTitle
                    && asked.extra?.title == TaskCalendarController.scopeFollowingTitle && asked.confirmIsDefault,
                  "the dialog offers Only this occurrence (the default) and This and following, got "
                  + "\(asked.confirmTitle) / \(asked.extra?.title ?? "no third button")")
            check(asked.body.contains(ShiftSeriesEdit.phrase(day(1), time: "09:00"))
                    && asked.body.contains(ShiftSeriesEdit.phrase(day(4), time: "09:00")),
                  "the dialog names the occurrence and where it goes, got \"\(asked.body)\"")
            let titles = HelmConfirm.makeContent(asked).debugButtonTitles
            check(titles.contains(TaskCalendarController.scopeOnlyThisTitle)
                    && titles.contains(TaskCalendarController.scopeFollowingTitle) && titles.contains("Cancel"),
                  "the drawn dialog carries all three buttons, got \(titles)")
        } else {
            check(false, "dragging a projection should ask which occurrences move")
        }
        let disk = ShiftStore()
        let diskLive = disk.activeTasks.first { $0.id == ferns }
        let oneOff = disk.activeTasks.first { $0.id != ferns }
        check(diskLive?.recurrence?.exceptionDates == [day(1)] && diskLive?.dueDate == start,
              "only this: the projection's date is skipped and the live instance stays, got "
              + "\(diskLive?.recurrence?.ruleText ?? "nil")")
        check(oneOff?.dueDate == day(4) && oneOff?.dueTime == "09:00" && oneOff?.recurrence == nil
                && oneOff?.seriesID == diskLive?.seriesID && oneOff?.seriesID != nil && oneOff?.occurrence == day(1),
              "only this: a one-off of the same series takes the new day, got "
              + "\(oneOff?.dueDate ?? "nil") \(oneOff?.dueTime ?? "nil") \(oneOff?.recurrence?.ruleText ?? "no rule")")
        _ = waitFor(timeout: 5) { (state(web)["skipped"] as? [String] ?? []).contains("\(ferns)@\(day(1)):skipped") }
        check((state(web)["skipped"] as? [String] ?? []).contains("\(ferns)@\(day(1)):skipped"),
              "the skipped date stays on the grid as a marker, got \(state(web)["skipped"] ?? "nothing")")
        if let oneOff {
            _ = waitFor(timeout: 3) { eventIn(web, id: oneOff.id, day: day(4)) }
            check(eventIn(web, id: oneOff.id, day: day(4)), "the one-off is a real chip on its new day")
        }
        let skippedTitle = js(web, "(() => { const el = document.querySelector('[data-event-id=\"\(ferns)@\(day(1)):skipped\"]');"
                              + " return el ? el.textContent : null })()") as? String ?? ""
        check(skippedTitle.contains("Skipped: Water the ferns"), "the marker says it is skipped, got \"\(skippedTitle)\"")

        // Undo puts both back: the date and the one-off.
        let undo = undoButton(in: controller.view)
        check(undo != nil, "a moved occurrence should offer Undo")
        undo?.performClick(nil)
        drain(turns: 10)
        let undone = ShiftStore()
        check(undone.activeTasks.map(\.id) == [ferns] && undone.activeTasks.first?.recurrence?.exceptionDates.isEmpty == true,
              "Undo should withdraw the one-off and un-skip the date, got \(undone.activeTasks.map(\.title)) "
              + "\(undone.activeTasks.first?.recurrence?.ruleText ?? "nil")")

        // MARK: The menu: Skip, and Restore from the marker

        var shown: NSMenu?
        controller.debugMenuPresenter = { shown = $0 }
        let rightClick = """
        const el = document.querySelector(`.sx__month-grid-event[data-event-id="${id}"]`);
        if (!el) return 'missing';
        const r = el.getBoundingClientRect();
        const event = new MouseEvent('contextmenu', {bubbles: true, cancelable: true, button: 2,
                                                     clientX: r.x + 6, clientY: r.y + 6});
        return el.dispatchEvent(event) ? 'not prevented' : 'prevented';
        """
        _ = waitFor(timeout: 5) { eventIn(web, id: "\(ferns)@\(day(2))", day: day(2)) }
        let prevented = asyncJS(web, rightClick, ["id": "\(ferns)@\(day(2))"]) as? String
        _ = waitFor(timeout: 3) { shown != nil }
        check(prevented == "prevented", "the page should take the right-click from WebKit's own menu, got \(prevented ?? "nil")")
        check(shown?.items.map(\.title) == ["Skip This Occurrence", "", "Open Task\u{2026}"],
              "a projection's menu offers Skip and Open, got \(shown?.items.map(\.title) ?? [])")
        shown?.performActionForItem(at: 0)
        _ = waitFor(timeout: 5) { live()?.recurrence?.exceptionDates.contains(day(2)) == true }
        check(ShiftStore().activeTasks.first { $0.id == ferns }?.recurrence?.exceptionDates == [day(2)],
              "Skip this occurrence writes the date to EXDATE")
        let marker = "\(ferns)@\(day(2)):skipped"
        _ = waitFor(timeout: 5) { (state(web)["skipped"] as? [String] ?? []).contains(marker) }
        check((state(web)["skipped"] as? [String] ?? []).contains(marker) && !eventIn(web, id: "\(ferns)@\(day(2))", day: day(2)),
              "the skipped projection becomes a marker")

        shown = nil
        _ = js(web, "document.querySelector('[data-event-id=\"\(marker)\"]').click()")
        _ = waitFor(timeout: 3) { shown != nil }
        check(shown?.items.first?.title == "Restore This Occurrence",
              "a click on a skipped date offers it back, got \(shown?.items.map(\.title) ?? [])")
        shown?.performActionForItem(at: 0)
        _ = waitFor(timeout: 5) { live()?.recurrence?.exceptionDates.isEmpty == true }
        check(ShiftStore().activeTasks.first { $0.id == ferns }?.recurrence?.exceptionDates.isEmpty == true,
              "Restore takes the date back out of EXDATE")
        _ = waitFor(timeout: 5) { eventIn(web, id: "\(ferns)@\(day(2))", day: day(2)) }
        check(eventIn(web, id: "\(ferns)@\(day(2))", day: day(2)), "the restored date is a projection again")
        controller.debugMenuPresenter = nil

        // MARK: A projection, "This and following"

        HelmConfirm.responderForTests = { _ in .extra }
        _ = waitFor(timeout: 5) { eventIn(web, id: "\(ferns)@\(day(5))", day: day(5)) }
        monthDrag(web, eventID: "\(ferns)@\(day(5))", toDay: day(6))
        _ = waitFor(timeout: 5) { store.activeTasks.count == 2 }
        let split = ShiftStore()
        let ended = split.activeTasks.first { $0.id == ferns }
        let series = split.activeTasks.first { $0.id != ferns }
        check(ended?.recurrence?.until == day(4) && ended?.dueDate == start,
              "this and following: the live rule ends the day before, got \(ended?.recurrence?.ruleText ?? "nil")")
        check(series?.dueDate == day(6) && series?.dueTime == "09:00" && series?.recurrence?.frequency == .daily
                && series?.recurrence?.until == nil && series?.seriesID != ended?.seriesID,
              "this and following: a new daily series starts on the drop, got "
              + "\(series?.dueDate ?? "nil") \(series?.recurrence?.ruleText ?? "no rule")")
        if let series {
            _ = waitFor(timeout: 5) { eventIn(web, id: "\(series.id)@\(day(7))", day: day(7)) }
            check(eventIn(web, id: series.id, day: day(6)) && eventIn(web, id: "\(series.id)@\(day(7))", day: day(7)),
                  "the new series draws its own chip and projections")
        }
        check(!eventIn(web, id: "\(ferns)@\(day(5))", day: day(5)), "the old series draws nothing on the 5th any more")

        _ = waitFor(timeout: 3) { web.debugPendingCallCount == 0 }
        check(web.debugPendingCallCount == 0, "\(web.debugPendingCallCount) exception bridge call(s) never got a reply")
    }

    private static func press(_ web: WKWebView, _ selector: String) {
        let script = """
        const el = document.querySelector(selector);
        if (!el) return 'missing';
        const r = el.getBoundingClientRect();
        const at = {bubbles: true, cancelable: true, clientX: r.x + r.width / 2, clientY: r.y + r.height / 2};
        el.dispatchEvent(new MouseEvent('mousedown', at));
        await new Promise(resolve => setTimeout(resolve, 220));
        el.dispatchEvent(new MouseEvent('mouseup', at));
        el.dispatchEvent(new MouseEvent('click', at));
        return 'ok';
        """
        _ = asyncJS(web, script, ["selector": selector])
    }

    /// The month grid's drag is HTML5 drag and drop: a mouse-down starts the
    /// core's drag timer (150ms), the plugin then listens for `dragover` on the
    /// day cells and `dragend` on the document. Synthesised in that order.
    private static func monthDrag(_ web: WKWebView, eventID: String, toDay day: String) {
        let script = """
        const el = document.querySelector(`.sx__month-grid-event[data-event-id="${eventID}"]`);
        const target = document.querySelector(`.sx__month-grid-day[data-date="${day}"]`);
        if (!el || !target) return 'missing';
        const r = el.getBoundingClientRect();
        el.dispatchEvent(new MouseEvent('mousedown', {bubbles: true, clientX: r.x + 4, clientY: r.y + 4}));
        await new Promise(resolve => setTimeout(resolve, 220));
        const t = target.getBoundingClientRect();
        target.dispatchEvent(new DragEvent('dragover', {bubbles: true, cancelable: true,
                                                        clientX: t.x + 10, clientY: t.y + 30}));
        document.dispatchEvent(new DragEvent('dragend', {bubbles: true}));
        document.dispatchEvent(new MouseEvent('mouseup', {bubbles: true}));
        return 'ok';
        """
        _ = asyncJS(web, script, ["eventID": eventID, "day": day])
    }

    /// The week view's time grid drag is mouse-driven: down on the event,
    /// move on the document, up on the document. 1680px per day here
    /// (`weekOptions.gridHeight`, FR5-UI-01), so an hour is 70px.
    private static func timeGridDrag(_ web: WKWebView, eventID: String, minutesLater: Int) {
        let script = """
        const el = document.querySelector(`.sx__time-grid-event[data-event-id="${eventID}"]`);
        if (!el) return 'missing';
        el.scrollIntoView();
        const r = el.getBoundingClientRect();
        const x = r.x + 4, y = r.y + 4, dy = minutes * 1680 / (24 * 60);
        el.dispatchEvent(new MouseEvent('mousedown', {bubbles: true, clientX: x, clientY: y}));
        await new Promise(resolve => setTimeout(resolve, 220));
        document.dispatchEvent(new MouseEvent('mousemove', {bubbles: true, clientX: x, clientY: y + dy}));
        await new Promise(resolve => setTimeout(resolve, 50));
        document.dispatchEvent(new MouseEvent('mouseup', {bubbles: true, clientX: x, clientY: y + dy}));
        return 'ok';
        """
        _ = asyncJS(web, script, ["eventID": eventID, "minutes": minutesLater])
    }

    /// A tray row dragged onto a month day, or onto a time slot in the week
    /// or day view (`minutes` after midnight). HTML5, as a pointer drives it:
    /// `dragstart` on the row, `dragover` and `drop` on the target, `dragend`
    /// on the row. Returns whether the drop target was drawn, and its label.
    private static func trayRowDrag(_ web: WKWebView, taskID: String, toDay day: String,
                                    minutes: Int?) -> [String: Any] {
        let script = """
        const row = document.querySelector(`.gl-tray-item[data-task-id="${taskID}"]`);
        const target = minutes === null
          ? document.querySelector(`.sx__month-grid-day[data-date="${day}"]`)
          : document.querySelector(`.sx__time-grid-day[data-time-grid-date="${day}"]`);
        if (!row || !target) return {missing: !row ? 'row' : 'target'};
        const t = target.getBoundingClientRect();
        const x = t.x + 10;
        const y = minutes === null ? t.y + 30 : t.y + (minutes + 5) / (24 * 60) * t.height;
        row.dispatchEvent(new DragEvent('dragstart', {bubbles: true}));
        target.dispatchEvent(new DragEvent('dragover', {bubbles: true, cancelable: true, clientX: x, clientY: y}));
        const shown = !document.getElementById('gl-drop').hidden;
        const label = document.getElementById('gl-drop-label').textContent;
        target.dispatchEvent(new DragEvent('drop', {bubbles: true, cancelable: true, clientX: x, clientY: y}));
        row.dispatchEvent(new DragEvent('dragend', {bubbles: true}));
        return {shown, label};
        """
        // `null` is how "a month day, no time" reaches the script.
        let minutesArgument: Any = minutes.map { $0 as Any } ?? NSNull()
        return asyncJS(web, script, ["taskID": taskID, "day": day, "minutes": minutesArgument]) as? [String: Any] ?? [:]
    }

    /// A month-grid chip dragged over `overDay` and then onto the tray: the
    /// plugin's own HTML5 drag, so the tray gets `dragover` and `drop` and the
    /// plugin its `dragend` after them, in the order WebKit sends them.
    private static func monthChipToTray(_ web: WKWebView, eventID: String, overDay: String) -> [String: Any] {
        let script = """
        const el = document.querySelector(`.sx__month-grid-event[data-event-id="${eventID}"]`);
        const day = document.querySelector(`.sx__month-grid-day[data-date="${overDay}"]`);
        const tray = document.getElementById('gl-tray');
        if (!el || !day) return {missing: !el ? 'chip' : 'day'};
        const r = el.getBoundingClientRect();
        el.dispatchEvent(new MouseEvent('mousedown', {bubbles: true, clientX: r.x + 4, clientY: r.y + 4}));
        await new Promise(resolve => setTimeout(resolve, 220));
        const d = day.getBoundingClientRect();
        day.dispatchEvent(new DragEvent('dragover', {bubbles: true, cancelable: true, clientX: d.x + 10, clientY: d.y + 30}));
        const t = tray.getBoundingClientRect();
        const at = {bubbles: true, cancelable: true, clientX: t.x + t.width / 2, clientY: t.y + t.height / 2};
        tray.dispatchEvent(new DragEvent('dragover', at));
        const highlighted = tray.classList.contains('is-drop-target');
        tray.dispatchEvent(new DragEvent('drop', at));
        document.dispatchEvent(new DragEvent('dragend', {bubbles: true}));
        document.dispatchEvent(new MouseEvent('mouseup', {bubbles: true}));
        return {highlighted};
        """
        return asyncJS(web, script, ["eventID": eventID, "overDay": overDay]) as? [String: Any] ?? [:]
    }

    /// A time grid chip dragged onto the tray: the plugin's mouse-driven
    /// drag, down on the chip and move and up on the document, with the
    /// button held through the move.
    private static func timeGridChipToTray(_ web: WKWebView, eventID: String) -> [String: Any] {
        let script = """
        const el = document.querySelector(`.sx__time-grid-event[data-event-id="${eventID}"]`);
        const tray = document.getElementById('gl-tray');
        if (!el) return {missing: 'chip'};
        el.scrollIntoView();
        const r = el.getBoundingClientRect();
        const t = tray.getBoundingClientRect();
        const x = t.x + t.width / 2, y = t.y + t.height / 2;
        el.dispatchEvent(new MouseEvent('mousedown', {bubbles: true, buttons: 1, clientX: r.x + 4, clientY: r.y + 4}));
        await new Promise(resolve => setTimeout(resolve, 220));
        document.dispatchEvent(new MouseEvent('mousemove', {bubbles: true, buttons: 1, clientX: x, clientY: y}));
        await new Promise(resolve => setTimeout(resolve, 50));
        const highlighted = tray.classList.contains('is-drop-target');
        document.dispatchEvent(new MouseEvent('mouseup', {bubbles: true, clientX: x, clientY: y}));
        return {highlighted};
        """
        return asyncJS(web, script, ["eventID": eventID]) as? [String: Any] ?? [:]
    }

    private static func eventIn(_ web: WKWebView, id: String, day: String) -> Bool {
        let script = "!!document.querySelector('.sx__month-grid-day[data-date=\"\(day)\"] [data-event-id=\"\(id)\"]')"
        return js(web, script) as? Bool == true
    }

    private static func cssVariable(_ web: WKWebView, _ name: String) -> String? {
        let value = js(web, "getComputedStyle(document.querySelector('.sx__calendar-wrapper'))"
                       + ".getPropertyValue('\(name)').trim()") as? String
        return value?.uppercased()
    }

    /// The page's own `state()` reply - read from the DOM, not the model.
    private static func state(_ web: ShiftCalendarWebView) -> [String: Any] {
        call(web, "state", [:]) ?? [:]
    }

    @discardableResult
    private static func call(_ web: ShiftCalendarWebView, _ name: String, _ payload: [String: Any]) -> [String: Any]? {
        var reply: [String: Any]?
        var done = false
        web.call(name, payload: payload) { result in
            if case .success(let body) = result { reply = body }
            done = true
        }
        _ = waitFor(timeout: 5) { done }
        return reply
    }

    private static func js(_ web: WKWebView, _ script: String) -> Any? {
        var value: Any?
        var done = false
        web.evaluateJavaScript(script) { result, _ in
            value = result
            done = true
        }
        _ = waitFor(timeout: 5) { done }
        return value
    }

    private static func asyncJS(_ web: WKWebView, _ body: String, _ arguments: [String: Any]) -> Any? {
        var value: Any?
        var done = false
        web.callAsyncJavaScript(body, arguments: arguments, in: nil, in: .page) { result in
            if case .success(let v) = result { value = v }
            done = true
        }
        _ = waitFor(timeout: 5) { done }
        return value
    }

    // MARK: Harness

    @discardableResult
    private static func seed(_ store: ShiftStore, title: String, due: String?, time: String?,
                             rule: ShiftRecurrence?, priority: ShiftPriority = .normal) -> String {
        var task = ShiftTask.fresh()
        task.title = title
        task.priority = priority
        task.dueDate = due
        task.dueTime = time
        task.recurrence = rule
        store.addTask(task)
        return task.id
    }

    /// Mounted hidden, the way the shell mounts a lazy page before it shows
    /// it, so the suite can see the page wait to load.
    private static func mount(store: ShiftStore) -> (TaskCalendarController, NSWindow) {
        let controller = TaskCalendarController(store: store)
        let window = OffScreenProbe.window(width: 1300, height: 950, styleMask: [.titled, .resizable])
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 1300, height: 950))
        window.contentView = container
        controller.view.isHidden = true
        controller.view.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(controller.view)
        NSLayoutConstraint.activate([
            controller.view.topAnchor.constraint(equalTo: container.topAnchor),
            controller.view.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            controller.view.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            controller.view.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
        window.orderFront(nil)
        controller.viewWillAppear()
        drain()
        controller.render()
        container.layoutSubtreeIfNeeded()
        return (controller, window)
    }

    /// `reloadAllAsync` renders on completion, so the queue is drained
    /// before anything reads the page.
    private static func drain(turns: Int = 40) {
        for _ in 0..<turns {
            RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.01))
        }
    }

    private static func waitFor(timeout: TimeInterval, until condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.02))
        }
        return condition()
    }

    private static func withScratchStore(_ body: (ShiftStore) -> Void) {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("shift-calendar-view-selftest-\(UUID().uuidString)", isDirectory: true)
        setenv("FM_SHIFT_DIR", root.path, 1)
        defer {
            unsetenv("FM_SHIFT_DIR")
            try? FileManager.default.removeItem(at: root)
        }
        body(ShiftStore())
    }

    private static func report(_ failures: [String]) -> Bool {
        if failures.isEmpty {
            print("[ShiftCalendarViewSelfTest] all checks passed")
            return true
        }
        print("[ShiftCalendarViewSelfTest] \(failures.count) failure(s):")
        for f in failures { print("  - \(f)") }
        return false
    }
}

#endif
