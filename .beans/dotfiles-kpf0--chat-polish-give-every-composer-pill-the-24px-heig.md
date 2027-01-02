---
# dotfiles-kpf0
title: 'chat-polish: give every composer pill the 24px height'
status: completed
type: bug
priority: normal
created_at: 2027-01-02T13:23:38Z
updated_at: 2027-01-02T13:31:06Z
---

In the pill row above Paseo's composer, pills that plugins add (last-response) are 32px high while the built-in ones are 24px: paseo-chat-polish's height rule names only four test ids.

- [x] Reproduce: measure the pills in a demo daemon
- [x] Patch the rule in packages/paseo-plugin-paseo-chat-polish to cover the whole row
- [x] Measure again; check that nothing outside the row matches
- [x] Check that the build fails when the patched line is gone

## Summary of Changes

packages/paseo-plugin-paseo-chat-polish patches the plugin's 24px rule to also match every button in the composer's pill row. Measured in demo daemons of Paseo 0.23.2 and 0.23.3: last-response went from 32px to 24px, like the other pills. `substituteInPlace --replace-fail` fails the build when the patched line changes.
