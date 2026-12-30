import { useAgent, usePaseo, type PluginTimelineItemProps } from "@getpaseo/plugin/client";
import { copyText, ExternalLink, Icon, useToast } from "@getpaseo/plugin/client/ui";
import { useEffect, useRef, useState } from "react";
import { Pressable, StyleSheet, Text, View } from "react-native";
import type { Status, StatusLink, StatusRow } from "../shared/status.ts";
import { formatAge } from "../shared/age.ts";
import { linkLabel } from "../shared/link-label.ts";

const TICK_MS = 30_000;

type Colors = PluginTimelineItemProps["theme"]["colors"];

function useNow(): number {
  const [now, setNow] = useState(() => Date.now());
  useEffect(() => {
    const timer = setInterval(() => setNow(Date.now()), TICK_MS);
    return () => clearInterval(timer);
  }, []);
  return now;
}

const LINK_ICONS: Record<string, string> = { pr: "GitPullRequest", review: "MessageSquareText" };

function CopyLink({ url, colors }: { url: string; colors: Colors }) {
  const toast = useToast();
  return (
    <Pressable
      accessibilityRole="button"
      accessibilityLabel={`Copy ${url}`}
      hitSlop={6}
      onPress={() =>
        copyText(url).then(
          () => toast.show("Copied link", { variant: "success" }),
          () => toast.error("Couldn't copy link"),
        )
      }
      style={styles.copy}
    >
      <Icon name="Copy" size={12} color={colors.foregroundMuted} />
    </Pressable>
  );
}

function LinkRow({ link, colors }: { link: StatusLink; colors: Colors }) {
  return (
    <View style={styles.row}>
      <View style={styles.iconSlot}>
        <Icon name={LINK_ICONS[link.kind] ?? "Link"} size={12} color={colors.foregroundMuted} />
      </View>
      <ExternalLink href={link.url} accessibilityLabel={`Open ${link.url}`}>
        <Text style={[styles.link, { color: colors.foregroundMuted }]} numberOfLines={1}>
          {linkLabel(link)}
        </Text>
      </ExternalLink>
      <CopyLink url={link.url} colors={colors} />
    </View>
  );
}

// Archiving a busy agent would cut off its turn or the shells and monitors it left
// running, so the button waits until it is idle with nothing in the background. An
// agent the client has no snapshot of reads as busy. Hosts before 0.20 send no
// `backgroundWork`, which reads as none.
function useArchivable(agentId: string) {
  const ref = useAgent(agentId, (agent) => agent.ref);
  const idle = useAgent(agentId, (agent) => agent.status === "idle" && (agent.backgroundWork?.count ?? 0) === 0);
  return idle === true && ref !== null ? ref : null;
}

function ArchiveButton({ agentId, colors }: { agentId: string; colors: Colors }) {
  const paseo = usePaseo();
  const ref = useArchivable(agentId);
  const [archiving, setArchiving] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const mounted = useRef(true);
  useEffect(() => {
    mounted.current = true;
    return () => {
      mounted.current = false;
    };
  }, []);

  if (ref === null) return null;

  function archive() {
    if (ref === null) return;
    setArchiving(true);
    setError(null);
    // On success the agent leaves the list and the card unmounts with it.
    paseo.agents
      .ref(ref)
      .archive()
      .catch((cause: unknown) => {
        if (mounted.current) setError(cause instanceof Error ? cause.message : String(cause));
      })
      .finally(() => {
        if (mounted.current) setArchiving(false);
      });
  }

  return (
    <View style={styles.archiveRow}>
      <Pressable
        accessibilityRole="button"
        accessibilityLabel="Archive this agent"
        disabled={archiving}
        onPress={archive}
        style={[styles.archive, { backgroundColor: colors.accent, borderColor: colors.accent }, archiving && styles.disabled]}
      >
        <Icon name="Archive" size={12} color={colors.accentForeground} />
        <Text style={[styles.archiveLabel, { color: colors.accentForeground }]}>{archiving ? "Archiving…" : "Archive"}</Text>
      </Pressable>
      {error ? (
        <Text style={[styles.error, { color: colors.statusDanger }]} numberOfLines={2}>
          Could not archive: {error}
        </Text>
      ) : null}
    </View>
  );
}

