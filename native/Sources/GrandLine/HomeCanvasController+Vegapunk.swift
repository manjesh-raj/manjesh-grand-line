// Grand Line - native macOS app.
//
// Vegapunk, Phase 6 ("Reach"): Home's Vegapunk card. It lists the first
// calls of Waiting on you, as the page lists them, and a row opens the page
// on that call. It is in Customize for every captain, and a new Operator
// Home does not show it until it is added (the standard set is the hub's own
// five, which the captain reviewed card by card).
//
// **It reads through the shell's one source (GL-23)**, as its own viewer
// (`.home`): while the card is on a Home that is showing, in a visible
// window, with the app unlocked. A read changes the card only when what it
// shows changed (`drawnVegapunkGlance`), and the grid keeps its cards for a
// render that changed only data (P2), so a fleet that keeps moving does not
// flash Home.
//
// **Unknown is never zero (GL-14).** A read that failed with nothing before
// it says so in words with a warning chip, a read that failed over an older
// one keeps the older rows and says how old they are, and a card with no
// source wired says "not read", never "nothing waiting".

import AppKit

extension HomeCanvasController {

    func fillVegapunk(_ content: inout HelmModuleCard.Content) {
        if hiddenModules.contains(.vegapunk) {
            content.subtitle = "hidden"
            content.body = .note("\(DaylightModule.vegapunk.title) is hidden from the sidebar, so Home does not "
                                 + "read the fleet for it.")
            drawnVegapunkGlance = nil
            return
        }
        guard let glance = vegapunkGlance?() else {
            content.subtitle = "not read"
            content.body = .note("The fleet has not been read.")
            drawnVegapunkGlance = nil
            return
        }
        drawnVegapunkGlance = glance
        switch glance.state {
        case .noHome:
            content.subtitle = "no firstmate"
            content.body = .note("No firstmate home on this Mac, so there is no fleet to read.")
            return
        case .notRead:
            content.subtitle = "not read"
            content.body = .note("Not read yet. The fleet is read while this card is on screen.")
            return
        case .reading:
            content.subtitle = "reading"
            content.toolTip = "Reading the fleet\u{2026}"
            content.body = .skeleton(rows: VegapunkReach.glanceRows)
            return
        case .failed:
            content.subtitle = "not read"
            content.chip = .warn("Can't read")
            let said = [glance.stateText ?? "Couldn\u{2019}t read the fleet.", glance.note].compactMap { $0 }
            content.body = .note(said.joined(separator: " "))
            return
        case .shown:
            break
        }
        // The subtitle counts the calls and the chip says what to do about
        // them, so neither repeats the other. Stale rows say how old they
        // are where the Merge queue's card does, in the subtitle.
        let total = glance.total ?? glance.rows.count
        content.toolTip = glance.note
        if glance.isStale {
            content.subtitle = "\(total) waiting" + (glance.asOf.map { " \u{00B7} as of \($0)" } ?? "")
            content.chip = .warn("Can't read")
        } else if total == 0 {
            content.subtitle = "nothing waiting"
        } else {
            content.subtitle = total == 1 ? "1 call waiting" : "\(total) calls waiting"
            content.chip = .warn("needs you")
        }
        // A stale list is never empty: a failed read over nothing waiting
        // is `.failed`, above.
        if glance.rows.isEmpty {
            content.body = .note("Nothing is waiting on you.")
            return
        }
        content.body = .peekRows(glance.rows.map { row -> HelmModulePeekRow in
            let id = row.id
            return HelmModulePeekRow(state: .warn, text: row.title, value: row.kicker,
                                     onOpen: { [weak self] in self?.onOpenVegapunkRow?(id) },
                                     openHelp: "Open this call in \(PlaceName.of(.vegapunk))")
        })
        // As the merge queue's card does: say so when the card shows only
        // the first of more.
        if total > glance.rows.count {
            content.footer = HelmModuleCard.Footer(
                caption: "Showing \(glance.rows.count) of \(total)",
                actionTitle: "All \(total) waiting",
                handler: { [weak self] in self?.onOpenDestination?(.vegapunk) })
        }
    }

    /// Whether the Vegapunk card is drawn on a Home that is showing.
    var vegapunkCardOnHome: Bool {
        guard isViewLoaded, isOnScreen, !view.isHidden else { return false }
        return visibleModules().contains(.vegapunk) && !hiddenModules.contains(.vegapunk)
    }

    /// Says when the card starts or stops being on screen, once for each
    /// change.
    func updateVegapunkDemand() {
        let seen = vegapunkCardOnHome
        guard seen != vegapunkCardSeen else { return }
        vegapunkCardSeen = seen
        onVegapunkCardSeen?(seen)
    }

    /// The shell's source read the fleet. Home renders again only when the
    /// card is on screen and what it shows changed.
    func vegapunkReadingChanged() {
        guard vegapunkCardSeen, let glance = vegapunkGlance?(), glance != drawnVegapunkGlance else { return }
        setNeedsRender()
    }
}
