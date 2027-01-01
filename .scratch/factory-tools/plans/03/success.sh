#!/usr/bin/env bash
# Success metrics for factory-tools #03, generated from plan.md.
# Frozen at the plan commit: any later edit must be justified in the PR body
# under "Success metrics changed after planning".
#
#   success.sh                     exit 0 only when every metric passes
#   FACTORY_BASELINE=1 success.sh  exit 0 only when every metric matches its
#                                  baseline expectation (the 4th argument)
cd "$(git rev-parse --show-toplevel)" || exit 1
BASE="${FACTORY_BASE:-origin/maintenance/factory-status}"   # the slice below, for a stacked slice
B=.agents/skills/plan-feature/boundaries.sh
# metric runs each command in a child `bash -c`, which sees exported variables
# only. Export every variable the plan adds here, and single-quote every metric
# command so the child expands it.
export BASE B REPLAY_TEST_IMAGE
failed=0

# A failing metric shows only the last 5 lines of its output. Helper scripts
# print the failure reason as their last line (one sentence naming what is
# missing or wrong), never a bare stack trace.
metric() { # id  description  command  baseline-expectation
  local id="$1" desc="$2" expect="${4:-}" out ok=1 tail re
  out=$(bash -c "$3" 2>&1) || ok=0
  tail=$(printf '%s\n' "$out" | tail -5)
  if [ -n "${FACTORY_BASELINE:-}" ]; then
    # expectation: "pass", or "fail:<ERE>" matched against the shown tail
    case "$expect" in
      pass) [ "$ok" = 1 ] && { echo "OK     $id  passes"; return; } ;;
      fail:?*) re="${expect#fail:}"
        [ "$ok" = 0 ] && printf '%s\n' "$tail" | grep -Eq -- "$re" &&
          { echo "OK     $id  fails: $re"; return; } ;;
    esac
    echo "WRONG  $id  expected ${expect:-<missing>}, got $([ "$ok" = 1 ] && echo pass || echo fail)"
    printf '%s\n' "$tail" | sed 's/^/        /'
    failed=1
  elif [ "$ok" = 1 ]; then
    echo "PASS  $id  $desc"
  else
    echo "FAIL  $id  $desc"
    printf '%s\n' "$tail" | sed 's/^/        /'
    failed=1
  fi
}

metric M1 'Offline replay, repeatability, deadlines and cleanup' 'node --test code-factory/test/replay.test.cjs' 'fail:replay.test.cjs'
metric M2 'Zero passes' 'node -e '\''const a=require("node:assert/strict");let summarize;try{({summarize}=require("./code-factory/replay.cjs"))}catch(e){console.error(e.code);process.exit(1)}const s=summarize([{outcome:"fail",cost:7}]);a.equal(s.costPerPass,null);a.equal(s.acceptanceRate,0);a.equal(s.cost,7)'\''' 'fail:MODULE_NOT_FOUND'
metric M3 'Selection guidance' 'grep -Fq "10–20" README.md || { echo missing-selection; exit 1; }' 'fail:missing-selection'
metric M4 'Malformed input' 'out=$(./factory replay /dev/null 2>&1); test $? -ne 0 && grep -i manifest <<<"$out" || { echo missing-diagnostic; exit 1; }' 'fail:missing-diagnostic'
metric M5 'Independent CLI replay and arithmetic' 'node -e '\''const f=require("node:fs"),p=require("node:path"),x=require("node:child_process").execFileSync,a=require("node:assert/strict"),d=f.mkdtempSync("/tmp/replay-smoke-"),cwd=d+"/repo",cli=p.resolve("factory"),image=process.env.REPLAY_TEST_IMAGE;try{a.ok(image);f.mkdirSync(cwd);const git=(...args)=>x("git",["-c","user.name=Replay","-c","user.email=replay@example.invalid","-c","commit.gpgsign=false","-c","core.hooksPath=/dev/null",...args],{cwd,encoding:"utf8"}).trim(),write=(name,data)=>f.writeFileSync(d+"/"+name,data);git("init","-q");write("repo/base","original");f.mkdirSync(cwd+"/.scratch");write("repo/.scratch/secret","hidden");git("add","-f",".");git("commit","-qm","before");const revision=git("rev-parse","HEAD");write("repo/answer","later");git("add","answer");git("commit","-qm","after");write("yes.sh","test \"$(cat submitted)\" = first && test \"$(cat base)\" = original\n# grader-sentinel\n");write("no.sh","test \"$(cat submitted)\" = wrong\n");const tickets=["first","second"].map((id,i)=>({id,brief:id,revision,grader:i?"no.sh":"yes.sh",cost:i?7:3,humanEdits:i,ciRounds:i?undefined:0}));write("manifest.json",JSON.stringify({model:"stub",workflow:"offline",image,timeoutMs:5000,argv:["/bin/sh","-ec","test ! -e .git; test ! -e .scratch; test ! -e answer; test ! -e submitted; test ! -e /grader.sh; test ! -e yes.sh; test ! -e no.sh; if grep -r -q grader-sentinel .; then exit 9; fi; cat > submitted"],tickets}));let result;try{result=x(cli,["replay",d+"/manifest.json"],{cwd,encoding:"utf8",stdio:["ignore","pipe","pipe"]})}catch(e){console.error(String(e.stderr));console.error("replay-cli-failed");process.exitCode=1}if(result!==undefined){const {attempts,summary:s}=JSON.parse(result);a.deepEqual(attempts.map(r=>[r.id,r.revision,r.model,r.workflow,r.outcome]),tickets.map((t,i)=>[t.id,revision,"stub","offline",i?"fail":"pass"]));for(const r of attempts)a.ok(Number.isFinite(r.elapsedMs)&&r.elapsedMs>=0);a.equal(attempts[0].ciRounds,0);a.equal(attempts[1].ciRounds,null);a.equal(s.attempts,2);a.equal(s.passes,1);a.equal(s.acceptanceRate,0.5);a.equal(s.cost,10);a.equal(s.costPerPass,10);a.equal(s.humanEdits,1);a.equal(s.ciRounds,null);a.equal(s.elapsedMs,attempts[0].elapsedMs+attempts[1].elapsedMs)}}finally{f.rmSync(d,{recursive:true,force:true})}'\''' 'fail:replay-cli-failed'
metric M6 'Existing dispatcher commands' 'bash code-factory/test/doctor.sh && node --test code-factory/test/status.test.cjs' 'pass'
metric B1 'Weaken tests' '"$B" tests-not-weakened "$BASE"' 'pass'
metric B2 'Expand scope' '"$B" paths-within "$BASE" factory README.md code-factory/replay.cjs code-factory/test/replay.test.cjs ".scratch/factory-tools/issues/03-replay.md" ".scratch/factory-tools/plans/03/*" ".scratch/code-factory/metrics/factory-tools-03.md"' 'pass'
metric B3 'Alter hooks or existing command implementations' '"$B" unchanged "$BASE" code-factory/hooks code-factory/doctor.cjs code-factory/status.cjs' 'pass'
exit "$failed"
