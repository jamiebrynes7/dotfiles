import { useTabState, type PluginWorkspacePanelProps } from "@getpaseo/plugin/client";
import { Icon, Loading, ScrollView } from "@getpaseo/plugin/client/ui";
import { useEffect, useRef, useState, type ReactNode } from "react";
import { Pressable, StyleSheet, Switch, Text, TextInput, View } from "react-native";
import { z } from "zod";
import {
  board as boardFor,
  boardCount,
  columnCounts,
  columnOf,
  featureRows,
  type FeatureRow,
  groupKey,
  layout,
  NO_EPIC_KEY,
  progress,
  anyFeatureRowExpanded,
  isRowSaved,
  resolveSelection,
  sidebar,
  visibleEntries,
  withFeatureRowsCollapsed,
  type Board,
  type Progress,
  type Row,
  type Selection,
  type Sidebar as SidebarData,
  type SidebarGroup,
} from "../shared/layout.ts";
import { MAX_SEARCH_LENGTH, type BoardBean } from "../shared/rpc.ts";
import { PriorityIcon, Tags, TypeBadge, typeColor, type Colors } from "./badges.tsx";
import { useSelection } from "./selection.ts";
import { useBoard } from "./use-polled.ts";

const TabState = z.object({
  showScrapped: z.boolean(),
  // Tabs saved before this field existed must still parse: useTabState discards the
  // whole state on a parse failure, which would reset showScrapped and collapsed.
  showArchived: z.boolean().default(false),
  /**
   * Feature id or sidebar group key → collapsed, only for rows and groups the user has
   * toggled. Tabs saved before the sidebar also hold lane keys, now ignored.
   */
  collapsed: z.record(z.string(), z.boolean()),
  /** The board on show: an epic id, "no-epic", or null for All. */
  epic: z.string().nullable().default(null),
  sidebarOpen: z.boolean().default(true),
});
type TabState = z.infer<typeof TabState>;
const DEFAULT_TAB_STATE: TabState = {
  showScrapped: false,
  showArchived: false,
  collapsed: {},
  epic: null,
  sidebarOpen: true,
};

const SEARCH_DEBOUNCE_MS = 300;
// The CLI's Bleve query syntax; whole words match, so prefixes need `*`.
const SEARCH_HINT =
  "Whole words · log* prefix · login~ fuzzy · a AND b · a OR b · title: body: slug: id:";

const COLUMN_TITLES: Record<string, string> = {
  draft: "Draft",
  todo: "Todo",
  "in-progress": "In progress",
  completed: "Completed",
  scrapped: "Scrapped",
};

function Card({
  bean,
  selected,
  onPress,
  colors,
  progress,
  heading = false,
  context = false,
}: {
  bean: BoardBean;
  selected: boolean;
  onPress(): void;
  colors: Colors;
  progress?: Progress;
  /** Leads its feature row, so it gets the feature's accent edge. */
  heading?: boolean;
  /** Shown only to head its row: dimmed, still pressable. */
  context?: boolean;
}) {
  return (
    <Pressable
      accessibilityRole="button"
      // The Pressable's label replaces its children's, so progress and context go here.
      accessibilityLabel={[
        `${bean.id}: ${bean.title}`,
        progress && `${progress.done} of ${progress.total} done`,
        context && "shown for context",
      ]
        .filter(Boolean)
        .join(", ")}
      onPress={onPress}
      style={[
        styles.card,
        {
          backgroundColor: colors.surface1,
          borderColor: selected ? colors.accent : colors.border,
        },
        heading && { borderLeftWidth: 3, borderLeftColor: typeColor(bean.type) },
        context && styles.context,
      ]}
    >
      <Text style={[styles.cardTitle, { color: colors.foreground }]}>{bean.title}</Text>
      <View style={styles.cardRow}>
        <TypeBadge type={bean.type} />
        <View style={styles.cardIcons}>
          {bean.blocked && (
            <View style={styles.inline} accessibilityLabel="Blocked">
              <Icon name="Ban" size={12} color={colors.statusDanger} />
              <Text style={[styles.small, { color: colors.statusDanger }]}>blocked</Text>
            </View>
          )}
          {progress && (
            <Text style={[styles.small, { color: colors.foregroundMuted }]}>
              {progress.done}/{progress.total}
            </Text>
          )}
          <PriorityIcon priority={bean.priority} colors={colors} />
        </View>
      </View>
      <Tags tags={bean.tags} colors={colors} />
      <Text style={[styles.small, styles.cardId, { color: colors.foregroundMuted }]}>{bean.id}</Text>
    </Pressable>
  );
}

