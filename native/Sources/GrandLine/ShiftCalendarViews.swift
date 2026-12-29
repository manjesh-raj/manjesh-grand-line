// Grand Line - native macOS app.
//
// The Calendar - Tasks' Calendar view (`TaskCalendarController`, embedded in
// the Tasks page), with the Calendar sidebar row and the toolbar's calendar
// button as its doors. The Tasks page's filters apply to it, and it colours
// chips by priority or by project.
//
// **It is a Schedule-X calendar in a web view** (the captain's choice, after
// the open-source calendar options review): month, week, day and agenda
// views, today's highlight, a now-line, and dragging a task or a follow-up to
// a new day or time. The bundle is vendored and offline
// (`Vendor/ScheduleX/README.md`); this file decides what goes into it and
// what comes back out.
//
// Three rules carry over from the hand-drawn grid this replaced
// (`docs/history/34-recurrence-and-calendar.md`), and all three are enforced
// here on the native side, where a self-test can see them without a page:
//
//   - **A projected occurrence is not a task.** Only one instance of a
//     recurring task exists in `active.yaml` at a time
//     (`ShiftStore.nextOccurrence`'s header says why); later dates are a
//     projection of the rule. The page draws them faint and marked. They
//     carry no check: only a real, open record is `completable`. A drop of
//     one names its slot, and like a drop of the live instance it asks
//     whether it moves only this occurrence or the series from here on
//     (`ShiftSeriesEdit`, tasks-calendar plan PR 6). A date the rule skips
//     is drawn too, faint and marked "Skipped", and its menu offers it back.
//   - **A completed task is shown and cannot be moved.** `updateTask` only
//     touches `active.yaml`, so a dropped completed task would save nothing.
//   - **What is on screen is stated** (GL-14). The caption above the calendar
//     counts the tasks in the visible period, and the open work the grid
//     cannot show: undated tasks, which the Unscheduled tray beside the card
//     lists, and overdue ones, which it pins. An empty grid with open tasks
//     behind it never reads as "nothing scheduled".
//
// A drop is a request. The page posts `move`, `TaskCalendarController.rescheduleTask`
// applies `ShiftCalendarReschedule` and writes through the store, and the
// events are pushed back - so a drop the store refuses snaps back to where it
// was, and Undo restores the date the controller already held (GL-33). A
// check is the same shape: the page posts `complete`, and
// `TaskCalendarController.completeTask` finishes the record through the store.

import AppKit

// MARK: - The model

/// The four views the calendar offers, by Schedule-X's own view names.
/// Agenda is Schedule-X's open-source list view: a month of records, day by
/// day.
enum ShiftCalendarScale: String, CaseIterable {
    case month = "month-grid"
    case week
    case day
    case agenda = "list"

    /// R5-UX-04: the Calendar's own tabs in the window toolbar, in the order
    /// the card's pills draw them.
    static let toolbarOrder: [ShiftCalendarScale] = [.day, .week, .month, .agenda]

    /// Also the Calendar's tab names in the window toolbar (`toolbarOrder`).
    var title: String {
        switch self {
        case .month: return "Month"
        case .week: return "Week"
        case .day: return "Day"
        case .agenda: return "Agenda"
        }
    }

    init?(title: String) {
        guard let match = Self.allCases.first(where: { $0.title == title }) else { return nil }
        self = match
    }
}

/// One task's or follow-up's appearance on one day.
///
/// A value rather than a view so the placement rules are assertable without a
/// window - which is what lets the recurrence projection be covered by the
/// blocking CI lane rather than only by the windowed one.
struct ShiftCalendarEntry: Equatable {
    /// The two Shift records that carry a date. A follow-up is its own type
    /// with its own `followUpAt`, so it opens its own editor and a drop
    /// writes its own date.
    enum Kind: String {
        case task
        case followUp
    }

    /// The record's id: a task's, or a follow-up's when `kind` says so.
    var taskID: String
    var title: String
    var day: String          // "YYYY-MM-DD"
    var time: String?        // "HH:MM", nil for an all-day task
    var projectID: String?
    var priority: ShiftPriority
    /// `true` for a date the recurrence rule produces but no task record
    /// exists for yet - see this file's header.
    var isProjected: Bool
    var isCompleted: Bool
    /// A cancelled task is still drawn (it is on the board too) but, like a
    /// completed one, it is not something a drag should reschedule.
    var isCancelled: Bool = false
    var kind: Kind = .task
    /// A date the rule skips (`EXDATE`), drawn so it can be offered back.
    var isSkipped: Bool = false
    /// The record repeats. Its open chips, its projections and its skipped
    /// dates carry a menu (Skip, or Restore).
    var repeats: Bool = false
    /// FA-UX-07: the task's estimate, which a timed entry is drawn as long as.
    var estimateMinutes: Int? = nil

    /// How many minutes a timed entry blocks out: its estimate, or the half
    /// hour a timed task has always been drawn as.
    var blockMinutes: Int { estimateMinutes ?? ShiftCalendarPayload.timedBlockMinutes }

    /// Whether a drag may move this entry: an open record, or a projection
    /// of one. A projection's drop is a request about one occurrence of the
    /// live record, which `TaskCalendarController.moveOccurrence` asks about.
    var isMovable: Bool { !isCompleted && !isCancelled && !isSkipped }

    /// Whether the chip offers a menu for its occurrence.
    var offersMenu: Bool { kind == .task && repeats && !isCompleted && !isCancelled }

    /// Whether the page draws a check on this entry (the captain's decision
    /// 4A). Only a real, open record: a projection has no record to finish
    /// until the live instance before it is done, and a finished or cancelled
    /// one has nothing left to finish. The same rule as `isMovable`, kept
    /// separate because it answers a different question and the two are free
    /// to diverge.
    var isCompletable: Bool { !isProjected && !isCompleted && !isCancelled && !isSkipped }
}

/// What lands on which day. Pure; no AppKit.
enum ShiftCalendarModel {

    /// Every entry falling inside `[from, through]`, sorted by time then
    /// title so two runs of the same data produce the same calendar.
    ///
    /// A task contributes its own due date when that date is in range, and -
    /// if it carries a rule - every occurrence the rule produces in range
    /// after its slot, and every date the rule skips there. The rule walks
    /// from the instance's slot (`ShiftTask.ruleAnchor`), not its due date,
    /// so an occurrence moved "only this" leaves the projections where they
    /// were.
    ///
    /// `perTaskLimit` bounds a daily rule across a long window (GL-35).
    static func entries(tasks: [ShiftTask], from: Date, through: Date,
                        calendar: Calendar = .current,
                        perTaskLimit: Int = 200) -> [ShiftCalendarEntry] {
        var out: [ShiftCalendarEntry] = []
        for task in tasks {
            guard let dueDate = task.dueDate else { continue }
            guard let anchor = ShiftDateFormatting.dateTime(from: dueDate, time: task.dueTime) else { continue }

            if anchor >= calendar.startOfDay(for: from) && anchor <= through {
                out.append(entry(for: task, day: dueDate, time: task.dueTime, projected: false))
            }
            guard let rule = task.recurrence, let slot = task.ruleAnchor else { continue }
            // A completed task's rule has already been advanced by
            // `ShiftStore.nextOccurrence` into a real successor record, so
            // projecting it again would double every repeated task on the
            // calendar for as long as the completed one stays in the Done
            // window.
            guard task.status != .completed, task.status != .cancelled else { continue }
            let start = max(from, slot.addingTimeInterval(1))
            let projected = rule.occurrences(anchor: slot, from: start, through: through, calendar: calendar,
                                             limit: perTaskLimit)
            for date in projected {
                let (day, time) = ShiftDateFormatting.components(from: date)
                out.append(entry(for: task, day: day, time: task.dueTime == nil ? nil : time, projected: true))
            }
            // The skipped dates: the same walk without `EXDATE`, kept where
            // it lands on one. A hand-written date the rule never produces
            // draws nothing.
            guard !rule.exceptionDates.isEmpty else { continue }
            var unskipped = rule
            unskipped.exceptionDates = []
            for date in unskipped.occurrences(anchor: slot, from: start, through: through, calendar: calendar,
                                              limit: perTaskLimit) {
                let day = ShiftDateFormatting.components(from: date).dateStr
                guard rule.exceptionDates.contains(day) else { continue }
                // All day, whatever the rule's time: a skipped date holds no
                // time, and in a narrow month cell a time would leave no room
                // for the word "Skipped".
                var skipped = entry(for: task, day: day, time: nil, projected: false)
                skipped.isSkipped = true
                skipped.title = "Skipped: \(task.title)"
                out.append(skipped)
            }
        }
        return out.sorted(by: inDayOrder)
    }

    /// Every pending follow-up whose date falls inside `[from, through]`. A
    /// follow-up marked done has been dealt with, and like a completed task's
    /// later dates it is not something still to come.
    static func entries(followUps: [ShiftFollowUp], from: Date, through: Date,
                        calendar: Calendar = .current) -> [ShiftCalendarEntry] {
        followUps.compactMap { item in
            guard item.status == .pending, let day = item.followUpAt,
                  let at = ShiftDateFormatting.dateTime(from: day, time: item.followUpTime),
                  at >= calendar.startOfDay(for: from), at <= through else { return nil }
            return ShiftCalendarEntry(taskID: item.id, title: item.title, day: day, time: item.followUpTime,
                                      projectID: item.projectID, priority: item.priority,
                                      isProjected: false, isCompleted: false, kind: .followUp)
        }
    }

    /// Tasks and follow-ups together, in the one order `entries(tasks:)`
    /// sorts by.
    static func entries(tasks: [ShiftTask], followUps: [ShiftFollowUp], from: Date, through: Date,
                        calendar: Calendar = .current) -> [ShiftCalendarEntry] {
        (entries(tasks: tasks, from: from, through: through, calendar: calendar)
            + entries(followUps: followUps, from: from, through: through, calendar: calendar))
            .sorted(by: inDayOrder)
    }

    /// By day; an all-day record above a timed one, because it is the day's
    /// heading rather than an event inside it; then by time and title.
    static func inDayOrder(_ lhs: ShiftCalendarEntry, _ rhs: ShiftCalendarEntry) -> Bool {
        if lhs.day != rhs.day { return lhs.day < rhs.day }
        switch (lhs.time, rhs.time) {
        case let (l?, r?) where l != r: return l < r
        case (nil, .some): return true
        case (.some, nil): return false
        default: return lhs.title < rhs.title
        }
    }

    private static func entry(for task: ShiftTask, day: String, time: String?,
                              projected: Bool) -> ShiftCalendarEntry {
        ShiftCalendarEntry(taskID: task.id, title: task.title, day: day, time: time,
                           projectID: task.projectID, priority: task.priority,
                           isProjected: projected,
                           isCompleted: task.status == .completed,
                           isCancelled: task.status == .cancelled,
                           repeats: task.recurrence != nil,
                           estimateMinutes: task.estimateMinutes)
    }

    /// The month grid's own date range around `anchor`: whole weeks covering
    /// its month, six rows. Used for the events pushed before the page has
    /// reported its first real range, which is the same period it opens on.
    static func range(for anchor: Date, scale: ShiftCalendarScale,
                      calendar: Calendar = .current) -> (start: Date, days: Int) {
        let startOfDay = calendar.startOfDay(for: anchor)
        switch scale {
        case .day:
            return (startOfDay, 1)
        case .week:
            return (weekStart(of: startOfDay, calendar: calendar), 7)
        case .month, .agenda:
            let components = calendar.dateComponents([.year, .month], from: startOfDay)
            let firstOfMonth = calendar.date(from: components) ?? startOfDay
            return (weekStart(of: firstOfMonth, calendar: calendar), 42)
        }
    }

    static func weekStart(of date: Date, calendar: Calendar = .current) -> Date {
        let weekday = calendar.component(.weekday, from: date)
        var back = weekday - calendar.firstWeekday
        if back < 0 { back += 7 }
        return calendar.date(byAdding: .day, value: -back, to: calendar.startOfDay(for: date)) ?? date
    }
}

// MARK: - The Unscheduled tray

