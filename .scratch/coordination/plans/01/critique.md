1. [blocker] Workflow: Every registry update conflicts with the agent branch rule.
Evidence: `docs/agents/factory.md` allows pushes “only to your own `agent/*` branches.” The plan requires a shared branch.
Fix: Explicitly authorize CLI-only atomic updates to the named registry ref. Preserve existing guards.

2. [major] Metric gaming: M1 passes with an empty test file. M3 passes with two incidental mentions while direct pushes remain mandatory.
Evidence: M1 checks only exit status. `.agents/skills/ship-ticket/SKILL.md:18–25,40` requires direct claims and pushes.
Fix: Require independently checked cross-clone behavior and verify the workflow explicitly supersedes those steps.

3. [major] Ownership: Two IDE sessions sharing a worktree inherit the same authority.
Evidence: The ticket requires “session ownership.” The plan stores the token “locally per worktree.”
Fix: Require a session-specific credential and test a second session in the same worktree, including rejection after transfer.

4. [major] Recovery: Release can strand committed work.
Evidence: The plan preserves heads but skips existing claims. No step tests reclaiming a released branch.
Fix: Distinguish released records from unmanaged branches and test reclaim from another clone with Git ancestry checks.

Single-slice scope and boundaries look sound. No concrete parser is specified.

Verdict: blocked