/** A feature row's header, which toggles it; a collapsed row shows only this. */
function RowHeader({
  feature,
  collapsed,
  searching,
  progress,
  onToggle,
  colors,
}: {
  feature: BoardBean;
  collapsed: boolean;
  searching: boolean;
  progress?: Progress;
  onToggle(): void;
  colors: Colors;
}) {
  const muted = { color: colors.foregroundMuted };
  return (
    <Pressable
      accessibilityRole="button"
      accessibilityLabel={`${collapsed ? "Expand" : "Collapse"} ${feature.title}`}
      onPress={onToggle}
      disabled={searching}
      style={styles.rowHeader}
    >
      {!searching && (
        <Icon name={collapsed ? "ChevronRight" : "ChevronDown"} size={14} color={colors.foregroundMuted} />
      )}
      <Text style={[styles.rowTitle, { color: colors.foreground }]} numberOfLines={1}>
        {feature.title}
      </Text>
      <Text style={[styles.small, muted]}>{feature.id}</Text>
      <Text style={[styles.small, styles.rowStatus, muted]}>
        {COLUMN_TITLES[columnOf(feature)] ?? columnOf(feature)}
      </Text>
      {progress && (
        <Text style={[styles.small, muted]}>
          {progress.done}/{progress.total}
        </Text>
      )}
    </Pressable>
  );
}

const TOOLTIP_DELAY_MS = 1000;

function SidebarItem({
  label,
  count,
  selected,
  dimmed,
  indented = false,
  tooltip,
  onHoverChange,
  onPress,
  colors,
}: {
  label: string;
  count: number;
  selected: boolean;
  dimmed: boolean;
  /** Under a group heading: its label lines up with the heading's text. */
  indented?: boolean;
  /** Shown under the entry after a hover, when the label is truncated. */
  tooltip?: string;
  /** Tells the sidebar to raise this entry's group while the tooltip shows. */
  onHoverChange?(hovered: boolean): void;
  onPress(): void;
  colors: Colors;
}) {
  // Hover only fires where there is a pointer (the desktop app); touch never sees it.
  const [hovered, setHovered] = useState(false);
  // react-native-web has no onTextLayout, so truncation is measured: an invisible,
  // unclamped copy of the label is taller than the label when the label is cut short.
  const [clampedHeight, setClampedHeight] = useState(0);
  const [fullHeight, setFullHeight] = useState(0);
  const truncated = fullHeight > clampedHeight + 1;
  const showsTooltip = tooltip !== undefined && truncated;
  // A timer of our own: react-native-web ignores Pressable's delayHoverIn.
  const timer = useRef<ReturnType<typeof setTimeout> | null>(null);
  const cancel = () => {
    if (timer.current !== null) clearTimeout(timer.current);
    timer.current = null;
  };
  // Unmounting mid-hover (a search filtering the entry out) must still lower its group.
  const onHoverChangeRef = useRef(onHoverChange);
  onHoverChangeRef.current = onHoverChange;
  useEffect(
    () => () => {
      cancel();
      onHoverChangeRef.current?.(false);
    },
    [],
  );
  const hoverIn = () => {
    cancel();
    timer.current = setTimeout(() => {
      setHovered(true);
      onHoverChange?.(true);
    }, TOOLTIP_DELAY_MS);
  };
  const hoverOut = () => {
    cancel();
    setHovered(false);
    onHoverChange?.(false);
  };
  return (
    <Pressable
      accessibilityRole="button"
      accessibilityState={{ selected }}
      accessibilityLabel={`${label}, ${count}`}
      onPress={onPress}
      // Always attached, so a label that stops truncating mid-hover still clears it.
      onHoverIn={tooltip !== undefined ? hoverIn : undefined}
      onHoverOut={tooltip !== undefined ? hoverOut : undefined}
      style={[
        styles.sidebarItem,
        indented && styles.indented,
        selected && { backgroundColor: colors.surface2 },
        // Raised so the tooltip paints over the entries after it in its group; the
        // sidebar raises the group itself over the groups after it.
        hovered && showsTooltip && styles.raised,
      ]}
    >
      <View style={[styles.sidebarItemRow, dimmed && styles.context]}>
        <View style={styles.sidebarLabel}>
          <Text
            style={[{ color: colors.foreground }, selected && styles.selectedLabel]}
            numberOfLines={2}
            onLayout={(event) => setClampedHeight(event.nativeEvent.layout.height)}
          >
            {label}
          </Text>
          {tooltip !== undefined && (
            <Text
              aria-hidden
              pointerEvents="none"
              style={[styles.measure, selected && styles.selectedLabel]}
              onLayout={(event) => setFullHeight(event.nativeEvent.layout.height)}
            >
              {label}
            </Text>
          )}
        </View>
        <Text style={[styles.small, styles.sidebarCount, { color: colors.foregroundMuted }]}>
          {count}
        </Text>
      </View>
      {hovered && showsTooltip ? (
        <View
          pointerEvents="none"
          style={[styles.tooltip, { backgroundColor: colors.surface1, borderColor: colors.border }]}
        >
          <Text style={[styles.toggleLabel, { color: colors.foreground }]}>{tooltip}</Text>
        </View>
      ) : null}
    </Pressable>
  );
}

