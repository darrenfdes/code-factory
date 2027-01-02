# Plan: Coordinate factory sessions across IDEs

Ticket: `.scratch/coordination/issues/01-coordinate.md`


## Goal

Let independent sessions safely select, isolate and transfer tickets using Git origin and Node.

## Approach

Create executable `code-factory/factory`. Store shared session records in one dedicated origin branch. Serialize updates with explicit expected Git object IDs and atomic pushes including affected ticket branches. Separate per-ticket locks cannot prevent simultaneous conflicting reservations. Refetch and reselect after contention. Reject unavailable origin, malformed state and unsupported atomic pushes.

Keep a random ownership token locally per worktree, publishing only its digest alongside owner, heartbeat, reservations and stack heads. Validate every mutation against fresh state. Require explicit stale takeover or handoff and rotate credentials. Preserve committed heads through release and recovery.

## Design decisions

Show ticket, state, owner, heartbeat age and conflicts in plain rows for terminal scanning. Avoid colour-dependent states. Report actionable errors on stderr.

## Slices

| # | Branch | Base | Delivers | Verified on its own by |
|---|---|---|---|---|
| 1 | agent-agnostic | 87d7616 | CLI and workflow | M1–M3 |

## Steps

### Slice 1

1. **[seam]** Race two clones against a bare origin. Test dependency filtering, existing claims, path ancestry, resources, retry and offline refusal.
2. **[seam]** Exercise ownership, heartbeat, checkpoint, pause, resume, handoff, release, stale takeover and doctor. Verify ancestry with Git across stacked branches.
3. **[seam]** Verify distinct worktrees, available ports and test database namespaces. Document commands, recovery, clock assumptions, advisory isolation and direct Git limitations in shared instructions.

## Success metrics

| ID | Measures | Command | Pass when | Expected before implementation | Guards against |
|---|---|---|---|---|---|
| M1 | Integration | `node --test code-factory/test/coordination.test.mjs` | exit 0 | `fail:coordination.test.mjs` | races and loss |
| M2 | Executable | `./code-factory/factory --help` | exit 0 | `fail:No such file` | missing mode |
| M3 | Workflow | `grep -l code-factory/factory docs/agents/factory.md && grep -l 'factory claim' docs/operating.md \|\| { echo missing; exit 1; }` | exit 0 | `fail:missing` | obsolete instructions |

## Boundaries (must not)

| ID | Must not | Command |
|---|---|---|
| B1 | Weaken tests | `.agents/skills/plan-feature/boundaries.sh tests-not-weakened "$BASE"` |
| B2 | Expand scope | `.agents/skills/plan-feature/boundaries.sh paths-within "$BASE" code-factory/factory code-factory/test/coordination.test.mjs docs/agents/factory.md docs/operating.md README.md .agents/skills/ship-ticket/SKILL.md '.scratch/coordination/*'` |
| B3 | Alter guards | `.agents/skills/plan-feature/boundaries.sh unchanged "$BASE" code-factory/hooks code-factory/git-hooks .github` |

## Acceptance criteria → metrics

| Criterion | Metrics |
|---|---|
| Selection, lifecycle, isolation | M1 |
| Tests, usage, guards | M1–M3, B1–B3 |

## Risks and unknowns

- Clock skew and unpushed work complicate takeover.

## Out of scope

- Dashboard, services, merge automation.

## Convergence notes
| Decision | From | Why |
| --- | --- | --- |
| Orphan registry with atomic branch updates and unmanaged branch checks | both | serialize all reservations |
| Digest and worktree-specific token | B | prevent accidental reuse |
| Mandatory factory rules supersede ship-ticket push/claim steps, also update skill if writable | new | sandbox protects .agents |
| Scripted integration and stable rows | both | exercise real refs across IDEs |
