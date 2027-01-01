# Plan: Benchmark agents on merged tickets

Ticket: `.scratch/factory-tools/issues/03-replay.md`

## Goal

Compare workflows on identical pre-change revisions with independent grading and explicit missing measurements.

## Approach

Dispatch `./factory replay MANIFEST [--live]` to `code-factory/replay.cjs`. Resolve commits in the current Git repository and grader paths relative to the manifest. Validate the entire JSON manifest before starting a run. Require nonblank strings `model`, `workflow` and `image`, a nonempty array `argv` of strings with a nonblank executable, a positive integer `timeoutMs` and a nonempty `tickets` array. Each ticket has a unique nonblank `id`, full local commit hash `revision`, nonblank original `brief` and `grader` pointing to a readable regular shell script whose canonical path is outside the repository. Optional `humanEdits` and `ciRounds` are nonnegative integer counts. Optional `cost` is a finite nonnegative amount in USD. Reject symbolic revisions, missing objects and non-commit objects. Disable Git lazy fetching and replacement objects.

Export regular files from each pinned tree into a fresh temporary directory, preserving executable bits. Omit `.git`, `.scratch`, `scenarios`, symlinks and submodules without following them. This repository tracks symlinks in `.claude/skills`, so rejecting the whole tree would prevent replay here. Never copy the working tree, repository history or surrounding manifest directory.

Run a locally cached Docker image with `--pull=never`, no inherited host credentials, no network by default and only the attempt workspace mounted at `/work`. Set `/work` as the working directory, override the entrypoint with `argv[0]`, pass remaining arguments literally and supply the brief on stdin. Require explicit `--live` for networked or paid agent execution. Remove the named agent container before starting an offline grader in a separate container with the candidate mounted read-only at `/work` and only the specified external script mounted read-only at `/grader.sh`. Run `/bin/sh /grader.sh` from `/work`. Bound each phase by `timeoutMs`, force-remove timed-out containers and clean up in `finally`. Surface cleanup failures.

Emit a single JSON object on stdout with `attempts` in manifest order and `summary`. Each attempt records `id`, `revision`, `model`, `workflow`, `outcome`, measured `elapsedMs`, `humanEdits`, `ciRounds` and `cost`. Use `pass` for grader exit 0, `fail` for grader exit 1, `timeout` for either deadline and `error` for agent failures, other grader exits or infrastructure failures. Record the failing phase and a diagnostic for errors and timeouts. Keep agent and grader output separate from JSON. Completed benchmarks with failed grades or timeouts exit 0. Invalid input produces a manifest diagnostic on stderr and exits nonzero. Infrastructure errors also exit nonzero while retaining available attempt records.

Export `summarize(attempts)` for independent arithmetic checks. `summary` contains `attempts` and `passes` as counts, `acceptanceRate` as passes divided by attempts, totals `humanEdits`, `ciRounds`, `elapsedMs` and `cost`, and `costPerPass` as total cost across all attempts divided by passes. Use `null` for unavailable observations, totals with any missing input and ratios with zero denominators or missing inputs. Preserve measured zeros.

## Design decisions

Print JSON attempts before the summary so reviewers can audit aggregate results and reuse the evidence. Explicit `null` distinguishes incomplete measurements from numeric zero. A separate grader mount keeps the grading script out of the agent workspace. A shared checkout would expose prior changes and later answers.

## Slices

| # | Branch | Base | Delivers | Verified on its own by |
|---|---|---|---|---|
|1|`maintenance/factory-replay`|`origin/maintenance/factory-status`|Replay CLI, tests and documentation stacked on Status PR #3|M1–M6, B1–B3|

## Steps

### Slice 1

