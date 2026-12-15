import type { BoardBean } from "./rpc.ts";

export const COLUMNS = ["draft", "todo", "in-progress", "completed"] as const;
export const SCRAPPED = "scrapped";

const CONTAINER_TYPES = new Set(["epic", "milestone"]);
const TERMINAL = new Set(["completed", SCRAPPED]);
const PRIORITY_RANK: Record<string, number> = {
  critical: 0,
  high: 1,
  normal: 2,
  low: 3,
  deferred: 4,
};

// Epic lanes group by the epic's own status, most active first.
export const LANE_GROUPS = ["in-progress", "todo", "draft", "completed", SCRAPPED] as const;
export const NO_EPIC_GROUP = "no-epic";

export interface Cell {
  column: string;
  cards: BoardBean[];
}

export interface Row {
  /** The row's feature, or null for "Other" (or a lane's only row). */
  feature: BoardBean | null;
  /** The feature card is shown only as context: dimmed and left out of counts. */
  featureIsContext: boolean;
  /** Cards per visible column, in column order; a feature row's feature card leads its cell. */
  cells: Cell[];
  /** Completed and scrapped features start collapsed; always false for "Other". */
  collapsedByDefault: boolean;
}

export interface Board {
  /** Feature rows in LANE_GROUPS order, then "Other" if it has any cards; never empty. */
  rows: Row[];
}

export interface Lane extends Board {
  /** The lane's epic, or null for "No epic". */
  epic: BoardBean | null;
  /** The epic's effective status, or NO_EPIC_GROUP; lanes come out grouped by it. */
  group: string;
}

/** The key of the "No epic" lane and sidebar entry; bean ids never take this form. */
export const NO_EPIC_KEY = "no-epic";

/** What the board shows: an epic id, NO_EPIC_KEY, or null for every card. */
export type Selection = string | null;

// The CLI's ready logic treats an inherited terminal status as the bean's own.
export function columnOf(bean: BoardBean): string {
  return bean.implicitStatus ?? bean.status;
}

function rank(priority: string): number {
  return PRIORITY_RANK[priority] ?? PRIORITY_RANK.normal;
}

function byPriorityThenUpdated(a: BoardBean, b: BoardBean): number {
  return rank(a.priority) - rank(b.priority) || b.updatedAt.localeCompare(a.updatedAt);
}

function byPriorityThenTitle(a: BoardBean, b: BoardBean): number {
  return rank(a.priority) - rank(b.priority) || a.title.localeCompare(b.title);
}

// A parent cycle cannot come out of the CLI, but a seen-set keeps a bad file from
// hanging the client.
function* ancestors(bean: BoardBean, byId: Map<string, BoardBean>): Generator<BoardBean> {
  const seen = new Set<string>();
  let current = bean.parentId ? byId.get(bean.parentId) : undefined;
  while (current && !seen.has(current.id)) {
    yield current;
    seen.add(current.id);
    current = current.parentId ? byId.get(current.parentId) : undefined;
  }
}

function nearestEpic(bean: BoardBean, byId: Map<string, BoardBean>): BoardBean | null {
  for (const ancestor of ancestors(bean, byId)) {
    if (ancestor.type === "epic") return ancestor;
  }
  return null;
}

// Stops at an epic: a feature above it belongs to another lane.
function nearestFeature(bean: BoardBean, byId: Map<string, BoardBean>): BoardBean | null {
  for (const ancestor of ancestors(bean, byId)) {
    if (ancestor.type === "feature") return ancestor;
    if (ancestor.type === "epic") return null;
  }
  return null;
}

function groupRank(group: string): number {
  const index = (LANE_GROUPS as readonly string[]).indexOf(group);
  return index === -1 ? LANE_GROUPS.length : index;
}

interface Placed {
  card: BoardBean;
  epicKey: string | null;
  featureKey: string | null;
}

function visibleColumns(showScrapped: boolean): string[] {
  return showScrapped ? [...COLUMNS, SCRAPPED] : [...COLUMNS];
}

