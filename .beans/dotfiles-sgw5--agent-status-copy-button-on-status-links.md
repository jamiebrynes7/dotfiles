---
# dotfiles-sgw5
title: 'agent-status: copy button on status links'
status: completed
type: feature
priority: normal
created_at: 2026-12-02T11:03:26Z
updated_at: 2026-12-02T11:08:01Z
---

Add a small copy icon beside each link in the agent-status card that copies the URL to the clipboard.

- [x] Add copy button to LinkRow
- [x] Typecheck

## Summary of Changes

Added a CopyLink button (Copy icon, 12px, muted) after each link in the agent-status card's LinkRow. It copies the full URL via copyText and confirms with a toast, following the beans plugin's CopyId pattern. Checked by hand in ts/paseo-demo.sh.
