1. [major] Metric gaming: The only healthy and broken-wiring checks can pass with an empty test script.
Evidence: Plan lines 39–42 put all fixture assertions in a new, editable `doctor.sh`. B1 counts JavaScript-style `test()` and `it()` calls against the base (`.agents/skills/plan-feature/boundaries.sh`, `ACTIVE_RE`). An empty shell suite and a CLI that always prints `package.json` and `MANUAL Codex` and exits 1 pass M1 and M2.
Fix: Freeze an independent offline smoke test in `success.sh`. Require a healthy exit, exactly one verification marker, then failure with the affected agent and event after removing one registration. Verify a deliberately failing script runs and its diagnostic survives.

2. [major] Spec coverage: A disabled guard can receive a wiring pass.
Evidence: Plan lines 13 and 32 cover event, type, prefix and arguments but omit matchers. `.claude/settings.json` limits `PreToolUse` by matcher, `.codex/hooks.json` uses `*`, and `.gemini/settings.json` uses `.*`. Changing Claude’s matcher to `Read` leaves every planned field intact while excluding Bash and edits.
Fix: Check the shipped guard matcher coverage and add a fixture that narrows the matcher while retaining the correct command. Keep unrelated registrations valid.

3. [major] Risk: The plan leaves the result for a documented single-agent installation undefined.
Evidence: README’s Install section tells operators to copy “the directory of each agent you use.” Ticket line 10 requires checking “each shipped agent.” Plan lines 13 and 32 assume shipped wiring and omit a missing agent directory. Treating every absence as a failure would reject installations the README recommends.
Fix: Explicitly define and document how absent agent directories differ from missing configuration in an installed directory. Test both and reconcile the README with the ticket’s four-agent coverage.

4. [minor] Test seams: A Bash launcher cannot diagnose missing Bash if its shebang already requires Bash.
Evidence: Plan line 11 promises an independent Bash check using a Bash dispatcher. With `#!/usr/bin/env bash` and no Bash in PATH, `env` exits before any diagnostics run.
Fix: Use a POSIX shell bootstrap or define Bash as a launch prerequisite and test the supported missing-tool cases explicitly.

Slicing and scope are sound. The proposed JSON parser and exact Git refs introduce no evident truncated-record parsing issue.

Verdict: proceed-after-fixes
