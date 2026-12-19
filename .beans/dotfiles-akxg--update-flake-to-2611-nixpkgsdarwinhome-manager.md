---
# dotfiles-akxg
title: Update flake to 26.11 nixpkgs/darwin/home-manager
status: completed
type: task
priority: normal
created_at: 2026-12-19T15:18:50Z
updated_at: 2026-12-19T15:38:24Z
---

Bump the four stable-channel inputs from 26.05 to 26.11.

nixpkgs 26.11 removed the `nixpkgs-<ver>-darwin` channels in favour of `nixpkgs-<ver>` (Hydra job `nixpkgs/release-26.11/tested`, which still gates on Darwin constituents), so `nixpkgs-darwin` now points at `nixpkgs-26.11`.

- [x] `nixpkgs.url` → `nixos-26.11`
- [x] `nixpkgs-darwin.url` → `nixpkgs-26.11`
- [x] `darwin.url` → `nix-darwin-26.11`
- [x] `home-manager.url` → `release-26.11`
- [x] Project templates → `nixos-26.11`
- [x] `nix flake update` the four inputs; re-pin beans/paseo hashes
- [x] Review nixpkgs / home-manager / nix-darwin 26.11 release notes for breaking changes
- [x] Update CLAUDE.md and workflow comments
- [x] `nix flake check` passes

## Summary of Changes

Bumped `nixpkgs` → `nixos-26.11`, `nixpkgs-darwin` → `nixpkgs-26.11` (upstream removed the `-darwin` channel suffix; the channel still gates on Darwin builds, so the two-input model is kept), `darwin` → `nix-darwin-26.11`, `home-manager` → `release-26.11`, and the go/typescript project templates → `nixos-26.11`. Locked only those four inputs. Re-pinning the paseo and beans hashes against the new nixpkgs produced no change.

26.11 deprecates `stdenv.isLinux`/`isDarwin`, so all uses moved to `stdenv.hostPlatform.is*`; the home-eval derivation is byte-identical afterwards.

Release notes reviewed: home-manager 26.11's stateVersion-gated changes do not apply (check configs stay on `26.05`, matching existing hosts); removed HM aliases would fail eval, and `home-eval` evaluates cleanly. nix-darwin's changes (tmux bindings under stateVersion 7; the homebrew rework already shipped in 26.05) do not affect this repo.

Verified: full `nix flake check` on aarch64-darwin passes; x86_64-linux `home-eval` and `skill-extra-references` evaluate. x86_64-linux builds are left to CI.