/**
 * Every card that survives the toggles and `matches`, with its nearest epic and feature.
 * `matches`, when given, keeps only those ids plus every card under a matching epic or
 * feature.
 */
function place(
  beans: readonly BoardBean[],
  byId: Map<string, BoardBean>,
  visible: ReadonlySet<string>,
  showArchived: boolean,
  matches: ReadonlySet<string> | null,
): Placed[] {
  const placed: Placed[] = [];
  for (const card of beans) {
    if (CONTAINER_TYPES.has(card.type) || !visible.has(columnOf(card))) continue;
    if (card.archived && !showArchived) continue;
    const epicKey = nearestEpic(card, byId)?.id ?? null;
    const featureKey = nearestFeature(card, byId)?.id ?? null;
    if (
      matches &&
      !matches.has(card.id) &&
      !(epicKey !== null && matches.has(epicKey)) &&
      !(featureKey !== null && matches.has(featureKey))
    ) {
      continue;
    }
    placed.push({ card, epicKey, featureKey });
  }
  return placed;
}

/**
 * One row per feature with a placed descendant, holding the feature's card and every
 * card whose nearest feature it is, then an "Other" row for the rest. A feature with no
 * placed descendant is a plain card in its parent's row.
 */
function rowsOf(placed: readonly Placed[], byId: Map<string, BoardBean>, columns: string[]): Row[] {
  const visible = new Set(columns);
  // Feature key (null for "Other") → placed cards.
  const groups = new Map<string | null, BoardBean[]>();
  for (const { card, featureKey } of placed) {
    const row = groups.get(featureKey);
    if (row) row.push(card);
    else groups.set(featureKey, [card]);
  }

  const toCells = (cards: BoardBean[], lead: BoardBean | null): Cell[] =>
    columns.map((column) => {
      const sorted = cards.filter((card) => columnOf(card) === column).sort(byPriorityThenUpdated);
      return { column, cards: lead && columnOf(lead) === column ? [lead, ...sorted] : sorted };
    });

  const placedIds = new Set(placed.map(({ card }) => card.id));
  // A feature heading a row leads it, rather than sitting in its parent's row too.
  // One in a hidden column heads nothing, since its card could not lead the row;
  // its cards fall to "Other".
  const heads = new Set(
    [...groups.keys()].filter(
      (key): key is string => key !== null && visible.has(columnOf(byId.get(key)!)),
    ),
  );
  const cardsOf = (key: string | null) =>
    [...groups.entries()]
      .filter(([group]) => (key === null ? group === null || !heads.has(group) : group === key))
      .flatMap(([, cards]) => cards)
      .filter((card) => !heads.has(card.id));

  const rows: Row[] = [...heads]
    .map((key) => byId.get(key)!)
    .sort((a, b) => groupRank(columnOf(a)) - groupRank(columnOf(b)) || byPriorityThenTitle(a, b))
    .map((feature) => ({
      feature,
      featureIsContext: !placedIds.has(feature.id),
      cells: toCells(cardsOf(feature.id), feature),
      collapsedByDefault: TERMINAL.has(columnOf(feature)),
    }));
  const other = cardsOf(null);
  if (other.length > 0 || rows.length === 0) {
    rows.push({
      feature: null,
      featureIsContext: false,
      cells: toCells(other, null),
      collapsedByDefault: false,
    });
  }
  return rows;
}

function groupOf(epic: BoardBean | null): string {
  return epic === null ? NO_EPIC_GROUP : columnOf(epic);
}

/** Epics by status group in LANE_GROUPS order, then priority and title; "No epic" last. */
function byEpicOrder(a: BoardBean | null, b: BoardBean | null): number {
  if (a === null) return b === null ? 0 : 1;
  if (b === null) return -1;
  return groupRank(columnOf(a)) - groupRank(columnOf(b)) || byPriorityThenTitle(a, b);
}

