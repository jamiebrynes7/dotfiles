---
# dotfiles-dss0
title: Switch CI to nix-quick-install-action
status: in-progress
type: task
priority: normal
created_at: 2026-12-04T17:20:07Z
updated_at: 2026-12-04T17:21:05Z
---

Replace DeterminateSystems/nix-installer-action with nixbuild/nix-quick-install-action (single-user, no daemon) in ci.yml, update-flake-lock.yml and auto-update.yml. The dotfiles don't assume Determinate Nix, so upstream Nix is a fine CI baseline, and install is faster.

Gotchas found reading the source:
- the nimbus netrc must be readable by the runner user (no root daemon any more), else 401s silently become cache misses
- passing nix_conf replaces its max-jobs = auto default

## Todo
- [x] Swap the installer in all three workflows
- [x] Rework the nimbus netrc step in ci.yml
- [ ] Full CI run via workflow_dispatch: niks3 reports daemon mode, paths reach nimbus
- [ ] Second run substitutes from nimbus rather than building
- [ ] Confirm Linux builds are sandboxed
