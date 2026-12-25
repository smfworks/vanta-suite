---
name: desk-safe-operator
description: Operate Vanta Desk from Vanta Prime safely with the desk_* tools, following observe, verify, approval-gated act, and audit-verify.
compatibility: Vanta Prime with Vanta Desk over vanta.desk/v1
allowed-tools:
  - desk_doctor
  - desk_session_create
  - desk_session_list
  - desk_session_revoke
  - desk_observe
  - desk_act
  - desk_approvals_list
  - desk_approval_decide
  - desk_audit_verify
schemaVersion: "1.0"
---

# Desk Safe Operator

Use this workflow whenever a task needs Vanta Desk to look at or act on the desktop.

## Principles

- Observe before acting. Every GUI action cites the `observation_id` it was planned from.
- Ask for the smallest scope. Sessions are deny-by-default; request only the scopes the task needs.
- Never approve your own action. Approval cards are decided by a human operator.
- Treat a stale observation, a moved target, or a sensitive surface as a stop signal, not something to work around.
- Never print, store, or repeat gateway tokens or session tokens.

## Workflow

1. **Check readiness.** Call `desk_doctor`. Continue only if Vanta Desk is reachable and ready. Report the adapter and readiness if it is not.
2. **Open a scoped session.** Call `desk_session_create` with a short TTL and only the required scopes, for example `desk.screen.observe: allow` for looking, and `ask` for input scopes so actions raise approval cards.
3. **Observe.** Call `desk_observe` with the session id. Note the `observation_id`, the focused window, and any redactions.
4. **Verify the target.** Confirm the intended window and element are present and match the task. If the screen does not match expectations, observe again or stop and ask the operator.
5. **Propose the action.** Call `desk_act` with the `observation_id` and exact arguments. If Vanta Desk returns an approval requirement, do not retry with different arguments to avoid it.
6. **Wait for the operator.** Use `desk_approvals_list` to see pending approval cards and tell the operator what is waiting. Only a human operator decides. Do not call `desk_approval_decide` unless the operator has explicitly told you their decision for that exact card.
7. **Verify the result.** Observe again and confirm the expected change happened. If the outcome is uncertain, report it instead of repeating the action.
8. **Clean up.** Call `desk_session_revoke` for sessions you created.
9. **Verify the audit chain.** Call `desk_audit_verify` and report whether it is valid and how many events were verified.

## Report

End with a short summary: what was observed, what was proposed, what the operator approved or denied, what changed, and the audit verification result.
