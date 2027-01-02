Status: claimed
Type: task
Blocked by: 01

# Integrate multi-agent coordination into the factory CLI

Finish the existing coordination implementation on current master. Reuse ticket 01's plan, implementation, documentation and tests. Use the same factory maintenance workflow on maintenance/factory-coordination.

## Acceptance criteria
- [ ] One ./factory entry point exposes help, claim (exact and --next), heartbeat/watch, checkpoint, pause, resume, handoff, takeover, release and isolated run. Preserve Replay.
- [ ] Preserve the read-only Status queue with dependencies, scope, worktrees and PR checks. Surface live owner, heartbeat age, state, path/resource conflicts and uncertainty. Provide machine-readable coordination status across clones.
- [ ] Keep default Doctor setup checks and add explicit coordination diagnostics for origin, atomic push capability, identity, registry, worktrees and stack drift without publishing changes.
- [ ] Preserve the ten existing coordination cases covering concurrent selection, ownership, recovery, isolation, stack preservation and offline refusal. Test through ./factory against disposable origins including an installed checkout.
- [ ] Document setup, workflow, recovery, limitations and command modes. Run Doctor, Status, Replay, hook and planning regression checks.

## Progress
- Claimed on a dedicated maintenance branch from 14b0442. Original ticket 01 was completed locally before the root CLI landed.
