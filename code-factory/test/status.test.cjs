const test = require('node:test')
const assert = require('node:assert/strict')
const fs = require('node:fs')
const { execFileSync } = require('node:child_process')

function fixture(t) {
  const cwd = fs.mkdtempSync('/tmp/status-')
  t.after(() => fs.rmSync(cwd, { recursive: true, force: true }))
  const git = (...args) => execFileSync('git', args, { cwd, encoding: 'utf8' }).trim()
  git('init', '-qb', 'master')
  git('init', '-q', '--bare', 'origin.git')
  git('remote', 'add', 'origin', cwd + '/origin.git')
  const issues = '.scratch/x/issues'
  fs.mkdirSync(cwd + '/' + issues, { recursive: true })
  function write(file, data) {
    fs.writeFileSync(cwd + '/' + file, data, { mode: 0o755 })
  }
  function ticket(id, status = 'ready-for-agent', paths = 'src', deps = '') {
    write(issues + '/' + id + '-work.md', `Status: ${status}
Paths: ${paths}
Blocked by: ${deps}

# Work
## Acceptance criteria
- [ ] Run
`)
  }
  function commit() {
    git('add', '-f', '.scratch', 'claims.json')
    git('-c', 'user.name=Test', '-c', 'user.email=test@example.invalid',
      '-c', 'commit.gpgsign=false', '-c', 'core.hooksPath=/dev/null', 'commit', '-qm', 'test')
    return git('rev-parse', 'HEAD')
  }
  write('claims.json', '{}')
  ticket('01')
  ticket('02', 'ready-for-agent', 'src2', '01, 05, 99')
  ticket('03', 'ready-for-agent', 'src/lib')
  ticket('04', 'ready-for-human')
  ticket('05', 'resolved')
  ticket('06', 'ready-for-agent', 'src2')
  ticket('07', 'ready-for-agent', '')
  const oid = commit()
  git('push', '-q', 'origin', 'HEAD:master', 'HEAD:agent/x-03-p2')
  git('worktree', 'add', '-q', '-b', 'agent/x-03-p2', 'linked')
  write('gh', `#!/bin/sh
test "$*" = "pr list --repo github.com/fixture/project --state open --limit 100 --json number,headRefName,headRefOid,statusCheckRollup,isCrossRepository" || { touch bad; exit 1; }
cat prs
`)
  write('git', `#!/bin/sh
test "$GIT_NO_LAZY_FETCH" = 1 || touch bad
case "$*" in
  "remote get-url origin") echo "https://secret@github.com/fixture/project.git"; exit 0;;
  "ls-remote --heads origin master factory-sessions agent/*") test "$#" = 6 || { touch bad; exit 1; };;
  "worktree list --porcelain -z") test "$#" = 4 || { touch bad; exit 1; };;
  "show "*) test "$#" = 2 && echo "$2" | grep -Eq '^[a-f0-9]{40}:(claims.json|[.]scratch/x/issues/[0-9]+-.+[.]md)$' || { touch bad; exit 1; };;
  *) touch bad; exit 1;;
esac
exec "${execFileSync('which', ['git'], { encoding: 'utf8' }).trim()}" "$@"
`)
  function status(prs = [], inspect = () => {}, search = cwd + ':' + process.env.PATH) {
    write('prs', JSON.stringify(prs))
    const snapshot = () => [git('show-ref'), git('ls-remote', 'origin'), git('worktree', 'list', '--porcelain'),
      git('diff', 'HEAD', '--', '.scratch'), git('ls-files', '--others', '--', '.scratch')]
    const before = snapshot()
    const result = require('node:child_process').spawnSync('./factory', ['status'], {
      cwd, encoding: 'utf8', env: { ...process.env, PATH: search, GH_REPO: 'other/project' }
    })
    assert.deepEqual(snapshot(), before)
    assert(!fs.existsSync(cwd + '/bad'))
    assert.equal(result.status, 0, result.stderr)
    inspect(result.stderr)
    return result.stdout
  }
  fs.copyFileSync('factory', cwd + '/factory')
  fs.mkdirSync(cwd + '/code-factory')
  const script = 'code-factory/status.cjs'
  if (fs.existsSync(script)) fs.copyFileSync(script, cwd + '/' + script)
  return { git, status, oid, write, ticket, commit, cwd }
}