function Sidebar({
  sidebar,
  selection,
  searching,
  isGroupCollapsed,
  onToggleGroup,
  onHide,
  onSelect,
  footer,
  colors,
}: {
  sidebar: SidebarData;
  selection: Selection;
  /** Groups are held open while searching, so their headings do not toggle. */
  searching: boolean;
  isGroupCollapsed(group: SidebarGroup): boolean;
  onToggleGroup(group: SidebarGroup): void;
  onHide(): void;
  onSelect(selection: Selection): void;
  /** Pinned below the scrolling list. */
  footer: ReactNode;
  colors: Colors;
}) {
  const [raisedGroup, setRaisedGroup] = useState<string | null>(null);
  const muted = { color: colors.foregroundMuted };
  const divider = <View style={[styles.divider, { backgroundColor: colors.border }]} />;
  return (
    <View style={[styles.sidebar, { borderColor: colors.border }]}>
      <ScrollView style={styles.fill} contentContainerStyle={styles.sidebarContent}>
        <View style={styles.sidebarTitleRow}>
          <Text style={[styles.sidebarTitle, muted]}>Epics</Text>
          <Pressable
            accessibilityRole="button"
            accessibilityLabel="Hide epics"
            onPress={onHide}
            style={styles.iconButton}
          >
            <Icon name="PanelLeftClose" size={14} color={colors.foregroundMuted} />
          </Pressable>
        </View>
        {divider}
        <SidebarItem
          label="All"
          count={sidebar.total}
          selected={selection === null}
          dimmed={false}
          onPress={() => onSelect(null)}
          colors={colors}
        />
        <SidebarItem
          label="No epic"
          count={sidebar.noEpic}
          selected={selection === NO_EPIC_KEY}
          dimmed={sidebar.noEpic === 0}
          onPress={() => onSelect(NO_EPIC_KEY)}
          colors={colors}
        />
        {sidebar.groups.length > 0 && divider}
        {sidebar.groups.map((group) => {
          const collapsed = isGroupCollapsed(group);
          const title = COLUMN_TITLES[group.group] ?? group.group;
          // A collapsed group still shows the selection, so it is never out of sight.
          const entries = visibleEntries(group, collapsed, selection);
          return (
            <View
            key={group.group}
            style={[styles.sidebarGroup, raisedGroup === group.group && styles.raised]}
          >
              <Pressable
                accessibilityRole="button"
                accessibilityLabel={`${title} epics`}
                accessibilityState={{ expanded: !collapsed, disabled: searching }}
                onPress={() => onToggleGroup(group)}
                disabled={searching}
                style={styles.sidebarHeading}
              >
                {/* A fixed slot, so headings line up whether or not the chevron shows. */}
                <View style={styles.chevronSlot}>
                  {!searching && (
                    <Icon
                      name={collapsed ? "ChevronRight" : "ChevronDown"}
                      size={14}
                      color={colors.foregroundMuted}
                    />
                  )}
                </View>
                <Text style={[styles.sidebarHeadingText, muted]} numberOfLines={1}>
                  {title}
                </Text>
              </Pressable>
              {entries.map((entry) => (
                <SidebarItem
                  key={entry.epic.id}
                  label={entry.epic.title}
                  count={entry.count}
                  selected={entry.epic.id === selection}
                  dimmed={entry.count === 0}
                  indented
                  tooltip={entry.epic.title}
                  onHoverChange={(hovered) =>
                    setRaisedGroup((current) =>
                      hovered ? group.group : current === group.group ? null : current,
                    )
                  }
                  onPress={() => onSelect(entry.epic.id)}
                  colors={colors}
                />
              ))}
            </View>
          );
        })}
      </ScrollView>
      <View style={[styles.sidebarFooter, { borderColor: colors.border }]}>{footer}</View>
    </View>
  );
}