/// One row of the Unscheduled tray: an open task with no date, or an
/// overdue task or follow-up pinned above them.
struct ShiftCalendarTrayItem: Equatable {
    var id: String
    var kind: ShiftCalendarEntry.Kind
    var title: String
    var priority: ShiftPriority
    var projectID: String?
    /// The day an overdue record was due, and how many days ago that was.
    /// `nil` and 0 for an undated task.
    var dueDay: String?
    var daysOverdue: Int = 0
}

/// Everything the calendar's grid cannot show by itself (GL-14): the open
/// tasks that have no date, and the overdue work whose own day is usually off
/// screen. Overdue records are also drawn on their own day; the tray pins
/// them so they are never only in a month nobody is looking at.
struct ShiftCalendarTray: Equatable {
    /// The undated tasks of one project, or of none.
    struct Group: Equatable {
        /// `nil` for the "No project" group.
        var projectID: String?
        var title: String
        var items: [ShiftCalendarTrayItem]
    }

    var overdue: [ShiftCalendarTrayItem] = []
    var groups: [Group] = []
    /// Every open task, dated or not.
    var openTasks = 0
    /// Open tasks and pending follow-ups that carry a date.
    var datedRecords = 0

    var unscheduledCount: Int { groups.reduce(0) { $0 + $1.items.count } }

    /// Open work exists and none of it has a date: the first-run state the
    /// captain reported, where the calendar used to read as if there was no
    /// work at all.
    var isUndatedOnly: Bool { datedRecords == 0 && unscheduledCount > 0 }

    static let noProjectTitle = "No project"
}

extension ShiftCalendarModel {

    /// The tray for `tasks` and `followUps` on `today` (`YYYY-MM-DD`).
    ///
    /// Undated open tasks are grouped by project in the store's own project
    /// order, with "No project" last, and sorted by priority then title
    /// inside a group. Overdue records come first, oldest first. A follow-up
    /// with no date is not a task and is not listed; one that is overdue is.
    static func tray(tasks: [ShiftTask], followUps: [ShiftFollowUp], projects: [ShiftProject],
                     today: String, calendar: Calendar = .current) -> ShiftCalendarTray {
        var tray = ShiftCalendarTray()
        var undated: [String?: [ShiftCalendarTrayItem]] = [:]
        let todayDate = ShiftDateFormatting.date(from: today)
        func daysBefore(_ day: String) -> Int {
            guard let todayDate, let due = ShiftDateFormatting.date(from: day) else { return 0 }
            return max(calendar.dateComponents([.day], from: calendar.startOfDay(for: due),
                                               to: calendar.startOfDay(for: todayDate)).day ?? 0, 0)
        }

        for task in tasks where task.status != .completed && task.status != .cancelled {
            tray.openTasks += 1
            let item = ShiftCalendarTrayItem(id: task.id, kind: .task, title: task.title,
                                             priority: task.priority, projectID: task.projectID)
            guard let due = task.dueDate, !due.isEmpty else {
                let key = (task.projectID?.isEmpty ?? true) ? nil : task.projectID
                undated[key, default: []].append(item)
                continue
            }
            tray.datedRecords += 1
            if due < today {
                var overdue = item
                overdue.dueDay = due
                overdue.daysOverdue = daysBefore(due)
                tray.overdue.append(overdue)
            }
        }
        for item in followUps where item.status == .pending {
            guard let due = item.followUpAt, !due.isEmpty else { continue }
            tray.datedRecords += 1
            guard due < today else { continue }
            tray.overdue.append(ShiftCalendarTrayItem(id: item.id, kind: .followUp, title: item.title,
                                                      priority: item.priority, projectID: item.projectID,
                                                      dueDay: due, daysOverdue: daysBefore(due)))
        }

        tray.overdue.sort { ($0.dueDay ?? "", $0.title) < ($1.dueDay ?? "", $1.title) }
        let rank: [ShiftPriority: Int] = [.high: 0, .normal: 1, .low: 2]
        func ordered(_ items: [ShiftCalendarTrayItem]) -> [ShiftCalendarTrayItem] {
            items.sorted { (rank[$0.priority] ?? 1, $0.title) < (rank[$1.priority] ?? 1, $1.title) }
        }
        for project in projects {
            guard let items = undated.removeValue(forKey: project.id) else { continue }
            tray.groups.append(.init(projectID: project.id, title: project.name, items: ordered(items)))
        }
        let noProject = undated.removeValue(forKey: nil)
        // A project id with no project record (deleted, or not yet synced):
        // still grouped, under its id rather than a name nobody chose.
        for key in undated.keys.compactMap({ $0 }).sorted() {
            tray.groups.append(.init(projectID: key, title: key, items: ordered(undated[key] ?? [])))
        }
        if let noProject {
            tray.groups.append(.init(projectID: nil, title: ShiftCalendarTray.noProjectTitle,
                                     items: ordered(noProject)))
        }
        return tray
    }

    /// The `completed/<YYYY-MM>.yaml` files the period `[from, through]`
    /// needs: every month it touches, and one either side. A task is filed by
    /// the month it was finished in, not the month it was due, so a task due
    /// on the 30th and finished on the 2nd lives in the next month's file.
    static func completedMonths(from: Date, through: Date, calendar: Calendar = .current) -> [String] {
        guard let first = calendar.date(byAdding: .month, value: -1, to: from),
              let last = calendar.date(byAdding: .month, value: 1, to: through) else { return [] }
        var months: [String] = []
        var cursor = calendar.date(from: calendar.dateComponents([.year, .month], from: first)) ?? first
        while cursor <= last, months.count < 24 {
            let parts = calendar.dateComponents([.year, .month], from: cursor)
            months.append(String(format: "%04d-%02d", parts.year ?? 0, parts.month ?? 0))
            guard let next = calendar.date(byAdding: .month, value: 1, to: cursor) else { break }
            cursor = next
        }
        return months
    }

    /// How the caption names the visible period: "this month" for the month
    /// grid and the agenda (which covers the same month), "this week", and
    /// "today" or "on this day" for the day view.
    static func periodPhrase(scale: ShiftCalendarScale, visibleStart: String?, today: String) -> String {
        switch scale {
        case .month, .agenda: return "this month"
        case .week: return "this week"
        case .day: return visibleStart == nil || visibleStart == today ? "today" : "on this day"
        }
    }
}

// MARK: - What crosses the bridge

/// The page's wire shapes. Pure functions from the store's values to JSON-ready
/// dictionaries, so the rules about what can move and how a task is drawn are
/// tested without WebKit.
enum ShiftCalendarPayload {

    /// One Schedule-X event for one entry.
    ///
    /// The id is the task's own for a real record, and the task id plus the
    /// day for a projection, so the many projections of one rule stay distinct
    /// while every one of them still opens the same task (`taskID`). A
    /// skipped date's id says so, so it never collides with the projection
    /// it replaced. A follow-up's carries a prefix, because a follow-up and a
    /// task are two stores whose ids nothing keeps apart.
    ///
    /// `slot` is the day of a projection or a skipped date: the occurrence a
    /// drop or a menu acts on. The live instance has none, because the native
    /// side knows which slot it fills.
    ///
    /// A timed task is drawn as a block as long as its estimate (FA-UX-07),
    /// or half an hour without one. It ends at 23:59 at the latest: a block
    /// that crossed midnight would become a two-day event in the week view's
    /// all-day row.
    static func event(for entry: ShiftCalendarEntry, colouring: ShiftCalendarColouring = .priority) -> [String: Any] {
        let start: String
        let end: String
        if let time = entry.time, let minutes = minutes(of: time) {
            start = "\(entry.day) \(time)"
            end = "\(entry.day) \(clock(min(minutes + entry.blockMinutes, 23 * 60 + 59)))"
        } else {
            start = entry.day
            end = entry.day
        }
        let id: String
        switch entry.kind {
        case .task where entry.isSkipped: id = "\(entry.taskID)@\(entry.day):skipped"
        case .task: id = entry.isProjected ? "\(entry.taskID)@\(entry.day)" : entry.taskID
        case .followUp: id = "followup:\(entry.taskID)"
        }
        var event: [String: Any] = [
            "id": id,
            "taskID": entry.taskID,
            "kind": entry.kind.rawValue,
            "title": entry.title,
            "start": start,
            "end": end,
            "allDay": entry.time == nil,
            "calendarId": ShiftCalendarPalette.calendarID(for: entry, colouring: colouring),
            "projected": entry.isProjected,
            "completed": entry.isCompleted,
            "skipped": entry.isSkipped,
            "movable": entry.isMovable,
            "completable": entry.isCompletable,
            "menu": entry.offersMenu,
        ]
        if entry.isProjected || entry.isSkipped { event["slot"] = entry.day }
        return event
    }

    static let timedBlockMinutes = 30

    /// F-01: one of the Mac's meetings, read-only: never movable, never
    /// completable, and drawn striped (`gl-meeting`).
    static func meeting(_ meeting: MacMeeting) -> [String: Any] {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = meeting.isAllDay ? "yyyy-MM-dd" : "yyyy-MM-dd HH:mm"
        let end = meeting.isAllDay ? meeting.end.addingTimeInterval(-1) : meeting.end
        return [
            "id": "meeting:\(meeting.id)",
            "taskID": meeting.id,
            "kind": "meeting",
            "title": meeting.title,
            "start": f.string(from: meeting.start),
            "end": f.string(from: max(meeting.start, end)),
            "allDay": meeting.isAllDay,
            "calendarId": MacCalendarRules.calendarID(for: meeting),
            "projected": false,
            "completed": false,
            "skipped": false,
            "movable": false,
            "completable": false,
            "menu": false,
            "meeting": true,
        ]
    }

    /// The Unscheduled tray, for `setTray`.
    ///
    /// Every word the page shows is decided here, where a self-test can read
    /// it without a page. Colours are resolved per theme (the row's edge is
    /// its category's, the group's dot its project's), so the page is sent a
    /// fresh tray on a theme change, which is a repaint of the tray it already
    /// holds (GL-24).
    static func tray(_ tray: ShiftCalendarTray, projectNames: [String: String],
                     theme: HelmTheme, collapsed: Bool,
                     colouring: ShiftCalendarColouring = .priority,
                     projects: [ShiftProject] = []) -> [String: Any] {
        func edge(_ item: ShiftCalendarTrayItem) -> String {
            let entry = ShiftCalendarEntry(taskID: item.id, title: item.title, day: "", time: nil,
                                           projectID: item.projectID, priority: item.priority,
                                           isProjected: false, isCompleted: false, kind: item.kind)
            return ShiftCalendarPalette.colours(for: entry, colouring: colouring, theme: theme,
                                                projects: projects)["main"] ?? ""
        }
        func row(_ item: ShiftCalendarTrayItem) -> [String: Any] {
            let meta: String
            if item.dueDay != nil {
                let late = item.daysOverdue == 1 ? "Overdue 1 day" : "Overdue \(item.daysOverdue) days"
                let what = item.kind == .followUp ? "Follow-up"
                    : item.projectID.flatMap { projectNames[$0] ?? $0 } ?? ShiftCalendarTray.noProjectTitle
                meta = "\(late) · \(what)"
            } else {
                meta = ShiftCalendarCategory(priority: item.priority).title
            }
            return ["taskID": item.id, "kind": item.kind.rawValue, "title": item.title,
                    "edge": edge(item), "meta": meta, "overdue": item.dueDay != nil]
        }
        let groups: [[String: Any]] = tray.groups.map { group in
            [
                "title": group.title,
                "count": group.items.count,
                // No project is the neutral field's dot, not page ink
                // (AGENTS.md's `.neutral` rule); the page draws it faint.
                "dot": group.projectID.map {
                    "#" + ShiftProjectPalette.hex(forProjectID: $0, in: projects, theme: theme)
                } ?? "",
                "items": group.items.map(row),
            ]
        }
        // No `empty` key, ever. The page still draws a centred "Nothing has a
        // date yet" card over a dimmed grid when one arrives, and the captain
        // asked for it gone: it covered the grid and repeated the header
        // line, the toolbar's New task and the tray's own hint, with no way
        // to close it. The tray's hint is the first-run guidance now.
        return [
            "count": tray.unscheduledCount,
            "overdue": tray.overdue.map(row),
            "overdueTitle": "Overdue · \(tray.overdue.count)",
            "groups": groups,
            "collapsed": collapsed,
            "hint": trayHint,
            "dropHint": trayDropHint,
            "nothing": tray.unscheduledCount + tray.overdue.count == 0 ? trayAllDated : "",
        ]
    }

