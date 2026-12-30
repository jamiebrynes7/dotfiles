---
# dotfiles-pes5
title: 'agent-status: say what the user has to do in a status'
status: completed
type: feature
priority: normal
created_at: 2026-12-30T12:47:18Z
updated_at: 2026-12-30T14:32:14Z
---

set_status gains an optional needs_user (1-60 characters), which says what the user has to do or decide. waiting_on is then only for other things, such as CI.

- [x] Schema: needs_user, stored as needsUser; at most one of needs_user, waiting_on and archivable: true, refused with an error naming the conflict
- [x] Rows and state saved before the change still load
- [x] Tool description and Stop hook reminder name needs_user for the user
- [x] The status card shows needs_user distinctly from waiting_on
- [x] Demo seed covers it

## Summary of Changes

- set_status takes needs_user (1-60 characters), stored as needsUser. A call with more than one of needs_user, waiting_on and archivable: true is refused, and the error names the fields.
- The tool description, the schema's field descriptions and the Stop hook reminder send anything the user has to do or decide to needs_user. The text of waiting_on is still not interpreted.
- The status card shows needs_user as "Needs you: ..." in a band filled with the warning colour. waiting_on keeps its line.
- The status shape is defined once, in shared/status.ts, for rows and the state file. The row version stays 1.
