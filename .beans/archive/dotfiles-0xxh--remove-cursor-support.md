---
# dotfiles-0xxh
title: Remove Cursor support
status: completed
type: task
priority: normal
created_at: 2026-12-03T08:53:05Z
updated_at: 2026-12-03T09:08:45Z
---

Drop the cursor home-manager module and every Cursor-specific path: the cursor frontmatter variant, checks, docs, and open beans that plan Cursor work.

- [x] Delete home/programs/cursor
- [x] Drop the cursor variant from process-frontmatter and skill frontmatter
- [x] Update checks (home-eval, skill-extra-references, paseo-repo-profiles fixture)
- [x] Update comments and CLAUDE.md files
- [x] Update open beans that reference Cursor
- [x] nix flake check passes (left to CI)

## Summary of Changes

Deleted the cursor home-manager module (skills fan-out and MCP config). Dropped the `cursor` frontmatter variant from process-frontmatter, the retro skill and the paseo-repo-profiles fixture. Removed cursor from the home-eval and skill-extra-references checks. Updated comments and both CLAUDE.md files. Retitled dotfiles-olcp and added a note to the open plugin-plan beans saying their Cursor steps no longer apply.