    static let trayHint = "No date yet. Drag a row onto a day, or onto a time in Week and Day."
    /// The tray's footer: the other direction of the same drag.
    static let trayDropHint = "Drop a chip here to clear its date."
    static let trayAllDated = "Every open task has a date."

    /// Schedule-X accepts a locale only in `ll-RR` form and throws on
    /// anything else ("en", "zh-Hans-CN"), so the captain's locale is reduced
    /// to that shape, and falls back to `en-US` when it has no region.
    static func scheduleXLocale(_ locale: Locale) -> String {
        guard let language = locale.language.languageCode?.identifier,
              let region = locale.region?.identifier,
              language.count == 2, region.count == 2,
              language.allSatisfy(\.isLowercase), region.allSatisfy(\.isUppercase) else { return "en-US" }
        return "\(language)-\(region)"
    }

    /// Schedule-X numbers weekdays Monday = 1 ... Sunday = 7; `Calendar`
    /// numbers them Sunday = 1 ... Saturday = 7.
    static func scheduleXFirstDayOfWeek(_ calendar: Calendar) -> Int {
        calendar.firstWeekday == 1 ? 7 : calendar.firstWeekday - 1
    }

    /// The first call the page gets, once it reports ready.
    static func configuration(theme: HelmTheme, scale: ShiftCalendarScale,
                              colouring: ShiftCalendarColouring = .priority, projects: [ShiftProject] = [],
                              calendar: Calendar = .current, locale: Locale = .current,
                              timeZone: TimeZone = .current) -> [String: Any] {
        [
            "timeZone": timeZone.identifier,
            "locale": scheduleXLocale(locale),
            // FR5-UI-03: Schedule-X's Agenda goes 24-hour for any locale but
            // en-US, whatever the Mac says; the page writes its times in the
            // user's own clock instead.
            "hour12": !ShiftDateFormatting.uses24HourClock,
            "firstDayOfWeek": scheduleXFirstDayOfWeek(calendar),
            "view": scale.rawValue,
            "dark": theme.mode == .dark,
            "theme": ShiftCalendarPalette.themePayload(for: theme, colouring: colouring, projects: projects),
            "calendars": ShiftCalendarPalette.calendars(for: theme, colouring: colouring, projects: projects),
        ]
    }

    static func minutes(of hhmm: String) -> Int? {
        let parts = hhmm.split(separator: ":")
        guard parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1]),
              (0..<24).contains(h), (0..<60).contains(m) else { return nil }
        return h * 60 + m
    }

    private static func clock(_ minutes: Int) -> String {
        String(format: "%02d:%02d", minutes / 60, minutes % 60)
    }
}

// MARK: - What each colour means

/// The calendar's colour categories, one per kind of record, and the legend
/// under the grid that names them.
///
/// A task is coloured by its priority and a follow-up by being one. Both are
/// real fields every record has, which is why priority is the default rather
/// than project: most tasks carry no project, and a calendar where nearly
/// every chip is the one no-project grey says nothing. Colouring by project
/// is the Tasks page's toggle (`ShiftCalendarColouring`). The mapping is
/// fixed, so a colour means the same thing in every month and every theme.
enum ShiftCalendarCategory: String, CaseIterable {
    case high = "kind-high"
    case normal = "kind-normal"
    case low = "kind-low"
    case followUp = "kind-followup"

    init(entry: ShiftCalendarEntry) {
        guard entry.kind == .task else { self = .followUp; return }
        self.init(priority: entry.priority)
    }

    init(priority: ShiftPriority) {
        switch priority {
        case .high: self = .high
        case .normal: self = .normal
        case .low: self = .low
        }
    }

    /// The legend's words.
    var title: String {
        switch self {
        case .high: return "High priority"
        case .normal: return "Normal priority"
        case .low: return "Low priority"
        case .followUp: return "Follow-up"
        }
    }

    /// A semantic hue, resolved per theme, so every palette supplies its own:
    /// the theme's red for urgent, its green for low, its amber for a
    /// follow-up, which is a thing to check on, and its violet for the
    /// commonest case, which must not read as a warning.
    var tint: HelmTint {
        switch self {
        case .high: return .critical
        case .normal: return .violet
        case .low: return .good
        case .followUp: return .warn
        }
    }
}

/// What a task chip's colour says (tasks-calendar plan PR 4). Priority is
/// the default, because every task has one. Project is the toggle for
/// planning a release, and a task with no project then takes the neutral
/// field fill rather than near-black page ink (AGENTS.md's `.neutral` rule).
/// A follow-up is amber either way, so it reads as a follow-up in both.
enum ShiftCalendarColouring: String, CaseIterable {
    case priority
    case project

    /// The Colour by control's words.
    var title: String {
        switch self {
        case .priority: return "Priority"
        case .project: return "Project"
        }
    }

    /// Remembered per machine, like the tray's fold.
    static let defaultsKey = "fm.calendar.colourBy"

    static var saved: ShiftCalendarColouring {
        AppDefaults.store.string(forKey: defaultsKey).flatMap(ShiftCalendarColouring.init(rawValue:)) ?? .priority
    }
}

// MARK: - The palette

/// The app theme, as Schedule-X's CSS variables.
///
/// Schedule-X themes itself through Material-style roles (`primary`,
/// `surface`, `on-surface`, `outline` ...), declared once for light and again
/// under `.is-dark`. The page writes these over both registers, so the
/// calendar follows the *app* theme (never the terminal's colours) and has no
/// purple left in it. Every text role goes through the same quantised contrast
/// correction Code Preview's palette uses (`CodePreviewTheme.legibleHex`), so a
/// colour that clears the floor as an `NSColor` and misses it as the shipped
/// `#rrggbb` cannot reach the page.
enum ShiftCalendarPalette {

    /// The roles the page must receive; `ShiftCalendarSelfTest` asserts every
    /// one is present, so a role dropped here cannot quietly fall back to
    /// Schedule-X's default purple.
    static let requiredVariables: [String] = [
        "--sx-color-primary", "--sx-color-on-primary",
        "--sx-color-primary-container", "--sx-color-on-primary-container",
        "--sx-color-secondary", "--sx-color-on-secondary",
        "--sx-color-secondary-container", "--sx-color-on-secondary-container",
        "--sx-color-tertiary", "--sx-color-on-tertiary",
        "--sx-color-tertiary-container", "--sx-color-on-tertiary-container",
        "--sx-color-surface", "--sx-color-surface-dim", "--sx-color-surface-bright",
        "--sx-color-on-surface",
        "--sx-color-surface-container", "--sx-color-surface-container-low",
        "--sx-color-surface-container-high",
        "--sx-color-background", "--sx-color-on-background",
        "--sx-color-outline", "--sx-color-outline-variant",
        "--sx-color-neutral", "--sx-color-neutral-variant",
        "--sx-color-shadow", "--sx-color-surface-tint",
        "--sx-internal-color-gray-ripple-background", "--sx-internal-color-light-gray",
        "--sx-internal-color-text",
        "--gl-now-line", "--gl-accent-ink",
        // The card and its cells (task-calendar.css).
        "--gl-ground", "--gl-card", "--gl-card-edge", "--gl-cell", "--gl-cell-dim",
        "--gl-ink", "--gl-muted", "--gl-faint", "--gl-control-edge", "--gl-control-hover",
        // The Unscheduled tray's Overdue heading and rows.
        "--gl-overdue-ink",
    ]

    /// Every CSS variable, resolved from `theme`.
    static func variables(for theme: HelmTheme) -> [String: String] {
        let surface = HelmTheme.nsColor(theme.chromeBackgroundHex)
        let inkColor = HelmTheme.nsColor(theme.chromeInkHex)
        let ink = CodePreviewTheme.legibleHex(inkColor, on: surface)
        let muted = CodePreviewTheme.legibleHex(opaque(HelmTheme.mutedInk(theme), over: surface), on: surface)
        let well = HelmField.fill(theme)
        let wellHex = CodePreviewTheme.hex(well)
        let line = CodePreviewTheme.hex(opaque(HelmField.border(theme), over: surface))
        let accent = HelmTheme.nsColor(theme.accentHex)
        // Text on a fill is measured against the fill *as shipped*: both
        // sides cross the bridge as 8-bit hex, and `legibleOn`'s answer lands
        // just over the floor by construction, so rounding either side can
        // take it under (measured 4.47-4.49:1 on seven themes).
        let onAccent = CodePreviewTheme.legibleHex(inkColor, on: accent)
        let accentWash = HelmContrast.tintedSurface(tintHex: theme.accentHex, theme: theme,
                                                   target: HelmContrast.textTarget)
        let washFill = CodePreviewTheme.hex(accentWash.fill)
        let washInk = CodePreviewTheme.legibleHex(accentWash.foreground, on: quantised(accentWash.fill))
        let surfaceHex = CodePreviewTheme.hex(surface)
        func toward(_ fraction: CGFloat) -> String {
            CodePreviewTheme.hex(surface.blended(withFraction: fraction, of: inkColor) ?? surface)
        }
        let cell = cellFill(theme)
        // A day outside the month sits almost flat on the card: present, so
        // the weeks stay whole, but plainly not this month's.
        let cellDim = CodePreviewTheme.hex(cell.blended(withFraction: 0.8, of: surface) ?? surface)
        let edge = CodePreviewTheme.hex(opaque(HelmTheme.nsColor(theme.chromeLineHex)
            .withAlphaComponent(theme.isDaylight ? 1 : HelmCard.borderAlpha), over: surface))
        let faint = faintHex(theme, on: HelmTheme.nsColor(String(cellDim.dropFirst())))
        return [
            "--sx-color-primary": "#" + theme.accentHex,
            "--sx-color-on-primary": onAccent,
            "--sx-color-primary-container": washFill,
            "--sx-color-on-primary-container": washInk,
            // Secondary and tertiary are barely used by the views this page
            // offers (the date picker, the view menu). They take the quiet
            // well and the accent wash rather than inventing two more hues.
            "--sx-color-secondary": muted,
            "--sx-color-on-secondary": surfaceHex,
            "--sx-color-secondary-container": wellHex,
            "--sx-color-on-secondary-container": ink,
            "--sx-color-tertiary": "#" + theme.accentHex,
            "--sx-color-on-tertiary": onAccent,
            "--sx-color-tertiary-container": washFill,
            "--sx-color-on-tertiary-container": washInk,
            "--sx-color-surface": surfaceHex,
            "--sx-color-surface-dim": wellHex,
            "--sx-color-surface-bright": surfaceHex,
            "--sx-color-on-surface": ink,
            // The month grid's drag-over day and the menus' hover.
            "--sx-color-surface-container": wellHex,
            "--sx-color-surface-container-low": toward(0.04),
            "--sx-color-surface-container-high": toward(0.12),
            "--sx-color-background": surfaceHex,
            "--sx-color-on-background": ink,
            "--sx-color-outline": muted,
            "--sx-color-outline-variant": line,
            "--sx-color-neutral": muted,
            "--sx-color-neutral-variant": line,
            "--sx-color-shadow": "#000000",
            "--sx-color-surface-tint": "#" + theme.accentHex,
            "--sx-internal-color-gray-ripple-background": wellHex,
            "--sx-internal-color-light-gray": wellHex,
            "--sx-internal-color-text": ink,
            // The default theme draws the now-line in a literal red. This is
            // the theme's own red, used as a line rather than as text.
            "--gl-now-line": "#" + theme.ansiHex[1],
            // Today's weekday name in the week view is text, so it takes the
            // accent corrected for legibility, not the raw fill colour.
            "--gl-accent-ink": CodePreviewTheme.legibleHex(accent, on: surface),
            // The card is a `HelmCard`'s own surface and edge, on the page
            // ground the native pane paints, so it reads as the same card
            // every other page draws.
            "--gl-ground": "#" + theme.backgroundHex,
            "--gl-card": surfaceHex,
            "--gl-card-edge": edge,
            "--gl-cell": CodePreviewTheme.hex(cell),
            "--gl-cell-dim": cellDim,
            "--gl-ink": ink,
            "--gl-muted": CodePreviewTheme.legibleHex(opaque(HelmTheme.mutedInk(theme), over: surface),
                                                      on: quantised(cell)),
            "--gl-faint": faint,
            "--gl-control-edge": line,
            "--gl-control-hover": toward(0.06),
            // The theme's red as text, so corrected for legibility on the
            // card the tray is drawn on (the now-line uses it raw, as a line).
            "--gl-overdue-ink": CodePreviewTheme.legibleHex(HelmTheme.nsColor(theme.ansiHex[1]), on: surface),
        ]
    }