function BoardView({
  board,
  searching,
  isRowCollapsed,
  onToggleRow,
  progressOf,
  selected,
  onOpenBean,
  colors,
}: {
  board: Board;
  /** Rows are held open while searching, so their headers do not toggle. */
  searching: boolean;
  isRowCollapsed(row: Row): boolean;
  onToggleRow(row: Row): void;
  progressOf: ReadonlyMap<string, Progress>;
  selected: string | null;
  onOpenBean(beanId: string): void;
  colors: Colors;
}) {
  const counts = columnCounts(board);
  // A board with no feature rows keeps a single row, with no "Other" header.
  const hasFeatureRows = board.rows.some((row) => row.feature !== null);
  return (
    <ScrollView horizontal contentContainerStyle={styles.boardBody}>
      <View style={styles.row}>
        {board.rows[0].cells.map((cell, index) => (
          <Text
            key={cell.column}
            style={[styles.column, styles.columnTitle, { color: colors.foregroundMuted }]}
          >
            {COLUMN_TITLES[cell.column] ?? cell.column} · {counts[index]}
          </Text>
        ))}
      </View>
      {board.rows.map((row) => {
        const feature = row.feature;
        const rowCollapsed = feature !== null && isRowCollapsed(row);
        return (
          <View
            key={feature?.id ?? "other"}
            style={[styles.rowBlock, hasFeatureRows && { borderTopWidth: 1, borderColor: colors.border }]}
          >
            {feature !== null ? (
              <RowHeader
                feature={feature}
                collapsed={rowCollapsed}
                searching={searching}
                progress={progressOf.get(feature.id)}
                onToggle={() => onToggleRow(row)}
                colors={colors}
              />
            ) : hasFeatureRows ? (
              <Text style={[styles.columnTitle, { color: colors.foregroundMuted }]}>Other</Text>
            ) : null}
            {!rowCollapsed && (
              <View style={styles.row}>
                {row.cells.map((cell) => (
                  <View key={cell.column} style={[styles.column, styles.cell]}>
                    {cell.cards.map((bean) => (
                      <Card
                        key={bean.id}
                        bean={bean}
                        selected={bean.id === selected}
                        onPress={() => onOpenBean(bean.id)}
                        colors={colors}
                        progress={progressOf.get(bean.id)}
                        heading={bean.id === feature?.id}
                        context={bean.id === feature?.id && row.featureIsContext}
                      />
                    ))}
                  </View>
                ))}
              </View>
            )}
          </View>
        );
      })}
    </ScrollView>
  );
}

export interface BoardPanelProps extends PluginWorkspacePanelProps {
  /** Selects the bean and reveals its detail in the Explorer. */
  onOpenBean(workspaceId: string, beanId: string): void;
}

/**
 * The query to search for: `text` once it has been still for SEARCH_DEBOUNCE_MS, but
 * blank at once when `text` is cleared.
 */
function useDebouncedSearch(text: string): string {
  const trimmed = text.trim();
  const [query, setQuery] = useState(trimmed);
  useEffect(() => {
    if (!trimmed) {
      setQuery("");
      return;
    }
    const timer = setTimeout(() => setQuery(trimmed), SEARCH_DEBOUNCE_MS);
    return () => clearTimeout(timer);
  }, [trimmed]);
  return trimmed ? query : "";
}