1. **[seam]** Drive the public CLI twice from synthetic Git history using a cached `REPLAY_TEST_IMAGE` with `/bin/sh` and standard shell utilities. Confirm identical revisions, metadata, outcomes and summaries apart from timing. Use stub agents and independent passing and failing graders. Probe later answers, `.git`, `.scratch`, synthetic holdouts, symlinks, grader sentinels and prior-attempt files. Confirm an in-repository grader and a symlink resolving to one are rejected before any agent starts. Exercise invalid pins, malformed entries, literal argv, offline defaults, explicit live opt-in without a paid call, agent and grader timeouts, infrastructure failures and cleanup after success and failure. Use short bounded fixtures and inspect Docker invocation arguments where real network access would otherwise be needed.
2. **[seam]** Test `summarize` against mixed outcomes, incomplete measurements, numeric zeros, zero passes and elapsed totals. Implement validation, export, container lifecycle, reporting and CLI dispatch incrementally against the tests. Run the existing Doctor and Status suites.
3. Document the manifest and output schema with an offline example, cached-image prerequisites, explicit live opt-in, measurement sources, exit behavior and export limitations. Explain how to select 10–20 representative merged tickets when available, pin each pre-change commit, recover original briefs, keep graders external and inspect historical trees and images for answers or equivalent grader copies. Explain how to rerun the same sample across workflows.
4. Freeze M5 directly in `success.sh` as a single inline command. It builds an independent temporary Git repository and external graders, invokes the real dispatcher and checks the result against Git and known fixture data. Keep repeated execution, deadline probes and container cleanup checks in M1 to stay within the 60-second budget. No metric helper scripts are added.

## Success metrics

Run offline with `FACTORY_BASE=origin/maintenance/factory-status` and export `REPLAY_TEST_IMAGE` alongside `BASE` and `B` in `success.sh`. Use a locally cached shell image. Missing Docker or image prerequisites must fail verification. Single-quote each metric command in the script, escaping embedded single quotes.

|ID|Measures|Command|Pass when|Expected before implementation|Guards against|
|---|---|---|---|---|---|
|M1|Offline replay, repeatability, deadlines and cleanup|`node --test code-factory/test/replay.test.cjs`|exit 0|`fail:replay.test.cjs`|Leakage, unbounded runs, missing records and accidental live execution|
|M2|Zero passes|`node -e 'const a=require("node:assert/strict");let summarize;try{({summarize}=require("./code-factory/replay.cjs"))}catch(e){console.error(e.code);process.exit(1)}const s=summarize([{outcome:"fail",cost:7}]);a.equal(s.costPerPass,null);a.equal(s.acceptanceRate,0);a.equal(s.cost,7)'`|exit 0|`fail:MODULE_NOT_FOUND`|Invalid ratios and discarded failure costs|
|M3|Selection guidance|`grep -Fq "10–20" README.md \|\| { echo missing-selection; exit 1; }`|exit 0|`fail:missing-selection`|Missing sampling guidance|
|M4|Malformed input|`out=$(./factory replay /dev/null 2>&1); test $? -ne 0 && grep -i manifest <<<"$out" \|\| { echo missing-diagnostic; exit 1; }`|exit 0|`fail:missing-diagnostic`|Silent input failure|
|M5|Independent CLI replay and arithmetic|`node -e 'const f=require("node:fs"),p=require("node:path"),x=require("node:child_process").execFileSync,a=require("node:assert/strict"),d=f.mkdtempSync("/tmp/replay-smoke-"),cwd=d+"/repo",cli=p.resolve("factory"),image=process.env.REPLAY_TEST_IMAGE;try{a.ok(image);f.mkdirSync(cwd);const git=(...args)=>x("git",["-c","user.name=Replay","-c","user.email=replay@example.invalid","-c","commit.gpgsign=false","-c","core.hooksPath=/dev/null",...args],{cwd,encoding:"utf8"}).trim(),write=(name,data)=>f.writeFileSync(d+"/"+name,data);git("init","-q");write("repo/base","original");f.mkdirSync(cwd+"/.scratch");write("repo/.scratch/secret","hidden");git("add","-f",".");git("commit","-qm","before");const revision=git("rev-parse","HEAD");write("repo/answer","later");git("add","answer");git("commit","-qm","after");write("yes.sh","test \"$(cat submitted)\" = first && test \"$(cat base)\" = original\n# grader-sentinel\n");write("no.sh","test \"$(cat submitted)\" = wrong\n");const tickets=["first","second"].map((id,i)=>({id,brief:id,revision,grader:i?"no.sh":"yes.sh",cost:i?7:3,humanEdits:i,ciRounds:i?undefined:0}));write("manifest.json",JSON.stringify({model:"stub",workflow:"offline",image,timeoutMs:5000,argv:["/bin/sh","-ec","test ! -e .git; test ! -e .scratch; test ! -e answer; test ! -e submitted; test ! -e /grader.sh; test ! -e yes.sh; test ! -e no.sh; if grep -r -q grader-sentinel .; then exit 9; fi; cat > submitted"],tickets}));let result;try{result=x(cli,["replay",d+"/manifest.json"],{cwd,encoding:"utf8",stdio:["ignore","pipe","pipe"]})}catch(e){console.error(String(e.stderr));console.error("replay-cli-failed");process.exitCode=1}if(result!==undefined){const {attempts,summary:s}=JSON.parse(result);a.deepEqual(attempts.map(r=>[r.id,r.revision,r.model,r.workflow,r.outcome]),tickets.map((t,i)=>[t.id,revision,"stub","offline",i?"fail":"pass"]));for(const r of attempts)a.ok(Number.isFinite(r.elapsedMs)&&r.elapsedMs>=0);a.equal(attempts[0].ciRounds,0);a.equal(attempts[1].ciRounds,null);a.equal(s.attempts,2);a.equal(s.passes,1);a.equal(s.acceptanceRate,0.5);a.equal(s.cost,10);a.equal(s.costPerPass,10);a.equal(s.humanEdits,1);a.equal(s.ciRounds,null);a.equal(s.elapsedMs,attempts[0].elapsedMs+attempts[1].elapsedMs)}}finally{f.rmSync(d,{recursive:true,force:true})}'`|exit 0|`fail:replay-cli-failed`|Always-failing graders, copied answers, exposed graders, shared attempts, fabricated revisions and incorrect totals|
|M6|Existing dispatcher commands|`bash code-factory/test/doctor.sh && node --test code-factory/test/status.test.cjs`|exit 0|`pass`|Broken Doctor or Status dispatch|

