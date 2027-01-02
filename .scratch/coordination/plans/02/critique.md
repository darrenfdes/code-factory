1. [blocker] Metric gaming: M1 is malformed and permits empty tests.
Evidence: The pass-count grep ends mid-expression. Its remaining input and duplicate tables appear under “Out of scope.” Nine named no-op tests plus five fillers satisfy the intended check.
Fix: Repair the table and command. Freeze independent checks for all ten original behaviors and four additions against disposable origins.

2. [major] Wrong assumptions: Extracting registry parsing into a required sibling module breaks installed Status.
Evidence: `code-factory/test/status.test.cjs:74–77` copies only `factory` and `status.cjs`. B2 excludes fixture edits.
Fix: Export shared parsing from import-safe `status.cjs` and keep plain Status independently executable.

3. [major] Lenient parsing: The draft accepts truncated origin advertisements.
Evidence: Draft `code-factory/factory:48–62` strips optional LF. A valid master line followed by `<40 hex>\trefs/heads/factory-sess` without LF returns a map missing `factory-sessions`, hiding ownership.
Fix: Validate raw framing and permitted refs before parsing. Inject truncation and require uncertainty or refusal.

4. [major] Spec coverage: M4 passes with two phrases and obsolete commands.
Evidence: Draft `docs/agents/factory.md:7–11` directs users to `code-factory/factory`, which M2 forbids.
Fix: Check recovery examples, modes, limitations and stale paths.

Single-slice scope and boundaries otherwise look sound.

Verdict: blocked