export function BoardPanel({ workspaceId, tab, theme, onOpenBean }: BoardPanelProps) {
  const { colors } = theme;
  // Plain state, not tab state: a forgotten filter must not outlive the tab.
  const [searchText, setSearchText] = useState("");
  const query = useDebouncedSearch(searchText);
  const { data: board, error, refresh } = useBoard(workspaceId, query);
  const selected = useSelection(workspaceId);
  const [state, setState] = useTabState(tab, TabState, DEFAULT_TAB_STATE);

  // Like `matches` below, only while a query is active, so clearing the box drops it.
  const searchError = query && board?.kind === "project" ? board.searchError : null;

  // A ternary, not `&&`: an empty string would render bare text, which crashes
  // React Native.
  const banner = error ? (
    <View style={[styles.banner, { borderColor: colors.statusDanger }]}>
      <Text style={[styles.bannerText, { color: colors.statusDanger }]}>{error}</Text>
      <Pressable accessibilityRole="button" onPress={refresh}>
        <Text style={{ color: colors.accent }}>Retry</Text>
      </Pressable>
    </View>
  ) : null;

  if (!board) {
    return error ? (
      <View style={[styles.fill, { backgroundColor: colors.surface0 }]}>{banner}</View>
    ) : (
      <Loading />
    );
  }

  if (board.kind === "none") {
    return (
      <View style={[styles.fill, { backgroundColor: colors.surface0 }]}>
        {banner}
        <View style={styles.empty}>
          <Text style={{ color: colors.foregroundMuted }}>
            No beans project in {board.directory}
          </Text>
        </View>
      </View>
    );
  }

  // Gated on `query` too, so clearing the box shows the full board at once instead of
  // the last search's matches until the unsearched read lands. A new query keeps the
  // previous one's matches on screen until its own arrive.
  const matches = query && board.matches ? new Set(board.matches) : null;
  const searching = matches !== null;
  const selection = resolveSelection(board.beans, state.epic);
  const lanes = layout(board.beans, state.showScrapped, state.showArchived, matches);
  const sidebarData = sidebar(board.beans, lanes, selection);
  const shown = boardFor(board.beans, state.showScrapped, state.showArchived, matches, selection);
  const progressOf = progress(board.beans);
  // Feature ids and group keys share the map: group keys contain ":", which bean ids never do.
  const isRowCollapsed = (row: Row) =>
    !searching && row.feature !== null && isRowSaved(state.collapsed, row as FeatureRow);
  const isGroupCollapsed = (group: SidebarGroup) =>
    !searching && (state.collapsed[groupKey(group.group)] ?? group.collapsedByDefault);

  // From the unsearched board, so a search only disables the button, never hides or
  // relabels it.
  const unsearched = searching
    ? boardFor(board.beans, state.showScrapped, state.showArchived, null, selection)
    : shown;
  const anyExpanded = anyFeatureRowExpanded(state.collapsed, unsearched);
  const featureToggle =
    featureRows(unsearched).length > 0 ? (
      <Pressable
        accessibilityRole="button"
        accessibilityHint={searching ? "Unavailable while searching" : undefined}
        onPress={() =>
          setState({
            ...state,
            collapsed: withFeatureRowsCollapsed(state.collapsed, unsearched, anyExpanded),
          })
        }
        disabled={searching}
        style={[styles.toolbarButton, { borderColor: colors.border }, searching && styles.disabled]}
      >
        <Icon
          name={anyExpanded ? "ChevronsDownUp" : "ChevronsUpDown"}
          size={14}
          color={colors.foreground}
        />
        <Text style={{ color: colors.foreground }}>
          {anyExpanded ? "Collapse features" : "Expand features"}
        </Text>
      </Pressable>
    ) : null;

  const toolbar = (
    <View style={[styles.toolbar, { borderColor: colors.border }]}>
      <View style={styles.toggles}>
        <View style={styles.searchGroup}>
          <View
            style={[styles.search, { backgroundColor: colors.surface1, borderColor: colors.border }]}
          >
            <Icon name="Search" size={14} color={colors.foregroundMuted} />
            <TextInput
              value={searchText}
              onChangeText={setSearchText}
              placeholder="Search beans"
              placeholderTextColor={colors.foregroundMuted}
              maxLength={MAX_SEARCH_LENGTH}
              autoCapitalize="none"
              autoCorrect={false}
              accessibilityLabel="Search beans"
              style={[styles.searchInput, { color: colors.foreground }]}
            />
            {searchText ? (
              <Pressable
                accessibilityRole="button"
                accessibilityLabel="Clear search"
                onPress={() => setSearchText("")}
              >
                <Icon name="X" size={14} color={colors.foregroundMuted} />
              </Pressable>
            ) : null}
          </View>
          <Text
            style={[
              styles.small,
              { color: searchError ? colors.statusDanger : colors.foregroundMuted },
            ]}
          >
            {searchError ? `Can't parse search: ${searchError}` : SEARCH_HINT}
          </Text>
        </View>
        {featureToggle}
      </View>
      <Pressable
        accessibilityRole="button"
        accessibilityLabel="Refresh"
        onPress={refresh}
        style={styles.iconButton}
      >
        <Icon name="RefreshCw" size={16} color={colors.foreground} />
      </Pressable>
    </View>
  );

  return (
    <View style={[styles.body, { backgroundColor: colors.surface0 }]}>
      {state.sidebarOpen ? (
        <Sidebar
          sidebar={sidebarData}
          selection={selection}
          searching={searching}
          isGroupCollapsed={isGroupCollapsed}
          onToggleGroup={(group) =>
            setState({
              ...state,
              collapsed: { ...state.collapsed, [groupKey(group.group)]: !isGroupCollapsed(group) },
            })
          }
          onHide={() => setState({ ...state, sidebarOpen: false })}
          onSelect={(epic) => setState({ ...state, epic })}
          footer={
            <>
              <View style={styles.toggle}>
                <Switch
                  value={state.showScrapped}
                  onValueChange={(showScrapped) => setState({ ...state, showScrapped })}
                  style={styles.smallSwitch}
                />
                <Text style={[styles.toggleLabel, { color: colors.foreground }]}>Show scrapped</Text>
              </View>
              <View style={styles.toggle}>
                <Switch
                  value={state.showArchived}
                  onValueChange={(showArchived) => setState({ ...state, showArchived })}
                  style={styles.smallSwitch}
                />
                <Text style={[styles.toggleLabel, { color: colors.foreground }]}>Show archived</Text>
              </View>
            </>
          }
          colors={colors}
        />
      ) : (
        // A rail rather than nothing, so the show button sits where the hide button was.
        <View style={[styles.rail, { borderColor: colors.border }]}>
          <Pressable
            accessibilityRole="button"
            accessibilityLabel="Show epics"
            onPress={() => setState({ ...state, sidebarOpen: true })}
            style={styles.iconButton}
          >
            <Icon name="PanelLeftOpen" size={14} color={colors.foregroundMuted} />
          </Pressable>
        </View>
      )}
      <View style={styles.fill}>
        {toolbar}
        {banner}
        <ScrollView style={styles.fill} contentContainerStyle={styles.board}>
          {boardCount(shown) === 0 ? (
            <Text style={[styles.empty, { color: colors.foregroundMuted }]}>
              {searching ? "No beans match" : "Nothing to show"}
            </Text>
          ) : (
            <BoardView
              board={shown}
              searching={searching}
              selected={selected}
              onOpenBean={(beanId) => onOpenBean(workspaceId, beanId)}
              colors={colors}
              progressOf={progressOf}
              isRowCollapsed={isRowCollapsed}
              onToggleRow={(row) => {
                if (!row.feature) return;
                setState({
                  ...state,
                  collapsed: { ...state.collapsed, [row.feature.id]: !isRowCollapsed(row) },
                });
              }}
            />
          )}
        </ScrollView>
      </View>
    </View>
  );
}

