# 2026-12-07 - The app bar's Search, small and beside the shortcuts

After Hs-5's app bar shipped, the captain found its centred Search field too big and asked for "a small one beside (before)" the Console, Connections and Calendar capsule (`fm/grandline-search-compact`).

- `WorkspaceToolbar` 3.0.0 → 4.0.0 (major): `setRoom(_:)`, `searchWidth(forRoom:scale:)`, `searchWidths`, `searchWidthBreaks`, `searchBaseWidth` and `searchShortPlaceholder` were removed, and `searchPlaceholder` is now "Search". Search is no longer the toolbar's centred item. It is placed just before the Open group, with a space after it, so it draws as its own capsule beside the shortcuts. It is a 150pt field (glyph, "Search" and ⌘K, scaled with the text) from the compact breakpoint up, and its glyph alone below it, which is the compact toolbar's fold step from before Hs-5. The defaults hold one flexible space instead of two, and a running focus timer's chip sits just before Search.