function StatusCard({ agentId, status, colors }: { agentId: string; status: Status; colors: Colors }) {
  const now = useNow();
  return (
    <View style={[styles.card, { backgroundColor: colors.surface1, borderColor: colors.border }]}>
      <View style={styles.row}>
        <Icon name="Activity" size={14} color={colors.accent} />
        <Text style={[styles.summary, { color: colors.foreground }]} numberOfLines={2}>
          {status.summary}
        </Text>
        <Text style={[styles.age, { color: colors.foregroundMuted }]}>{formatAge(now - status.setAt)}</Text>
      </View>
      {status.needsUser ? (
        <View style={[styles.needsUser, { backgroundColor: colors.statusWarning }]}>
          <View style={styles.iconSlot}>
            <Icon name="Hand" size={14} color={colors.surface1} />
          </View>
          <Text style={[styles.needsUserText, { color: colors.surface1 }]} numberOfLines={3}>
            Needs you: {status.needsUser}
          </Text>
        </View>
      ) : null}
      {status.waitingOn ? (
        <View style={styles.row}>
          <View style={styles.iconSlot}>
            <Icon name="Hourglass" size={12} color={colors.statusWarning} />
          </View>
          <Text style={[styles.waiting, { color: colors.statusWarning }]} numberOfLines={2}>
            Waiting on {status.waitingOn}
          </Text>
        </View>
      ) : null}
      {status.links?.map((link, index) => (
        <LinkRow key={index} link={link} colors={colors} />
      ))}
      {status.archivable ? <ArchiveButton agentId={agentId} colors={colors} /> : null}
    </View>
  );
}

export function StatusCardView({ agentId, item, theme }: PluginTimelineItemProps<StatusRow>) {
  if ("superseded" in item.data) return null;
  return <StatusCard agentId={agentId} status={item.data} colors={theme.colors} />;
}

const styles = StyleSheet.create({
  card: {
    gap: 4,
    borderWidth: 1,
    borderRadius: 8,
    paddingHorizontal: 10,
    paddingVertical: 8,
  },
  // Icons sit on the first line of text rather than centring on a wrapped block.
  row: { flexDirection: "row", alignItems: "flex-start", gap: 8 },
  // The 12px icons take the 14px summary icon's width, so every line's text, and the
  // Archive button, starts at the same indent.
  iconSlot: { width: 14, alignItems: "center" },
  summary: { fontSize: 13, fontWeight: "600", lineHeight: 18, flex: 1 },
  age: { fontSize: 11, lineHeight: 18 },
  // A filled band, the strongest thing on the card, since it is the user's move. The theme
  // has no foreground for statusWarning, so the text takes the card's own background, which
  // statusWarning has to contrast with anyway for the waiting line. The negative margin
  // cancels the padding, so the icon and text keep the indent of the other lines.
  needsUser: {
    flexDirection: "row",
    alignItems: "flex-start",
    gap: 8,
    borderRadius: 6,
    paddingVertical: 8,
    paddingHorizontal: 7,
    marginHorizontal: -7,
    marginVertical: 4,
  },
  needsUserText: { fontSize: 14, fontWeight: "700", lineHeight: 18, flex: 1 },
  waiting: { fontSize: 12, fontWeight: "500", lineHeight: 16, flex: 1 },
  link: { fontSize: 12, lineHeight: 16, textDecorationLine: "underline" },
  // Indented past the 14px icon slot and its gap, so the button lines up with the text
  // above. It closes the card, set apart from the lines above since it is the card's
  // one action.
  archiveRow: { flexDirection: "row", alignItems: "center", gap: 8, marginTop: 8, marginBottom: 2, paddingLeft: 22 },
  archive: {
    flexDirection: "row",
    alignItems: "center",
    gap: 6,
    borderWidth: 1,
    borderRadius: 6,
    paddingVertical: 5,
    paddingHorizontal: 14,
  },
  archiveLabel: { fontSize: 12, fontWeight: "600", lineHeight: 16 },
  disabled: { opacity: 0.5 },
  error: { fontSize: 12, lineHeight: 16, flex: 1 },
  // Centres the 12px icon on the 16px line of the link beside it.
  copy: { paddingVertical: 2 },
});