test('queue explains blockers and flags nested paths across stacked work', t => {
  const out = fixture(t).status()
  assert.match(out, /^x-01 ready .*overlap.*x-03/m)
  assert.match(out, /^x-02 blocked .*x-01.*x-99 missing/m)
  assert.doesNotMatch(out, /^x-02 .*x-05/m)
  assert.match(out, /^x-03 claimed .*worktree.*linked/m)
  assert.match(out, /^x-04 waiting for human/m)
  assert.match(out, /^x-05 resolved/m)
  assert.match(out, /^x-06 ready/m)
  assert.doesNotMatch(out, /^x-06 .*overlap/m)
  assert.match(out, /^x-07 ready .*scope unknown/m)
})
function pr(oid, ...checks) {
  return { number: 3, isCrossRepository: false, headRefName: 'agent/x-03-p2', headRefOid: oid, statusCheckRollup: checks }
}

test('checks require matching heads and complete evidence', t => {
  const { status, oid, git, commit, ticket } = fixture(t)
  const pass = { __typename: 'CheckRun', name: 'ci', status: 'COMPLETED', conclusion: 'SUCCESS' }
  const legacy = { __typename: 'StatusContext', context: 'lint', state: 'FAILURE' }
  assert.match(status([pr(oid, pass)]), /x-03 claimed .*checks passing/)
  assert.match(status([{ ...pr(oid, pass), isCrossRepository: true }]), /checks unknown/)
  assert.match(status([pr(oid, pass, legacy)]), /checks failing/)
  assert.match(status([pr(oid, { ...pass, status: 'QUEUED', conclusion: null })]), /checks pending/)
  for (const bad of [null, {}, { ...pass, conclusion: null }, { ...pass, status: 'BAD' },
    { ...legacy, state: 'BAD' }]) {
    assert.match(status([pr(oid, bad)]), /x-03 claimed .*checks unknown/)
  }
  assert.match(status([pr(oid, ...Array(100).fill(pass))]), /checks unknown/)
  assert.match(status(Array(100).fill(pr(oid, pass))), /checks unknown/)
  ticket('08', 'ready-for-agent', 'src', '01')
  ticket('01', 'resolved')
  assert.match(status(), /x-08 blocked .*x-01 unknown/)
  assert.match(status(), /x-01 resolved .*master unknown/)
  commit()
  git('push', '-q', 'origin', 'HEAD:agent/x-03-p2')
  assert.match(status([pr(oid, pass)]), /x-03 claimed .*worktree.*unknown.*checks unknown/)
  assert.match(status([{ ...pr(oid, pass), isCrossRepository: true }]), /checks unknown/)
})
test('registry reservations survive stale evidence and releases suppress branches', t => {
  const { oid, git, status, commit, write } = fixture(t)
  function publish(claims) {
    write('claims.json', JSON.stringify({ version: 1, claims }))
    commit()
    git('push', '-q', 'origin', 'HEAD:factory-sessions')
  }
  const active = {
    state: 'active', started: Date.now(), heartbeat: Date.now(), paths: ['reserved'], resources: [],
    session: 'a'.repeat(64), port: 8000, database: 'factory_' + 'b'.repeat(16),
    owner: 'test', host: 'local', note: '', heads: [oid],
  }
  git('push', '-q', 'origin', 'HEAD:agent/x-03', 'HEAD:agent/x-04', 'HEAD:agent/x-06')
  publish({
    'x-03': { ...active, state: 'released' },
    'x-04': { ...active, state: 'paused' },
    'x-05': active,
    'x-06': { ...active, heartbeat: Date.now() - 1800000 },
    'x-07': { ...active, state: 'handoff' },
    'x-08': active,
    'x-09': { ...active, state: 'released' },
  })
  const out = status()
  assert.match(out, /x-07 claimed .*scope unknown.*overlap x-08/)
  assert.match(out, /x-08 claimed .*ticket unknown/)
  assert.doesNotMatch(out, /x-09/)
  assert.match(out, /x-03 ready .*released/)
  assert.match(out, /x-04 waiting for human .*paused.*overlap x-07/)
  assert.match(out, /x-05 resolved/)
  assert.match(out, /x-06 claimed .*active.*freshness unknown/)
  assert.match(out, /x-07 claimed .*handoff.*freshness unknown/)
  git('push', '-q', 'origin', ':agent/x-03-p2')
  publish({ 'x-03': active })
  assert.match(status(), /x-03 claimed .*active fresh\b/)
  git('push', '-q', 'origin', 'HEAD:agent/x-03')
  assert.match(status(), /x-03 claimed .*freshness unknown/)
  publish({ 'x-03': { ...active, resources: [false] } })
  assert.match(status(), /x-03 .*ownership unknown/)
})
test('incomplete probes, missing objects and duplicate ticket IDs remain unknown', t => {
  const { status, write, oid } = fixture(t)
  write('.scratch/x/issues/01-other.md', 'Status: resolved')
  write('git', `#!/bin/sh
case "$1" in
  remote) echo https://github.com/fixture/project.git;;
  ls-remote) printf '%s\\trefs/heads/master\\njunk' '${oid}';;
  worktree) printf 'worktree /here\\0HEAD ${oid}\\0detached\\0';;
  *) exit 1;;
esac`)
  const out = status()
  assert.match(out, /x-01 .*duplicate/)
  assert.match(out, /x-03 .*origin unknown.*worktrees unknown/)
  write('git', `#!/bin/sh
case "$1" in
  remote) echo https://github.com/fixture/project.git;;
  ls-remote) printf '%s\\trefs/heads/master\\n%s\\trefs/heads/factory-sessions\\n' '${oid}' '${'f'.repeat(40)}';;
  worktree) printf 'worktree /here\\0HEAD ${oid}\\0branch refs/heads/bad name\\0\\0';;
  *) exit 1;;
esac`)
  assert.match(status([], err => assert.match(err, /show registry exit 1.*\n.*show ticket x-01 exit 1/)),
    /x-03 .*ownership unknown.*worktrees unknown/)
  write('git', `#!/bin/sh
case "$1" in
  remote) echo https://github.com/fixture/project.git;;
  ls-remote) printf '%s\\trefs/heads/master\\n%s\\trefs/heads/agent/x-03\\n' '${oid}' '${oid}';;
  worktree) printf 'worktree /gone\\0HEAD ${oid}\\0branch refs/heads/agent/x-03\\0prunable gone\\0\\0';;
  *) exit 1;;
esac`)
  assert.match(status(), /x-03 claimed .*worktree .*unknown/)
})