/**
 * One lane per epic that has a visible card, in epic order, with "No epic" last. Epics
 * and milestones are never cards; only epics are lanes. Each lane's rows follow
 * `rowsOf`.
 *
 * Archiving hides cards, not lanes or rows: an archived epic still heads the lane of
 * any unarchived descendants, and an archived feature still heads its row, as context.
 *
 * `matches`, when given, narrows the cards to those ids, plus every card in the lane of
 * a matching epic or the row of a matching feature. Lanes and rows still come from
 * every bean, so a matching card stays under its epic and feature whether or not they
 * matched; a row's unmatched feature is shown as context.
 */
export function layout(
  beans: readonly BoardBean[],
  showScrapped: boolean,
  showArchived: boolean,
  matches: ReadonlySet<string> | null = null,
): Lane[] {
  const columns = visibleColumns(showScrapped);
  const byId = new Map(beans.map((bean) => [bean.id, bean]));
  const byEpic = new Map<string | null, Placed[]>();
  for (const entry of place(beans, byId, new Set(columns), showArchived, matches)) {
    const lane = byEpic.get(entry.epicKey);
    if (lane) lane.push(entry);
    else byEpic.set(entry.epicKey, [entry]);
  }

  const lanes: Lane[] = [...byEpic].map(([epicKey, placed]) => {
    const epic = epicKey === null ? null : (byId.get(epicKey) ?? null);
    return { epic, group: groupOf(epic), rows: rowsOf(placed, byId, columns) };
  });
  return lanes.sort((a, b) => byEpicOrder(a.epic, b.epic));
}

/**
 * The single board for `selection`: one epic's lane, the "No epic" lane, or (for null)
 * every placed card, with feature rows from every epic and one shared "Other" row.
 * Placement follows `layout`. A selection with no placed card gets one empty row.
 */
export function board(
  beans: readonly BoardBean[],
  showScrapped: boolean,
  showArchived: boolean,
  matches: ReadonlySet<string> | null,
  selection: Selection,
): Board {
  const columns = visibleColumns(showScrapped);
  const byId = new Map(beans.map((bean) => [bean.id, bean]));
  const placed = place(beans, byId, new Set(columns), showArchived, matches).filter(
    ({ epicKey }) => selection === null || (epicKey ?? NO_EPIC_KEY) === selection,
  );
  return { rows: rowsOf(placed, byId, columns) };
}

/**
 * The saved selection if it still names something to show: All, "No epic", or an epic
 * in `beans`. Otherwise All.
 */
export function resolveSelection(beans: readonly BoardBean[], saved: Selection): Selection {
  if (saved === null || saved === NO_EPIC_KEY) return saved;
  return beans.some((bean) => bean.id === saved && bean.type === "epic") ? saved : null;
}

export interface SidebarEntry {
  epic: BoardBean;
  /** Placed cards, leaving out context cards; 0 for a pinned selection with none. */
  count: number;
}

export interface SidebarGroup {
  /** An epic status. */
  group: string;
  entries: SidebarEntry[];
  /** Completed and scrapped epics start collapsed. */
  collapsedByDefault: boolean;
}

export interface Sidebar {
  /** Every placed card: the All entry's count. */
  total: number;
  /** Placed cards outside every epic: the No epic entry's count. */
  noEpic: number;
  /** One group per epic status with an entry, in LANE_GROUPS order. */
  groups: SidebarGroup[];
}

/**
 * The sidebar's counts and epic entries: one entry per epic lane, grouped and ordered
 * as lanes are. A selected epic is always listed, joining its group with a count of 0
 * when it has no lane. `selection` should come from `resolveSelection`.
 */
