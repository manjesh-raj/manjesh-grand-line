// Grand Line - the Tasks page's calendar, as a Schedule-X page.
//
// This is the hand-written half of the bundle. `native/Scripts/build-schedule-x-web.sh`
// bundles it with the pinned packages in `package.json` into one classic IIFE,
// and `ShiftCalendarWebView.swift` is the native half of the bridge below.
//
// What this page owns, and what it does not:
//
//   - It draws. Month, week, day and agenda views, today's highlight, the
//     now-line, and the drag of an event to a new day or time are all
//     Schedule-X's own. The card around them - the round previous and next
//     buttons, the period's title, the view pills, the weekday row and the
//     legend - is this file's, because Schedule-X's own header is a Today
//     button, a view menu and a date field rather than the captain's design.
//     In the sidebar layout that header and the tray's are native views
//     over the page instead (Cal-8, `setHeads`), and the page makes room.
//   - It does not own a single record. Every event (a task or a follow-up)
//     arrives from the native side
//     (`setEvents`), and a drop only *asks* the native side to move the task
//     (`move`). The store decides; the native side then pushes the new events
//     back. A drop the store refuses is undone by that same push, so this page
//     never shows a position the store does not hold. The check on a chip is
//     the same: it asks (`complete`), and the push draws the result. So are a
//     tray row dropped on a day (`place`), a chip dropped on the tray
//     (`unschedule`) and a task typed into a day's quick add (`quickAdd`):
//     each is a request, and the next `setEvents` and `setTray` are the
//     answer.
//
// The palette is the app theme's, never Schedule-X's own Material purple:
// `setTheme` writes the native side's resolved colours over the theme's CSS
// variables (see `applyTheme`).

import 'temporal-polyfill/global'
import {
  createCalendar,
  createViewDay,
  createViewList,
  createViewMonthGrid,
  createViewWeek,
  toDateString,
} from '@schedule-x/calendar'
import { createCalendarControlsPlugin } from '@schedule-x/calendar-controls'
import { createCurrentTimePlugin } from '@schedule-x/current-time'
import { createScrollControllerPlugin } from '@schedule-x/scroll-controller'
// The last MIT release of the official plugin. Schedule-X 4 moved drag and
// drop out of the open-source repository into a paid package; the core still
// calls a `dragAndDrop` plugin through the same three-method interface, and
// this release implements exactly that interface. See ../README.md.
import { createDragAndDropPlugin } from '@schedule-x/drag-and-drop'
import '@schedule-x/theme-default/dist/index.css'
import './task-calendar.css'

const handler = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.grandlineTaskCalendar

function post(message) {
  if (handler) handler.postMessage(message)
}

function reply(callID, ok, extra) {
  post(Object.assign({ type: 'reply', callID, ok }, extra || {}))
}

window.addEventListener('error', (event) => {
  post({ type: 'error', message: String((event && event.message) || 'script error') })
})
window.addEventListener('unhandledrejection', (event) => {
  post({ type: 'error', message: String((event && event.reason) || 'unhandled rejection') })
})

// MARK: Dates
//
// The native side speaks "YYYY-MM-DD" for a day and "YYYY-MM-DD HH:MM" for a
// timed task, in the captain's own time zone - the same two shapes
// `ShiftTask.dueDate` / `dueTime` are stored in.

let timeZone = 'UTC'

function toTemporal(text) {
  if (text.length <= 10) return Temporal.PlainDate.from(text)
  return Temporal.PlainDateTime.from(text.replace(' ', 'T')).toZonedDateTime(timeZone)
}

function pad(n) {
  return String(n).padStart(2, '0')
}

function describe(value) {
  if (value instanceof Temporal.ZonedDateTime) {
    return { day: toDateString(value), time: pad(value.hour) + ':' + pad(value.minute) }
  }
  return { day: toDateString(value), time: null }
}

// MARK: Events

// Event id -> the record behind it, for events the store lets move. `kind`
// is "task" or "followUp"; the native side routes on it. A repeat rule's
// projection moves too, and carries its `slot` (the day the rule puts it
// on), so a drop says which occurrence it moved rather than moving the live
// instance.
const movable = new Map()

// A `gl-menu-N` class -> the occurrence a chip's menu acts on, for the events
// the native side marks `menu` (a repeating task's live chip, its projections
// and its skipped dates). A class for the same reason the check uses one:
// agenda rows carry no `data-event-id`.
const menus = new Map()

// A `gl-ref-N` class -> the record a chip's check completes, for the events
// the native side marks `completable` (a real, open record; never a
// projection). A class rather than the event id because Schedule-X's agenda
// rows carry no `data-event-id`, only the event's additional classes, and a
// class built from a counter is safe whatever characters a hand-edited id
// holds.
const completable = new Map()

// FR5-UI-01 and FR5-UI-03: a `gl-ev-N` class -> the event's start and end
// ("HH:mm"), for every timed event. Schedule-X writes its own times with the
// locale's default hour cycle (its Agenda goes 24-hour for anything but
// en-US), so the page rewrites every time it draws in the user's own clock,
// from the event rather than from Schedule-X's text. A class for the same
// reason the check uses one: Agenda rows carry no `data-event-id`.
const eventTimes = new Map()

function timeOf(stamp) {
  const match = /(\d{2}):(\d{2})$/.exec(String(stamp || ''))
  return match ? match[1] + ':' + match[2] : null
}

function minutesBetween(start, end) {
  try {
    const from = Temporal.PlainDateTime.from(String(start).replace(' ', 'T'))
    const to = Temporal.PlainDateTime.from(String(end).replace(' ', 'T'))
    return from.until(to, { largestUnit: 'minutes' }).minutes
  } catch (error) {
    return Infinity
  }
}

function toCalendarEvent(item) {
  const classes = []
  const start = item.allDay ? null : timeOf(item.start)
  const end = item.allDay ? null : timeOf(item.end)
  if (start) {
    const ref = 'gl-ev-' + eventTimes.size
    eventTimes.set(ref, { start, end: end || start })
    classes.push(ref)
    // FR5-UI-01: under 45 minutes, the one-line chip.
    if (minutesBetween(item.start, item.end) < 45) classes.push('gl-short')
  }
  if (item.projected) classes.push('gl-projected')
  if (item.completed) classes.push('gl-completed')
  if (item.skipped) classes.push('gl-skipped')
  if (item.allDay) classes.push('gl-all-day')
  // F-01: one of the Mac's meetings - read-only, drawn striped.
  if (item.meeting) classes.push('gl-meeting')
  if (item.movable) {
    movable.set(item.id, { id: item.taskID, kind: item.kind || 'task', slot: item.slot || null })
  } else {
    classes.push('gl-fixed')
  }
  if (item.completable) {
    const ref = 'gl-ref-' + completable.size
    completable.set(ref, { id: item.taskID, kind: item.kind || 'task', title: item.title })
    classes.push('gl-completable', ref)
  }
  if (item.menu) {
    const ref = 'gl-menu-' + menus.size
    menus.set(ref, { id: item.taskID, kind: item.kind || 'task', slot: item.slot || null, skipped: !!item.skipped })
    classes.push(ref)
  }
  return {
    id: item.id,
    taskID: item.taskID,
    kind: item.kind || 'task',
    projected: !!item.projected,
    skipped: !!item.skipped,
    title: item.title,
    start: toTemporal(item.start),
    end: toTemporal(item.end),
    calendarId: item.calendarId,
    _options: {
      disableDND: !item.movable,
      disableResize: true,
      additionalClasses: classes,
    },
  }
}

// MARK: The check
//
// Schedule-X draws every chip and agenda row itself, and re-renders them as
// it likes, so the check is added after it draws rather than inside its
// templates: one observer gives every `gl-completable` event a check, and
// takes it off an element Schedule-X has reused for anything else. Which
// record a check finishes is read from its chip's class at click time, never
// remembered on the button, for the same reason.
//
// The check sits inside the chip, so it stops every event the chip listens
// for: a click would otherwise also open the task, a press would start the
// drag timer, and a double-click would reach the day's "new task".

function refOf(chip) {
  for (const name of chip.classList) if (name.startsWith('gl-ref-')) return name
  return null
}

function completeFrom(button) {
  const chip = button.closest('.sx__event')
  const record = chip && completable.get(refOf(chip))
  if (!record) return
  chip.classList.add('is-completing')
  post({ type: 'complete', taskID: record.id, kind: record.kind })
}

