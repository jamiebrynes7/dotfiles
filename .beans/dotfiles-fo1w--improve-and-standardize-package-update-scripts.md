---
# dotfiles-fo1w
title: Improve and standardize package update scripts
status: todo
type: feature
priority: normal
created_at: 2026-04-27T10:44:37Z
updated_at: 2026-12-30T15:39:55Z
---

Standardize the package update scripts under `packages/*/update.sh` and add two behavior improvements: skipping hash recomputation when the resolved version hasn't changed (done), and honoring a per-package pin file that opts the package out of auto-updates.

## Background

This covers three of the update scripts:

- `packages/plannotator/update.sh` — GitHub release flow with a `PLATFORM_MAP`, fetches per-platform hashes, writes `hashes.json`.
- `packages/sprite/update.sh` — largely the same structure as plannotator (different download host, version lookup, artifact format and platform suffixes, and no check that the release exists), same `hashes.json` shape.
- `packages/beans/update.sh` — `main`-branch unstable flow, computes source hash + Go vendor hash + pnpm deps hash, writes `data.json`.

plannotator and sprite share much of their code. All three skip the hash work when the upstream version hasn't moved (dotfiles-4d6w), but there is no way to tell the periodic update job "leave this package alone for now".

## Goals

- Reduce duplication between `plannotator` and `sprite` (and leave a clean shape for future release-tarball packages).
- Make repeated runs of an update script cheap when nothing changed upstream (done).
- Give a simple, in-tree mechanism to pin a package to a specific version and skip it during auto-updates.

## Children

- **dotfiles-4d6w** — Skip hash recomputation when upstream version is unchanged.
- **dotfiles-56hj** — Add pin-file marker to opt packages out of auto-updates (includes documenting the convention).

## Todo

- [ ] Audit the three existing scripts and decide on a shared structure (shared library vs. per-script convention) — keep it pragmatic, only factor out what is actually duplicated.
- [ ] Standardize the metadata file shape and naming (currently `hashes.json` for plannotator/sprite, `data.json` for beans) where it makes sense; document any intentional differences.
- [ ] Standardize CLI surface: `update.sh [VERSION]` resolution, error messages, exit codes.
- [ ] Verify each script still works end-to-end after the refactor (run against current upstream, confirm the metadata file is byte-identical when there are no changes).
