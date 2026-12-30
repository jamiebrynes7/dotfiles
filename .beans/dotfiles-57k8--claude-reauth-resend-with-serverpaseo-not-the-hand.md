---
# dotfiles-57k8
title: 'claude-reauth: resend with server.paseo, not the handler''s scoped client'
status: in-progress
type: bug
priority: normal
created_at: 2026-12-30T17:48:10Z
updated_at: 2026-12-30T17:49:09Z
---

Paseo now rejects a handler's context.paseo once the handler has returned, so the resend after login & reload fails with 'Caller-scoped context.paseo cannot be used after its handler returned'.

- [x] Use a client that outlives the handler for the background job
- [x] Check the other repo-local plugins for the same pattern
- [x] Typecheck, and load the plugin in a throwaway 0.23.0 daemon
- [ ] Confirm the resend on a real expired login

## Notes

The recovery job now uses server.paseo. Only RPC and subscription handlers get a scoped client in 0.23.0; hooks get the long-lived one, so agent-status and repo-profiles are unaffected. The resent message is sent by the plugin service account, so it carries no user attribution.
