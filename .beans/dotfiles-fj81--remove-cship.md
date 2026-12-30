---
# dotfiles-fj81
title: Remove cship
status: completed
type: task
priority: normal
created_at: 2026-12-30T15:37:21Z
updated_at: 2026-12-30T15:38:45Z
---

cship, a status line for Claude Code, is no longer used.

- [x] Remove packages/cship and home/programs/claude-code/cship
- [x] Drop it from CLAUDE.md and the open beans
- [x] Check that Claude Code's settings build without a statusLine

## Summary of Changes

Removed the cship package and its home-manager module, and its mentions in CLAUDE.md. The open beans about update scripts no longer name it: dotfiles-fo1w now compares plannotator's script with sprite's, which has largely the same structure. Claude Code's generic statusLine option stays, and settings.json builds without a statusLine when it is unset.
