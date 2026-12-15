# Epic sidebar on the beans board — spec

Date: 2026-12-15
Supersedes: docs/specs/2026-11-12-paseo-beans-feature-rows.md §Toolbar (the button now acts on the selected board, and lane collapse no longer exists); lane stacking and lane collapse from docs/specs/2026-11-05-paseo-beans-plugin.md

This spec replaces the stacked epic lanes on the beans plugin's board (`ts/paseo-plugin-beans/`)
with a collapsible sidebar. You pick one epic in the sidebar, or "All", and the board shows only
that. Feature rows, search, the toggles and the detail panel keep working as they do now.

## Problem

The board stacks a lane for every epic that has a visible card. With many epics you have to
scroll through and collapse lanes to reach the one you care about. There's no way to focus on a
single epic.

## Goals

- Select a single epic and see only its work.
- Select "All" and see every card on one merged board.
- Hide the sidebar when you want the width back.

## Non-goals

- **No editing.** The board stays read-only.
- **No epic indicator on cards** in the All view. Select the epic to see its work.
- **No epic detail.** Selecting a sidebar entry selects a board. It doesn't open the epic in the
  detail panel.
- **No server or RPC changes.**

## Design

### Sidebar

A fixed-width (220px) column down the full height of the board tab, left of the toolbar and
board. From top to bottom it holds:

1. An **"EPICS"** heading, not pressable, with a hide button at its right end.
2. **All**, with the total card count of the merged board, then **No epic**, with the count
   of cards outside every epic. "No epic" is always listed, dimmed when its count is 0, so
   this block never moves.
3. **Epic entries**, grouped under status headings ("IN PROGRESS", "TODO", and so on) in
   `LANE_GROUPS` order. Within a group they are ordered as lanes are today: by priority,
   then title. Each entry shows the epic title, indented to line up with its heading's
   text, and its card count. That count is today's `laneCount`, so it's a match count
   during a search.
4. A footer pinned below the scrolling list, holding the **Show scrapped** and **Show
   archived** switches (scaled down, since `Switch` has no size prop).

The listed epics are exactly those that would get a lane today: epics with at least one visible
card under the current toggles and search. One exception: the **selected** epic is always listed,
even with no visible cards. Then it's dimmed, with a count of 0, and the board shows its empty
message (see below).

The selected entry is highlighted. Pressing an entry selects it.

**Long titles.** An epic title wraps to two lines, then truncates. When it is truncated,
hovering the entry for a second shows the full title in a tooltip under it. Truncation is
measured by laying out an invisible, unclamped copy of the title, because react-native-web has
no `onTextLayout`. The delay is a timer of our own, because react-native-web ignores
`Pressable`'s `delayHoverIn`. Touch devices never hover, so they never see the tooltip.

**Group collapsing.** Each status heading has a chevron and toggles its group. The Completed and
Scrapped groups start collapsed, as terminal lanes do today. A collapsed group still shows the
selected entry if it's in that group, so the selection is never hidden. While a search is active,
groups are held open and their chevrons hidden, as lanes are today. Group collapse state goes in
the existing per-tab `collapsed` map, under keys that can't clash with bean ids (they contain a
character bean ids never do, e.g. `group:completed`).

### Board

The board area shows a single board for the current selection:

- **An epic:** that epic's cards in feature rows and the Other row, exactly as its lane renders
  today.
- **No epic:** the cards outside every epic, as the "No epic" lane renders today.
- **All:** every visible card on one board. Feature rows come from every epic, ordered as rows
  are now (feature status in `LANE_GROUPS` order, then priority, then title). All the non-feature
  cards share one Other row. Feature ids are unique, so rows from different epics can't collide.

There is no header above the board: the sidebar already names the selection and its count.
The column headings and per-column counts stay as they are. With no lane header to press,
**lane collapse goes away**. Lane keys already saved in `collapsed` are left in place and
ignored.

The board still scrolls horizontally as one unit, with the same column widths.

Empty states:

- With a search active, an empty board reads "No beans match". That includes a pinned epic with
  no matches.
- Otherwise it reads "Nothing to show".

### Search and toggles

Search stays in the toolbar; Show scrapped and Show archived move to the sidebar footer. All
three apply as they do today. Their
results feed both the sidebar (which epics are listed, and their counts) and the board. The rule
that a matching epic shows its whole lane still holds. It now means the whole board when that
epic is selected, and that epic's cards when All is selected. Search does not change the
selection.

### "Collapse features" button

The button acts on the feature rows of the **board on screen**, not the whole project. Its label
and enablement work as before: hidden when that board has no feature rows, disabled while
searching, and its state read from the unsearched board. With lane collapse gone, "any feature
row expanded" no longer needs to skip rows in collapsed lanes.

### Hiding the sidebar

The hide button in the sidebar's heading collapses it to a 32px full-height rail holding a
show button, in the same spot. The toolbar never holds a sidebar button. A hidden sidebar keeps
the selection, and its footer switches keep applying, out of reach until it is shown again.

### Tab state

`TabState` gains two fields. Both have zod defaults, so tabs saved before this change still
parse (`useTabState` throws away the whole state on a parse failure):

```ts
/** Selected board: an epic id, "no-epic", or null for All. */
epic: z.string().nullable().default(null),
sidebarOpen: z.boolean().default(true),
```

So a new tab starts on All with the sidebar open.

### Layout contract (`shared/layout.ts`)

It stays pure and client-only. It needs two things:

- **Sidebar entries.** The epics with visible cards under the current toggles and matches, with
  group and count, in display order. Plus the "No epic" count and the All total.
  Pinning the selected epic can be done here or in the panel. That's the implementer's call.
- **A single board for a selection** (an epic id, "no-epic", or All) as one `Lane`-like value:
  rows built by today's row rules, restricted to the selection's cards. For All, it's every
  placed card.

The exact function shapes are the implementer's call. Today's `layout()` can be refactored or
reused. The rules for rows, context cards, search and progress don't change.

## Error handling

There are no new failure modes. A saved selection that no longer names an epic in the bean list
(the epic was deleted, or the tab came from another project) shows All. The saved value is left
alone until you pick something else.

## Testing

`shared/layout.test.ts`, run by the existing `paseo-plugin-beans-test` check, covers:

- the sidebar entries: which epics are listed, their grouping, order and counts, the "No epic"
  entry, and narrowing by search and toggles
- the All board: rows from several epics merged and ordered, and one shared Other row
- the single-epic and "No epic" boards, which match today's lane for that epic
- the matching-epic rule in both All and single-epic boards
- the "Collapse features" helpers scoped to one board

The rest is checked by hand with `ts/paseo-demo.sh beans`: the sidebar UI, the pinned dimmed
entry, group collapse, the rail, the long-title tooltip, and tab-state defaults and persistence. Extend the
demo seed if it doesn't have several epics across status groups.
