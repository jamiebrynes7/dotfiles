---
# dotfiles-6v9x
title: Re-pin the paseo SDK's exact peers (zod) alongside the SDK
status: completed
type: bug
priority: normal
created_at: 2026-12-26T17:17:25Z
updated_at: 2026-12-26T17:48:35Z
---

Since @getpaseo/plugin 0.22.0 pins its zod peer to exactly 4.6.7, ts/update-paseo-sdk.sh fails with ERESOLVE: it bumps the SDK but leaves zod locked at 4.4.3 in every plugin. The nightly auto-update has been red since 2026-12-13 and paseo is stuck at 0.21.1.

- [x] Re-pin exact-version SDK peers a plugin lists in devDependencies
- [x] Run packages/paseo/update.sh to bump to the latest release
- [x] Plugin typecheck/sdk-version checks pass

## Summary of Changes

ts/update-paseo-sdk.sh now re-pins any peer that @getpaseo/plugin pins to an exact version (today only zod) in each plugin that lists it, alongside the SDK itself (#530). The manually dispatched auto-update then opened #532, bumping paseo 0.21.1 -> 0.22.4 with every plugin on SDK 0.22.4 / zod 4.6.7; it passed flake checks on Linux and macOS and merged.
