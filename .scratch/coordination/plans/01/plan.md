# Plan: Coordinate factory sessions across IDEs

Ticket: `.scratch/coordination/issues/01-coordinate.md`

## Goal

Coordinate independent IDE sessions through Git origin and Node.

## Approach

Create executable `code-factory/factory`. Serialize reservations on orphan `refs/heads/factory-sessions` with explicit expected-OID leases and atomic pushes covering changed ticket refs. Refetch and reselect after contention. Reject offline, malformed or unsupported origins. Store owner, heartbeat, reservations, stack heads and a digest of a random session credential supplied through the session environment. Never infer authority from a worktree.

## Design decisions

Use plain terminal rows showing owner, state, ticket, heartbeat age and conflicts for scanning without colour support. Send actionable errors to stderr.

## Slices

| # | Branch | Base | Delivers | Verified on its own by |
|---|---|---|---|---|
| 1 | agent-agnostic | 87d7616 | CLI and workflow | M1–M3 |

## Steps

### Slice 1

1. **[seam]** Race real clones against a bare origin. Assert independent ready selections, dependency filtering, unmanaged branch avoidance, path ancestry and resource conflicts, shared status, retries and offline refusal. Inspect remote refs directly.
2. **[seam]** Check fresh ownership on every mutation. Reject another session sharing the worktree. Test heartbeat, checkpoint, pause, resume, doctor, handoff and explicit stale takeover. Rotate credentials on transfers and reject prior owners. Reclaim released records across clones, verifying preserved stack heads with `git merge-base --is-ancestor`.
3. **[seam]** Verify separate worktrees, available ports and distinct test database namespaces. Document commands, recovery, clock skew, advisory isolation and direct Git limitations. Authorize only CLI atomic registry pushes and explicitly supersede ship-ticket branch checks, claims and direct pushes with claim/checkpoint.

## Success metrics

| ID | Measures | Command | Pass when | Expected before implementation | Guards against |
|---|---|---|---|---|---|
| M1 | Git integration | `tap=$(node --test --test-reporter=tap code-factory/test/coordination.test.mjs) && for t in race ownership recovery isolation offline; do grep -Eq "^ok [0-9]+ - $t$" <<<"$tap" \|\| exit 1; done` | exit 0 | `fail:coordination.test.mjs` | empty/skipped tests |
| M2 | Executable | `./code-factory/factory --help` | exit 0 | `fail:No such file` | missing mode |
| M3 | Workflow | `grep -F 'supersedes ship-ticket' docs/agents/factory.md && grep -F 'factory-sessions' docs/agents/factory.md && grep -F 'factory claim' docs/operating.md \|\| { echo missing; exit 1; }` | exit 0 | `fail:missing` | obsolete instructions |

## Boundaries (must not)

| ID | Must not | Command |
|---|---|---|
| B1 | Weaken tests | `.agents/skills/plan-feature/boundaries.sh tests-not-weakened "$BASE"` |
| B2 | Expand scope | `.agents/skills/plan-feature/boundaries.sh paths-within "$BASE" code-factory/factory code-factory/test/coordination.test.mjs docs/agents/factory.md docs/operating.md README.md '.scratch/coordination/*'` |
| B3 | Alter guards | `.agents/skills/plan-feature/boundaries.sh unchanged "$BASE" code-factory/hooks code-factory/git-hooks .github .agents` |

## Acceptance criteria → metrics

| Criterion | Metrics |
|---|---|
| Selection, ownership, isolation | M1 |
| Tests, usage, guards | M1–M3, B1–B3 |

## Risks and unknowns

Unpushed work remains local.

## Out of scope

Dashboard, services, merge automation.

## Convergence notes

| Decision | From | Why |
|---|---|---|
| Shared registry | Both | Serialize conflicting reservations |

## Critique resolution

| # | Severity | Action | How, or why rejected |
|---|---|---|---|
| 1 | blocker | fixed | Narrow registry exception |
| 2 | major | fixed | Named TAP passes, Git assertions and workflow override |
| 3 | major | fixed | Session credentials and revocation |
| 4 | major | fixed | Cross-clone reclaim and ancestry checks |
