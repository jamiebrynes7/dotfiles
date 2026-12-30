import { z } from "zod";

export const LINK_KINDS = ["pr", "review", "other"] as const;
export const MAX_LINKS = 3;

const linkInputSchema = z.object({
  kind: z.enum(LINK_KINDS).describe('"pr" for a pull request, "review" for a review page (e.g. Plannotator), "other" for anything else.'),
  url: z.url({ protocol: /^https?$/ }).trim().max(500).describe("An http(s) URL."),
});

export const statusInputSchema = z
  .object({
    summary: z
      .string()
      .trim()
      .min(1)
      .max(80)
      .describe("What you are doing right now, in one short line, e.g. \"Fixing the flaky auth test\"."),
    needs_user: z
      .string()
      .trim()
      .min(1)
      .max(60)
      .optional()
      .describe('What the user has to do or decide, if anything, e.g. "pick a schema" or "review the spec".'),
    waiting_on: z
      .string()
      .trim()
      .min(1)
      .max(60)
      .optional()
      .describe('What you are blocked on other than the user, if anything, e.g. "CI on #1234".'),
    links: z
      .array(linkInputSchema)
      .min(1)
      .max(MAX_LINKS)
      .optional()
      .describe("Links worth opening for this task, such as its pull request or a review awaiting the user."),
    archivable: z
      .boolean()
      .optional()
      .describe("True when you are finished and nothing is left for you or the user to do, so the user can archive you."),
  })
  // Each of these answers whose move it is: the user's, something else's, or nobody's.
  .superRefine((input, ctx) => {
    const set = (["needs_user", "waiting_on", "archivable"] as const).filter((field) => input[field]);
    if (set.length < 2) return;
    ctx.addIssue({
      code: "custom",
      message: `${set.join(" and ")} can't be set together: use needs_user when the user has to do or decide something, waiting_on when you are blocked on anything else, and archivable: true only when nothing is left for you or the user to do`,
    });
  });

export type StatusInput = z.output<typeof statusInputSchema>;

/** The status one `set_status` call records. Each call replaces the whole status, so an omitted field is cleared. */
export function statusFromInput(input: StatusInput, setAt: number): Status {
  return {
    summary: input.summary,
    ...(input.needs_user ? { needsUser: input.needs_user } : {}),
    ...(input.waiting_on ? { waitingOn: input.waiting_on } : {}),
    ...(input.links ? { links: input.links } : {}),
    ...(input.archivable ? { archivable: true } : {}),
    setAt,
  };
}

export const STATUS_ROW_KIND = "agent-status";
export const STATUS_ROW_VERSION = 1;

/** `kind` is a plain string here so a client older than a new kind still renders the row. */
export const statusLinkSchema = z.object({ kind: z.string(), url: z.string() });
export type StatusLink = z.output<typeof statusLinkSchema>;

/** A status as rows and the state file hold it. */
export const statusSchema = z.object({
  summary: z.string(),
  needsUser: z.string().optional(),
  waitingOn: z.string().optional(),
  links: z.array(statusLinkSchema).optional(),
  archivable: z.boolean().optional(),
  setAt: z.number(),
});
export type Status = z.output<typeof statusSchema>;

/**
 * A row is either the current status or one a later status replaced. Replaced rows stay in
 * the timeline because the daemon can't delete a row, only overwrite it under the same id.
 */
export const statusRowSchema = z.union([
  z.object({ superseded: z.literal(true) }),
  statusSchema,
]);
export type StatusRow = z.output<typeof statusRowSchema>;