function makeCheck() {
  const button = document.createElement('button')
  button.type = 'button'
  button.className = 'gl-check'
  button.draggable = false
  for (const type of ['mousedown', 'mouseup', 'touchstart', 'touchend', 'dblclick', 'keydown']) {
    button.addEventListener(type, (event) => event.stopPropagation())
  }
  button.addEventListener('dragstart', (event) => {
    event.preventDefault()
    event.stopPropagation()
  })
  button.addEventListener('click', (event) => {
    event.preventDefault()
    event.stopPropagation()
    completeFrom(button)
  })
  return button
}

function decorateChecks() {
  for (const stale of document.querySelectorAll('.sx__event:not(.gl-completable) > .gl-check')) stale.remove()
  for (const chip of document.querySelectorAll('.sx__event.gl-completable')) {
    const record = completable.get(refOf(chip))
    if (!record) continue
    let button = chip.querySelector(':scope > .gl-check')
    if (!button) {
      button = makeCheck()
      chip.appendChild(button)
    }
    const label = 'Complete \u201C' + record.title + '\u201D'
    if (button.getAttribute('aria-label') !== label) {
      button.setAttribute('aria-label', label)
      button.title = record.kind === 'followUp' ? 'Mark done' : 'Complete'
    }
  }
}

// MARK: The month chips (UI-03 of full review 4)
//
// A timed chip read "9:30 AM R...": the time took the chip and the title,
// which is what tells tasks apart, was gone. Schedule-X writes the time with
// the locale's hour and minute, so a twelve-hour locale gets its "AM" and
// "PM" back on every render. The chip keeps the short form ("9:30") as a
// leading label in the quiet ink (the stylesheet's), and the title has the
// rest. A twenty-four-hour locale's time is short already and is left alone.

const twelveHour = /^(\d{1,2}[:.]\d{2})\s*[AaPp]\.?\s?[Mm]\.?$/

function shortTime(text) {
  const match = twelveHour.exec(text.trim())
  return match ? match[1] : null
}

// A day's overflow drew Schedule-X's untranslated template, "+ {{n}}
// events": its count never reached the words. It is what is left to see, so
// it says "+2 more", counted here from the events the page was handed, and
// VoiceOver keeps Schedule-X's own label on the same element.
const eventsByDay = new Map()

function countEventsByDay(events) {
  eventsByDay.clear()
  for (const event of events) {
    const day = String(event.start).slice(0, 10)
    eventsByDay.set(day, (eventsByDay.get(day) || 0) + 1)
  }
}

function decorateMonthChips() {
  for (const time of document.querySelectorAll('.sx__month-grid-event-time')) {
    const chip = time.closest('.sx__event')
    const times = chip && eventTimes.get(evRefOf(chip))
    const full = times ? formatClock(times.start) : time.textContent
    const short = shortTime(full) || full
    if (time.textContent !== short) {
      time.title = full
      time.textContent = short
    }
    // FR5-UI-06: "9:30 Platfor..." - the chip drops its time before it cuts
    // the title, since the title is what tells chips apart. Decided from
    // widths that do not depend on the decision, so it cannot flip-flop.
    const title = chip && chip.querySelector('.sx__month-grid-event-title')
    if (!title) continue
    const dropped = chip.classList.contains('gl-time-dropped')
    const timeWidth = textWidth(short, time) + 4
    const room = title.clientWidth + (dropped ? 0 : time.offsetWidth + 4)
    const drop = title.scrollWidth + timeWidth > room + 1
    if (drop !== dropped) chip.classList.toggle('gl-time-dropped', drop)
  }
  for (const more of document.querySelectorAll('.sx__month-grid-day__events-more')) {
    const day = more.closest('.sx__month-grid-day')
    if (!day || !day.dataset.date) continue
    const shown = day.querySelectorAll('.sx__month-grid-event').length
    const hidden = (eventsByDay.get(day.dataset.date) || 0) - shown
    const words = hidden > 0 ? '+' + hidden + ' more' : 'More'
    if (more.textContent !== words) more.textContent = words
  }
}

// MARK: Times in the user's own clock (FR5-UI-03)

// True or false from the native side (the Mac's 12- or 24-hour setting), or
// null for the locale's own default.
let hour12 = null
let clockFormatter = null

function formatClock(hhmm) {
  const [h, m] = String(hhmm).split(':').map(Number)
  if (!clockFormatter) {
    const options = { hour: 'numeric', minute: '2-digit', timeZone: 'UTC' }
    if (hour12 !== null) options.hour12 = hour12
    clockFormatter = new Intl.DateTimeFormat(locale, options)
  }
  return clockFormatter.format(new Date(Date.UTC(2024, 0, 1, h || 0, m || 0)))
}

function evRefOf(chip) {
  for (const name of chip.classList) if (name.startsWith('gl-ev-')) return name
  return null
}

// A text's width in an element's font, without touching the DOM: measuring
// by writing would be a mutation, and the observer would decorate again.
const measureContext = document.createElement('canvas').getContext('2d')

function textWidth(text, element) {
  const style = getComputedStyle(element)
  measureContext.font = style.font || `${style.fontWeight} ${style.fontSize} ${style.fontFamily}`
  return measureContext.measureText(text).width
}

// Schedule-X writes an event's time as one text node after its clock icon.
function setTimeText(element, text) {
  let node = Array.from(element.childNodes).find((child) => child.nodeType === Node.TEXT_NODE)
  if (!node) {
    node = document.createTextNode('')
    element.appendChild(node)
  }
  if (node.nodeValue !== text) node.nodeValue = text
}

// MARK: The time grid's chips (FR5-UI-01)
//
// A 15-minute meeting was a 12px strip with its one line cut in half, a range
// was cut at the chip's edge ("10:00 AM - 10:"), and a two-line title pushed
// the time out of its chip. The grid is 70px an hour now and a chip is at
// least one line tall (the stylesheet). Under 36px Schedule-X draws its own
// one-line chip, title then start time, and the stylesheet keeps the time
// whole and the title ellipsised. A taller chip keeps its range when it fits
// and its start time alone when it does not, and its title takes whole lines
// above the time, never the time's room.

// FA-UI-04 of the 2026-12-23 review: in the week of a 1100pt window a day
// is about 57pt wide. A one-line chip's time then left its title a letter
// ("P. 9:30"), and a taller chip's title broke a syllable a line ("Quarte /
// rly / plannin / g"). Where the chip is placed already says when it starts,
// so a one-line chip too narrow for both drops the time and keeps the title;
// and a title with a word wider than its chip takes one line with an
// ellipsis rather than breaking inside the word.

// The least of a title a one-line chip shows beside its time: three letters
// and the ellipsis.
function titleFloor(title, element) {
  return textWidth(title.trim().slice(0, 3) + '\u2026', element)
}

function setChipClass(chip, name, on) {
  if (chip.classList.contains(name) !== on) chip.classList.toggle(name, on)
}

function decorateTimeGridChips() {
  for (const chip of document.querySelectorAll('.sx__time-grid-event')) {
    const times = eventTimes.get(evRefOf(chip))
    const time = chip.querySelector('.sx__time-grid-event-time')
    if (!times || !time) continue
    const start = formatClock(times.start)
    const compact = chip.querySelector('.sx__title-and-time-compact')
    if (compact || chip.classList.contains('gl-short')) {
      // A chip sharing its column can be narrower than "9:30 AM": the time
      // then drops its AM or PM rather than its digits.
      const row = compact || chip.querySelector('.sx__time-grid-event-inner')
      const text = textWidth(start, time) <= row.clientWidth ? start : shortTime(start) || start
      setTimeText(time, text)
      const title = row.querySelector('.sx__time-grid-event-title')
      const gap = parseFloat(getComputedStyle(row).columnGap) || 4
      const room = row.clientWidth - textWidth(text, time) - gap
      setChipClass(chip, 'gl-time-hidden', !!title && room < titleFloor(title.textContent, title))
      continue
    }
    setChipClass(chip, 'gl-time-hidden', false)
    const range = start + ' \u2013 ' + formatClock(times.end)
    const icon = time.querySelector('svg')
    const full = time.clientWidth
    // The clock's room: as measured while it shows, and its usual 16px while
    // a narrow chip hides it, so whether it shows never decides whether it
    // fits.
    const room = full - (icon ? (icon.getBoundingClientRect().width || 16) + 4 : 0)
    const fits = (text, width) => textWidth(text, time) <= width
    // Too narrow even for the start time beside its clock (FA-UI-04), it
    // drops the clock, as a one-line chip has none, and then its AM or PM.
    setChipClass(chip, 'gl-time-bare', !!icon && !fits(range, room) && !fits(start, room))
    setTimeText(time, fits(range, room) ? range : fits(start, room) ? start
      : fits(start, full) ? start : shortTime(start) || start)
    const title = chip.querySelector('.sx__time-grid-event-inner > .sx__time-grid-event-title')
    const inner = chip.querySelector('.sx__time-grid-event-inner')
    if (!title || !inner) continue
    const widest = Math.max(0, ...title.textContent.split(/\s+/).map((word) => textWidth(word, title)))
    const oneLine = widest > title.clientWidth + 0.5
    setChipClass(chip, 'gl-title-one-line', oneLine)
    const line = parseFloat(getComputedStyle(title).lineHeight) || 16
    const lines = oneLine ? '1' : String(Math.max(1, Math.floor((inner.clientHeight - time.offsetHeight) / line)))
    if (title.style.webkitLineClamp !== lines) title.style.webkitLineClamp = lines
  }
}

