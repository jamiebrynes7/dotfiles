---
name: maintaining-project-context
description: Use when completing a development phase or branch, or after a change that may have made a CLAUDE.md or AGENTS.md file untrue - finds the lines that the change affects, corrects or removes them, and holds additions to a high bar
user-invocable: false
---

# Maintaining Project Context

**REQUIRED SUB-SKILL:** Use writing-claude-md-files for all context file creation and updates — it owns the test for every line, where a line goes, and the length of a file.

## Core Principle

**Correct and remove what the change made untrue.** That is the main job, because a wrong line misleads every later agent. Adding is the exception. Most changes add nothing, and many need no edit at all.

**Trigger:** end of a development phase or branch, or any finished change, however small: a fix inside one file can make a line untrue as well.

## Format Detection (do this first)

```bash
ls -la AGENTS.md CLAUDE.md 2>/dev/null
```

An `AGENTS.md` at the root means the repo is AGENTS.md-canonical: read the existing file before editing, write content to `AGENTS.md`, and give each one a companion `CLAUDE.md` alongside it containing exactly:

```markdown
Read @./AGENTS.md and treat its contents as if they were in CLAUDE.md
```

Otherwise the repo is CLAUDE.md-canonical — edit `CLAUDE.md` files directly. The filename is only about cross-platform agent compatibility; the same rules hold for both.

## The Process

Diff the working tree against the base — the branch point or the start of the phase — so that uncommitted work counts too:

```bash
git status --short
git diff <base-sha> --stat
git diff <base-sha>
```

1. **Find the lines it affects.** Read the root context file and those in the folders above each changed file. Then search all context files for what the diff renamed, removed or changed: names, paths, commands, numbers, behaviour.
2. **Check each one against the code**, not only the diff. Correct a line if the corrected version still passes the test in writing-claude-md-files, and remove it otherwise. Don't leave half a list: in a directory tree or a table, correct the entry, or remove the whole block.
3. **Add a line only if it passes that test.** A changed contract, a new export or a new folder is by itself no reason: an agent sees those in the code.
4. **Leave the rest of the file alone.** If it is over its length, say so, and suggest trimming it as a change of its own.

Finish by saying which lines you corrected, removed or added, or that nothing needed to change.
