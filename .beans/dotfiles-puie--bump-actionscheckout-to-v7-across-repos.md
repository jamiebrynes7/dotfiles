---
# dotfiles-puie
title: Bump actions/checkout to v7 across repos
status: completed
type: task
priority: normal
created_at: 2026-12-04T17:39:36Z
updated_at: 2026-12-04T17:41:09Z
---

actions/checkout@v4 is deprecated (Node 20). Bump to v7 (latest v7.0.1) in every active repo.

- [x] dotfiles
- [x] obelus
- [x] sys-enterprise
- [x] jamiebrynes.com
- [x] sprite-cli-nix
- [x] obsidian-todoist-plugin

## Summary of Changes

Bumped every actions/checkout reference to @v7 and opened a PR in each repo: obelus#90, sys-enterprise#8, jamiebrynes.com#147 (also moved a v3 reference), sprite-cli-nix#12, obsidian-todoist-plugin#496, and this repo. nimbus and beans-archive-action were already on v7. Six repos untouched since 2019-2021 (cookery, roam-backup, obsidian-hover-external-link, github-actions-dotnet, dotnet-build-github-action, git-tools) still use v1/v2/@master and were left alone.