    /// A day cell: a step from the card toward the page ground, which is the
    /// captain's design (cells sunk a shade into their card), or, where a
    /// palette paints the two the same (`chromeBackgroundHex ==
    /// backgroundHex` in several), the smallest step that still separates
    /// the cell from its card - sinking first, and rising toward ink where
    /// the card is already too close to black to sink from (High contrast
    /// dark: black can only give it 1.05:1).
    static func cellFill(_ theme: HelmTheme) -> NSColor {
        let surface = HelmTheme.nsColor(theme.chromeBackgroundHex)
        let ground = HelmTheme.nsColor(theme.backgroundHex)
        let step = theme.mode == .dark ? 0.55 : 0.6
        let towardGround = quantised(surface.blended(withFraction: step, of: ground) ?? surface)
        if HelmContrast.ratio(towardGround, surface) >= cellSeparation { return towardGround }
        let ink = HelmTheme.nsColor(theme.chromeInkHex)
        let targets: [NSColor] = theme.mode == .dark ? [.black, ink] : [ink]
        for target in targets {
            var fraction: CGFloat = 0.01
            while fraction <= 0.3 {
                let fill = quantised(surface.blended(withFraction: fraction, of: target) ?? surface)
                if HelmContrast.ratio(fill, surface) >= cellSeparation { return fill }
                fraction += 0.01
            }
        }
        return towardGround
    }

    /// How far a cell steps from its card: Daylight's own card-over-paper
    /// separation, the same floor a page's nav column clears.
    static let cellSeparation = HelmTheme.sidePanelSeparation

    /// A day number outside the month: quiet, not gone. Muted ink stepped
    /// toward the dimmed cell for as long as it still clears 3:1 against it,
    /// the large-text floor (WCAG 1.4.3), which a 14pt medium numeral that
    /// is not the month's own is held to here rather than to body text's.
    static let faintTextFloor = 3.0

    static func faintHex(_ theme: HelmTheme, on dimCell: NSColor) -> String {
        let surface = HelmTheme.nsColor(theme.chromeBackgroundHex)
        let muted = quantised(opaque(HelmTheme.mutedInk(theme), over: surface))
        var best = muted
        var fraction: CGFloat = 0.05
        while fraction <= 0.6 {
            let candidate = quantised(muted.blended(withFraction: fraction, of: dimCell) ?? muted)
            guard HelmContrast.ratio(candidate, dimCell) >= faintTextFloor else { break }
            best = candidate
            fraction += 0.05
        }
        return CodePreviewTheme.hex(best)
    }

    /// `setTheme`'s payload: the variables plus the register, the calendars
    /// and the legend that names them. Coloured by project, the calendars
    /// and the legend carry `projects` too.
    static func themePayload(for theme: HelmTheme, colouring: ShiftCalendarColouring = .priority,
                             projects: [ShiftProject] = []) -> [String: Any] {
        ["vars": variables(for: theme), "dark": theme.mode == .dark,
         "calendars": calendars(for: theme, colouring: colouring, projects: projects),
         "legend": legend(for: theme, colouring: colouring, projects: projects)]
    }

    /// The legend under the grid. By priority, one item per category in a
    /// fixed order. By project, one per project in the store's order, then
    /// No project and Follow-up, because those are the colours a chip can
    /// then be.
    static func legend(for theme: HelmTheme, colouring: ShiftCalendarColouring = .priority,
                       projects: [ShiftProject] = []) -> [[String: String]] {
        func item(_ id: String, _ label: String, _ colours: [String: String]) -> [String: String] {
            ["id": id, "label": label, "main": colours["main"] ?? "", "container": colours["container"] ?? ""]
        }
        // FR5-UI-10: the Mac's meetings are the striped chips. The page
        // shows this item only while the period holds a meeting.
        let meeting = ["id": meetingLegendID, "label": "Meeting", "striped": "1", "main": "", "container": ""]
        switch colouring {
        case .priority:
            return ShiftCalendarCategory.allCases.map { category in
                item(category.rawValue, category.title, colours(for: category, theme: theme))
            } + [meeting]
        case .project:
            return projects.map { project in
                item(projectCalendarID(project.id), projectName(project),
                     projectColours(project.id, theme: theme, projects: projects))
            } + [
                item(projectCalendarID(nil), ShiftCalendarTray.noProjectTitle, projectColours(nil, theme: theme)),
                item(ShiftCalendarCategory.followUp.rawValue, ShiftCalendarCategory.followUp.title,
                     colours(for: .followUp, theme: theme)),
                meeting,
            ]
        }
    }

    /// The legend's meeting item (FR5-UI-10).
    static let meetingLegendID = "meeting"

    /// The Schedule-X calendar an entry is drawn in. A follow-up is always
    /// its own; a task is its priority's or its project's.
    static func calendarID(for entry: ShiftCalendarEntry, colouring: ShiftCalendarColouring) -> String {
        guard entry.kind == .task, colouring == .project else { return ShiftCalendarCategory(entry: entry).rawValue }
        return projectCalendarID(entry.projectID)
    }

    /// A project's calendar id. Schedule-X builds CSS custom property names
    /// from it, so it keeps to lower-case letters, digits and hyphens.
    static func projectCalendarID(_ projectID: String?) -> String {
        guard let projectID, !projectID.isEmpty else { return "project-none" }
        let safe = projectID.lowercased().unicodeScalars.map { scalar -> String in
            CharacterSet.alphanumerics.contains(scalar) && scalar.isASCII ? String(scalar) : "-"
        }.joined()
        return "project-" + safe
    }

    static func projectName(_ project: ShiftProject) -> String {
        project.name.isEmpty ? "Untitled project" : project.name
    }

    /// An entry's three colours under `colouring` - what its chip and its
    /// tray row's edge are painted in.
    static func colours(for entry: ShiftCalendarEntry, colouring: ShiftCalendarColouring,
                        theme: HelmTheme, projects: [ShiftProject] = []) -> [String: String] {
        guard entry.kind == .task, colouring == .project else {
            return colours(for: ShiftCalendarCategory(entry: entry), theme: theme)
        }
        return projectColours(entry.projectID, theme: theme, projects: projects)
    }

    /// A project's chip: the board's own project hue as a tinted surface. No
    /// project is the neutral field fill with ink text and a muted edge, the
    /// treatment the Kanban's cards give it, never a wash of page ink.
    static func projectColours(_ projectID: String?, theme: HelmTheme,
                               projects: [ShiftProject] = []) -> [String: String] {
        guard let projectID, !projectID.isEmpty else {
            let surface = HelmTheme.nsColor(theme.chromeBackgroundHex)
            let fill = quantised(opaque(HelmField.fill(theme), over: surface))
            return [
                "main": CodePreviewTheme.hex(opaque(HelmTheme.mutedInk(theme), over: surface)),
                "container": CodePreviewTheme.hex(fill),
                "onContainer": CodePreviewTheme.legibleHex(HelmTheme.nsColor(theme.chromeInkHex), on: fill),
            ]
        }
        return colours(tintHex: ShiftProjectPalette.hex(forProjectID: projectID, in: projects, theme: theme),
                       theme: theme)
    }

    /// One Schedule-X calendar per category (`ShiftCalendarCategory`).
    ///
    /// A chip is a tinted surface: the fill and the label come from
    /// `HelmContrast.tintedSurface` rather than being picked, because a
    /// `HelmTint` hue is safe as a fill and not automatically as text. The
    /// accent edge is the hue itself. Both registers get the same values: the
    /// page is re-themed on every theme change, so the light/dark pair
    /// Schedule-X asks for is always the active theme's.
    ///
    /// Coloured by project, every project and No project get one too. The
    /// categories stay, because a follow-up keeps its own.
    /// F-01: the meeting slots, one per identity hue.
    static func meetingCalendarID(_ hue: HelmDomainHue) -> String { "meeting-\(hue.rawValue)" }
    static var meetingCalendarIDs: [String] { HelmDomainHue.allCases.map(meetingCalendarID) }

    static func calendars(for theme: HelmTheme, colouring: ShiftCalendarColouring = .priority,
                          projects: [ShiftProject] = []) -> [String: Any] {
        var out: [String: Any] = [:]
        func add(_ id: String, _ colours: [String: String]) {
            out[id] = ["colorName": id, "lightColors": colours, "darkColors": colours]
        }
        for category in ShiftCalendarCategory.allCases {
            add(category.rawValue, colours(for: category, theme: theme))
        }
        // F-01: a slot per identity hue for the Mac's meetings, so a meeting
        // takes its calendar's nearest colour with no reconfigure.
        for hue in HelmDomainHue.allCases {
            add(meetingCalendarID(hue), colours(tintHex: hue.categoricalHex, theme: theme))
        }
        if colouring == .project {
            for project in projects {
                add(projectCalendarID(project.id), projectColours(project.id, theme: theme, projects: projects))
            }
            add(projectCalendarID(nil), projectColours(nil, theme: theme))
        }
        return out
    }

    /// One category's three colours: the edge, the chip's fill and its text.
    static func colours(for category: ShiftCalendarCategory, theme: HelmTheme) -> [String: String] {
        colours(tintHex: category.tint.hex(in: theme), theme: theme)
    }

    /// A hue's three colours as a chip.
    static func colours(tintHex hex: String, theme: HelmTheme) -> [String: String] {
        let surface = HelmContrast.tintedSurface(tintHex: hex, theme: theme, target: HelmContrast.textTarget)
        return [
            "main": "#" + hex,
            "container": CodePreviewTheme.hex(surface.fill),
            "onContainer": CodePreviewTheme.legibleHex(surface.foreground, on: quantised(surface.fill)),
        ]
    }

    /// `color` as the page will receive it: rounded to 8 bits per channel.
    static func quantised(_ color: NSColor) -> NSColor {
        HelmTheme.nsColor(String(CodePreviewTheme.hex(color).dropFirst()))
    }

    /// A translucent colour composited over an opaque one, as an opaque
    /// colour - what the page needs, since a CSS variable's alpha would be
    /// composited over whatever happens to be underneath it.
    static func opaque(_ color: NSColor, over base: NSColor) -> NSColor {
        let rgb = color.usingColorSpace(.sRGB) ?? color
        let alpha = rgb.alphaComponent
        guard alpha < 1 else { return rgb }
        return base.blended(withFraction: alpha, of: rgb.withAlphaComponent(1)) ?? base
    }
}

// MARK: - Rescheduling

/// What a drop does to a task. Pure, so the rule is tested without a page.
enum ShiftCalendarReschedule {

    enum Outcome: Equatable {
        /// Write this task.
        case moved(ShiftTask)
        /// Nothing to write: the drop landed where the task already was.
        case unchanged
        /// The drop is refused, and the page is told by being redrawn.
        case refused(String)
    }

    /// A drop of `task` on `day`, at `time` when it landed in a time grid.
    ///
    /// An all-day task stays all-day wherever it lands: a time is only
    /// adopted by a task that already had one. That keeps a drop in the month
    /// grid (which carries no time of its own) from inventing one, and keeps
    /// "due on this day" from silently becoming "due at 9:00".
    ///
    /// `adoptsTime` is the one exception, for a row dragged out of the
    /// Unscheduled tray onto a time slot: there the slot *is* the captain's
    /// answer to "when", so an all-day task takes it. A tray row dropped on a
    /// day (no time) still keeps whatever time it had.
    static func apply(task: ShiftTask, day: String, time: String?, adoptsTime: Bool = false) -> Outcome {
        guard task.status != .completed, task.status != .cancelled else {
            return .refused("A finished task can't be moved.")
        }
        guard ShiftDateFormatting.date(from: day) != nil, day.count == 10 else {
            return .refused("That isn't a day the calendar can save.")
        }
        let newTime: String? = task.dueTime == nil && !adoptsTime ? nil : (time ?? task.dueTime)
        if let newTime, !isClock(newTime) {
            return .refused("That isn't a time the calendar can save.")
        }
        guard day != task.dueDate || newTime != task.dueTime else { return .unchanged }
        var moved = task
        moved.dueDate = day
        moved.dueTime = newTime
        return .moved(moved)
    }

