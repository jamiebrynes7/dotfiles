import { defineAgentTool, type PluginHookContext, type PluginServerContext } from "@getpaseo/plugin/server";
import { createStatusRows } from "./server/status-rows.ts";
import { openStatusStore } from "./server/status-store.ts";
import { statusFromInput, statusInputSchema } from "./shared/status.ts";
import { SET_STATUS_TOOL, STATUS_ENV } from "./shared/tool-contract.ts";

const DESCRIPTION = `Set the status shown at the bottom of your chat, so the user can tell at a glance what you are doing, and whether you need them, when they come back to you among many parallel agents. It appears when your turn ends.

Call it when you start a task, whenever your phase changes, and always before you end a turn, even if the status is unchanged.

- summary: the task and where it stands, e.g. "Fixing the flaky auth test" or "Auth test fixed, all tests pass". Don't repeat what you are blocked on here; that goes in needs_user or waiting_on. At most 80 characters.
- needs_user: set whenever the user has to do or decide something, even if your own work is finished, and say what, e.g. "pick raise or clamp" or "merge the PR". Omit it otherwise. At most 60 characters.
- waiting_on: set whenever you are blocked on anything other than the user, e.g. "CI on #1234". Never use it for something the user has to do or decide; that goes in needs_user. Omit it while you are working, and when you have finished. At most 60 characters.
- links: up to 3 links worth opening, each with a kind: "pr" for the task's pull request, "review" for a review page awaiting the user (e.g. a Plannotator spec or docs review), "other" for anything else. Pass every link that still applies on every call, since each call replaces the whole status. Omit it when there are none.
- archivable: set it to true when you have finished and nothing is left for you or the user to do: the work is done and recorded, or you filed a reminder to pick it up later. The user gets a one-click Archive button. Omit it otherwise; a later call without it removes the button.

Set at most one of needs_user, waiting_on and archivable: true; a call with more than one is refused. If you need the user, set needs_user, even if you are also blocked on something else or have finished.`;

const PAGE_LIMIT = 200;

// Every non-archived agent the daemon knows of. A directory read, unlike a timeline
// fetch, never loads an agent.
async function listAgentIds(paseo: PluginHookContext["paseo"]): Promise<Set<string>> {
  const ids = new Set<string>();
  let cursor: string | undefined;
  do {
    const { entries, pageInfo } = await paseo.agents.list({
      page: { limit: PAGE_LIMIT, ...(cursor ? { cursor } : {}) },
    });
    for (const { agent } of entries) ids.add(agent.id);
    cursor = pageInfo.hasMore ? (pageInfo.nextCursor ?? undefined) : undefined;
  } while (cursor);
  return ids;
}

export default function contribute(server: PluginServerContext) {
  const store = openStatusStore();
  const rows = store.then(createStatusRows);

  // The server context has no Paseo handle, so pruning waits for the first hook to
  // bring one. Pruning here rather than on an archive hook also catches agents removed
  // while the plugin was off.
  let pruned: Promise<void> | undefined;
  function pruneOnce(paseo: PluginHookContext["paseo"]): void {
    pruned ??= Promise.all([store, listAgentIds(paseo)])
      .then(([saved, ids]) => saved.retain(ids))
      .catch((error: unknown) => console.warn("agent-status: could not list agents to prune saved statuses", error));
  }

  const setStatus = defineAgentTool({
    name: SET_STATUS_TOOL,
    title: "Set status",
    description: DESCRIPTION,
    input: statusInputSchema,
    async execute(input, { agent }) {
      (await rows).record(agent.id, statusFromInput(input, Date.now()));
      return { text: "Status updated." };
    },
  });

  const removeOpenHook = server.addHook("agent.open.before", async ({ request }, { paseo }) => {
    pruneOnce(paseo);
    if (request.purpose !== "interactive") return request;
    // Not awaited: the agent is registered only after this hook returns, and the
    // restore waits for that.
    void rows.then((statusRows) => statusRows.restore(paseo, request.agentId));
    return {
      ...request,
      tools: [...request.tools, setStatus],
      env: { ...request.env, [STATUS_ENV]: "1" },
    };
  });
  // Every outcome counts: a cancelled or failed turn still leaves the agent idle with
  // its last status worth showing.
  const removeTurnHook = server.addHook("agent.turn.after", async ({ agent }, { paseo }) => {
    pruneOnce(paseo);
    await (await rows).showAtBottom(paseo, agent.id);
  });
  return async () => {
    removeOpenHook();
    removeTurnHook();
    await (await store).flush();
  };
}