## Boundaries (must not)

|ID|Must not|Command|
|---|---|---|
|B1|Weaken tests|`"$B" tests-not-weakened "$BASE"`|
|B2|Expand scope|`"$B" paths-within "$BASE" factory README.md code-factory/replay.cjs code-factory/test/replay.test.cjs ".scratch/factory-tools/issues/03-replay.md" ".scratch/factory-tools/plans/03/*" ".scratch/code-factory/metrics/factory-tools-03.md"`|
|B3|Alter hooks or existing command implementations|`"$B" unchanged "$BASE" code-factory/hooks code-factory/doctor.cjs code-factory/status.cjs`|

## Acceptance criteria → metrics

|Acceptance criterion|Metrics|
|---|---|
|Accept pinned merged-ticket manifests with original briefs and separate graders. Document selecting 10–20 examples when available.|M1, M3, M4, M5|
|Isolate runs from answers, graders and other attempts. Record model, workflow, revision and outcome including timeouts.|M1, M5|
|Report acceptance rate, human edits, CI rounds, elapsed time and cost per passing ticket. Distinguish unavailable values and handle zero passes.|M1, M2, M5|
|Demonstrate repeatable offline runs with synthetic Git history, a stub agent and passing and failing graders. Keep live paid runs opt-in.|M1, M5|

## Risks and unknowns

- Operators must curate answer-free snapshots and trusted images. External grader paths alone cannot identify equivalent copies under unrelated names in historical trees.
- Omitted symlinks and submodules may prevent some projects from building. Document this limitation when choosing examples.
- Docker startup time varies. Use cached images, short timeout probes and the two-attempt independent smoke run to keep verification under 60 seconds.

## Out of scope

Automatic ticket mining, paid trials, provider-specific billing integrations, external record parsers and reconstructing omitted submodules or symlinks.

## Convergence notes

|Decision|From|Why|
|---|---|---|
|Docker and JSON|both|Separate environments and explicit missing values|
|Aggregate seam|B|Independent arithmetic check|
|Malformed input|A|Public CLI validation|
|Export restrictions|new|Keep holdouts outside attempts while supporting repositories with tracked symlinks|
|Frozen smoke run and dispatcher regression guard|new|Check real CLI results independently and preserve existing commands|

## Critique resolution

| # | Severity | Action (fixed / rejected) | How, or why rejected |
| --- | --- | --- | --- |
|1|major|fixed|M5 freezes an independent synthetic CLI run with one pass and one failure, exact Git provenance, isolation probes, elapsed totals, missing counts and all-attempt costs. M1 covers repeated runs, deadlines and cleanup within the time budget. M2 independently verifies zero passes.|
|2|major|fixed|Validate canonical grader paths outside the repository before running any agent. Mount the script only after agent removal. M1 checks path rejection and M5 probes for a grader sentinel. Document historical copy inspection.|
|3|minor|fixed|The shared `factory` dispatcher handles both existing commands. M6 runs the existing Doctor and Status suites as a passing baseline regression guard.|
