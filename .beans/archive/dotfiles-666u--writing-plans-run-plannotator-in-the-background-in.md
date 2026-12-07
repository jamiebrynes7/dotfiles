---
# dotfiles-666u
title: 'writing-plans: run plannotator in the background instead of a 30-minute timeout'
status: completed
type: task
priority: low
created_at: 2026-10-11T16:25:55Z
updated_at: 2026-12-04T17:41:22Z
---

Mirror the brainstorming change from dotfiles-cs7q in `home/lib/ai/skills/writing-plans/SKILL.md`: where it says to set a 30-minute Bash timeout for the plannotator breakdown review, run the command in the background when the shell tool notifies on exit (allowing at least 30 minutes), falling back to a 30-minute foreground timeout otherwise. The skill also deploys to Cursor and Codex, so keep the wording tool-agnostic.

## Acceptance criteria

- [x] writing-plans' plannotator instruction prefers a background run with exit notification, with the timeout as the fallback

## Note (dotfiles-0xxh)

Cursor support has been removed from this repo: `home/programs/cursor` and the `cursor` frontmatter variant no longer exist. Skip every Cursor step, file and expectation in this plan; Codex is the only assistant that flattens skills.

## Summary of Changes

The writing-plans plannotator breakdown review now runs in the background where the shell tool notifies on exit (allowing at least 30 minutes), falling back to a foreground run with a 30-minute timeout. The wording is the same as brainstorming's and names no assistant's tools.
