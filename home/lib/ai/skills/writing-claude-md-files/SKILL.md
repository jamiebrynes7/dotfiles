---
name: writing-claude-md-files
description: Use when creating, editing, reviewing or shortening a CLAUDE.md or AGENTS.md file, at the root of a project or in a folder - the test every line has to pass, how long the file may get, what goes in the root and what in a folder, and where everything else belongs
cc:user-invocable: false
---

# Writing CLAUDE.md Files

**REQUIRED**: Load the writing-claude-directives skill for how to word a directive. What goes into a CLAUDE.md file, and how long it gets, is decided here. All of it holds for an `AGENTS.md` too.

## The test for every line

Agents load the file whatever they are working on, so each line takes attention from every task, including the many it has nothing to do with. Ask of each line, new or old:

1. Could an agent find this by reading the code?
2. Would it actually go and look?

If both are yes, the line stays out. If you can't tell, don't add a new line: it can still be added once an agent gets it wrong. An old line may be there because something went wrong, so look at `git blame` before you remove it.

What often passes:

- **Exact commands** that can't be guessed, such as how to run a single test.
- **Hard rules**, such as a file nobody may edit by hand.
- **Places where the code is misleading**: an old pattern that is everywhere but must not be copied, or a folder that looks unused and isn't.
- **What had to be corrected more than once.**

These are examples, not sections to fill. Use the headings that the content needs, or none. Directory trees, lists of dependencies or exports, and summaries of what the code does nearly always fail, and they are the first to become untrue.

## Where the rest goes

- What explains one piece of code is a comment there.
- A procedure that gets repeated is a skill.
- For anything else, follow the project's own way of documenting, if it has one. If it has none, leave it out.

## Root and folder

There are two levels:

- **Root**: what every session needs, whatever it works on.
- **Folder**: only the traps of that area. Claude Code loads it once an agent opens a file there, on top of the root file, so it never repeats the root. Most folders need no file; create one for the first trap that passes the test.

## Length

About **1,000 words** for the root file and **400** for one in a folder. Check with `wc -w`, because long lines hide the size from a line count. These are ceilings, not targets.

A file over its length gets shorter by removing lines that fail the test. Splitting it with `@` imports saves nothing, because imported files load along with it. To point at a file, write its plain path.

## No "last verified" date

Don't add one, and don't update one that is there. It changes with any edit, whether or not anybody checked the rest, and git already knows when the file changed.

## Example

A folder file, complete:

```markdown
# Billing

- Amounts are integer cents, but `legacy_total` is in euros. Convert it with `fromLegacy()`.
- `invoices/v1/` looks unused. Two customers still call it, so don't delete it.
- Run one test against the fake gateway: `GATEWAY=fake pnpm vitest run <file>`. Without the variable it charges the sandbox account.
```

It doesn't say what billing does, what it exports or what uses it. An agent working there reads that in the code.