// FA-UI-04: whether a title's text breaks a line inside a word - two
// letters of one word on different lines.
function breaksInsideAWord(element) {
  const node = Array.from(element.childNodes).find((child) => child.nodeType === Node.TEXT_NODE)
  if (!node || !node.nodeValue) return false
  const text = node.nodeValue
  const range = document.createRange()
  let previousTop = null
  for (let i = 0; i < text.length; i++) {
    range.setStart(node, i)
    range.setEnd(node, i + 1)
    const rect = range.getBoundingClientRect()
    if (rect.width === 0 && rect.height === 0) continue
    if (previousTop !== null && rect.top > previousTop + 1 && !/\s/.test(text[i - 1]) && !/\s/.test(text[i])) {
      return true
    }
    previousTop = rect.top
  }
  return false
}

// MARK: The Agenda opens at today (FR5-UI-10)
//
// On a Friday the Agenda opened on Tuesday and today was below the fold. The
// days before today fold into one "Earlier this week" row above today's
// heading, which opens them, and only in the period that holds today.
//
// Schedule-X's Preact owns the list, so the page never inserts into it or
// reorders it (that threw "Out-of-order effect" and blanked the list): the
// folded days are hidden by a stylesheet the page owns, and the row is
// appended at the end of today's heading, the same kind of append the checks
// make, and drawn above the date by the stylesheet.

let agendaEarlierOpen = false
const agendaFoldStyle = document.createElement('style')
agendaFoldStyle.id = 'gl-agenda-fold'
document.head.appendChild(agendaFoldStyle)

function startOfWeek(date) {
  return date.subtract({ days: (date.dayOfWeek - firstDayOfWeek + 7) % 7 })
}

function setTextOf(element, text) {
  if (element && element.textContent !== text) setTimeText(element, text)
}

function makeEarlierRow() {
  const row = document.createElement('button')
  row.type = 'button'
  row.className = 'gl-earlier'
  for (const type of ['mousedown', 'mouseup', 'dblclick', 'keydown']) {
    row.addEventListener(type, (event) => event.stopPropagation())
  }
  row.addEventListener('click', (event) => {
    event.stopPropagation()
    agendaEarlierOpen = !agendaEarlierOpen
    queueDecorate()
  })
  return row
}

function decorateAgenda() {
  const wrapper = document.querySelector('.sx__list-wrapper')
  for (const stale of document.querySelectorAll('.gl-earlier')) {
    if (!wrapper || !wrapper.contains(stale)) stale.remove()
  }
  if (!wrapper) {
    if (agendaFoldStyle.textContent) agendaFoldStyle.textContent = ''
    return
  }
  for (const row of wrapper.querySelectorAll('.sx__list-event')) {
    const times = eventTimes.get(evRefOf(row))
    if (!times) continue
    setTextOf(row.querySelector('.sx__list-event-start-time'), formatClock(times.start))
    setTextOf(row.querySelector('.sx__list-event-end-time'), formatClock(times.end))
  }
  const days = Array.from(wrapper.querySelectorAll('.sx__list-day[data-date]'))
  const today = Temporal.Now.plainDateISO(timeZone).toString()
  const range = controls.getRange()
  const holdsToday = range && toDateString(range.start) <= today && today <= toDateString(range.end)
  const past = holdsToday ? days.filter((day) => day.dataset.date < today) : []
  const host = past.length ? days.find((day) => day.dataset.date >= today) : null
  // The row lives in today's heading; with nothing from today on, nothing
  // folds (the earlier days are all there is to see).
  const header = host && host.querySelector('.sx__list-day-header')
  for (const row of wrapper.querySelectorAll('.gl-earlier')) {
    if (row.parentElement !== header) row.remove()
  }
  const fold = header && !agendaEarlierOpen
    ? past.map((day) => `.sx__list-day[data-date="${day.dataset.date}"]`).join(',\n') + ' {\n  display: none;\n}\n'
    : ''
  if (agendaFoldStyle.textContent !== fold) agendaFoldStyle.textContent = fold
  if (!header) return
  let row = header.querySelector(':scope > .gl-earlier')
  if (!row) {
    row = makeEarlierRow()
    header.appendChild(row)
  }
  const weekStart = startOfWeek(Temporal.PlainDate.from(today)).toString()
  const scope = past.every((day) => day.dataset.date >= weekStart) ? 'this week' : 'this month'
  const items = past.reduce((sum, day) => sum + day.querySelectorAll('.sx__list-event').length, 0)
  const words = (agendaEarlierOpen ? 'Hide earlier ' : 'Earlier ') + scope + ' \u00B7 ' + items + (items === 1 ? ' item' : ' items')
  if (row.textContent !== words) row.textContent = words
  const expanded = agendaEarlierOpen ? 'true' : 'false'
  if (row.getAttribute('aria-expanded') !== expanded) row.setAttribute('aria-expanded', expanded)
}

// How many chips a month day shows before "+N more": as many as its cell
// holds at the window's height, and never fewer than one. Schedule-X takes
// one fixed number, and at four the fourth chip and the "+N more" under it
// ran out of the bottom of a day at a laptop's height, where they could not
// be seen or clicked. Measured from a real day: its height, less its date
// and the "+N more" line, over one chip and the gap after it.
const chipHeight = 24
const chipGap = 5
const moreLine = 18

function fitChipsPerDay() {
  const app = controls.$app
  const day = document.querySelector('.sx__month-grid-day')
  if (!app || !day) return
  const header = day.querySelector('.sx__month-grid-day__header')
  const style = getComputedStyle(day)
  const room = day.getBoundingClientRect().height - parseFloat(style.paddingTop) - parseFloat(style.paddingBottom)
    - (header ? header.getBoundingClientRect().height : 0) - moreLine
  if (!(room > 0)) return
  const fits = Math.max(1, Math.floor((room + chipGap) / (chipHeight + chipGap)))
  const options = app.config.monthGridOptions.value
  if (options.nEventsPerDay !== fits) app.config.monthGridOptions.value = { ...options, nEventsPerDay: fits }
}

// A microtask rather than an animation frame: WebKit stops animation frames
// for a page nobody can see, and a chip finished from the Agenda must not
// wait for the window to come forward before its neighbours get their checks.
let decorateQueued = false

function queueDecorate() {
  if (decorateQueued) return
  decorateQueued = true
  queueMicrotask(() => {
    decorateQueued = false
    decorateChecks()
    decorateMonthChips()
    decorateTimeGridChips()
    decorateAgenda()
  })
}

// MARK: The calendar

// Schedule-X 4.0.1 renamed the three hooks the core calls on a drag plugin
// (`create*DragHandler` became `start*Drag`); the arguments are unchanged, and
// the 3.7.3 handlers they construct register their own listeners. So the
// adapter is a rename and nothing more. `ShiftCalendarViewSelfTest` drives a
// real drag in all three grids, which is what catches a later core release
// moving anything the handlers read.
function adaptDragAndDrop(plugin) {
  plugin.startTimeGridDrag = (dependencies, dayBounds) => plugin.createTimeGridDragHandler(dependencies, dayBounds)
  plugin.startDateGridDrag = (dependencies) => plugin.createDateGridDragHandler(dependencies)
  plugin.startMonthGridDrag = (calendarEvent, $app) => plugin.createMonthGridDragHandler(calendarEvent, $app)
  return plugin
}

const controls = createCalendarControlsPlugin()
const currentTime = createCurrentTimePlugin({ fullWeekWidth: false })
// Week and day views draw all 24 hours (a task due at 23:30 must still have
// somewhere to be), and open scrolled to the working morning rather than to
// midnight.
const scrollController = createScrollControllerPlugin({ initialScroll: '07:50' })
const dragAndDrop = adaptDragAndDrop(createDragAndDropPlugin(15))
let calendar = null

function timeAxisFormat() {
  if (hour12 === false) return { hour: '2-digit', minute: '2-digit', hour12: false }
  if (hour12 === true) return { hour: 'numeric', hour12: true }
  return { hour: 'numeric' }
}

