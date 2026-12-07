---
# dotfiles-3o91
title: Always allow substitutes in CI
status: completed
type: task
created_at: 2026-12-04T18:04:44Z
updated_at: 2026-12-04T18:04:44Z
---

nix-quick-install-action doesn't set always-allow-substitutes, unlike the Determinate installer, so allowSubstitutes = false derivations (user-environment, paseo-plugin-*-sdk-version) built locally instead of coming from nimbus after dotfiles-dss0. Found when porting the switch to sys-enterprise, where it doubled flake check time.

## Todo
- [x] Set always-allow-substitutes = true in ci.yml's nix_conf

## Summary of Changes

Added always-allow-substitutes = true to nix_conf in ci.yml.
