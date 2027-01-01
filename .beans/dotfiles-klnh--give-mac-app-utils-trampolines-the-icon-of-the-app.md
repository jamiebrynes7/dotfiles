---
# dotfiles-klnh
title: Give mac-app-util's trampolines the icon of the app they open
status: completed
type: bug
priority: normal
created_at: 2027-01-01T23:26:41Z
updated_at: 2027-01-01T23:28:09Z
---

The trampolines in `~/Applications/Home Manager Trampolines` show AppleScript's script icon on recent macOS. `osacompile` writes `CFBundleIconName = applet` and its own `Assets.car`, which macOS prefers to the `.icns` that mac-app-util copies in.

Upstream issue: https://github.com/hraban/mac-app-util/issues/36
Upstream fix, unmerged: https://github.com/hraban/mac-app-util/pull/44

## Todo

- [x] Carry the PR's diff as a patch and have the activation use the patched tool
- [x] Build the patched tool in `checks.aarch64-darwin`

## Summary of Changes

- `home/mac-app-util/package.nix` patches the input's own package with the PR's diff, `app-icons.patch`.
- `home/mac-app-util/default.nix` imports upstream's home-manager module and replaces its `trampolineApps` activation entry, so that it runs the patched tool.
- `checks.aarch64-darwin.mac-app-util` builds the patched tool.

The directory goes once upstream has merged the PR and the input is updated.