function mount(config) {
  timeZone = config.timeZone || 'UTC'
  calendar = createCalendar(
    {
      views: [createViewMonthGrid(), createViewWeek(), createViewDay(), createViewList()],
      defaultView: config.view || 'month-grid',
      locale: config.locale || 'en-US',
      firstDayOfWeek: config.firstDayOfWeek || 1,
      timezone: timeZone,
      isDark: !!config.dark,
      calendars: config.calendars || {},
      events: [],
      monthGridOptions: { nEventsPerDay: 4 },
      // FR5-UI-01: 70px an hour, so a 30-minute event holds one full line
      // (it was 50, and a 15-minute one was a 12px strip). The axis takes
      // the user's own clock (FR5-UI-03).
      weekOptions: { gridHeight: 1680, eventOverlap: false, timeAxisFormatOptions: timeAxisFormat() },
      skipValidation: true,
      // The native app owns the layout, and the view. Left on, Schedule-X
      // switches to Day whenever its wrapper is under 700px - which is every
      // time the shell hides this page, because a hidden page loses its pins
      // and collapses - and the wide branch never switches back, since Day
      // also counts as wide-screen. Leave the page, come back: Day, for good
      // (review #4's R4-BUG-01).
      isResponsive: false,
      callbacks: {
        // "+N more" on a crowded day opens that day. Schedule-X would switch
        // the view itself; going through the pill handler instead is what
        // tells the native side, which only follows a view the captain chose.
        onClickPlusEvents(date) {
          controls.setDate(date)
          selectView('day')
        },
        // The chip's own rectangle rides along, so the native side can open
        // the When panel beside it. Which record gets the panel and which
        // gets its editor is the native side's call.
        // A skipped date has no record to open: its click asks for its menu,
        // which offers it back.
        onEventClick(event, uiEvent) {
          const target = uiEvent && uiEvent.target && uiEvent.target.closest
            ? uiEvent.target.closest('[data-event-id]') : null
          if (event.skipped) {
            const record = target && menus.get(menuRefOf(target))
            if (record) postMenu(record, target)
            return
          }
          post({
            type: 'open',
            taskID: event.taskID,
            kind: event.kind || 'task',
            projected: !!event.projected,
            rect: rectOf(target),
          })
        },
        onDoubleClickDate(date) {
          post({ type: 'add', day: toDateString(date), time: null })
        },
        onDoubleClickDateTime(dateTime) {
          post({ type: 'add', day: toDateString(dateTime), time: pad(dateTime.hour) + ':' + pad(dateTime.minute) })
        },
        onRangeUpdate(range) {
          agendaEarlierOpen = false
          postRange(range)
        },
        onRender($app) {
          postRange($app.calendarState.range.value)
        },
        // The selected date can move without the header's own buttons
        // ("+N more" opens its day), and the header's title has to follow.
        onSelectedDateUpdate() {
          refreshHeader()
        },
        // The plugin already refuses to start a drag on `disableDND`; this is
        // the second gate, so a completed task or a skipped date can never
        // reach `move` whatever the DOM was persuaded to do. A chip the tray
        // just took is refused too: the plugin would otherwise also move it
        // to the last day the pointer crossed on its way there.
        onBeforeEventUpdate(oldEvent) {
          if (unscheduledChip !== null && String(oldEvent.id) === unscheduledChip) return false
          return movable.has(oldEvent.id)
        },
        // A projection's drop names its slot. Whether a repeating task's
        // drop moves only this occurrence or the series from here on is the
        // native side's question to ask.
        onEventUpdate(event) {
          const record = movable.get(event.id)
          if (!record) return
          const at = describe(event.start)
          post({ type: 'move', taskID: record.id, kind: record.kind, slot: record.slot, day: at.day, time: at.time })
        },
      },
    },
    [controls, currentTime, scrollController, dragAndDrop],
  )
  const root = document.getElementById('calendar')
  calendar.render(root)
  // Only the calendar's own subtree, and only structure and classes: the
  // check's own insertions settle in one more pass, because a decorated chip
  // is skipped.
  // Text too: Schedule-X rewrites a chip's time and a day's "+N events" in
  // place, and the short forms are put back on each. A pass that changes
  // nothing changes no text, so it does not wake itself.
  new MutationObserver(queueDecorate).observe(root, {
    subtree: true,
    childList: true,
    characterData: true,
    attributes: true,
    attributeFilter: ['class'],
  })
  // The month's days grow and shrink with the window, and so does what
  // they hold. So do the week's chips, whose fit (`decorateTimeGridChips`)
  // was otherwise only redone on a change to the page's DOM, and stayed
  // whatever the old width had made it (FA-UI-04).
  new ResizeObserver(() => {
    fitChipsPerDay()
    queueDecorate()
  }).observe(root)
  wireHeader()
  renderWeekdays()
  refreshHeader()
}

// An element's place in the page, in CSS pixels from the top left, which is
// the web view's own points at the page's 1x zoom. `null` when there is no
// element to measure.
function rectOf(element) {
  if (!element || !element.getBoundingClientRect) return null
  const r = element.getBoundingClientRect()
  return { x: r.left, y: r.top, width: r.width, height: r.height }
}

// MARK: The chip's menu
//
// A right-click (or a Control-click) on a repeating task's chip or agenda
// row, or a click on a skipped date, asks the native side for that
// occurrence's menu beside it: "Skip this occurrence", or "Restore this
// occurrence" on a skipped date. Which items it holds is the native side's
// call; the page only says which occurrence and where it is.

function menuRefOf(chip) {
  for (const name of chip.classList) if (name.startsWith('gl-menu-')) return name
  return null
}

function postMenu(record, chip) {
  post({ type: 'menu', taskID: record.id, kind: record.kind, slot: record.slot, skipped: record.skipped, rect: rectOf(chip) })
}

document.addEventListener('contextmenu', (event) => {
  const chip = event.target.closest && event.target.closest('.sx__event')
  const record = chip && menus.get(menuRefOf(chip))
  if (!record) return
  event.preventDefault()
  postMenu(record, chip)
})

function postRange(range) {
  refreshHeader()
  // A quick add belongs to a day on screen; a new period has other days.
  closeQuickAdd()
  if (!range) return
  post({
    type: 'range',
    view: controls.getView(),
    date: toDateString(controls.getDate()),
    start: toDateString(range.start),
    end: toDateString(range.end),
  })
}

// MARK: The card's header
//
// Previous and next step by the view's own unit (a month in the month grid
// and the agenda, a week, a day), the title names the period in the
// captain's locale, and the pill for the showing view is the filled one. Every
// change goes through `calendar-controls`, so Schedule-X's own range update
// is what reports the new period to the native side.

let locale = 'en-US'
let firstDayOfWeek = 1

function step(direction) {
  const date = controls.getDate()
  const view = controls.getView()
  let next
  if (view === 'week') next = date.add({ days: 7 * direction })
  else if (view === 'day') next = date.add({ days: direction })
  else next = date.add({ months: direction })
  controls.setDate(next)
}

// The one place the page changes its view, for a pill, for "+N more" and for
// the native side's `setView`. It says so in a `view` message of its own: a
// `range` report only ever moves the period on the native side, so nothing
// Schedule-X does by itself can change the scale behind the captain's back.
function selectView(view) {
  if (!calendar || controls.getView() === view) return
  controls.setView(view)
  post({ type: 'view', view })
  // The scroll controller's `initialScroll` only applies to the first time
  // a time grid mounts. Every later switch to week or day would open at
  // midnight, an empty screen for any task in the working day.
  if (view === 'week' || view === 'day') setTimeout(() => scrollController.scrollTo('07:50'), 0)
  // Month grid and agenda cover the same month, so switching between the two
  // may not move the range and Schedule-X then reports nothing. The native
  // side still needs to hear which view is showing.
  postRange(controls.getRange())
}

// MARK: The native heads (Cal-8)
//
// In the sidebar layout the card's head and the tray's are native views drawn
// over this page (`ShiftCalendarHeroHead`, `ShiftCalendarTrayHead`), fused to
// the top of each. The native side says how tall each one is, and the page
// leaves exactly that much of the card's and the tray's top to it, hides its
// own header and weekday row, and squares the two cards' top corners
// (`html.gl-hero` in task-calendar.css). The heads' arrows reach `step`
// through the bridge, so they page the way the card's own arrows did.

function cssPixels(value) {
  const n = Number(value)
  return Number.isFinite(n) && n >= 0 ? n + 'px' : '0px'
}

function setHeads(heads) {
  const root = document.documentElement
  const on = !!heads.on
  root.classList.toggle('gl-hero', on)
  root.style.setProperty('--gl-hero-card', on ? cssPixels(heads.card) : '0px')
  root.style.setProperty('--gl-hero-tray', on ? cssPixels(heads.tray) : '0px')
}

