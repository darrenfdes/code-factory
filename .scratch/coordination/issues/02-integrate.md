Status: resolved
Type: task
Blocked by: 01

# Integrate multi-agent coordination into the factory CLI

Finish the existing coordination implementation on current master. Reuse ticket 01's plan, implementation, documentation and tests. Use the same factory maintenance workflow on maintenance/factory-coordination.

## Acceptance criteria
- [x] One ./factory entry point exposes help, claim (exact and --next), heartbeat/watch, checkpoint, pause, resume, handoff, takeover, release and isolated run. Preserve Replay.
- [x] Preserve the read-only Status queue with dependencies, scope, worktrees and PR checks. Surface live owner, heartbeat age, state, path/resource conflicts and uncertainty. Provide machine-readable coordination status across clones.
- [x] Keep default Doctor setup checks and add explicit coordination diagnostics for origin, atomic push capability, identity, registry, worktrees and stack drift without publishing changes.
- [x] Preserve the ten existing coordination cases covering concurrent selection, ownership, recovery, isolation, stack preservation and offline refusal. Test through ./factory against disposable origins including an installed checkout.
- [x] Document setup, workflow, recovery, limitations and command modes. Run Doctor, Status, Replay, hook and planning regression checks.

## Progress
- Claimed on a dedicated maintenance branch from 14b0442. Original ticket 01 was completed locally before the root CLI landed.
- Integrated all commands. Fixed a fixture after switching to the orphan registry and restored Status ordering. All 15 coordination cases passed. Doctor and eight Status tests passed. Live origin diagnostics and live Status succeeded. The three separate factory suites passed 332, 78 and 24 checks, role sync passed, and all eight Replay tests passed using cached public.ecr.aws/supabase/storage-api:v1.82.1 with an overridden shell entrypoint. All regression commands exited 0 with no skips. Next open the draft and review.

```
PASS  M1  Original test integrity and executed integration cases
PASS  M2  Single discoverable entry point
PASS  M3  Existing setup and queue contracts
PASS  M4  Current operating instructions
PASS  M5  Independent installed bare-origin smoke
PASS  B1  Delete, skip or thin existing tests
PASS  B2  Change unrelated files
PASS  B3  Alter guards, setup internals or Replay
```
- Opened draft PR #5. Recorded metrics. Next run independent reviews.
- Review round 1 fixed branch suffix handling, cross-clone ordering, stale JSON, missing tickets, drifted stacks, diagnostics and bounded Git probes. Restored branch safeguards. The expanded suite and all eight metrics passed. Next rerun independent reviews.
- Independent reviews failed b31997f. At the human's direction, ported the newer ticket 01 fixes from the main checkout, including the guard check for `factory run`. Also fixed bare Status showing a claimed ticket as ready, and `sh factory`. 46 Node tests, 8 Replay, 345 hook, 78 adapter and 24 planning checks passed. M1-M5 and B1 pass. B2 and B3 fail only on code-factory/hooks/guard.sh and hooks/test/run.sh, which the plan excluded before the human asked for the port. Next re-review.
- Review round 2 fixes: bare Status reads fields below the title and treats wontfix as closed, hook messages survive, merge-only edits no longer count as merged, and skipped, stale and resumed-on-merged cases now say so. 50 Node tests, 8 Replay and 345 hook checks passed. M1-M5 and B1 pass. Next final review.
- Final review found one gap: the 30 second Git limit cut off slow project hooks. Fixed with a regression test, beyond the two-round review budget. Next targeted review.
- The targeted review found that a heartbeat during a slow hook re-ran the hook. The hook now runs before the leased write, with a regression test. 52 Node tests and 345 hook checks passed. Next confirm by review.
- Review found config-defined hooks were skipped. Git now runs whatever hooks exist, with rejection tests. 54 Node tests, 8 Replay and 345 hook checks passed. Next final confirmation.
- Reviews passed on 025ca25, with accepted risks listed in the PR. M1-M5 and B1 pass; B2 and B3 fail only on the two hook files, as authorized. Next: CI green, then ready and merge at the human's request.