test('a terminated worktree needs a branch or detached marker and failed PR queries stay unknown', t => {
  const { status, write, oid } = fixture(t)
  write('git', `#!/bin/sh
case "$1" in
  remote) echo https://github.com/fixture/project.git;;
  ls-remote) printf '%s\\trefs/heads/master\\n' '${oid}';;
  worktree) printf 'worktree /here\\0HEAD ${oid}\\0\\0';;
  *) exit 1;;
esac`)
  write('gh', `#!/bin/sh
echo 'authentication failed private diagnostic' >&2
exit 2
`)
  const out = status([], err => {
    assert.match(err, /status: gh pr exit 2 authentication/)
    assert.doesNotMatch(err, /private diagnostic/)
  })
  assert.match(out, /x-03 .*worktrees unknown.*PR checks unknown/)
})

test('advertised branches reserve missing tickets until released or ownership becomes unknown', t => {
  const { git, status, write, commit } = fixture(t)
  git('push', '-q', 'origin', 'HEAD:agent/x-08', 'HEAD:agent/y-09-p2')
  const out = status()
  assert.match(out, /^x-08 claimed .*ticket unknown/m)
  assert.match(out, /^y-09 claimed .*ticket unknown/m)
  write('claims.json', '{} ')
  commit()
  git('push', '-q', 'origin', 'HEAD:factory-sessions')
  assert.match(status(), /^x-08 unknown .*ownership unknown/m)
})

test('malformed PR names and unavailable gh cannot establish an empty PR list', t => {
  const { status, oid, write, cwd } = fixture(t)
  for (const name of ['agent/x-03 ', '.bad', '/bad'])
    assert.match(status([{ ...pr(oid), headRefName: name }]), /x-03 .*PR checks unknown/)
  write('git', `#!/bin/sh
case "$1" in
  remote) echo https://github.com/fixture/project.git;;
  ls-remote) printf '%s\\trefs/heads/master\\n' '${oid}';;
  *) exit 1;;
esac`)
  fs.unlinkSync(cwd + '/gh')
  fs.symlinkSync(process.execPath, cwd + '/node')
  assert.match(status([], err => assert.match(err, /gh pr ENOENT/), cwd), /PR checks unknown/)
})

test('probe warnings distinguish network failures from missing ticket objects', t => {
  const { status, write, oid } = fixture(t)
  write('git', `#!/bin/sh
case "$1" in
  ls-remote) printf '%s\\trefs/heads/master\\n' '${oid}';;
  remote) echo 'git@github.com:fixture/project.git';;
  show) echo 'fatal: invalid object secret' >&2; exit 128;;
  *) exit 1;;
esac`)
  write('gh', '#!/bin/sh\necho "dial tcp secret" >&2\nexit 1\n')
  status([], err => {
    assert.match(err, /show ticket x-03 exit 128 missing object/)
    assert.match(err, /gh pr exit 1 network/)
    assert.doesNotMatch(err, /secret/)
  })
})