function wireHeader() {
  document.getElementById('gl-prev').addEventListener('click', () => step(-1))
  document.getElementById('gl-next').addEventListener('click', () => step(1))
  document.getElementById('gl-today').addEventListener('click', () => {
    controls.setDate(Temporal.Now.plainDateISO(timeZone))
  })
  for (const button of document.querySelectorAll('#gl-views [data-view]')) {
    button.addEventListener('click', () => selectView(button.dataset.view))
  }
}

function jsDate(plainDate) {
  // Noon, so no time zone can move it onto a neighbouring day.
  return new Date(Date.UTC(plainDate.year, plainDate.month - 1, plainDate.day, 12))
}

function periodTitle() {
  const view = controls.getView()
  const date = controls.getDate()
  const utc = { timeZone: 'UTC' }
  if (view === 'day') {
    return jsDate(date).toLocaleDateString(locale, { ...utc, weekday: 'long', month: 'long', day: 'numeric', year: 'numeric' })
  }
  if (view === 'week') {
    const range = controls.getRange()
    if (range) {
      const start = jsDate(Temporal.PlainDate.from(toDateString(range.start)))
      const end = jsDate(Temporal.PlainDate.from(toDateString(range.end)))
      const format = new Intl.DateTimeFormat(locale, { ...utc, month: 'short', day: 'numeric', year: 'numeric' })
      return typeof format.formatRange === 'function' ? format.formatRange(start, end) : format.format(start)
    }
  }
  return jsDate(date).toLocaleDateString(locale, { ...utc, month: 'long', year: 'numeric' })
}

function refreshHeader() {
  if (!calendar) return
  const view = controls.getView()
  document.getElementById('gl-title').textContent = periodTitle()
  for (const button of document.querySelectorAll('#gl-views [data-view]')) {
    const on = button.dataset.view === view
    button.classList.toggle('is-active', on)
    button.setAttribute('aria-pressed', on ? 'true' : 'false')
  }
  document.documentElement.dataset.view = view
}

// The month grid's weekday names, once, above the cells rather than inside
// the first week's (Schedule-X's own placement). In the captain's first
// weekday and locale.
function renderWeekdays() {
  const row = document.getElementById('gl-weekdays')
  row.textContent = ''
  // 2024-01-01 was a Monday, which is Schedule-X's weekday 1.
  const monday = Temporal.PlainDate.from('2024-01-01')
  for (let i = 0; i < 7; i++) {
    const day = monday.add({ days: (firstDayOfWeek - 1 + i) % 7 })
    const cell = document.createElement('span')
    cell.textContent = jsDate(day).toLocaleDateString(locale, { timeZone: 'UTC', weekday: 'short' })
    row.appendChild(cell)
  }
}

// What each colour means, from the native side: the same categories the
// events' `calendarId`s name, with the theme's own colours.
function renderLegend(items) {
  const footer = document.getElementById('gl-legend')
  footer.textContent = ''
  for (const item of items || []) {
    const entry = document.createElement('span')
    entry.className = 'gl-legend-item'
    entry.dataset.category = item.id
    const swatch = document.createElement('i')
    // FR5-UI-10: the Mac's meetings are striped, so their swatch is too.
    if (item.striped) {
      swatch.className = 'is-striped'
    } else {
      swatch.style.background = item.container
      swatch.style.borderInlineStartColor = item.main
    }
    entry.appendChild(swatch)
    entry.appendChild(document.createTextNode(item.label))
    footer.appendChild(entry)
  }
}

// MARK: The Unscheduled tray
//
// Beside the card: the open tasks with no date, grouped by project, and the
// overdue ones pinned above them. The native side sends every word and every
// colour (`ShiftCalendarPayload.tray`), so this only builds rows. A row's
// Today and Tomorrow post `schedule` with the button's word, never a date:
// which day "today" is belongs to the native clock. The fold button asks the
// native side, which remembers the choice and sends the tray back folded.

let trayCollapsed = false

function trayButton(label, when, title) {
  const button = document.createElement('button')
  button.type = 'button'
  button.className = 'gl-quick'
  button.dataset.when = when
  button.textContent = label
  if (title) button.title = title
  return button
}

function trayRow(item) {
  const row = document.createElement('div')
  row.className = 'gl-tray-item' + (item.overdue ? ' is-overdue' : '')
  row.dataset.taskId = item.taskID
  row.dataset.kind = item.kind
  row.tabIndex = 0
  row.setAttribute('role', 'button')
  // A row drags onto a day or a time (see "Dragging from the tray").
  row.draggable = true
  const edge = document.createElement('span')
  edge.className = 'gl-tray-edge'
  edge.style.background = item.edge
  const body = document.createElement('div')
  body.className = 'gl-tray-body'
  const title = document.createElement('div')
  title.className = 'gl-tray-title'
  title.textContent = item.title
  const meta = document.createElement('div')
  meta.className = 'gl-tray-meta'
  meta.textContent = item.meta
  const quick = document.createElement('div')
  quick.className = 'gl-tray-quick'
  quick.appendChild(trayButton('Today', 'today'))
  quick.appendChild(trayButton('Tomorrow', 'tomorrow'))
  quick.appendChild(trayButton('Pick\u2026', 'pick', 'Choose a date, a time and a repeat'))
  body.appendChild(title)
  body.appendChild(meta)
  body.appendChild(quick)
  row.appendChild(edge)
  row.appendChild(body)
  return row
}

function trayGroup(title, dot, extraClass) {
  const heading = document.createElement('div')
  heading.className = 'gl-tray-group' + (extraClass ? ' ' + extraClass : '')
  if (dot !== undefined) {
    const swatch = document.createElement('i')
    if (dot) swatch.style.background = dot
    heading.appendChild(swatch)
  }
  heading.appendChild(document.createTextNode(title))
  return heading
}

function renderTray(tray) {
  const aside = document.getElementById('gl-tray')
  const list = document.getElementById('gl-tray-list')
  trayCollapsed = !!tray.collapsed
  aside.hidden = false
  aside.classList.toggle('is-collapsed', trayCollapsed)
  const toggle = document.getElementById('gl-tray-toggle')
  toggle.setAttribute('aria-expanded', trayCollapsed ? 'false' : 'true')
  toggle.setAttribute('aria-label', trayCollapsed ? 'Expand Unscheduled' : 'Collapse Unscheduled')
  document.getElementById('gl-tray-count').textContent = String(tray.count || 0)
  document.getElementById('gl-tray-hint').textContent = tray.hint || ''
  document.getElementById('gl-tray-drop').textContent = tray.dropHint || ''
  list.textContent = ''
  const overdue = tray.overdue || []
  if (overdue.length) {
    list.appendChild(trayGroup(tray.overdueTitle || 'Overdue', undefined, 'is-overdue'))
    for (const item of overdue) list.appendChild(trayRow(item))
  }
  for (const group of tray.groups || []) {
    list.appendChild(trayGroup(group.title + ' \u00B7 ' + group.count, group.dot || ''))
    for (const item of group.items || []) list.appendChild(trayRow(item))
  }
  if (tray.nothing) {
    const none = document.createElement('p')
    none.className = 'gl-tray-nothing'
    none.textContent = tray.nothing
    list.appendChild(none)
  }
  renderEmpty(tray.empty || null)
}

// The first-run state over the grid: open tasks exist and none has a date.
function renderEmpty(empty) {
  const section = document.getElementById('gl-empty')
  document.getElementById('gl-card').classList.toggle('is-empty', !!empty)
  section.hidden = !empty
  if (!empty) return
  document.getElementById('gl-empty-title').textContent = empty.title
  document.getElementById('gl-empty-body').textContent = empty.body
  document.getElementById('gl-empty-new').textContent = empty.newTask
  document.getElementById('gl-empty-list').textContent = empty.openList
}

function wireTray() {
  const list = document.getElementById('gl-tray-list')
  list.addEventListener('click', (event) => {
    const row = event.target.closest('.gl-tray-item')
    if (!row) return
    const button = event.target.closest('.gl-quick')
    if (button) {
      post({
        type: 'schedule',
        taskID: row.dataset.taskId,
        kind: row.dataset.kind,
        when: button.dataset.when,
        rect: rectOf(row),
      })
    } else {
      post({ type: 'open', taskID: row.dataset.taskId, kind: row.dataset.kind })
    }
  })
  list.addEventListener('keydown', (event) => {
    const row = event.target
    if (!row.classList || !row.classList.contains('gl-tray-item')) return
    if (event.key !== 'Enter' && event.key !== ' ') return
    event.preventDefault()
    post({ type: 'open', taskID: row.dataset.taskId, kind: row.dataset.kind })
  })
  document.getElementById('gl-tray-toggle').addEventListener('click', () => {
    post({ type: 'tray', collapsed: !trayCollapsed })
  })
  document.getElementById('gl-empty-new').addEventListener('click', () => post({ type: 'newTask' }))
  document.getElementById('gl-empty-list').addEventListener('click', () => post({ type: 'openList' }))
}

