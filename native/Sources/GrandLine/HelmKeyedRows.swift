// Grand Line - native macOS app.
//
// P2 of the Grand Line vs Automic Vault polish report: refresh in place
// instead of rebuilding.
//
// Most of this app's lists are an `NSStackView` of rows that every refresh
// emptied and refilled - 61 teardown loops in 46 files by the report's count.
// A refresh that rebuilds a row it could have updated throws away the row's
// own state (a hover, a focus, a half-typed reply), re-registers its theme
// observer, re-solves its constraints, and makes the list flash.
//
// This is the one reconciler for that shape: rows are keyed by a stable id,
// a row whose key is still in the list is **updated in place**, only a new key
// builds a row, only a key that left removes one, and rows are moved only
// when their order changed. The first fill builds everything, as before; a
// row that appears after that fades in on the motion table's state duration
// (instant under Reduce Motion). A row that leaves goes at once, so the list's
// arranged subviews - which suites and the key view loop read - always match
// the data synchronously.
//
// `update` must fully configure a row from its item, because it runs for new
// and reused rows alike: that is what makes "updated in place" and "built
// fresh" render the same.
//
// **A moved row never leaves its stack.** Reordering takes a row out of the
// stack's arranged list and puts it back, but it stays a subview the whole
// time, so a row holding the keyboard keeps it through any reconcile that
// keeps its key (FA-PF-01 of the 2026-12-23 review: the Vegapunk desk lost
// a focused row on every fleet read before it reconciled).
//
// **Separators** (1.1.0). A list whose hairlines belong to the list rather
// than to the rows (`HelmFlatList`) passes `separator`. Each row then gets
// one, above it, kept by the row's key: none above the first row unless
// `separatesFirst`, so a row that becomes first loses its line and a row
// that stops being first gains one, and no list can show a doubled or a
// dangling line. A separator is never one of `orderedRows`.

import AppKit

final class HelmKeyedRows {

    private weak var stack: NSStackView?
    private(set) var rowsByKey: [String: NSView] = [:]
    private var placeholder: NSView?
    private var hasFilled = false
    /// Views already pinned to the stack's width, so a move never adds a
    /// second tie.
    private var tied = Set<ObjectIdentifier>()
    /// Each row's separator, by the row's key, while the row has one.
    private var separatorsByKey: [String: NSView] = [:]

    init(stack: NSStackView) {
        self.stack = stack
    }

    /// The rows in display order, as the stack holds them now.
    var orderedRows: [NSView] {
        let separators = Set(separatorsByKey.values.map(ObjectIdentifier.init))
        return stack?.arrangedSubviews.filter { $0 !== placeholder && !separators.contains(ObjectIdentifier($0)) } ?? []
    }

    /// The separators in display order, as the stack holds them now.
    var orderedSeparators: [NSView] {
        let separators = Set(separatorsByKey.values.map(ObjectIdentifier.init))
        return stack?.arrangedSubviews.filter { separators.contains(ObjectIdentifier($0)) } ?? []
    }

    /// Reconcile the stack against `items`, in order.
    ///
    /// - Parameters:
    ///   - key: a stable identity for an item - the same thing keeps the same
    ///     key across refreshes.
    ///   - make: builds the row for a key seen for the first time.
    ///   - update: configures a row (new or reused) for its item.
    ///   - placeholder: shown in place of the rows when `items` is empty;
    ///     built once and kept.
    ///   - tiesWidth: pins each row's width to the stack's, once, when built.
    ///   - tiePriority: that tie's priority. A list that can span the page
    ///     passes one under the window's own 500 (gotcha (13)).
    ///   - separator: builds a row's separator. Nil, the default, puts none.
    ///   - separatesFirst: whether the first row has one too.
    ///   - fadesIn: whether a row that appears after the first fill fades
    ///     in. A list that never animated its rows passes false.
    func reconcile<Item>(_ items: [Item],
                         key: (Item) -> String,
                         make: (Item) -> NSView,
                         update: (NSView, Item) -> Void,
                         placeholder makePlaceholder: (() -> NSView)? = nil,
                         tiesWidth: Bool = true,
                         tiePriority: NSLayoutConstraint.Priority = .required,
                         separator makeSeparator: (() -> NSView)? = nil,
                         separatesFirst: Bool = false,
                         fadesIn: Bool = true) {
        guard let stack else { return }
        var desired: [NSView] = []
        var seen = Set<String>()
        var built: [NSView] = []
        var wantedSeparators = Set<String>()
        for item in items {
            let id = key(item)
            guard seen.insert(id).inserted else { continue }   // a duplicate key shows once
            let row: NSView
            if let existing = rowsByKey[id] {
                row = existing
            } else {
                row = make(item)
                rowsByKey[id] = row
                built.append(row)
            }
            update(row, item)
            if let makeSeparator, !desired.isEmpty || separatesFirst {
                let line = separatorsByKey[id] ?? makeSeparator()
                separatorsByKey[id] = line
                wantedSeparators.insert(id)
                desired.append(line)
            }
            desired.append(row)
        }
        for (id, row) in rowsByKey where !seen.contains(id) {
            rowsByKey[id] = nil
            tied.remove(ObjectIdentifier(row))
            if row.superview === stack {
                stack.removeArrangedSubview(row)
                row.removeFromSuperview()
            }
        }
        for (id, line) in separatorsByKey where !wantedSeparators.contains(id) {
            separatorsByKey[id] = nil
            tied.remove(ObjectIdentifier(line))
            if line.superview === stack {
                stack.removeArrangedSubview(line)
                line.removeFromSuperview()
            }
        }

        if desired.isEmpty, let makePlaceholder {
            let shown = placeholder ?? makePlaceholder()
            if placeholder == nil {
                placeholder = shown
                if tiesWidth { shown.translatesAutoresizingMaskIntoConstraints = false }
            }
            desired = [shown]
        } else if let placeholder, placeholder.superview === stack {
            stack.removeArrangedSubview(placeholder)
            placeholder.removeFromSuperview()
        }

        // Anything arranged that is no longer wanted (a row from before this
        // reconciler owned the stack, or the placeholder) comes out.
        for view in stack.arrangedSubviews where !desired.contains(where: { $0 === view }) {
            stack.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        // Then put the wanted views in order, moving only what is out of place.
        for (index, view) in desired.enumerated() {
            let arranged = stack.arrangedSubviews
            if index < arranged.count, arranged[index] === view { continue }
            if view.superview === stack { stack.removeArrangedSubview(view) }
            stack.insertArrangedSubview(view, at: min(index, stack.arrangedSubviews.count))
            if tiesWidth, tied.insert(ObjectIdentifier(view)).inserted {
                let tie = view.widthAnchor.constraint(equalTo: stack.widthAnchor)
                tie.priority = tiePriority
                tie.isActive = true
            }
        }

        if hasFilled, fadesIn {
            for row in built {
                row.alphaValue = 0
                HelmMotion.fade(row, to: 1, duration: HelmMotion.stateDuration, animated: true)
            }
        }
        hasFilled = true
    }
}