export function sidebar(
  beans: readonly BoardBean[],
  lanes: readonly Lane[],
  selection: Selection,
): Sidebar {
  const entries = lanes.flatMap((lane) =>
    lane.epic ? [{ group: lane.group, entry: { epic: lane.epic, count: boardCount(lane) } }] : [],
  );
  if (
    selection !== null &&
    selection !== NO_EPIC_KEY &&
    !entries.some(({ entry }) => entry.epic.id === selection)
  ) {
    const epic = beans.find((bean) => bean.id === selection && bean.type === "epic");
    if (epic) entries.push({ group: groupOf(epic), entry: { epic, count: 0 } });
  }
  entries.sort((a, b) => byEpicOrder(a.entry.epic, b.entry.epic));

  const groups: SidebarGroup[] = [];
  for (const { group, entry } of entries) {
    const last = groups.at(-1);
    if (last?.group === group) last.entries.push(entry);
    else groups.push({ group, entries: [entry], collapsedByDefault: TERMINAL.has(group) });
  }
  const noEpicLane = lanes.find((lane) => lane.epic === null);
  return {
    total: lanes.reduce((sum, lane) => sum + boardCount(lane), 0),
    noEpic: noEpicLane ? boardCount(noEpicLane) : 0,
    groups,
  };
}

/** The entries a group shows: all of them, or when collapsed only the selected one. */
export function visibleEntries(
  group: SidebarGroup,
  collapsed: boolean,
  selection: Selection,
): SidebarEntry[] {
  return collapsed ? group.entries.filter((entry) => entry.epic.id === selection) : group.entries;
}

/** A sidebar group's key in the tab's collapse map; bean ids never contain ":". */
export function groupKey(group: string): string {
  return `group:${group}`;
}

export type FeatureRow = Row & { feature: BoardBean };

export function featureRows(board: Board): FeatureRow[] {
  return board.rows.filter((row): row is FeatureRow => row.feature !== null);
}

/** A row's collapse state as saved in the tab, ignoring the hold-open while searching. */
export function isRowSaved(saved: Readonly<Record<string, boolean>>, row: FeatureRow): boolean {
  return saved[row.feature.id] ?? row.collapsedByDefault;
}

export function anyFeatureRowExpanded(
  saved: Readonly<Record<string, boolean>>,
  board: Board,
): boolean {
  return featureRows(board).some((row) => !isRowSaved(saved, row));
}

/**
 * `saved` with every feature row of `board` set to `collapsed`; other keys untouched. A
 * row that lands on its default loses its key, so the default applies again if it
 * changes.
 */
export function withFeatureRowsCollapsed(
  saved: Readonly<Record<string, boolean>>,
  board: Board,
  collapsed: boolean,
): Record<string, boolean> {
  const next = { ...saved };
  for (const row of featureRows(board)) {
    if (collapsed === row.collapsedByDefault) delete next[row.feature.id];
    else next[row.feature.id] = collapsed;
  }
  return next;
}

function isContext(row: Row, card: BoardBean): boolean {
  return row.featureIsContext && card.id === row.feature?.id;
}

/** Placed cards per visible column across the board's rows, leaving out context cards. */
export function columnCounts(board: Board): number[] {
  return board.rows[0].cells.map((_, index) =>
    board.rows.reduce(
      (sum, row) => sum + row.cells[index].cards.filter((card) => !isContext(row, card)).length,
      0,
    ),
  );
}

export function boardCount(board: Board): number {
  return columnCounts(board).reduce((sum, count) => sum + count, 0);
}

export interface Progress {
  done: number;
  total: number;
}

/**
 * Feature id → its non-scrapped descendants and how many of those are completed, by
 * effective status, over every bean whatever the toggles and search show. Features
 * with no such descendant are absent.
 */
export function progress(beans: readonly BoardBean[]): Map<string, Progress> {
  const byId = new Map(beans.map((bean) => [bean.id, bean]));
  const counts = new Map<string, Progress>();
  for (const bean of beans) {
    const column = columnOf(bean);
    if (CONTAINER_TYPES.has(bean.type) || column === SCRAPPED) continue;
    // Stops at an epic, as nearestFeature does, so a feature counts only its own lane's work.
    for (const ancestor of ancestors(bean, byId)) {
      if (ancestor.type === "epic") break;
      if (ancestor.type !== "feature") continue;
      const count = counts.get(ancestor.id) ?? { done: 0, total: 0 };
      count.total += 1;
      if (column === "completed") count.done += 1;
      counts.set(ancestor.id, count);
    }
  }
  return counts;
}