wireTray()

// MARK: Dragging from the tray, and back to it
//
// A tray row is an HTML5 drag source of this page's own, so the grid Schedule-X
// draws is the drop target: a month cell (`.sx__month-grid-day`, the drag
// plugin's own day lookup), a time in Week and Day (`.sx__time-grid-day`, a
// column 24 hours tall) or the all-day row (`.sx__date-grid-day`). A drop
// posts `place` with the day and, for a time slot, the time. Which task may
// land where is the native side's rule (`ShiftCalendarReschedule`).
//
// The other way, a real chip dropped on the tray posts `unschedule`. The
// chip's own drag belongs to the drag plugin - HTML5 in the month grid, mouse
// events in the time grid - so this only notes which chip was pressed, sees
// where the drag ended, and has `onBeforeEventUpdate` refuse the plugin's own
// move of it. A finished task or a skipped date is never pressed here,
// because only `movable` events count. A projection is, and the native side
// refuses it, because a repeating task keeps its date.

const SLOT_MINUTES = 15
const DAY_MINUTES = 24 * 60
// The row being dragged: { taskID, kind }.
let trayDrag = null
// The movable chip under a mouse-down, until that drag ends: { eventID,
// taskID, kind, x, y, moved }.
let pressedChip = null
// The chip the tray just took, so the plugin's own update of it is refused.
let unscheduledChip = null

function shortDay(day) {
  return jsDate(Temporal.PlainDate.from(day)).toLocaleDateString(locale, {
    timeZone: 'UTC',
    weekday: 'short',
    day: 'numeric',
    month: 'short',
  })
}

// The day, and for a time slot the time, under the pointer: `null` when it
// is over nothing a task can be dated to.
function dropTargetAt(element, clientY) {
  if (!element || !element.closest) return null
  const cell = element.closest('.sx__month-grid-day[data-date]')
  if (cell) return { element: cell, day: cell.dataset.date, time: null }
  const column = element.closest('.sx__time-grid-day[data-time-grid-date]')
  if (column) {
    const rect = column.getBoundingClientRect()
    const fraction = Math.min(Math.max((clientY - rect.top) / rect.height, 0), 1)
    const minutes = Math.min(Math.floor((fraction * DAY_MINUTES) / SLOT_MINUTES) * SLOT_MINUTES, DAY_MINUTES - SLOT_MINUTES)
    return {
      element: column,
      day: column.dataset.timeGridDate,
      time: pad(Math.floor(minutes / 60)) + ':' + pad(minutes % 60),
      top: rect.top + (minutes / DAY_MINUTES) * rect.height,
      height: (30 / DAY_MINUTES) * rect.height,
    }
  }
  const allDay = element.closest('.sx__date-grid-day[data-date-grid-date]')
  if (allDay) return { element: allDay, day: allDay.dataset.dateGridDate, time: null }
  return null
}

// The dashed target over the cell or the slot a row would land on, with the
// day (and time) it means. Drawn over the grid, never inside it.
function showDrop(target) {
  const drop = document.getElementById('gl-drop')
  const body = document.querySelector('.gl-body').getBoundingClientRect()
  const rect = target.element.getBoundingClientRect()
  const top = target.time ? target.top : rect.top
  const height = target.time ? Math.max(target.height, 26) : rect.height
  drop.style.left = rect.left - body.left + 'px'
  drop.style.top = top - body.top + 'px'
  drop.style.width = rect.width + 'px'
  drop.style.height = height + 'px'
  drop.classList.toggle('is-slot', !!target.time)
  document.getElementById('gl-drop-label').textContent = target.time
    ? target.time + ' \u00B7 ' + shortDay(target.day)
    : 'Drop to schedule ' + shortDay(target.day)
  drop.dataset.day = target.day
  drop.dataset.time = target.time || ''
  drop.hidden = false
}

function hideDrop() {
  const drop = document.getElementById('gl-drop')
  drop.hidden = true
  drop.dataset.day = ''
  drop.dataset.time = ''
}

function setTrayDropTarget(on) {
  document.getElementById('gl-tray').classList.toggle('is-drop-target', on)
}

function insideTray(x, y) {
  const tray = document.getElementById('gl-tray')
  if (tray.hidden) return false
  const r = tray.getBoundingClientRect()
  return x >= r.left && x <= r.right && y >= r.top && y <= r.bottom
}

function endTrayDrag() {
  if (!trayDrag) return
  for (const row of document.querySelectorAll('.gl-tray-item.is-dragging')) row.classList.remove('is-dragging')
  trayDrag = null
  hideDrop()
}

function unscheduleChip(chip) {
  unscheduledChip = chip.eventID
  post({ type: 'unschedule', taskID: chip.taskID, kind: chip.kind })
  // Long enough for the plugin's own drop to ask and be refused, and no
  // longer: the store's answer redraws the chip or takes it away.
  setTimeout(() => {
    if (unscheduledChip === chip.eventID) unscheduledChip = null
  }, 1000)
}

function wireDragging() {
  const list = document.getElementById('gl-tray-list')
  const tray = document.getElementById('gl-tray')

  list.addEventListener('dragstart', (event) => {
    const row = event.target.closest && event.target.closest('.gl-tray-item')
    if (!row) return
    closeQuickAdd()
    trayDrag = { taskID: row.dataset.taskId, kind: row.dataset.kind }
    row.classList.add('is-dragging')
    if (event.dataTransfer) {
      event.dataTransfer.effectAllowed = 'move'
      event.dataTransfer.setData('text/plain', row.querySelector('.gl-tray-title').textContent)
    }
  })
  list.addEventListener('dragend', endTrayDrag)

  document.addEventListener('dragover', (event) => {
    if (!trayDrag) return
    const target = dropTargetAt(event.target, event.clientY)
    if (!target) {
      hideDrop()
      return
    }
    event.preventDefault()
    if (event.dataTransfer) event.dataTransfer.dropEffect = 'move'
    showDrop(target)
  })
  document.addEventListener('drop', (event) => {
    if (!trayDrag) return
    event.preventDefault()
    const target = dropTargetAt(event.target, event.clientY)
    if (target) post({ type: 'place', taskID: trayDrag.taskID, kind: trayDrag.kind, day: target.day, time: target.time })
    endTrayDrag()
  })

  // A chip dragged in the month grid: HTML5, so the tray is a real drop
  // target. `drop` fires before the plugin's own `dragend`.
  tray.addEventListener('dragover', (event) => {
    if (trayDrag || !pressedChip) return
    event.preventDefault()
    if (event.dataTransfer) event.dataTransfer.dropEffect = 'move'
    setTrayDropTarget(true)
  })
  tray.addEventListener('dragleave', (event) => {
    if (!event.relatedTarget || !tray.contains(event.relatedTarget)) setTrayDropTarget(false)
  })
  tray.addEventListener('drop', (event) => {
    if (trayDrag || !pressedChip) return
    event.preventDefault()
    event.stopPropagation()
    setTrayDropTarget(false)
    unscheduleChip(pressedChip)
  })

  // Which chip a drag started on, read before the plugin sees the press.
  document.addEventListener(
    'mousedown',
    (event) => {
      const el = event.target.closest && event.target.closest('.sx__event[data-event-id]')
      const record = el && movable.get(el.dataset.eventId)
      pressedChip = record
        ? { eventID: el.dataset.eventId, taskID: record.id, kind: record.kind, x: event.clientX, y: event.clientY, moved: false }
        : null
    },
    true,
  )
  // A chip dragged in the time grid: mouse events, so the tray is found by
  // where the pointer is when the button comes up.
  document.addEventListener('mousemove', (event) => {
    if (!pressedChip || !(event.buttons & 1)) return
    if (Math.abs(event.clientX - pressedChip.x) + Math.abs(event.clientY - pressedChip.y) > 4) pressedChip.moved = true
    if (pressedChip.moved) setTrayDropTarget(insideTray(event.clientX, event.clientY))
  })
  document.addEventListener(
    'mouseup',
    (event) => {
      const chip = pressedChip
      if (!chip) return
      setTrayDropTarget(false)
      if (chip.moved && insideTray(event.clientX, event.clientY)) unscheduleChip(chip)
      // After the plugin's own handlers, which run on this same event.
      setTimeout(() => {
        if (pressedChip === chip) pressedChip = null
      }, 0)
    },
    true,
  )
  document.addEventListener('dragend', () => {
    setTrayDropTarget(false)
    const chip = pressedChip
    setTimeout(() => {
      if (pressedChip === chip) pressedChip = null
    }, 0)
  })
}

