# 2026-12-28 - The breadcrumb whole and centred

After PR 686 the captain saw "Work › Console" in a pill that was too small, with its first and last letters cut and its text at the top of the pill.
PR 686 had put the crumb label in a plain host view, sized to the label's alignment rect and masked to its bounds, and pinned the label top and bottom.

- `WorkspaceToolbar` 4.0.1 → 4.0.2 (patch): the crumb is its toolbar item's own view again (`WorkspaceCrumbLabel`). It draws its text after the FA-UI-01 inset and 8pt of padding, keeps 8pt before its end, and centres its one line, so the item clips nothing and a pill drawn round it holds the text in its middle.