    /// A drop of a follow-up. The same rule as a task's: a follow-up with no
    /// time stays dated only, and a done one cannot move.
    enum FollowUpOutcome: Equatable {
        case moved(ShiftFollowUp)
        case unchanged
        case refused(String)
    }

    static func apply(followUp: ShiftFollowUp, day: String, time: String?,
                      adoptsTime: Bool = false) -> FollowUpOutcome {
        guard followUp.status == .pending else { return .refused("A finished follow-up can't be moved.") }
        guard ShiftDateFormatting.date(from: day) != nil, day.count == 10 else {
            return .refused("That isn't a day the calendar can save.")
        }
        let newTime: String? = followUp.followUpTime == nil && !adoptsTime
            ? nil : (time ?? followUp.followUpTime)
        if let newTime, !isClock(newTime) {
            return .refused("That isn't a time the calendar can save.")
        }
        guard day != followUp.followUpAt || newTime != followUp.followUpTime else { return .unchanged }
        var moved = followUp
        moved.followUpAt = day
        moved.followUpTime = newTime
        return .moved(moved)
    }

    /// A chip dropped on the Unscheduled tray: the task loses its date, its
    /// time and the reminder that hung off them, and lands in the tray.
    ///
    /// A repeating task is refused rather than stripped of its rule. A rule
    /// is anchored on the due date (`ShiftRecurrence`'s header), so a rule
    /// with no date is not a thing the store can hold, and quietly deleting
    /// the captain's repeat to make room for a drop would lose more than the
    /// drop asked for.
    static func unschedule(task: ShiftTask) -> Outcome {
        guard task.status != .completed, task.status != .cancelled else {
            return .refused("A finished task can't be moved.")
        }
        guard task.recurrence == nil else {
            return .refused("\u{201C}\(task.title)\u{201D} repeats, so it keeps a date. Open it to stop the repeat first.")
        }
        guard task.dueDate != nil || task.dueTime != nil else { return .unchanged }
        var cleared = task
        cleared.dueDate = nil
        cleared.dueTime = nil
        cleared.reminderMinutesBefore = nil
        return .moved(cleared)
    }

    /// A follow-up's date is the reason it exists - the day to come back to
    /// it - and the tray does not list undated follow-ups, so taking the date
    /// away would take it off the calendar altogether.
    static let followUpKeepsItsDate = "A follow-up keeps its date. Open it to change when it comes back."

    private static func isClock(_ text: String) -> Bool {
        let parts = text.split(separator: ":")
        guard parts.count == 2, parts.allSatisfy({ $0.count == 2 }),
              let h = Int(parts[0]), let m = Int(parts[1]) else { return false }
        return (0..<24).contains(h) && (0..<60).contains(m)
    }
}

// MARK: - Quick add in a day

/// What a day's quick add makes of the text typed into it. Pure, so the
/// reading is tested without a page.
///
/// The day is the cell's, unless the text names one of its own ("tomorrow",
/// "next mon"); a time phrase sets the time; a repeat phrase ("every tue",
/// "monthly on the last day") sets the rule and moves the date to the rule's
/// first date on or after the cell. Every phrase that became data comes out
/// of the title, through the same `ShiftDateParser` the New Task sheet uses,
/// so a quick add and the sheet read the same words the same way.
enum ShiftCalendarQuickAdd {

    struct Draft: Equatable {
        var title: String
        var day: String
        var time: String?
        var recurrence: ShiftRecurrence?
    }

    /// `nil` for empty text, or a cell day the calendar cannot save.
    static func draft(text: String, day: String, now: Date = Date()) -> Draft? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, day.count == 10, let cellDay = ShiftDateFormatting.date(from: day) else { return nil }
        guard let parsed = ShiftDateParser.parse(trimmed, now: now, on: cellDay) else {
            return Draft(title: trimmed, day: day, time: nil, recurrence: nil)
        }
        let (dateStr, timeStr) = ShiftDateFormatting.components(from: parsed.date)
        return Draft(title: ShiftDateParser.titleWithoutDatePhrase(trimmed, parsed: parsed),
                     day: dateStr, time: parsed.hasTime ? timeStr : nil, recurrence: parsed.recurrence)
    }

    /// The new task the draft describes.
    static func task(from draft: Draft) -> ShiftTask {
        var task = ShiftTask.fresh()
        task.title = draft.title
        task.dueDate = draft.day
        task.dueTime = draft.time
        task.recurrence = draft.recurrence
        return task
    }

    /// What the field shows under itself as the captain types: the day the
    /// task will land on, its time and its rule, each as a pill. `kind` lets
    /// a self-test tell them apart; the page only draws `label`.
    static func pills(for draft: Draft) -> [[String: String]] {
        var pills = [["kind": "day", "label": ShiftDateFormatting.friendly(draft.day)]]
        if let time = draft.time { pills.append(["kind": "time", "label": ShiftDateFormatting.clock(time)]) }
        if let rule = draft.recurrence { pills.append(["kind": "repeat", "label": "\u{21BB} \(rule.displayName)"]) }
        return pills
    }
}

// MARK: - The view

/// The calendar: the Schedule-X page, with a caption stating what is in the
/// visible period, which the Tasks page's header carries on its Calendar
/// view (`ShiftController.drillHeaderSubtitle`). The page draws its own card
/// (the captain's raised card, with its header, the Day, Week, Month and
/// Agenda pills, the weekday row and the legend), so this view only hosts it
/// and fills whatever its page gives it - except in the sidebar layout, where
/// the card's head and the tray's are Cal-8's native heads over the page
/// (`ShiftCalendarHero.swift`). The page is not loaded until the
/// view is first shown, so a session that never opens the calendar pays
/// nothing for it.
final class ShiftCalendarView: NSView {

    /// F-01: the Mac's meetings in the visible period, read-only.
    private(set) var meetings: [MacMeeting] = []
    var meetingSource: MacCalendarSource = .shared
    private var meetingPopover: NSPopover?

    /// Opens the task behind an event, through the one task editor
    /// (`ShiftRecordSheets`).
    var onOpenTask: ((String) -> Void)?
    /// Opens the follow-up behind an event.
    var onOpenFollowUp: ((String) -> Void)?
    /// A new task on a double-clicked day, at a time when one was clicked.
    var onAddTask: ((_ day: String, _ time: String?) -> Void)?
    /// A dropped task. The controller decides; see this file's header.
    var onMoveTask: ((_ taskID: String, _ day: String, _ time: String?) -> Void)?
    /// A dropped follow-up.
    var onMoveFollowUp: ((_ id: String, _ day: String, _ time: String?) -> Void)?
    /// A dropped projection: the occurrence on `slot` of the task `taskID`.
    var onMoveOccurrence: ((_ taskID: String, _ slot: String, _ day: String, _ time: String?) -> Void)?
    /// A repeating task's occurrence menu, anchored at its chip in this
    /// view's coordinates (`nil` when the page could not measure it).
    var onOccurrenceMenu: ((_ taskID: String, _ slot: String?, _ skipped: Bool, _ anchor: NSRect?) -> Void)?
    /// The visible period or the view changed: the caption and the scale
    /// may both be new.
    var onPeriodChanged: (() -> Void)?
    /// A tray row's Today, Tomorrow or Pick… (`when` is the button's word).
    var onScheduleFromTray: ((_ id: String, _ kind: ShiftCalendarEntry.Kind, _ when: String) -> Void)?
    /// The check on a real chip or an Agenda row. The controller decides.
    var onCompleteTask: ((String) -> Void)?
    /// The check on a follow-up's chip or row.
    var onCompleteFollowUp: ((String) -> Void)?
    /// The When panel for a task, anchored at its chip or tray row, in this
    /// view's coordinates. Unset, a click opens the task as before.
    var onEditSchedule: ((_ taskID: String, _ anchor: NSRect, _ edge: NSRectEdge) -> Void)? {
        didSet {
            webView.onEditSchedule = onEditSchedule == nil ? nil : { [weak self] id, rect, edge in
                guard let self else { return }
                self.onEditSchedule?(id, self.convert(rect, from: self.webView), edge)
            }
        }
    }
    /// A tray row dropped on a day, or on a time slot.
    var onPlaceFromTray: ((_ id: String, _ kind: ShiftCalendarEntry.Kind, _ day: String, _ time: String?) -> Void)?
    /// A chip dropped on the tray.
    var onUnschedule: ((_ id: String, _ kind: ShiftCalendarEntry.Kind) -> Void)?
    /// A day's quick add was submitted: Return, or Command-Return for the
    /// full sheet (`details`).
    var onQuickAdd: ((_ day: String, _ text: String, _ details: Bool) -> Void)?
    /// The finished tasks filed in these `completed/` months. The calendar
    /// asks for the months its visible period needs, so a past month shows
    /// what got done in it.
    var completedTasks: ((_ months: [String]) -> [ShiftTask])?

    private(set) var scale: ShiftCalendarScale = .month
    /// The scale `show(scale:)` asked the page for, until the page confirms
    /// it (its own `view` report naming it) or the call completes. A `view`
    /// report naming anything else in that window is the page catching up on
    /// an earlier request - two toolbar tabs clicked in quick succession - and
    /// adopting it would undo the later click (R4-ARCH-01).
    private var requestedScale: ShiftCalendarScale?

    private let host = NSView()
    private let webView = ShiftCalendarWebView()
    /// Cal-8's heads, over the page's card and its tray
    /// (`ShiftCalendarHero.swift`). Drawn only in the sidebar layout
    /// (`drawsHeroHead`) and once the page is up to make room for them.
    private let heroHead = ShiftCalendarHeroHead()
    private let trayHead = ShiftCalendarTrayHead()
    private var trayHeadWidth: NSLayoutConstraint!
    /// The heads' pins to the page, active only while they are drawn: a
    /// hidden view stays in the constraint graph (gotcha (15)), and the
    /// heads' figures would otherwise hold a page whose own pins the shell
    /// has released at their natural width rather than letting it collapse.
    private var headPins: [NSLayoutConstraint] = []
    /// What the page was last told about the heads, so it is told again only
    /// when that changes.
    private var sentHeads: [String: AnyHashable]?
    /// Built only when this machine has no bundle, which is never on a
    /// normal install.
    private var missingBundleState: HelmEmptyState?
    /// What a task chip's colour says. The Tasks page's Colour by control
    /// sets it, and it is remembered per machine.
    private(set) var colouring = ShiftCalendarColouring.saved

    private var tasks: [ShiftTask] = []
    private var followUps: [ShiftFollowUp] = []
    private var projects: [ShiftProject] = []
    /// The Tasks page's own counts, which the caption's overdue figures come
    /// from so the Board and Calendar headers agree (R5-BUG-04). `nil` when
    /// nothing hands them over; the tray's own records stand in then.
    var pageSummary: ShiftStore.Summary?
    private(set) var tray = ShiftCalendarTray()
    private(set) var lastTrayPayload: [String: Any] = [:]
    /// The tray folded to a strip. The page asks, this side decides and
    /// remembers it across launches.
    private(set) var trayCollapsed = AppDefaults.store.bool(forKey: ShiftCalendarView.trayCollapsedDefaultsKey)
    static let trayCollapsedDefaultsKey = "fm.calendar.trayCollapsed"
    /// The period the page last reported, as `YYYY-MM-DD` strings. Until the
    /// first report it is the month grid around today, which is what the page
    /// opens on.
    private var visibleRange: (start: String, end: String)?
    /// The day the page is focused on, as it last reported it.
    private(set) var focusedDay: String?
    /// The period on screen, once the page has reported one.
    var visibleDays: (start: String, end: String)? { visibleRange }
    private var isConfigured = false
    private(set) var lastEventsPayload: [[String: Any]] = []
    private(set) var caption = ""