wireDragging()

// MARK: Quick add in a day
//
// Hovering a day in the month grid shows a small + beside its date. It opens
// a title field over that day. The native side reads what is typed with the
// app's own title parser and answers with what it understood - the day, a
// time, a repeat rule - as pills under the field (`setQuickAddHint`). Return
// adds the task, Command-Return opens the full sheet with everything filled
// in, and Escape closes the field. The day belongs to the cell; which day
// "tomorrow" or "every tue" means belongs to the native clock and parser.

let quickAdd = null // { day, seq }
let hoverDay = null

function placeCellAdd(cell) {
  const button = document.getElementById('gl-cell-add')
  const body = document.querySelector('.gl-body').getBoundingClientRect()
  const rect = cell.getBoundingClientRect()
  button.style.left = rect.right - body.left - 30 + 'px'
  button.style.top = rect.top - body.top + 9 + 'px'
  button.dataset.day = cell.dataset.date
  button.setAttribute('aria-label', 'Add a task on ' + shortDay(cell.dataset.date))
  button.hidden = false
}

function hideCellAdd() {
  const button = document.getElementById('gl-cell-add')
  button.hidden = true
  hoverDay = null
}

function openQuickAdd(day) {
  const cell = document.querySelector(`.sx__month-grid-day[data-date="${day}"]`)
  if (!cell) return
  hideCellAdd()
  const panel = document.getElementById('gl-quick-add')
  const input = document.getElementById('gl-quick-add-input')
  const bodyEl = document.querySelector('.gl-body')
  const body = bodyEl.getBoundingClientRect()
  const rect = cell.getBoundingClientRect()
  const width = Math.max(rect.width - 8, 220)
  const left = Math.min(rect.left - body.left + 4, body.width - width - 4)
  panel.style.left = Math.max(left, 4) + 'px'
  panel.style.top = rect.top - body.top + 32 + 'px'
  panel.style.width = width + 'px'
  panel.dataset.day = day
  input.value = ''
  input.placeholder = 'New task on ' + shortDay(day)
  document.getElementById('gl-quick-add-keys').textContent = '\u21A9 add \u00B7 \u2318\u21A9 details'
  quickAdd = { day, seq: 0 }
  renderQuickAddPills([])
  panel.hidden = false
  input.focus()
}

function closeQuickAdd() {
  if (!quickAdd) return
  quickAdd = null
  const panel = document.getElementById('gl-quick-add')
  panel.hidden = true
  panel.dataset.day = ''
  document.getElementById('gl-quick-add-input').value = ''
  renderQuickAddPills([])
}

function renderQuickAddPills(pills) {
  const row = document.getElementById('gl-quick-add-pills')
  row.textContent = ''
  for (const pill of pills) {
    const chip = document.createElement('b')
    chip.className = 'gl-quick-add-pill'
    if (pill.kind) chip.dataset.kind = pill.kind
    chip.textContent = pill.label
    row.appendChild(chip)
  }
}

function wireQuickAdd() {
  document.addEventListener('mouseover', (event) => {
    if (quickAdd || trayDrag || pressedChip || controls.getView() !== 'month-grid') return
    if (event.target.closest && event.target.closest('#gl-cell-add')) return
    const cell = event.target.closest && event.target.closest('.sx__month-grid-day[data-date]')
    if (!cell) {
      if (hoverDay) hideCellAdd()
      return
    }
    if (hoverDay === cell.dataset.date) return
    hoverDay = cell.dataset.date
    placeCellAdd(cell)
  })
  document.querySelector('.gl-body').addEventListener('mouseleave', hideCellAdd)
  document.getElementById('gl-cell-add').addEventListener('click', (event) => {
    event.stopPropagation()
    openQuickAdd(event.currentTarget.dataset.day)
  })

  const input = document.getElementById('gl-quick-add-input')
  input.addEventListener('input', () => {
    if (!quickAdd) return
    quickAdd.seq += 1
    const text = input.value
    if (!text.trim()) {
      renderQuickAddPills([])
      return
    }
    post({ type: 'quickAddParse', day: quickAdd.day, text, seq: quickAdd.seq })
  })
  input.addEventListener('keydown', (event) => {
    if (!quickAdd) return
    if (event.key === 'Escape') {
      event.preventDefault()
      closeQuickAdd()
      return
    }
    if (event.key !== 'Enter' || event.isComposing) return
    event.preventDefault()
    const text = input.value.trim()
    if (!text) return
    post({ type: 'quickAdd', day: quickAdd.day, text, details: !!event.metaKey })
    closeQuickAdd()
  })
  // Clicking away from an empty field puts it away. A field with words in
  // it stays until Return or Escape, so a stray click loses nothing.
  input.addEventListener('blur', () => {
    if (quickAdd && !input.value.trim()) setTimeout(() => {
      if (document.activeElement !== input && !input.value.trim()) closeQuickAdd()
    }, 0)
  })
}

wireQuickAdd()

function visible(id) {
  const el = document.getElementById(id)
  return !!el && !el.hidden && getComputedStyle(el).display !== 'none'
}

// MARK: Theme
//
// Schedule-X themes itself through CSS variables declared on `:root` and
// again on `.is-dark`. One injected rule at `:root, :root .is-dark` beats both
// on specificity, so the dark register cannot quietly fall back to the
// default theme's purple, and the date picker's teleported popup (which is not
// inside the calendar wrapper) picks the same values up from `:root`.

const themeStyle = document.createElement('style')
themeStyle.id = 'gl-theme'
document.head.appendChild(themeStyle)

function applyTheme(theme) {
  const lines = Object.keys(theme.vars)
    .sort()
    .map((key) => `  ${key}: ${theme.vars[key]};`)
  themeStyle.textContent = `:root,\n:root .is-dark {\n${lines.join('\n')}\n}\n`
  document.documentElement.dataset.theme = theme.dark ? 'dark' : 'light'
  if (theme.legend) renderLegend(theme.legend)
  if (calendar) {
    calendar.setTheme(theme.dark ? 'dark' : 'light')
    if (theme.calendars) controls.setCalendars(theme.calendars)
  }
}

// MARK: Bridge

function guarded(fn) {
  return (callID, payload) => {
    try {
      const extra = fn(payload || {})
      reply(callID, true, extra)
    } catch (error) {
      reply(callID, false, { message: String((error && error.message) || error) })
    }
  }
}

