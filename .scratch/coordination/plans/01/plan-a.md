# Plan: Coordinate factory sessions across IDEs

Ticket: `.scratch/coordination/issues/01-coordinate.md`
Lens: Minimal

## Goal

Let independent IDE sessions pick available tickets, see ownership and safely continue committed work using Git origin alone.

## Approach

Build `code-factory/factory` with Node built-ins and Git. Store shared reservations in a single orphan coordination branch. Publish changes with explicit expected-OID leases and atomic pushes covering affected slice branches. On contention refetch and reselect. Fail closed on unavailable origin or unsupported atomic pushes. Separate per-ticket locks would race across overlapping resources.

Bind a random session ID to each worktree’s Git directory. Track owner, heartbeat, state, slice tips, declared paths/resources, port and database namespace. Preserve branch history across transfers and release. Treat unmanaged remote branches as busy.

## Design decisions

Use plain, stable status rows with ticket and owner first, then state, age and conflicts. Avoid colour-only signals and interactive prompts so every IDE can capture diagnostics.

## Slices

| # | Branch | Base | Delivers | Verified on its own by |
| --- | --- | --- | --- | --- |
| 1 | `agent-agnostic` | `87d7616` | CLI, workflow, tests | M1–M3 |

## Steps

### Slice 1

1. **[seam]** Race CLI processes in clones of a temporary bare origin. Verify independent selection, dependency filtering, offline refusal and shared status against Git refs.
2. **[seam]** Check ownership on mutations. Test heartbeat, checkpoint, pause/resume, handoff, release, doctor and explicit stale takeover with a controlled clock. Verify old-owner rejection and Git ancestry.
3. **[seam]** Reject ancestor-path and resource collisions. Allocate isolated worktrees, ports and database names. Exercise stacked slices.
4. Update factory rules and ship-ticket usage. Explain raw Git bypass, clock skew and local port availability.

## Success metrics

| ID | Measures | Command | Pass when | Expected before implementation | Guards against |
| --- | --- | --- | --- | --- | --- |
| M1 | Integration | `node --test code-factory/test/coordination.test.mjs` | exit 0 | `fail:coordination.test.mjs` | races, lost work |
| M2 | Executability | `code-factory/factory --help` | exit 0 | `fail:factory` | missing executable bit |
| M3 | Adoption | `grep -q code-factory/factory .agents/skills/ship-ticket/SKILL.md \|\| { echo missing-workflow; exit 1; }` | exit 0 | `fail:missing-workflow` | stale instructions |

## Boundaries (must not)

| ID | Must not | Command |
| --- | --- | --- |
| B1 | Weaken tests | `.agents/skills/plan-feature/boundaries.sh tests-not-weakened "$BASE"` |
| B2 | Expand scope | `.agents/skills/plan-feature/boundaries.sh paths-within "$BASE" code-factory/factory code-factory/test/coordination.test.mjs docs/agents/factory.md .agents/skills/ship-ticket/SKILL.md '.scratch/coordination/*'` |
| B3 | Alter guards | `.agents/skills/plan-feature/boundaries.sh unchanged "$BASE" code-factory/hooks code-factory/git-hooks` |

## Acceptance criteria → metrics

| Acceptance criterion | Metrics |
| --- | --- |
| Concurrent selection/status | M1 |
| Ownership/lifecycle | M1 |
| Isolation/stacks | M1 |
| Integration, usage, guards | M1–M3, B3 |

## Risks and unknowns

- Shared writes serialize. Git cannot recover uncommitted edits across clones.

## Out of scope

- Dashboard, services and merge automation.