    /// The calendar's floor. The page fills the height its page gives it, so
    /// month view's cells grow with the window; below this the month grid's
    /// six weeks stop fitting two chips a day.
    static let minimumHeight: CGFloat = 520

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        build()
        // F-01: a meeting's card shows who and where, so it closes on the
        // way into the lock (§5.1(b)).
        AppLockGate.shared.registerLockDismissiblePopover(owner: self) { [weak self] in self?.meetingPopover }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not supported") }

    private func build() {
        translatesAutoresizingMaskIntoConstraints = false

        host.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(webView)
        addSubview(host)
        NSLayoutConstraint.activate([
            host.topAnchor.constraint(equalTo: topAnchor),
            host.leadingAnchor.constraint(equalTo: leadingAnchor),
            host.trailingAnchor.constraint(equalTo: trailingAnchor),
            host.bottomAnchor.constraint(equalTo: bottomAnchor),
            host.heightAnchor.constraint(greaterThanOrEqualToConstant: Self.minimumHeight),
            webView.topAnchor.constraint(equalTo: host.topAnchor),
            webView.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: host.trailingAnchor),
            webView.bottomAnchor.constraint(equalTo: host.bottomAnchor),
        ])
        buildHeads()

        webView.onReady = { [weak self] in self?.pageDidBecomeReady() }
        webView.onPageError = { message in
            AppLog.lifecycle.error("task calendar page error: \(message, privacy: .public)")
        }
        // The page reports, the native side decides (R4-ARCH-01): a range
        // report moves the period and nothing else, and only the page's own
        // view handler (a pill, "+N more") or `show(scale:)` changes `scale`
        // (R4-BUG-01). No callback here assigns `scale` itself;
        // `WebIslandOwnershipSelfTest` holds that.
        webView.onRangeChanged = { [weak self] start, end, reportedView in
            guard let self else { return }
            self.logDroppedView(reportedView)
            self.visibleRange = (start, end)
            self.focusedDay = self.webView.focusedDay
            self.pushEvents()
            self.refreshHeads()
            self.onPeriodChanged?()
        }
        webView.onViewSelected = { [weak self] view in self?.adoptSelectedView(view) }
        webView.onOpenTask = { [weak self] id in self?.onOpenTask?(id) }
        webView.onOpenMeeting = { [weak self] id, rect in
            guard let self else { return }
            self.showMeeting(id: id, anchor: rect.map { self.convert($0, from: self.webView) })
        }
        webView.onOpenFollowUp = { [weak self] id in self?.onOpenFollowUp?(id) }
        webView.onAddTask = { [weak self] day, time in self?.onAddTask?(day, time) }
        webView.onMoveTask = { [weak self] id, day, time in self?.moveTaskAvoidingMeetings(id: id, day: day, time: time) }
        webView.onMoveFollowUp = { [weak self] id, day, time in self?.onMoveFollowUp?(id, day, time) }
        webView.onMoveOccurrence = { [weak self] id, slot, day, time in self?.onMoveOccurrence?(id, slot, day, time) }
        webView.onOccurrenceMenu = { [weak self] id, slot, skipped, rect in
            guard let self else { return }
            self.onOccurrenceMenu?(id, slot, skipped, rect.map { self.convert($0, from: self.webView) })
        }
        webView.onScheduleFromTray = { [weak self] id, kind, when in self?.onScheduleFromTray?(id, kind, when) }
        webView.onCompleteTask = { [weak self] id in self?.onCompleteTask?(id) }
        webView.onCompleteFollowUp = { [weak self] id in self?.onCompleteFollowUp?(id) }
        webView.onPlaceFromTray = { [weak self] id, kind, day, time in self?.onPlaceFromTray?(id, kind, day, time) }
        webView.onUnschedule = { [weak self] id, kind in self?.onUnschedule?(id, kind) }
        webView.onQuickAdd = { [weak self] day, text, details in self?.onQuickAdd?(day, text, details) }
        // The field's pills are a reading of the text, with nothing to
        // decide, so this view answers it itself.
        webView.onQuickAddParse = { [weak self] day, text, seq in self?.answerQuickAddParse(day: day, text: text, seq: seq) }
        webView.onTrayCollapse = { [weak self] collapsed in self?.setTrayCollapsed(collapsed) }
        heroHead.calendarsMenu = { [weak self] in self?.calendarsMenu() }
        meetingSource.observe { [weak self] in
            self?.pushEvents()
            self?.refreshHeads()
        }