window.GrandLineTaskCalendar = {
  // The first call, once the page reports ready. The page draws nothing until
  // it arrives, because the time zone, the locale, the first weekday and the
  // theme all decide what the first render looks like.
  configure: guarded((payload) => {
    if (calendar) return { alreadyMounted: true }
    locale = payload.locale || 'en-US'
    hour12 = typeof payload.hour12 === 'boolean' ? payload.hour12 : null
    clockFormatter = null
    firstDayOfWeek = payload.firstDayOfWeek || 1
    // Which of the month grid's columns are the weekend
    // (task-calendar.css's `data-first-day` rules).
    document.documentElement.dataset.firstDay = String(firstDayOfWeek)
    if (payload.theme) applyTheme(payload.theme)
    mount(payload)
    return {}
  }),

  setTheme: guarded((payload) => {
    applyTheme(payload)
  }),

  setEvents: guarded((payload) => {
    movable.clear()
    completable.clear()
    menus.clear()
    eventTimes.clear()
    const events = (payload.events || []).map(toCalendarEvent)
    // FR5-UI-10: the legend names meetings while there are some to name.
    document.documentElement.dataset.meetings = (payload.events || []).some((item) => item.meeting) ? '1' : '0'
    if (payload.calendars) controls.setCalendars(payload.calendars)
    countEventsByDay(events)
    calendar.events.set(events)
    // A chip Schedule-X keeps across the set keeps its element, so the
    // observer may see nothing change; the new refs still need checking.
    queueDecorate()
    return { count: events.length }
  }),

  setTray: guarded((payload) => {
    renderTray(payload)
    return { rows: document.querySelectorAll('#gl-tray-list .gl-tray-item').length }
  }),

  setView: guarded((payload) => {
    selectView(payload.view)
  }),

  // The native parser's reading of the quick-add field, for the text whose
  // `seq` it names. An answer to an older keystroke is dropped.
  setQuickAddHint: guarded((payload) => {
    if (!quickAdd || payload.seq !== quickAdd.seq) return { applied: false }
    renderQuickAddPills(payload.pills || [])
    return { applied: true }
  }),

  showDate: guarded((payload) => {
    controls.setDate(Temporal.PlainDate.from(payload.date))
  }),

  // The native head's previous and next arrows: the card's own `step`.
  step: guarded((payload) => {
    step(payload.direction < 0 ? -1 : 1)
  }),

  // The native heads' heights, or `on: false` for the page's own header.
  setHeads: guarded((payload) => {
    setHeads(payload)
    return { on: document.documentElement.classList.contains('gl-hero') }
  }),

  // Paused while the destination is hidden: the now-line's once-a-minute
  // timer is the one timer this page owns, and CSS transitions stop too.
  suspend: guarded(() => {
    document.documentElement.classList.add('gl-suspended')
    if (currentTime.timeout) {
      clearTimeout(currentTime.timeout)
      currentTime.timeout = null
    }
  }),

  resume: guarded(() => {
    document.documentElement.classList.remove('gl-suspended')
    if (calendar && typeof currentTime.setIndicator === 'function') currentTime.setIndicator()
  }),

  // What is on screen, read back from the DOM rather than from the model, so
  // a caller asking "did it render" is answered by the render.
  state: guarded(() => {
    const range = controls.getRange()
    return {
      view: controls.getView(),
      date: toDateString(controls.getDate()),
      start: range ? toDateString(range.start) : null,
      end: range ? toDateString(range.end) : null,
      dark: document.documentElement.dataset.theme === 'dark',
      renderedEvents: document.querySelectorAll('.sx__event').length,
      todayCells: document.querySelectorAll('.sx__month-grid-day__header-date.sx__is-today, .sx__week-grid__date--is-today').length,
      title: document.getElementById('gl-title').textContent,
      activePill: (document.querySelector('#gl-views .is-active') || {}).dataset?.view || null,
      weekdays: Array.from(document.querySelectorAll('#gl-weekdays span')).map((el) => el.textContent),
      legend: Array.from(document.querySelectorAll('#gl-legend .gl-legend-item')).map((el) => el.dataset.category),
      // FR5-UI-10: the legend's items that draw, and the meeting swatch's stripe.
      legendShown: Array.from(document.querySelectorAll('#gl-legend .gl-legend-item'))
        .filter((el) => getComputedStyle(el).display !== 'none').map((el) => el.dataset.category),
      // FR5-UI-01: each time-grid chip as drawn - its height, its time, and
      // whether the time or the title runs past the chip.
      timeChips: Array.from(document.querySelectorAll('.sx__time-grid-event')).map((el) => {
        const time = el.querySelector('.sx__time-grid-event-time')
        const title = el.querySelector('.sx__time-grid-event-title')
        const chip = el.getBoundingClientRect()
        const timeBox = time ? time.getBoundingClientRect() : null
        return {
          id: el.dataset.eventId,
          height: chip.height,
          compact: !!el.querySelector('.sx__title-and-time-compact') || el.classList.contains('gl-short'),
          time: time ? time.textContent : null,
          timeCut: time ? (time.scrollWidth > time.clientWidth + 1 || timeBox.bottom > chip.bottom + 0.5
            || timeBox.right > chip.right + 0.5 || timeBox.width < 1) : false,
          titleCut: title ? title.getBoundingClientRect().bottom > chip.bottom + 0.5 : false,
          // FA-UI-04: what a narrow column did to the chip.
          width: chip.width,
          timeHidden: time ? getComputedStyle(time).display === 'none' : false,
          titleOneLine: el.classList.contains('gl-title-one-line'),
          titleBreaksWord: title ? breaksInsideAWord(title) : false,
          titleWidth: title ? title.getBoundingClientRect().width : 0,
        }
      }),
      // FR5-UI-06: each month chip's time, and whether it was dropped.
      monthTimes: Array.from(document.querySelectorAll('.sx__month-grid-event')).map((el) => ({
        id: el.dataset.eventId,
        dropped: el.classList.contains('gl-time-dropped'),
        time: (el.querySelector('.sx__month-grid-event-time') || {}).textContent || null,
      })),
      // FR5-UI-10: the Agenda's first day that shows, and its fold row.
      agendaDays: Array.from(document.querySelectorAll('.sx__list-day[data-date]'))
        .filter((el) => getComputedStyle(el).display !== 'none').map((el) => el.dataset.date),
      agendaEarlier: (document.querySelector('.gl-earlier') || {}).textContent || null,
      agendaTimes: Array.from(document.querySelectorAll('.sx__list-event-start-time')).map((el) => el.textContent),
      axisLabels: Array.from(document.querySelectorAll('.sx__week-grid__hour-text')).slice(8, 10).map((el) => el.textContent),
      dimmedCells: document.querySelectorAll('.sx__month-grid-day.is-leading-or-trailing').length,
      // Each month-grid chip's accent edge names its category's colour
      // variable, so a caller can see which category a chip was drawn as.
      chipEdges: Array.from(document.querySelectorAll('.sx__month-grid-event')).map((el) => el.style.borderInlineStart),
      // The tray and the empty state, as drawn.
      trayVisible: visible('gl-tray'),
      trayCollapsed: document.getElementById('gl-tray').classList.contains('is-collapsed'),
      trayCount: document.getElementById('gl-tray-count').textContent,
      trayRows: Array.from(document.querySelectorAll('#gl-tray-list .gl-tray-item')).map((el) => el.dataset.taskId),
      trayOverdueRows: Array.from(document.querySelectorAll('#gl-tray-list .gl-tray-item.is-overdue')).map(
        (el) => el.dataset.taskId,
      ),
      trayGroups: Array.from(document.querySelectorAll('#gl-tray-list .gl-tray-group')).map((el) => el.textContent),
      // The checks, as drawn: the record each one would complete, and how
      // many sit on a projection (which must be none).
      checks: Array.from(document.querySelectorAll('.sx__event > .gl-check')).map((button) => {
        const record = completable.get(refOf(button.parentElement))
        return record ? record.id : null
      }),
      projectedChecks: document.querySelectorAll('.sx__event.gl-projected .gl-check').length,
      // Skipped dates, and the chips that offer a menu, as drawn.
      skipped: Array.from(document.querySelectorAll('.sx__month-grid-event.gl-skipped')).map((el) => el.dataset.eventId),
      menuChips: Array.from(document.querySelectorAll('.sx__month-grid-event')).filter((el) => menuRefOf(el)).map(
        (el) => el.dataset.eventId,
      ),
      emptyVisible: visible('gl-empty'),
      emptyTitle: document.getElementById('gl-empty-title').textContent,
      // Dragging and quick add, as drawn.
      trayDraggableRows: document.querySelectorAll('#gl-tray-list .gl-tray-item[draggable="true"]').length,
      trayDropHint: document.getElementById('gl-tray-drop').textContent,
      trayDropTarget: document.getElementById('gl-tray').classList.contains('is-drop-target'),
      dropVisible: visible('gl-drop'),
      dropLabel: document.getElementById('gl-drop-label').textContent,
      cellAddVisible: visible('gl-cell-add'),
      cellAddDay: document.getElementById('gl-cell-add').dataset.day || null,
      quickAddOpen: visible('gl-quick-add'),
      quickAddDay: document.getElementById('gl-quick-add').dataset.day || null,
      quickAddFocused: document.activeElement === document.getElementById('gl-quick-add-input'),
      quickAddPills: Array.from(document.querySelectorAll('#gl-quick-add-pills .gl-quick-add-pill')).map((el) => el.textContent),
      // The native heads (Cal-8), as the page laid itself out around them:
      // the card's and the tray's rectangles, whether the page's own header
      // and weekday row still draw, a week's day numbers, and each
      // of that week's cell fills, so a caller can see the weekend shaded.
      // The second week, which is always the month's own days.
      hero: document.documentElement.classList.contains('gl-hero'),
      headVisible: getComputedStyle(document.querySelector('.gl-head')).display !== 'none',
      weekdaysVisible: visible('gl-weekdays'),
      cardRect: rectOf(document.getElementById('gl-card')),
      trayRect: visible('gl-tray') ? rectOf(document.getElementById('gl-tray')) : null,
      trayHeadVisible: getComputedStyle(document.querySelector('.gl-tray-head')).display !== 'none',
      trayToggleVisible: visible('gl-tray-toggle'),
      cardTopRadius: getComputedStyle(document.getElementById('gl-card')).borderTopLeftRadius,
      weekNumbers: Array.from((document.querySelectorAll('.sx__month-grid-week')[1] || { children: [] }).children).map(
        (el) => rectOf(el.querySelector('.sx__month-grid-day__header-date')),
      ),
      weekFills: Array.from((document.querySelectorAll('.sx__month-grid-week')[1] || { children: [] }).children).map(
        (el) => getComputedStyle(el, '::before').backgroundColor,
      ),
    }
  }),
}

post({ type: 'ready' })
