import assert from "node:assert/strict";
import { test } from "node:test";
import { formatAge } from "./age.ts";
import { linkLabel } from "./link-label.ts";
import { statusFromInput, statusInputSchema, statusRowSchema } from "./status.ts";
import { isSetStatusToolName } from "./tool-contract.ts";

const MINUTE = 60_000;

test("formatAge picks the largest unit", () => {
  assert.equal(formatAge(-5_000), "just now");
  assert.equal(formatAge(59_999), "just now");
  assert.equal(formatAge(12 * MINUTE + 30_000), "12m ago");
  assert.equal(formatAge(3 * 60 * MINUTE), "3h ago");
  assert.equal(formatAge(50 * 60 * MINUTE), "2d ago");
});

test("statusInputSchema enforces the length limits", () => {
  assert.ok(statusInputSchema.safeParse({ summary: "a".repeat(80), waiting_on: "b".repeat(60) }).success);
  assert.ok(!statusInputSchema.safeParse({ summary: "a".repeat(81) }).success);
  assert.ok(!statusInputSchema.safeParse({ summary: "ok", waiting_on: "b".repeat(61) }).success);
  assert.ok(statusInputSchema.safeParse({ summary: "ok", needs_user: "b".repeat(60) }).success);
  assert.ok(!statusInputSchema.safeParse({ summary: "ok", needs_user: "b".repeat(61) }).success);
  assert.ok(!statusInputSchema.safeParse({ summary: "ok", needs_user: "   " }).success);
  assert.ok(!statusInputSchema.safeParse({ summary: "   " }).success);
});

test("statusInputSchema validates links", () => {
  const parse = (links: unknown) => statusInputSchema.safeParse({ summary: "ok", links });
  const pr = { kind: "pr", url: "https://github.com/o/r/pull/1" };
  assert.deepEqual(parse([{ ...pr, url: `  ${pr.url} ` }]).data?.links, [pr]);
  assert.ok(parse([pr, { kind: "review", url: "http://localhost:19432/" }, { kind: "other", url: "https://x.dev" }]).success);
  assert.ok(!parse([pr, pr, pr, pr]).success);
  assert.ok(!parse([]).success);
  assert.ok(!parse([{ kind: "spec", url: pr.url }]).success);
  assert.ok(!parse([{ kind: "other", url: "javascript:alert(1)" }]).success);
  assert.ok(!parse([{ kind: "other", url: "file:///etc/passwd" }]).success);
  assert.ok(!parse([{ kind: "pr", url: "#1234" }]).success);
  assert.ok(!parse([{ kind: "other", url: `https://example.com/${"a".repeat(500)}` }]).success);
});

test("linkLabel names each kind of link", () => {
  const pr = (url: string) => linkLabel({ kind: "pr", url });
  assert.equal(pr("https://github.com/owner/repo/pull/1234"), "owner/repo#1234");
  assert.equal(pr("https://github.com/owner/repo/pull/1234/"), "owner/repo#1234");
  assert.equal(pr("https://github.com/owner/repo/pull/1234#discussion_r1"), "owner/repo#1234");
  assert.equal(pr("https://github.com/owner/repo/pull/1234/files"), "github.com/owner/repo/pull/1234/files");
  assert.equal(pr("https://gitlab.com/g/p/-/merge_requests/7/?tab=diffs"), "gitlab.com/g/p/-/merge_requests/7");
  assert.equal(linkLabel({ kind: "review", url: "http://localhost:19432/#abc" }), "Review");
  assert.equal(linkLabel({ kind: "other", url: "https://github.com/owner/repo/pull/1" }), "github.com/owner/repo/pull/1");
  assert.equal(linkLabel({ kind: "from-the-future", url: "https://x.dev/a/" }), "x.dev/a");
});

test("isSetStatusToolName matches the tool under Paseo's MCP server only", () => {
  assert.ok(isSetStatusToolName("mcp__paseo__set_status"));
  assert.ok(isSetStatusToolName("paseo.set_status"));
  assert.ok(!isSetStatusToolName("set_status"));
  assert.ok(!isSetStatusToolName("mcp__other__set_status"));
  assert.ok(!isSetStatusToolName("mcp__paseo__set_status_extra"));
});

test("statusInputSchema refuses more than one of needs_user, waiting_on and archivable, naming them", () => {
  const conflict = (fields: object) => {
    const result = statusInputSchema.safeParse({ summary: "ok", ...fields });
    return result.success ? null : result.error.issues.map((issue) => issue.message.split(" can't be set together")[0]);
  };
  const needs_user = "pick a schema";
  const waiting_on = "CI on #1";
  assert.deepEqual(conflict({ needs_user, waiting_on }), ["needs_user and waiting_on"]);
  assert.deepEqual(conflict({ needs_user, archivable: true }), ["needs_user and archivable"]);
  assert.deepEqual(conflict({ waiting_on, archivable: true }), ["waiting_on and archivable"]);
  assert.deepEqual(conflict({ needs_user, waiting_on, archivable: true }), ["needs_user and waiting_on and archivable"]);
  for (const alone of [{ needs_user }, { waiting_on }, { archivable: true }]) {
    assert.equal(conflict(alone), null);
    assert.equal(conflict({ archivable: false, ...alone }), null);
  }
});

test("waiting_on is free text, so one that names the user is still accepted", () => {
  const input = statusInputSchema.parse({ summary: "ok", waiting_on: "you: pick a schema" });
  assert.deepEqual(statusFromInput(input, 5), { summary: "ok", waitingOn: "you: pick a schema", setAt: 5 });
});

test("needs_user is trimmed and stored as needsUser", () => {
  const input = statusInputSchema.parse({ summary: "ok", needs_user: "  pick a schema " });
  assert.deepEqual(statusFromInput(input, 5), { summary: "ok", needsUser: "pick a schema", setAt: 5 });
});

test("a row saved before needsUser existed parses unchanged", () => {
  const row = { summary: "ok", waitingOn: "you: pick a schema", setAt: 5 };
  assert.deepEqual(statusRowSchema.parse(row), row);
});

test("statusFromInput keeps archivable only when true, so a later call without it clears it", () => {
  const parse = (input: unknown) => statusInputSchema.parse(input);
  assert.deepEqual(statusFromInput(parse({ summary: "Done", archivable: true }), 5), {
    summary: "Done",
    archivable: true,
    setAt: 5,
  });
  assert.deepEqual(statusFromInput(parse({ summary: "Back at it" }), 6), { summary: "Back at it", setAt: 6 });
  assert.deepEqual(statusFromInput(parse({ summary: "Back at it", archivable: false }), 7), {
    summary: "Back at it",
    setAt: 7,
  });
});