        applyTheme(ThemeManager.shared.theme)
        refreshCaption()
    }

    // MARK: Loading

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        activateIfShowing()
    }

    override func viewDidUnhide() {
        super.viewDidUnhide()
        activateIfShowing()
    }

    /// Loads the page the first time the calendar is genuinely on screen, or
    /// puts up the "no bundle" state when this machine has none.
    private func activateIfShowing() {
        guard window != nil, !isHiddenOrHasHiddenAncestor, !webView.hasLoaded else { return }
        if webView.activate() { showLoading() } else { showMissingBundle() }
    }

    /// S18: a month of skeleton cells while the calendar's bundle loads,
    /// cross-faded out when the page says it is ready.
    private var loadingState: HelmSkeletonList?

    private func showLoading() {
        guard loadingState == nil else { return }
        let state = HelmSkeletonList(island: .monthGrid,
                                     caption: "Loading the calendar from this machine \u{00B7} nothing is fetched from the network")
        host.addSubview(state)
        NSLayoutConstraint.activate([
            state.leadingAnchor.constraint(equalTo: host.leadingAnchor, constant: HelmMetrics.s4),
            state.trailingAnchor.constraint(equalTo: host.trailingAnchor, constant: -HelmMetrics.s4),
            state.topAnchor.constraint(equalTo: host.topAnchor, constant: HelmMetrics.s4),
            state.bottomAnchor.constraint(equalTo: host.bottomAnchor, constant: -HelmMetrics.s4),
        ])
        loadingState = state
    }

    private func hideLoading() {
        guard let state = loadingState else { return }
        loadingState = nil
        HelmMotion.fade(state, to: 0, duration: HelmMotion.stateDuration, animated: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + HelmMotion.stateDuration) { state.removeFromSuperview() }
    }

    #if FM_SELFTESTS
    var debugLoadingState: HelmSkeletonList? { loadingState }
    #endif

    private func showMissingBundle() {
        webView.isHidden = true
        guard missingBundleState == nil else { return }
        let state = HelmEmptyState(symbol: "calendar.badge.exclamationmark",
                                   title: "Calendar unavailable",
                                   body: ShiftCalendarAssets.missingBundleMessage)
        state.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(state)
        NSLayoutConstraint.activate([
            state.centerXAnchor.constraint(equalTo: host.centerXAnchor),
            state.centerYAnchor.constraint(equalTo: host.centerYAnchor),
            state.widthAnchor.constraint(lessThanOrEqualTo: host.widthAnchor, constant: -48),
        ])
        missingBundleState = state
    }

    /// R5-UX-04: the window toolbar carries Today and the periods (the
    /// sidebar layout's Calendar), so the card leaves its own copies out.
    var periodControlsInToolbar = false {
        didSet {
            guard periodControlsInToolbar != oldValue, isConfigured else { return }
            webView.setPeriodControlsHidden(periodControlsInToolbar)
        }
    }

    private func pageDidBecomeReady() {
        isConfigured = false
        let theme = ThemeManager.shared.theme
        let configuration = ShiftCalendarPayload.configuration(theme: theme, scale: scale, colouring: colouring,
                                                               projects: projects)
        webView.call("configure", payload: configuration) {
            [weak self] result in
            guard let self else { return }
            if case .failure(let error) = result {
                AppLog.lifecycle.error("task calendar: configure failed: \(error.message, privacy: .public)")
                return
            }
            self.isConfigured = true
            self.hideLoading()
            // A reloaded page starts with its own controls again, and with
            // its own header rather than room for the heads.
            if self.periodControlsInToolbar { self.webView.setPeriodControlsHidden(true) }
            self.sentHeads = nil
            self.pushEvents()
            self.pushTray()
            self.refreshHeads()
        }
    }

    // MARK: The heads (Cal-8)

    /// Over the page, so the heads draw on top of the room it leaves them.
    /// The month card's head spans the card, from the page's own margin to
    /// the gap before the tray; the tray's head is the tray's width at the
    /// page's other margin. Both sit at the page's top margin, which is where
    /// the two cards would otherwise start.
    private func buildHeads() {
        for head in [heroHead, trayHead] as [NSView] {
            head.isHidden = true
            host.addSubview(head)
        }
        let insets = TaskCalendarController.cardInsets
        trayHeadWidth = trayHead.widthAnchor.constraint(equalToConstant: trayHead.trayWidth)
        headPins = [
            heroHead.topAnchor.constraint(equalTo: host.topAnchor, constant: insets.top),
            heroHead.leadingAnchor.constraint(equalTo: host.leadingAnchor, constant: insets.left),
            heroHead.trailingAnchor.constraint(equalTo: trayHead.leadingAnchor, constant: -ShiftCalendarTrayHead.gap),
            trayHead.topAnchor.constraint(equalTo: host.topAnchor, constant: insets.top),
            trayHead.trailingAnchor.constraint(equalTo: host.trailingAnchor, constant: -insets.right),
        ]
        trayHeadWidth.isActive = true
        heroHead.onPrevious = { [weak self] in self?.step(-1) }
        heroHead.onNext = { [weak self] in self?.step(1) }
        heroHead.onToday = { [weak self] in self?.showToday() }
        heroHead.onHeightChange = { [weak self] in self?.pushHeads() }
        trayHead.onToggle = { [weak self] in
            guard let self else { return }
            self.setTrayCollapsed(!self.trayCollapsed)
        }
        trayHead.onHeightChange = { [weak self] in self?.pushHeads() }
    }

    /// Cf-4: the Tasks page's filters as the month head's menus, and where a
    /// click on one goes. `nil` filters draw no menus.
    func setHeroFilters(_ filters: ShiftCalendarHeroHead.Filters?) { heroHead.setFilters(filters) }
    var scopeMenu: (() -> NSMenu?)? {
        get { heroHead.scopeMenu }
        set { heroHead.scopeMenu = newValue }
    }
    var projectMenu: (() -> NSMenu?)? {
        get { heroHead.projectMenu }
        set { heroHead.projectMenu = newValue }
    }
    var colourMenu: (() -> NSMenu?)? {
        get { heroHead.colourMenu }
        set { heroHead.colourMenu = newValue }
    }

    /// Cal-8's heads in place of the page's own header: the sidebar
    /// layout's calendar, which is where T-4's bands are too.
    var drawsHeroHead = false {
        didSet {
            guard drawsHeroHead != oldValue else { return }
            refreshHeads()
        }
    }

    /// Re-fills both heads from what this view holds - the period, the
    /// records, the tray and the page's counts - and tells the page what
    /// room to leave them.
    private func refreshHeads(now: Date = Date()) {
        let showing = drawsHeroHead && isConfigured
        heroHead.isHidden = !showing
        trayHead.isHidden = !showing
        if headPins.first?.isActive != showing {
            if showing { NSLayoutConstraint.activate(headPins) } else { NSLayoutConstraint.deactivate(headPins) }
        }
        heroHead.configure(ShiftCalendarHeroWords.head(scale: scale, focusedDay: focusedDay, range: visibleRange,
                                                       tasks: tasks, followUps: followUps, tray: tray,
                                                       summary: pageSummary, now: now,
                                                       meetings: meetingFigures(now: now)),
                           scale: scale)
        heroHead.setCalendarsTitle(calendarsTitle())
        trayHead.configure(count: tray.unscheduledCount, collapsed: trayCollapsed)
        if trayHeadWidth.constant != trayHead.trayWidth { trayHeadWidth.constant = trayHead.trayWidth }
        pushHeads()
    }

    /// The heads' heights, for the page to leave that much of each card's
    /// top. Only on a change, and only to a page that is up.
    private func pushHeads() {
        guard isConfigured else { return }
        let on = drawsHeroHead
        let heads: [String: AnyHashable] = on
            ? ["on": true, "card": Double(heroHead.headHeight), "tray": Double(trayHead.headHeight)]
            : ["on": false]
        guard heads != sentHeads else { return }
        sentHeads = heads
        webView.call("setHeads", payload: heads) { result in
            if case .failure(let error) = result {
                AppLog.lifecycle.error("task calendar: setHeads failed: \(error.message, privacy: .public)")
            }
        }
    }

    /// The head's previous and next arrows, through the page's own step, so
    /// they page the way the card's own arrows do.
    private func step(_ direction: Int) {
        guard isConfigured else { return }
        webView.call("step", payload: ["direction": direction]) { result in
            if case .failure(let error) = result {
                AppLog.lifecycle.error("task calendar: step failed: \(error.message, privacy: .public)")
            }
        }
    }

    // MARK: Views

    /// The page's own view handler ran - the captain picked a pill or "+N
    /// more" inside the card - so its view becomes the scale. A view name
    /// this side has no scale for is logged and dropped.
    private func adoptSelectedView(_ view: String) {
        guard let selected = ShiftCalendarScale(rawValue: view) else {
            AppLog.ui.info("task calendar: the page selected view \(view, privacy: .public), which has no scale here - dropped")
            return
        }
        if let requested = requestedScale {
            guard selected == requested else {
                #if FM_SELFTESTS
                debugDroppedViewReports += 1
                #endif
                AppLog.ui.info("""
                    task calendar: the page reported view \(view, privacy: .public) while \
                    \(requested.rawValue, privacy: .public) was requested - a stale report, dropped
                    """)
                return
            }
            requestedScale = nil
        }
        guard selected != scale else { return }
        scale = selected
        // The caption names the period ("this week"), so it follows the view,
        // and so does the head's title.
        refreshCaption()
        refreshHeads()
        onPeriodChanged?()
    }

    /// A range report also names the view Schedule-X is showing. When that is
    /// not the native scale the report is not allowed to change it; it is
    /// logged so the disagreement is visible rather than silent.
    private func logDroppedView(_ reportedView: String?) {
        guard let reportedView, reportedView != scale.rawValue else { return }
        #if FM_SELFTESTS
        debugDroppedViewReports += 1
        #endif
        AppLog.ui.info("""
            task calendar: a range report named view \(reportedView, privacy: .public) \
            while the scale is \(self.scale.rawValue, privacy: .public) - the view was dropped
            """)
    }

    /// Shows `scale`, through the page's own pill handler, so a toolbar tab
    /// and a pill in the card are one path. Before the page is up it is the
    /// view the page opens on.
    func show(scale: ShiftCalendarScale) {
        guard scale != self.scale else { return }
        self.scale = scale
        refreshCaption()
        refreshHeads()
        onPeriodChanged?()
        guard isConfigured else { return }
        requestedScale = scale
        webView.call("setView", payload: ["view": scale.rawValue]) { [weak self] result in
            // The page has answered this request either way, so a later
            // report is the captain's own again - unless a newer request is
            // still out.
            if self?.requestedScale == scale { self?.requestedScale = nil }
            if case .failure(let error) = result {
                AppLog.lifecycle.error("task calendar: setView failed: \(error.message, privacy: .public)")
            }
        }
    }

    /// R5-UX-04: the window toolbar's Today, through the page's own
    /// `showDate`, which is the card's Today button's path too. Which day
    /// "today" is belongs to the native clock.
    func showToday(now: Date = DayRollover.now()) {
        guard isConfigured else { return }
        let today = ShiftDateFormatting.components(from: now).dateStr
        webView.call("showDate", payload: ["date": today]) { result in
            if case .failure(let error) = result {
                AppLog.lifecycle.error("task calendar: showDate failed: \(error.message, privacy: .public)")
            }
        }
    }

    /// Full review 2026-11-25, B-01: the day moved on. Schedule-X works out
    /// which cell is today as it draws each one, so yesterday keeps the today
    /// pill until the cells redraw, and setting the page's date redraws them.
    /// A calendar on the old today follows the day, as a calendar app does at
    /// midnight. One the captain moved elsewhere stays where it is.
    func dayDidChange(from previousDay: String, now: Date = DayRollover.now()) {
        guard isConfigured else { return }
        let date = Self.dateAfterDayChange(focusedDay: focusedDay, previousDay: previousDay,
                                           today: ShiftDateFormatting.components(from: now).dateStr)
        #if FM_SELFTESTS
        debugDayChangeDates.append(date)
        #endif
        webView.call("showDate", payload: ["date": date]) { result in
            if case .failure(let error) = result {
                AppLog.lifecycle.error("task calendar: showDate after the day changed failed: \(error.message, privacy: .public)")
            }
        }
    }

    /// The date the page shows once the day moved on: today, when it was on
    /// the old today or had not reported a date yet, and otherwise the date
    /// it was on, which still redraws its cells.
    static func dateAfterDayChange(focusedDay: String?, previousDay: String, today: String) -> String {
        guard let focusedDay, focusedDay != previousDay else { return today }
        return focusedDay
    }

    #if FM_SELFTESTS
    /// The dates `dayDidChange` asked the page to show.
    private(set) var debugDayChangeDates: [String] = []
    #endif

    // MARK: Data

    func configure(tasks: [ShiftTask], followUps: [ShiftFollowUp] = [], projects: [ShiftProject] = [],
                   today: Date = DayRollover.now()) {
        let projectsChanged = projects.map(\.id) != self.projects.map(\.id)
            || projects.map(\.name) != self.projects.map(\.name)
        self.tasks = tasks
        self.followUps = followUps
        self.projects = projects
        tray = ShiftCalendarModel.tray(tasks: tasks, followUps: followUps, projects: projects,
                                       today: ShiftDateFormatting.components(from: today).dateStr)
        // Coloured by project, the projects are calendars and legend items,
        // so a new or renamed project repaints them before its chips arrive.
        if projectsChanged, colouring == .project { pushPalette() }
        pushEvents()
        pushTray()
        refreshHeads()
    }

    /// Colours chips by priority or by project. The page gets the calendars
    /// and the legend first, then the events that name them.
    func setColouring(_ colouring: ShiftCalendarColouring) {
        guard colouring != self.colouring else { return }
        self.colouring = colouring
        AppDefaults.store.set(colouring.rawValue, forKey: ShiftCalendarColouring.defaultsKey)
        pushPalette()
        pushEvents()
        pushTray()
    }

    /// The theme's variables, the calendars and the legend, for the current
    /// colouring. A repaint of what the page already holds (GL-24).
    private func pushPalette() {
        guard isConfigured else { return }
        let payload = ShiftCalendarPalette.themePayload(for: ThemeManager.shared.theme, colouring: colouring,
                                                        projects: projects)
        webView.call("setTheme", payload: payload) { result in
            if case .failure(let error) = result {
                AppLog.lifecycle.error("task calendar: setTheme failed: \(error.message, privacy: .public)")
            }
        }
    }

    /// Hands the tray (and the empty state, when there is one) to the page.
    private func pushTray() {
        let names = Dictionary(projects.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        lastTrayPayload = ShiftCalendarPayload.tray(tray, projectNames: names, theme: ThemeManager.shared.theme,
                                                    collapsed: trayCollapsed, colouring: colouring,
                                                    projects: projects)
        guard isConfigured else { return }
        webView.call("setTray", payload: lastTrayPayload) { result in
            if case .failure(let error) = result {
                AppLog.lifecycle.error("task calendar: setTray failed: \(error.message, privacy: .public)")
            }
        }
    }

    /// Answers the quick-add field with what its text means, for the
    /// keystroke `seq` names. The page drops an answer to an older one.
    func answerQuickAddParse(day: String, text: String, seq: Int, now: Date = Date()) {
        let pills = ShiftCalendarQuickAdd.draft(text: text, day: day, now: now).map(ShiftCalendarQuickAdd.pills(for:)) ?? []
        guard isConfigured else { return }
        webView.call("setQuickAddHint", payload: ["seq": seq, "pills": pills]) { result in
            if case .failure(let error) = result {
                AppLog.lifecycle.error("task calendar: setQuickAddHint failed: \(error.message, privacy: .public)")
            }
        }
    }

    func setTrayCollapsed(_ collapsed: Bool) {
        guard collapsed != trayCollapsed else { return }
        trayCollapsed = collapsed
        AppDefaults.store.set(collapsed, forKey: Self.trayCollapsedDefaultsKey)
        pushTray()
        refreshHeads()
    }

    /// Recomputes the visible period's entries, states them in the caption,
    /// and hands them to the page when it is up.
    private func pushEvents() {
        let entries = visibleEntries()
        meetings = meetingSource.isShowing || meetingSource.meetingsProvider != nil
            ? meetingSource.meetings(in: visibleInterval()) : []
        lastEventsPayload = entries.map { ShiftCalendarPayload.event(for: $0, colouring: colouring) }
            + meetings.map(ShiftCalendarPayload.meeting)
        refreshCaption(entries: entries)
        guard isConfigured else { return }
        webView.call("setEvents", payload: ["events": lastEventsPayload]) { result in
            if case .failure(let error) = result {
                AppLog.lifecycle.error("task calendar: setEvents failed: \(error.message, privacy: .public)")
            }
        }
    }

    /// F-01: the visible period as an interval, for EventKit.
    private func visibleInterval() -> DateInterval {
        let calendar = Calendar.current
        if let visibleRange, let s = ShiftDateFormatting.date(from: visibleRange.start),
           let e = ShiftDateFormatting.date(from: visibleRange.end) {
            return DateInterval(start: s, end: calendar.date(byAdding: .day, value: 1, to: e) ?? e)
        }
        let (s, days) = ShiftCalendarModel.range(for: Date(), scale: .month, calendar: calendar)
        return DateInterval(start: s, end: calendar.date(byAdding: .day, value: days, to: s) ?? s)
    }

    // MARK: F-01 - the Mac's calendars

    /// FA-UX-07: the time `day`'s open, timed tasks block out, each as long
    /// as the calendar draws it.
    nonisolated static func taskBlocks(on day: Date, tasks: [ShiftTask]) -> [DateInterval] {
        let dayString = ShiftDateFormatting.components(from: day).dateStr
        return tasks.compactMap { task in
            guard task.status != .completed, task.status != .cancelled, task.dueDate == dayString,
                  let time = task.dueTime,
                  let start = ShiftDateFormatting.dateTime(from: task.dueDate, time: time) else { return nil }
            let minutes = task.estimateMinutes ?? ShiftCalendarPayload.timedBlockMinutes
            return DateInterval(start: start, duration: TimeInterval(minutes * 60))
        }
    }

    /// This week's meetings and today's free time, or nil when the calendars
    /// are not shown.
    func meetingFigures(now: Date = Date()) -> ShiftCalendarHeroWords.Meetings? {
        guard meetingSource.isShowing || meetingSource.meetingsProvider != nil else { return nil }
        let calendar = Calendar.current
        guard let week = calendar.dateInterval(of: .weekOfYear, for: now) else { return nil }
        let thisWeek = meetingSource.meetings(in: week).filter { !$0.isAllDay }.count
        // FA-UX-07: today's timed tasks block out their time too.
        let free = MacCalendarRules.freeGaps(on: now, meetings: meetingSource.meetings(on: now), from: now,
                                             busy: Self.taskBlocks(on: now, tasks: tasks))
            .reduce(0) { $0 + $1.duration }
        return .init(thisWeek: thisWeek, freeToday: free)
    }

    func calendarsTitle() -> String {
        switch meetingSource.access {
        case .notAsked: return "Show my calendars"
        case .denied: return "Calendars off"
        case .granted:
            guard AppSettings.shared.macCalendarsShown else { return "Calendars hidden" }
            let hidden = AppSettings.shared.macCalendarsHidden
            let shown = meetingSource.calendars().filter { !hidden.contains($0.id) }.map(\.title)
            if shown.isEmpty { return "No calendars" }
            return "Calendars: " + (shown.count <= 2 ? shown.joined(separator: ", ") : "\(shown.count) on")
        }
    }

    /// Ask once; once allowed, pick which calendars; refused, say where to
    /// turn it on.
    private func calendarsMenu() -> NSMenu {
        let menu = NSMenu()
        switch meetingSource.access {
        case .notAsked:
            menu.addItem(sleeveItem("Show my Mac\u{2019}s calendars\u{2026}", symbol: "calendar") { [weak self] in
                self?.askForCalendars()
            })
        case .denied:
            let note = NSMenuItem(title: "Calendar access is off in System Settings, Privacy, Calendars.", action: nil, keyEquivalent: "")
            note.isEnabled = false
            menu.addItem(note)
            menu.addItem(sleeveItem("Open System Settings", symbol: "gearshape") { MacCalendarSource.openPrivacySettings() })
        case .granted:
            let shown = AppSettings.shared.macCalendarsShown
            menu.addItem(sleeveItem(shown ? "Hide meetings" : "Show meetings", symbol: shown ? "eye.slash" : "eye") { [weak self] in
                AppSettings.shared.macCalendarsShown = !shown
                self?.pushEvents()
                self?.refreshHeads()
            })
            menu.addItem(.separator())
            let hidden = AppSettings.shared.macCalendarsHidden
            for info in meetingSource.calendars() {
                let item = sleeveItem("\(info.title) \u{00B7} \(info.source)", symbol: "circle.fill") { [weak self] in
                    var now = AppSettings.shared.macCalendarsHidden
                    if now.contains(info.id) { now.remove(info.id) } else { now.insert(info.id) }
                    AppSettings.shared.macCalendarsHidden = now
                    self?.pushEvents()
                    self?.refreshHeads()
                }
                item.state = hidden.contains(info.id) ? .off : .on
                menu.addItem(item)
            }
        }
        let foot = NSMenuItem(title: "Read-only. Nothing leaves this Mac and no account is added.", action: nil, keyEquivalent: "")
        foot.isEnabled = false
        menu.addItem(.separator())
        menu.addItem(foot)
        return menu
    }

    private var menuSleeves: [ClosureSleeve] = []

    private func sleeveItem(_ title: String, symbol: String, _ run: @escaping () -> Void) -> NSMenuItem {
        let sleeve = ClosureSleeve(run)
        menuSleeves.append(sleeve)
        let item = NSMenuItem(title: title, action: #selector(ClosureSleeve.invoke), keyEquivalent: "")
        item.target = sleeve
        item.image = HelmSymbol.image(symbol, pointSize: HelmType.scaled(12), weight: .medium)
        return item
    }

    /// The one-time ask, in the mock-up's words, then the system's prompt.
    func askForCalendars() {
        var request = HelmConfirm.Request(
            title: "Show your Mac\u{2019}s calendars here",
            body: "Grand Line reads the calendars already in the Calendar app, including iCloud, Google or Exchange "
                + "accounts added there. Read-only. Nothing is copied off this Mac and no account is added.")
        request.confirmTitle = "Show my calendars"
        request.cancelTitle = "Not now"
        request.symbol = "calendar"
        guard HelmConfirm.confirm(request) == .confirm else { return }
        meetingSource.requestAccess { [weak self] _ in
            self?.pushEvents()
            self?.refreshHeads()
        }
    }

    /// A meeting's read-only popover: when, which calendar, who, where, and
    /// "Prep task before it".
    private func showMeeting(id: String, anchor: NSRect?) {
        guard let meeting = meetings.first(where: { $0.id == id }) else { return }
        let card = MacMeetingCard(meeting: meeting)
        card.onPrepTask = { [weak self] in
            self?.onAddPrepTask?(meeting)
            self?.meetingPopover?.performClose(nil)
        }
        let controller = NSViewController()
        controller.view = card
        let popover = NSPopover()
        popover.contentViewController = controller
        popover.behavior = .transient
        popover.appearance = NSAppearance(named: ThemeManager.shared.theme.mode == .dark ? .darkAqua : .aqua)
        popover.contentSize = card.fittingSize
        meetingPopover = popover
        guard window != nil else { return }
        popover.show(relativeTo: anchor ?? bounds, of: self, preferredEdge: .maxX)
    }

    /// F-01: "Prep task before it" - the controller files it.
    var onAddPrepTask: ((MacMeeting) -> Void)?

    /// A timed drop onto a meeting is offered the next free gap instead; a
    /// drop with no time, or into a free slot, goes through as it always did.
    func moveTaskAvoidingMeetings(id: String, day: String, time: String?) {
        guard let time, let date = ShiftDateFormatting.date(from: day),
              let minutes = ShiftCalendarPayload.minutes(of: time),
              let start = Calendar.current.date(byAdding: .minute, value: minutes, to: date) else {
            onMoveTask?(id, day, time)
            return
        }
        let dayMeetings = meetingSource.meetings(on: date)
        // FA-UX-07: the block the task will be drawn as - its estimate.
        let estimate = tasks.first { $0.id == id }?.estimateMinutes
        let length = TimeInterval((estimate ?? ShiftCalendarPayload.timedBlockMinutes) * 60)
        guard let clash = MacCalendarRules.overlaps(start: start, length: length, meetings: dayMeetings) else {
            onMoveTask?(id, day, time)
            return
        }
        let ahead = meetingSource.meetings(in: DateInterval(start: date, duration: 7 * 86_400))
        guard let next = MacCalendarRules.nextGap(after: start, length: max(60 * 60, length), meetings: ahead) else {
            Toast.show(in: self, message: "\(clash.title) is there, and no free hour shows in the next week", kind: .warning)
            pushEvents()
            return
        }
        let nextFree = Calendar.current.isDate(next, inSameDayAs: date)
            ? ShiftDateFormatting.clockTime(next)
            : "\(ShiftDateFormatting.shortDate(next, weekday: true)), \(ShiftDateFormatting.clockTime(next))"
        var request = HelmConfirm.Request(title: "\(clash.title) is at that time",
                                          body: "The next free hour is \(nextFree). Put the task there?")
        request.confirmTitle = "Put it there"
        request.cancelTitle = "Keep it where I dropped it"
        request.symbol = "calendar.badge.exclamationmark"
        if HelmConfirm.confirm(request) == .confirm {
            let (nextDay, nextTime) = ShiftDateFormatting.components(from: next)
            onMoveTask?(id, nextDay, nextTime)
        } else {
            onMoveTask?(id, day, time)
        }
    }

    private func visibleEntries() -> [ShiftCalendarEntry] {
        let calendar = Calendar.current
        let start: Date
        let end: Date
        if let visibleRange,
           let s = ShiftDateFormatting.date(from: visibleRange.start),
           let e = ShiftDateFormatting.date(from: visibleRange.end) {
            start = s
            end = calendar.date(byAdding: .day, value: 1, to: e) ?? e
        } else {
            let (s, days) = ShiftCalendarModel.range(for: Date(), scale: .month, calendar: calendar)
            start = s
            end = calendar.date(byAdding: .day, value: days, to: s) ?? s
        }
        let through = end.addingTimeInterval(-1)
        let finished = completedTasks?(ShiftCalendarModel.completedMonths(from: start, through: through,
                                                                          calendar: calendar)) ?? []
        // A record in both files (R2-BUG-01's worst case) is drawn once, as
        // the open task it still is.
        let open = Set(tasks.map(\.id))
        return ShiftCalendarModel.entries(tasks: tasks + finished.filter { !open.contains($0.id) },
                                          followUps: followUps,
                                          from: start, through: through, calendar: calendar)
    }

    private func refreshCaption(entries: [ShiftCalendarEntry]? = nil) {
        let list = entries ?? visibleEntries()
        // A skipped date is drawn so it can be offered back, and is not work.
        let tasksOnly = list.filter { $0.kind == .task && !$0.isSkipped }
        let today = ShiftDateFormatting.components(from: Date()).dateStr
        let period = ShiftCalendarModel.periodPhrase(scale: scale, visibleStart: visibleRange?.start, today: today)
        let projected = tasksOnly.filter(\.isProjected).count
        heroHead.repeatDates = projected
        caption = Self.subtitle(total: tasksOnly.count, projected: projected,
                                followUps: list.filter { $0.kind == .followUp }.count, tray: tray, period: period,
                                summary: pageSummary)
    }

    /// GL-14: what is on screen and what is not, in one line.
    ///
    /// It counts the visible period's records, says how many of them are a
    /// repeat rule's dates rather than records (a month showing 40 events of
    /// which 35 are projections is a different fact from 40 real tasks), and
    /// then the work the grid cannot show: tasks with no date, and overdue
    /// ones. An empty grid with open tasks behind it never reads as "nothing
    /// scheduled", which is what the captain saw with 13 undated tasks.
    ///
    /// R5-BUG-04: the overdue figures are the page's (`summary`), so this
    /// header says the same "N overdue" the Board header does - open tasks -
    /// and names late follow-ups as follow-ups. It used to count the tray's
    /// overdue list, both kinds together, and read "2 overdue" beside the
    /// Board's "1 overdue".
    static func subtitle(total: Int, projected: Int, followUps: Int = 0,
                         tray: ShiftCalendarTray = ShiftCalendarTray(), period: String = "this month",
                         summary: ShiftStore.Summary? = nil) -> String {
        let unscheduled = tray.unscheduledCount
        let overdueTasks = summary?.overdue ?? tray.overdue.filter { $0.kind == .task }.count
        let overdueFollowUps = summary?.overdueFollowUps ?? tray.overdue.filter { $0.kind == .followUp }.count
        if tray.isUndatedOnly, total + followUps == 0 {
            let open = tray.openTasks == 1 ? "1 open task" : "\(tray.openTasks) open tasks"
            return "\(open) · none on the calendar yet · \(unscheduled) unscheduled"
        }
        var parts: [String] = []
        if total + followUps > 0 {
            var nouns: [String] = []
            if total > 0 { nouns.append(total == 1 ? "1 task" : "\(total) tasks") }
            if followUps > 0 { nouns.append(followUps == 1 ? "1 follow-up" : "\(followUps) follow-ups") }
            var text = nouns.joined(separator: " and ") + " " + period
            // UI-05: the head's own words for the same thing.
            if projected == 1 {
                text += ", 1 of them an upcoming repeat"
            } else if projected > 1 {
                text += ", \(projected) of them upcoming repeats"
            }
            parts.append(text)
        } else if unscheduled + overdueTasks + overdueFollowUps > 0 {
            parts.append("Nothing dated \(period)")
        } else {
            return "Nothing scheduled \(period)."
        }
        if unscheduled > 0 { parts.append("\(unscheduled) unscheduled") }
        if overdueTasks > 0 { parts.append("\(overdueTasks) overdue") }
        if let late = ShiftStore.Summary.overdueFollowUpsPhrase(overdueFollowUps) { parts.append(late) }
        return parts.joined(separator: " · ")
    }

    // MARK: Theme

    /// GL-24: a repaint, never a fetch - the events are already in the page,
    /// and only their colours change.
    func applyTheme(_ theme: HelmTheme) {
        // AGENTS.md's theming rule: a themed view forces its appearance, or
        // anything resolving a system colour (the web view's own scrollers)
        // follows the OS instead of the theme.
        host.appearance = NSAppearance(named: theme.mode == .dark ? .darkAqua : .aqua)
        guard isConfigured else { return }
        pushPalette()
        // The tray's edges and dots are resolved colours too.
        pushTray()
    }

    // MARK: Debug hooks (GL-27)

    #if FM_SELFTESTS
    var debugWebView: ShiftCalendarWebView { webView }
    /// How many range reports named a view that was logged and dropped
    /// (R4-ARCH-01).
    private(set) var debugDroppedViewReports = 0
    var debugCaption: String { caption }
    var debugIsConfigured: Bool { isConfigured }
    var debugShowsMissingBundle: Bool { missingBundleState != nil }
    var debugEventIDs: [String] { lastEventsPayload.compactMap { $0["id"] as? String } }
    var debugTrayPayload: [String: Any] { lastTrayPayload }
    var debugHeroHead: ShiftCalendarHeroHead? { heroHead.isHidden ? nil : heroHead }
    var debugTrayHead: ShiftCalendarTrayHead? { trayHead.isHidden ? nil : trayHead }
    #endif
}
