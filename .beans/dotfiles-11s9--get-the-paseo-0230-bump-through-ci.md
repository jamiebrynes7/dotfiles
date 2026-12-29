---
# dotfiles-11s9
title: Get the paseo 0.23.0 bump through CI
status: completed
type: task
priority: normal
created_at: 2026-12-29T10:20:17Z
updated_at: 2026-12-29T10:32:09Z
---

PR #538: paseo 0.23.0 fails in postInstall because npm now hoists node-pty.

- [x] Replace the node-pty copy with a check on the built package
- [x] Parse every built-in tool name again for the denylist
- [x] Verify the source patches and the SQLite migration

## Summary of Changes

- Dropped the node-pty copy: upstream's trace script ships the addon again. An install check loads it from $out, wherever npm put it, and requires an executable spawn-helper on macOS.
- The built-in tool denylist reads upstream's tool-metadata.ts, because 0.23.0 builds the browser tool names at runtime. An assertion fails the eval if a tool is missed.

- The home-eval check enables paseo, so CI runs that assertion.
