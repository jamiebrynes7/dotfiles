---
# dotfiles-193n
title: 'Beans board: epic sidebar replaces stacked lanes'
status: completed
type: task
priority: normal
created_at: 2026-12-15T16:10:56Z
updated_at: 2026-12-15T17:21:47Z
---

**Spec:** `docs/specs/2026-12-15-paseo-beans-epic-sidebar.md` — whole spec

## What to build

The beans plugin's board tab gets a collapsible left sidebar for choosing what the board shows: "All", one epic, or "No epic". Epics are grouped by status, and terminal groups start collapsed. The board area then shows a single board for that selection instead of stacking every epic lane. "All" merges every card onto one board, with feature rows from all epics and one shared Other row. The selection and whether the sidebar is open persist per tab. Search, the scrapped/archived toggles and "Collapse features" keep working, scoped to the board on screen.

## Acceptance criteria

- [x] The sidebar lists "All" and "No epic" (always, dimmed at 0), then the epics that have visible cards, grouped under status headings in lane-group order (priority, then title, within a group). Each entry shows its card count, which is a match count while searching
- [x] Selecting an epic shows only that epic's feature rows and Other row, with no header or collapse chevron above them
- [x] Selecting "All" shows one board: feature rows from every epic, ordered by feature status, then priority, then title, plus one shared Other row
- [x] The selected epic stays listed (dimmed, count 0) when toggles or search leave it no visible cards. The board then shows "No beans match" while searching, otherwise "Nothing to show"
- [x] A saved selection naming an epic that isn't in the bean list shows All, without rewriting the saved value
- [x] Sidebar status groups toggle via their heading. Completed and Scrapped start collapsed. A collapsed group still shows the selected entry. Groups are held open with no chevron while searching
- [x] A hide button in the sidebar heading collapses it to a rail holding a show button
- [x] Show scrapped and Show archived sit in a footer pinned to the sidebar's bottom
- [x] Epic titles wrap to two lines, then truncate; a truncated title shows in full in a tooltip after a one-second hover
- [x] The selection (default All) and sidebar visibility (default open) persist in tab state. Tabs saved before this change still load with their existing toggles intact
- [x] "Collapse features" acts only on the rows of the board on screen. It is hidden when that board has no feature rows and disabled while searching
- [x] `shared/layout.test.ts` covers: sidebar entries (membership, grouping, order, counts, "No epic", narrowing by search and toggles), the merged All board, single-epic and "No epic" boards, the matching-epic rule in both views, and the scoped collapse-features helpers. The `paseo-plugin-beans-test` check passes
- [x] Checked by hand with `ts/paseo-demo.sh beans` (the demo seed extended if it lacks several epics across status groups)

## Constraints

- No server or RPC changes. Everything is computed on the client from the existing board response
- The layout module stays pure and client-only. Rules for rows, context cards, search and progress are unchanged
- The board stays read-only. Selecting a sidebar entry doesn't open the epic's detail

## Notes

Lane collapse goes away. Lane keys already saved in the per-tab `collapsed` map are ignored rather than migrated. Group-collapse keys must not be able to clash with bean ids.

## Summary of Changes

The beans board panel now shows one board at a time, chosen from a full-height left sidebar, instead of stacking a collapsible lane per epic.

- `shared/layout.ts`: placement and row-building split out of `layout()`; new `board()` (one epic, No epic, or All merged), `sidebar()` (All/No epic counts and status-grouped epic entries, pinning the selection), `resolveSelection()`, `visibleEntries()` and `groupKey()`. Lane collapse and `laneKey` removed; collapse-features helpers take one board.
- `client/board-panel.tsx`: sidebar with EPICS heading and hide button, All/No epic block, collapsible status groups (terminal ones start closed), footer holding the scrapped/archived switches, and a 32px rail when hidden. Two-line epic titles with a 1 s hover tooltip shown only when truncated. Board header and per-lane chrome removed. Tab state gains `epic` and `sidebarOpen` with defaults.
- Spec updated with the shape settled during the demo (no board header, No epic beside All, footer switches, full-height sidebar and rail, tooltip).
- Tests: 75 layout tests, including the merged All board, per-epic boards, sidebar membership/order/counts/pinning, selection resolution and collapsed-group visibility.