const styles = StyleSheet.create({
  fill: { flex: 1 },
  body: { flex: 1, flexDirection: "row" },
  sidebar: { width: 220, flexGrow: 0, borderRightWidth: 1 },
  sidebarContent: { padding: 8, gap: 2 },
  sidebarFooter: { paddingHorizontal: 8, paddingVertical: 8, gap: 2, borderTopWidth: 1 },
  // Switch has no size prop. A scale leaves its layout box full size, so negative
  // margins take back the space the scale frees.
  smallSwitch: { transform: [{ scale: 0.7 }], marginHorizontal: -6, marginVertical: -4 },
  toggleLabel: { fontSize: 13 },
  sidebarTitleRow: {
    flexDirection: "row",
    alignItems: "center",
    justifyContent: "space-between",
  },
  sidebarTitle: { fontSize: 12, fontWeight: "600", textTransform: "uppercase", paddingHorizontal: 8 },
  divider: { height: 1, marginVertical: 6 },
  sidebarGroup: { gap: 2 },
  sidebarHeading: { flexDirection: "row", alignItems: "center", gap: 4, paddingHorizontal: 4, paddingVertical: 6 },
  chevronSlot: { width: 14, height: 14, alignItems: "center", justifyContent: "center" },
  sidebarHeadingText: {
    flex: 1,
    fontSize: 12,
    fontWeight: "600",
    lineHeight: 14,
    textTransform: "uppercase",
  },
  // The heading's padding, chevron and gap (4 + 14 + 4), less the item's own padding (8).
  indented: { marginLeft: 14 },
  sidebarItem: { paddingHorizontal: 8, paddingVertical: 6, borderRadius: 6 },
  sidebarItemRow: { flexDirection: "row", alignItems: "flex-start", gap: 8 },
  sidebarLabel: { flex: 1 },
  // Nudged down so the smaller count sits level with the label's first line.
  sidebarCount: { paddingTop: 2 },
  raised: { zIndex: 1 },
  measure: { position: "absolute", top: 0, left: 0, right: 0, opacity: 0 },
  tooltip: {
    position: "absolute",
    top: "100%",
    left: 0,
    right: 0,
    marginTop: 2,
    padding: 6,
    borderWidth: 1,
    borderRadius: 6,
  },
  selectedLabel: { fontWeight: "600" },
  toolbar: {
    flexDirection: "row",
    alignItems: "center",
    justifyContent: "space-between",
    paddingHorizontal: 12,
    paddingVertical: 8,
    borderBottomWidth: 1,
  },
  toggles: { flexDirection: "row", flexWrap: "wrap", flexShrink: 1, alignItems: "center", gap: 16 },
  toggle: { flexDirection: "row", alignItems: "center", gap: 8 },
  searchGroup: { gap: 4, flexShrink: 1 },
  search: {
    flexDirection: "row",
    alignItems: "center",
    gap: 6,
    minWidth: 220,
    paddingHorizontal: 8,
    paddingVertical: 4,
    borderWidth: 1,
    borderRadius: 6,
  },
  searchInput: { flex: 1, paddingVertical: 2 },
  iconButton: { padding: 4 },
  rail: { width: 32, alignItems: "center", paddingTop: 8, borderRightWidth: 1 },
  toolbarButton: {
    flexDirection: "row",
    alignItems: "center",
    gap: 6,
    paddingHorizontal: 8,
    paddingVertical: 4,
    borderWidth: 1,
    borderRadius: 6,
  },
  disabled: { opacity: 0.5 },
  banner: {
    flexDirection: "row",
    alignItems: "center",
    gap: 12,
    margin: 12,
    padding: 8,
    borderWidth: 1,
    borderRadius: 6,
  },
  bannerText: { flex: 1 },
  empty: { padding: 24, alignItems: "center" },
  board: { padding: 12, gap: 12 },
  // A column, not the default row: the board's rows stack, and stretch to its width.
  boardBody: { flexGrow: 1, flexDirection: "column", gap: 6 },
  // Columns share the row's width equally, down to a floor below which the board scrolls.
  row: { flexDirection: "row", gap: 8 },
  rowBlock: { gap: 6, paddingTop: 6 },
  rowHeader: { flexDirection: "row", alignItems: "center", gap: 6 },
  rowTitle: { fontSize: 13, fontWeight: "500", flexShrink: 1 },
  rowStatus: { textTransform: "uppercase" },
  // A definite `width`, not `flex: 1`: flex: 1 sizes columns from their content,
  // misaligning them between rows. Not `width: 0` with `minWidth`: Yoga leaves the
  // floor out of the content width, so the board can't scroll.
  column: { width: 300, flexGrow: 1 },
  cell: { gap: 6 },
  columnTitle: { fontSize: 12, fontWeight: "600", textTransform: "uppercase" },
  card: { borderWidth: 1, borderRadius: 6, padding: 10, gap: 6 },
  context: { opacity: 0.5 },
  cardTitle: { fontWeight: "500" },
  cardRow: { flexDirection: "row", alignItems: "center", justifyContent: "space-between" },
  cardIcons: { flexDirection: "row", alignItems: "center", gap: 6 },
  cardId: { alignSelf: "flex-end", fontStyle: "italic" },
  small: { fontSize: 11 },
  inline: { flexDirection: "row", alignItems: "center", gap: 2 },
});
