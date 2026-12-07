---
# dotfiles-dss0
title: Switch CI to nix-quick-install-action
status: completed
type: task
priority: normal
created_at: 2026-12-04T17:20:07Z
updated_at: 2026-12-04T17:46:21Z
---

Replace DeterminateSystems/nix-installer-action with nixbuild/nix-quick-install-action (single-user, no daemon) in ci.yml, update-flake-lock.yml and auto-update.yml. The dotfiles don't assume Determinate Nix, so upstream Nix is a fine CI baseline, and install is faster.

Gotchas found reading the source:
- the nimbus netrc must be readable by the runner user (no root daemon any more), else 401s silently become cache misses
- passing nix_conf replaces its max-jobs = auto default

## Todo
- [x] Swap the installer in all three workflows
- [x] Rework the nimbus netrc step in ci.yml
- [x] First master run after merge: niks3 reports Push mode: daemon and paths reach nimbus
- [x] Branch runs substitute from nimbus rather than building
- [x] Confirm Linux builds are sandboxed (needed apparmor_restrict_unprivileged_userns=0)

## Notes

Branch runs 47386057229 (sandbox probe failed: unsandboxed) and 47386556910 (green after the sysctl). Nimbus reads work on both systems. Push can only be confirmed by the first master run, since skip-push is set off master. Sandbox probe step removed before merge.

## Summary of Changes

CI, update-flake-lock and auto-update now install upstream single-user Nix with nixbuild/nix-quick-install-action@v36 instead of the Determinate installer (#499). Installs dropped from ~50s to ~15s on macOS and ~16s to ~2s on Linux.

Single-user Nix needed three adjustments: the nimbus netrc is written to $RUNNER_TEMP as the runner user, nix_conf restates max-jobs = auto, and Ubuntu runners set kernel.apparmor_restrict_unprivileged_userns=0 so builds stay sandboxed rather than silently falling back. niks3-action needed no change.

Uploads verified on master run 47390136617 (after #501): it built the new x86_64-linux home-eval output /nix/store/vkqffkv9wzxbhw8xgv0hg7f3h21lspaf-home-eval in daemon push mode, and that path is now in nimbus.
