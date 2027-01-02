import test from 'node:test'
import assert from 'node:assert/strict'
import { spawn, execFile, execFileSync } from 'node:child_process'
import { promisify } from 'node:util'
import { once } from 'node:events'
import { setTimeout as delay } from 'node:timers/promises'
import { randomUUID } from 'node:crypto'
import { copyFileSync, cpSync, existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join, resolve } from 'node:path'

const cli = './factory'
const env = {
  ...process.env,
  GIT_CONFIG_GLOBAL: '/dev/null',
  GIT_AUTHOR_NAME: 'tester',
  GIT_COMMITTER_NAME: 'tester',
  GIT_AUTHOR_EMAIL: 'a@example.org',
  GIT_COMMITTER_EMAIL: 'a@example.org',
}
const git = (cwd, ...args) =>
  execFileSync('git', args, { cwd, env, encoding: 'utf8', stdio: 'pipe' }).trim()

function fixture(t) {
  const dir = mkdtempSync(join(tmpdir(), 'factory test '))
  t.after(() => rmSync(dir, { recursive: true, force: true }))
  const origin = join(dir, 'origin'),
    a = join(dir, 'a'),
    b = join(dir, 'b')
  git(dir, 'init', '--bare', '-b', 'master', origin)
  git(dir, 'clone', origin, a)
  mkdirSync(join(a, '.scratch/demo/issues'), { recursive: true })
  mkdirSync(join(a, 'code-factory'))
  for (const file of ['factory', 'code-factory/status.cjs', 'code-factory/coordination.cjs'])
    copyFileSync(resolve(file), join(a, file))
  const tickets = [
    'Blocked by: 09',
    'Paths: src/ui\nResources: db',
    'Paths: src/ui/a',
    'Resources: db',
    'Paths: lib',
    'Paths: api',
    'Blocked by: 07',
    'Blocked by: 02\nPaths: misc',
  ]
  tickets.forEach((fields, i) =>
    writeFileSync(
      join(a, '.scratch/demo/issues/0' + (i + 1) + '-task.md'),
      'Status: ready-for-agent\n' + fields + '\n\n# Work\n## Acceptance criteria\n- [ ] test\n'
    )
  )
  git(a, 'add', '.')
  git(a, 'commit', '-m', 'tickets')
  git(a, 'push', 'origin', 'master', 'HEAD:refs/heads/agent/demo-05')
  git(dir, 'clone', origin, b)
  const session = (cwd, name) => {
    const token = randomUUID()
    const command = async (args, at = cwd) => {
      // Editing the orphan registry removes the CLI. Use the other installed clone in that case.
      const executable = existsSync(join(at, cli)) ? cli : join(b, cli)
      const { stdout } = await promisify(execFile)(executable, args[0] === 'run' ? args : [...args, '--json'], {
        cwd: at,
        env: { ...env, FACTORY_SESSION: token, FACTORY_AGENT_NAME: name },
      })
      return JSON.parse(stdout)
    }
    command.token = token
    return command
  }
  return { origin, a, b, first: session(a, 'Codex'), second: session(b, 'Cursor'), session }
}
const next = ['claim', '--next', 'demo']

const invoke = (cwd, ...args) => execFileSync(cli, args, { cwd, env, encoding: 'utf8', stdio: 'pipe' })

test('installed', async (t) => {
  const { a, first, origin } = fixture(t)
  assert.match(invoke(a, '--help'), /claim --next/)
  const refs = git(origin, 'show-ref')
  for (const args of [['claim', '--next', '--watch'], ['claim', 'demo-02', 'extra'], ['takeover', '--next']])
    await assert.rejects(first(args), /Usage/)
  assert.equal(git(origin, 'show-ref'), refs)
  const r = await first(['claim', 'demo-02'])
  assert.equal(git(origin, 'rev-parse', 'agent/demo-02'), git(r.worktree, 'rev-parse', 'HEAD'))
  assert.match(invoke(r.worktree, 'help'), /heartbeat --watch/)
})

test('queue', async (t) => {
  const { first, second, b } = fixture(t)
  await first(next)
  const snapshot = () => ['show-ref', 'count-objects', 'status'].map(command => git(b, command))
  const before = snapshot()
  assert.match(invoke(b, 'status'), /ownership unknown/)
  assert.deepEqual(snapshot(), before)
  const rows = await second(['status'])
  assert.deepEqual(rows, await first(['status']))
  assert.equal(rows[1].owner, 'Codex')
  assert.ok(rows[1].heartbeat)
  assert.equal(rows[1].session, undefined)
  assert.deepEqual(rows.slice(2, 4).map(r => r.state), ['conflict', 'conflict'])
  assert.match(invoke(b, 'status', '--live'), /demo-02 +active +Codex@.* +\d+m/)
  const queue = invoke(b, 'status')
  assert.match(queue, /demo-02 claimed .*Codex.*\d+m/)
  assert.match(queue, /demo-03 .*overlap demo-02/)
  assert.match(queue, /demo-04 .*resource conflict demo-02/)
})

test('watch', async (t) => {
  const { first, origin } = fixture(t)
  const { worktree } = await first(next)
  const tip = () => git(origin, 'rev-parse', 'factory-sessions')
  const before = tip()
  const watcher = spawn(cli, ['heartbeat', '--watch'], {
    cwd: worktree, env: { ...env, FACTORY_SESSION: first.token }, stdio: 'ignore',
  })
  const exit = once(watcher, 'exit')
  try {
    for (let i = 0; i < 100 && watcher.exitCode === null && tip() === before; i++) await delay(50)
    assert.notEqual(tip(), before)
    await delay(100)
    assert.equal(watcher.exitCode, null)
    assert.equal(watcher.kill(), true)
  } finally {
    const timer = setTimeout(() => watcher.kill('SIGKILL'), 2000)
    const [, signal] = await exit
    clearTimeout(timer)
    assert.equal(signal, 'SIGTERM')
  }
})

function gitWrapper(a) {
  const bin = join(a, '..', 'bin')
  mkdirSync(bin)
  const real = execFileSync('which', ['git'], { encoding: 'utf8' }).trim()
  writeFileSync(join(bin, 'git'), `#!/bin/sh
if [ "$STALL" = 1 ]; then exec sleep 2; fi
test -z "$FACTORY_SESSION" || exit 99
if [ "$BREAK_PUSH" = yes ]; then
  if [ "$1" = push ]; then
    touch ../push-failed
    echo 'authentication failure PRIVATE_URL' >&2
    exit 7
  fi
  if [ "$1" = ls-remote ] && [ -e ../push-failed ]; then exit 8; fi
fi
if [ "$1" = worktree ] && [ "$2" = list ] && [ "$BREAK_TREES" = yes ]; then exit 3; fi
if [ "$1" = ls-remote ] && [ -n "$ADVERTISEMENT" ]; then
  printf '%s' "$ADVERTISEMENT"
  exit 0
fi
exec "${real}" "$@"
`, { mode: 0o755 })
  return { PATH: bin + ':' + env.PATH }
}

test('diagnostics', async (t) => {
  const { a, b, origin, first } = fixture(t)
  function check(ok, extra = {}) {
    const before = git(origin, 'show-ref')
    const options = { cwd: a, env: { ...env, ...extra }, stdio: 'pipe' }
    if (ok) assert.match(execFileSync(cli, ['doctor', '--coordination'], options).toString(), /OK/)
    else assert.throws(() => execFileSync(cli, ['doctor', '--coordination'], options), /factory:/)
    assert.equal(git(origin, 'show-ref'), before)
  }
  check(true)
  git(origin, 'config', 'receive.advertiseAtomic', 'false')
  check(false)
  git(origin, 'config', 'receive.advertiseAtomic', 'true')
  check(false, { GIT_AUTHOR_NAME: '' })
  check(false, { ...gitWrapper(a), BREAK_TREES: 'yes' })
  git(a, 'remote', 'set-url', 'origin', join(a, 'missing'))
  check(false)
  git(a, 'remote', 'set-url', 'origin', origin)
  const { worktree } = await first(next)
  check(true)
  git(worktree, 'commit', '--allow-empty', '-m', 'drift')
  git(worktree, 'push', 'origin', 'HEAD:agent/demo-02')
  check(false)
  git(b, 'fetch', 'origin', 'factory-sessions')
  git(b, 'switch', '--detach', 'FETCH_HEAD')
  writeFileSync(join(b, 'claims.json'), '{')
  git(b, 'commit', '-am', 'broken registry')
  git(b, 'push', 'origin', 'HEAD:factory-sessions')
  check(false)
})

test('truncation', (t) => {
  const { a, origin } = fixture(t)
  const wrapper = gitWrapper(a)
  const sha = git(origin, 'rev-parse', 'master')
  const record = sha + '\trefs/heads/'
  const master = record + 'master\n'
  const before = git(origin, 'show-ref')
  for (const tail of ['factory-sess', 'other\n', 'master\n']) {
    const options = {
      cwd: a, stdio: 'pipe', encoding: 'utf8',
      env: { ...env, ...wrapper, ADVERTISEMENT: master + record + tail, FACTORY_SESSION: randomUUID() },
    }
    assert.match(execFileSync(cli, ['status'], options), /origin unknown/)
    for (const args of [['status', '--live'], ['status', '--json'], ['doctor', '--coordination'], next])
      assert.throws(() => execFileSync(cli, args, options), /Invalid origin advertisement/)
    assert.equal(git(origin, 'show-ref'), before)
  }
})

test('suffix refs and missing stack bases', async t => {
  const { a, origin, first } = fixture(t)
  git(a, 'push', 'origin', 'HEAD:backup/master', 'HEAD:other/factory-sessions', 'HEAD:other/agent/demo-02')
  assert.doesNotMatch(invoke(a, 'status'), /origin unknown/)
  const { worktree } = await first(next)
  git(worktree, 'switch', '-c', 'agent/demo-02-p2')
  git(worktree, 'commit', '--allow-empty', '-m', 'slice')
  await first(['checkpoint'], worktree)
  git(origin, 'branch', '-D', 'agent/demo-02')
  await assert.rejects(first(['doctor']), /Remote drift/)
  assert.equal((await first(['status']))[1].state, 'drift')
  const lower = git(origin, 'rev-parse', 'agent/demo-02-p2^')
  git(origin, 'update-ref', 'refs/heads/master', lower)
  assert.equal((await first(['doctor'])).ok, true)
})

test('missing ticket and Unicode slug', async t => {
  const { a, first, second } = fixture(t)
  git(a, 'mv', '.scratch/demo/issues/02-task.md', '.scratch/demo/issues/02-café.md')
  git(a, 'commit', '-m', 'rename')
  git(a, 'push', 'origin', 'master')
  const claim = await first(next)
  assert.equal(claim.id, 'demo-02')
  await first(['handoff'], claim.worktree)
  git(a, 'rm', '.scratch/demo/issues/02-café.md')
  git(a, 'commit', '-m', 'remove')
  git(a, 'push', 'origin', 'master')
  assert.match(invoke(a, 'status', '--live'), /demo-02 .*Codex.*missing/)
  await assert.rejects(second(['takeover', 'demo-02']), /missing/)
})

test('bounded Git errors', t => {
  const { a } = fixture(t)
  assert.throws(() => execFileSync(cli, ['status', '--json'], {
    cwd: a, stdio: 'pipe', env: { ...env, ...gitWrapper(a), STALL: '1', FACTORY_GIT_TIMEOUT_MS: '300' },
  }), /timeout/)
})

test('uncertain publication preserves both sanitized errors', t => {
  const { a } = fixture(t)
  assert.throws(() => execFileSync(cli, next, {
    cwd: a, stdio: 'pipe',
    env: { ...env, ...gitWrapper(a), BREAK_PUSH: 'yes', FACTORY_SESSION: randomUUID() },
  }), error => {
    assert.match(error.message, /push origin failed .*exit 7, authentication.*ls-remote origin failed .*exit 8/)
    assert.doesNotMatch(error.message, /PRIVATE_URL/)
    return true
  })
})

test('released drift skips the affected ticket', async t => {
  const { origin, first, second } = fixture(t)
  const { worktree } = await first(next)
  await first(['release'], worktree)
  git(origin, 'branch', '-D', 'agent/demo-02')
  assert.equal((await second(['status']))[1].state, 'drift')
  assert.equal((await second(next)).id, 'demo-03')
})

test('shared status preserves timestamps and ordering across locales', async t => {
  const { a, b, origin, first, second } = fixture(t)
  mkdirSync(join(a, '.scratch/alpha/issues'), { recursive: true })
  git(a, 'mv', '.scratch/demo/issues/01-task.md', '.scratch/alpha/issues/01-task.md')
  git(a, 'mv', '.scratch/demo', '.scratch/Zdemo')
  git(a, 'commit', '-m', 'uppercase effort')
  git(a, 'push', 'origin', 'master')
  await first(['claim', 'Zdemo-02'])
  git(b, 'fetch', 'origin', 'factory-sessions')
  git(b, 'switch', '--detach', 'FETCH_HEAD')
  const state = JSON.parse(git(origin, 'show', 'factory-sessions:claims.json'))
  state.claims['Zdemo-02'].heartbeat = 1
  writeFileSync(join(b, 'claims.json'), JSON.stringify(state))
  git(b, 'commit', '-am', 'stale')
  git(b, 'push', 'origin', 'HEAD:factory-sessions')
  assert.match(invoke(a, 'status', '--live'), /Zdemo-02 +stale/)
  const rows = locale => JSON.parse(execFileSync(cli, ['status', '--json'], {
    cwd: a, env: { ...env, LC_ALL: locale }, encoding: 'utf8',
  }))
  const shared = rows('en_US.UTF-8')
  assert.deepEqual(shared, rows('sv_SE.UTF-8'))
  assert.equal(shared[0].id, 'Zdemo-02')
  assert.equal(shared[0].state, 'active')
  assert.equal(shared[0].heartbeat, 1)
  git(b, 'switch', 'master')
  assert.equal((await second(['takeover', 'Zdemo-02'])).id, 'Zdemo-02')
})

// --- Regression tests for review findings ---

const ready = '\n## Acceptance criteria\n- [ ] test\n'
function addTicket(a, effort, file, body) {
  const dir = join(a, '.scratch', effort, 'issues')
  mkdirSync(dir, { recursive: true })
  writeFileSync(join(dir, file), body)
}
function pushMaster(a, message = 'update') {
  git(a, 'add', '.')
  git(a, 'commit', '-m', message)
  git(a, 'push', 'origin', 'HEAD:master')
}
function commitFile(cwd, file, text = file) {
  writeFileSync(join(cwd, file), text)
  git(cwd, 'add', '.')
  git(cwd, 'commit', '-m', file)
  return git(cwd, 'rev-parse', 'HEAD')
}
function editRegistry(origin, change) {
  const dir = mkdtempSync(join(origin, '..', 'admin'))
  git(dir, 'clone', '-b', 'factory-sessions', origin, '.')
  const state = JSON.parse(git(dir, 'show', 'HEAD:claims.json'))
  change(state.claims)
  writeFileSync(join(dir, 'claims.json'), JSON.stringify(state))
  git(dir, 'commit', '-am', 'edit registry')
  git(dir, 'push', 'origin', 'factory-sessions')
}

test('runs in a project whose package.json is an ES module', (t) => {
  const dir = mkdtempSync(join(tmpdir(), 'factory-esm-'))
  t.after(() => rmSync(dir, { recursive: true, force: true }))
  cpSync(resolve('code-factory'), join(dir, 'code-factory'), { recursive: true })
  cpSync(resolve('factory'), join(dir, 'factory'))
  writeFileSync(join(dir, 'package.json'), '{"type":"module"}')
  assert.match(execFileSync(join(dir, 'factory'), ['--help'], { encoding: 'utf8' }), /claim/)
})

test('a malformed ticket stops only itself', async (t) => {
  const { a, first } = fixture(t)
  const { worktree: w } = await first(next)
  addTicket(a, 'bad', '01-a.md', 'Status: ready-for-agent\nBlocked by: none\n\n# T\n' + ready)
  addTicket(a, 'bad', '02-b.md', 'Status: ready-for-agent\nPaths: app/[slug]/page.tsx\n\n# T\n' + ready)
  addTicket(a, 'bad', '03-c.md', 'Status: resolved\nBlocked by: none\n\n# T\n')
  addTicket(a, 'bad', '04-d.md', 'Status: ready-for-agent\n\n# T\n' + ready)
  addTicket(a, 'bad', '04-e.md', 'Status: resolved\n\n# T\n')
  pushMaster(a)
  await first(['checkpoint', 'still works'], w)
  const rows = (await first(['status'])).filter((r) => r.id.startsWith('bad'))
  assert.deepEqual(rows.map((r) => r.state), ['invalid', 'invalid', 'resolved', 'invalid'])
  assert.match(rows[0].reason, /Invalid Blocked by/)
  assert.match(rows[3].reason, /Duplicate ticket/)
})

test('claim --next skips a released ticket it cannot start', async (t) => {
  const { a, first, session } = fixture(t)
  addTicket(a, 'solo', '01-a.md', 'Status: ready-for-agent\n\n# T\n' + ready)
  pushMaster(a)
  const solo = ['claim', '--next', 'solo']
  await first(['release'], (await first(solo)).worktree)
  await first(['release'], (await first(next)).worktree)
  await assert.rejects(session(a, 'Other')(solo), /Skipped solo-01: Local branch/)
  // demo-02 is released, so it no longer conflicts with demo-03.
  assert.equal((await first(next)).id, 'demo-03')
})

for (const how of ['merge', 'squash'])
  test('slice 2 continues after slice 1 is merged and deleted: ' + how, async (t) => {
    const { a, first, origin } = fixture(t)
    const { worktree: w } = await first(next)
    commitFile(w, 'one.txt')
    await first(['checkpoint'], w)
    git(a, 'fetch', 'origin')
    if (how === 'merge') git(a, 'merge', '--no-ff', '--no-edit', 'origin/agent/demo-02')
    else {
      git(a, 'merge', '--squash', 'origin/agent/demo-02')
      git(a, 'commit', '-m', 'squashed')
    }
    commitFile(a, 'later.txt')
    git(a, 'push', 'origin', 'HEAD:master', ':refs/heads/agent/demo-02')
    await first(['checkpoint', 'no new work'], w)
    assert.doesNotMatch(git(origin, 'branch'), /demo-02/)
    git(w, 'switch', '-c', 'agent/demo-02-p2')
    const two = commitFile(w, 'two.txt')
    await first(['heartbeat'], w)
    await first(['checkpoint'], w)
    assert.equal(git(origin, 'rev-parse', 'agent/demo-02-p2'), two)
  })

test('a deleted slice that was not merged is still drift', async (t) => {
  const { a, first } = fixture(t)
  const { worktree: w } = await first(next)
  git(a, 'push', 'origin', ':refs/heads/agent/demo-02')
  await assert.rejects(first(['heartbeat'], w), /Remote drift/)
})

test('a paused ticket is recovered only when stale and confirmed abandoned', async (t) => {
  const { a, first, second, origin } = fixture(t)
  const { worktree: w } = await first(next)
  await first(['pause'], w)
  const take = ['takeover', 'demo-02', '--abandoned']
  await assert.rejects(second(take), /stale/)
  editRegistry(origin, (claims) => (claims['demo-02'].heartbeat = Date.now() - 86400000))
  await assert.rejects(second(take.slice(0, 2)), /--abandoned/)
  assert.equal((await second(take)).state, 'active')
  await assert.rejects(first(['resume'], w), /owner/)
  writeFileSync(join(a, '.scratch/demo/issues/02-task.md'), 'Status: wontfix\n\n# T\n')
  pushMaster(a)
  const rows = await first(['status'])
  assert.equal(rows[1].state, 'ineligible')
  assert.equal(rows[2].state, 'available')
})

test('a ticket released after slice 1 merged can be claimed again', async (t) => {
  const { a, first, second } = fixture(t)
  const { worktree: w } = await first(next)
  git(a, 'fetch', 'origin')
  git(a, 'merge', '--no-edit', 'origin/agent/demo-02')
  git(a, 'push', 'origin', 'HEAD:master')
  git(w, 'switch', '-c', 'agent/demo-02-p2')
  const two = commitFile(w, 'two.txt')
  await first(['release'], w)
  const r = await second(['claim', 'demo-02'])
  assert.equal(r.head, two)
  assert.equal(r.branch, 'agent/demo-02-p2')
})

test('a lower slice takes review fixes after the next slice exists', async (t) => {
  const { first, origin } = fixture(t)
  const { worktree: w } = await first(next)
  git(w, 'switch', '-c', 'agent/demo-02-p2')
  const two = commitFile(w, 'two.txt')
  await first(['checkpoint'], w)
  git(w, 'switch', 'agent/demo-02')
  const fix = commitFile(w, 'fix.txt')
  assert.equal((await first(['checkpoint'], w)).head, fix)
  assert.equal(git(origin, 'rev-parse', 'agent/demo-02'), fix)
  assert.equal(git(origin, 'rev-parse', 'agent/demo-02-p2'), two)
  await assert.rejects(first(['handoff'], w), /newest slice/)
  git(w, 'switch', 'agent/demo-02-p2')
  await first(['handoff'], w)
})

test('a claim brings origin/master up to date', async (t) => {
  const { a, second, origin } = fixture(t)
  commitFile(a, 'other.txt')
  git(a, 'push', 'origin', 'HEAD:master')
  const { worktree: w } = await second(next)
  assert.equal(git(w, 'rev-parse', 'origin/master'), git(origin, 'rev-parse', 'master'))
  assert.equal(git(w, 'rev-list', '--count', 'origin/master..HEAD'), '1')
})

test('pre-push hooks run for code, not for registry updates', async (t) => {
  const { a, first } = fixture(t)
  const { worktree: w } = await first(next)
  writeFileSync(join(a, '.git/hooks/pre-push'), '#!/bin/sh\necho tests are red >&2\nexit 1\n', {
    mode: 0o755,
  })
  await first(['heartbeat'], w)
  commitFile(w, 'one.txt')
  await assert.rejects(first(['checkpoint'], w), /tests are red/)
  git(w, 'reset', '--hard', 'HEAD~1')
  await first(['pause'], w)
})

test('run gives the child a short temp directory outside .git and the real locale', async (t) => {
  const { a } = fixture(t)
  const full = { ...env, FACTORY_SESSION: randomUUID(), FACTORY_AGENT_NAME: 'x', LC_ALL: 'en_US.UTF-8' }
  const call = (args, cwd) => execFileSync(cli, args, { cwd, env: full, encoding: 'utf8' })
  const { worktree: w } = JSON.parse(call([...next, '--json'], a))
  const script = 'console.log(JSON.stringify([process.env.TMPDIR, process.env.LC_ALL]))'
  const [tmp, locale] = JSON.parse(call(['run', '--', process.execPath, '-e', script], w))
  assert.doesNotMatch(tmp, /\.git/)
  assert.ok(tmp.length <= join(tmpdir(), 'f-123456', 'factory-tmp').length)
  assert.equal(existsSync(tmp), false)
  assert.equal(locale, 'en_US.UTF-8')
})

test('reads fields below the title, non-ASCII names and dotted efforts', async (t) => {
  const { a, first } = fixture(t)
  addTicket(a, 'title', '01-a.md', '# T\n\nStatus: ready-for-agent\nType: task\n\nProse.\nPaths: a b\n' + ready)
  addTicket(a, 'title', '02-b.md', '# T\n\nStatus: resolved\n')
  addTicket(a, 'title', '03-c.md', 'Status: ready-for-agent\nBlocked by: 02\n\n# T\n\nPaths: in prose\n' + ready)
  addTicket(a, 'title', '04-d.md', '# T\n' + ready)
  addTicket(a, 'uni', '01-café.md', 'Status: ready-for-agent\n\n# T\n' + ready)
  addTicket(a, 'v1.2', '01-a.md', 'Status: ready-for-agent\n\n# T\n' + ready)
  pushMaster(a)
  const rows = Object.fromEntries((await first(['status'])).map((r) => [r.id, r]))
  for (const id of ['title-01', 'title-03', 'uni-01', 'v1.2-01']) assert.equal(rows[id]?.state, 'available', id)
  assert.equal(rows['title-02'].state, 'resolved')
  assert.match(rows['title-04'].reason, /no Status/)
  const r = await first(['claim', '--next', 'v1.2'])
  await first(['release'], r.worktree)
  assert.equal((await first(['claim', '--next', 'uni'])).id, 'uni-01')
})

test('the heartbeat watcher survives a failed refresh and stops on lost ownership', async (t) => {
  const { a, origin } = fixture(t)
  const full = { ...env, FACTORY_SESSION: randomUUID(), FACTORY_AGENT_NAME: 'x' }
  const claim = execFileSync(cli, [...next, '--json'], { cwd: a, env: full, encoding: 'utf8' })
  const { worktree: w } = JSON.parse(claim)
  // Shorten only the minute-long waits between refreshes.
  const shim = join(origin, '..', 'fast.cjs')
  writeFileSync(
    shim,
    'const wait = setTimeout\nglobalThis.setTimeout = (f, ms) => wait(f, ms >= 60000 ? 300 : ms)\n' +
    'const now = Date.now, later = ' + JSON.stringify(join(origin, '..', 'later')) + '\n' +
    'Date.now = () => now() + (require("node:fs").existsSync(later) ? 31 * 60000 : 0)\n'
  )
  const child = spawn(process.execPath, ['-r', shim, join(w, 'code-factory/coordination.cjs'), 'heartbeat', '--watch'], { cwd: w, env: full })
  t.after(() => child.kill())
  let log = ''
  child.stdout.on('data', (d) => (log += 'B'))
  child.stderr.on('data', (d) => (log += d))
  const exited = new Promise((done) => child.on('exit', done))
  const until = async (test) => {
    for (let i = 0; i < 200 && !test(); i++) await new Promise((done) => setTimeout(done, 50))
    assert.ok(test(), log)
  }
  await until(() => log.includes('B'))
  git(w, 'remote', 'set-url', 'origin', join(a, 'missing'))
  await until(() => log.includes('will retry'))
  assert.doesNotMatch(log, /claim is stale/)
  writeFileSync(join(origin, '..', 'later'), '')
  await until(() => log.includes('claim is stale'))
  rmSync(join(origin, '..', 'later'))
  git(w, 'remote', 'set-url', 'origin', origin)
  log = ''
  await until(() => log.includes('B'))
  editRegistry(origin, (claims) => (claims['demo-02'].session = '0'.repeat(64)))
  assert.equal(await exited, 1)
  assert.match(log, /Not the current owner/)
})

test('bare status never calls a claimed ticket ready when the registry is unreadable', async t => {
  const { b, first } = fixture(t)
  await first(next)
  // b has not fetched the registry commit, as any clone other than the publisher.
  assert.match(invoke(b, 'status'), /^demo-02 claimed .*ownership unknown/m)
})

test('the launcher works when run through sh', t => {
  const { a } = fixture(t)
  copyFileSync(resolve('code-factory/replay.cjs'), join(a, 'code-factory/replay.cjs'))
  const sh = (...args) => execFileSync('sh', ['factory', ...args], { cwd: a, env, encoding: 'utf8', stdio: 'pipe' })
  assert.match(sh('help'), /claim --next/)
  assert.match(sh('status'), /demo-02 /)
  assert.throws(() => sh('replay'), error => !/Cannot find module/.test(error.stderr))
})

test('coordination doctor accepts a detached checkout', async t => {
  const { a, first } = fixture(t)
  git(a, 'switch', '--detach')
  assert.equal((await first(['doctor'])).ok, true)
})

test('bare status reads fields below the title and treats wontfix as closed', async t => {
  const { a, first } = fixture(t)
  addTicket(a, 'low', '01-a.md', '# T\n\nStatus: ready-for-agent\nPaths: low\n' + ready)
  addTicket(a, 'low', '02-b.md', '# T\n\nStatus: ready-for-agent\nPaths: low\nBlocked by: 01\n' + ready)
  pushMaster(a)
  assert.match(invoke(a, 'status'), /^low-01 ready(?!.*scope unknown)/m)
  assert.match(invoke(a, 'status'), /^low-02 blocked low-01 unresolved.*overlap low-01/m)
  await first(['claim', 'low-01'])
  addTicket(a, 'low', '01-a.md', '# T\n\nStatus: wontfix\nPaths: low\n')
  pushMaster(a)
  assert.match(invoke(a, 'status'), /^low-01 wontfix/m)
  assert.doesNotMatch(invoke(a, 'status'), /overlap low-01/)
})

test('a push hook keeps its message even when it mentions the network', async t => {
  const { a, first } = fixture(t)
  const { worktree: w } = await first(next)
  writeFileSync(join(a, '.git/hooks/pre-push'), '#!/bin/sh\necho Failed to resolve import >&2\nexit 1\n', { mode: 0o755 })
  commitFile(w, 'one.txt')
  await assert.rejects(first(['checkpoint'], w), /Failed to resolve import/)
})

test('edits held only in a merge commit do not count as merged', async t => {
  const { a, first } = fixture(t)
  const { worktree: w } = await first(next)
  const one = commitFile(w, 'one.txt')
  commitFile(a, 'main.txt')
  git(a, 'push', 'origin', 'HEAD:master')
  git(w, 'fetch', 'origin')
  git(w, 'merge', '--no-commit', 'origin/master')
  commitFile(w, 'only-in-merge.txt')
  await first(['checkpoint'], w)
  git(a, 'fetch', 'origin')
  git(a, 'cherry-pick', git(w, 'rev-parse', one + '^'), one)
  git(a, 'push', 'origin', 'HEAD:master', ':refs/heads/agent/demo-02')
  await assert.rejects(first(['heartbeat'], w), /Remote drift/)
})

test('claim --next says why it skipped a drifted ticket', async t => {
  const { a, origin, first } = fixture(t)
  await first(['release'], (await first(next)).worktree)
  git(origin, 'branch', '-D', 'agent/demo-02')
  const out = await promisify(execFile)(cli, [...next, '--json'], {
    cwd: a, env: { ...env, FACTORY_SESSION: randomUUID(), FACTORY_AGENT_NAME: 'x' },
  })
  assert.equal(JSON.parse(out.stdout).id, 'demo-03')
  assert.match(out.stderr, /Skipped demo-02: Remote drift/)
})

test('a slow hook is not cut off, and diagnostics run none', async t => {
  const { a } = fixture(t)
  const hook = join(a, '.git/hooks/pre-push')
  const full = { ...env, FACTORY_SESSION: randomUUID(), FACTORY_AGENT_NAME: 'x', FACTORY_GIT_TIMEOUT_MS: '2000' }
  const run = (...args) => execFileSync(cli, args, { cwd: a, env: full, encoding: 'utf8', stdio: 'pipe' })
  writeFileSync(hook, '#!/bin/sh\nsleep 3\n', { mode: 0o755 })
  assert.equal(JSON.parse(run(...next, '--json')).id, 'demo-02')
  writeFileSync(hook, '#!/bin/sh\nexit 1\n', { mode: 0o755 })
  assert.match(run('doctor', '--coordination'), /OK/)
})

test('a heartbeat during a slow hook does not run the hook again', async t => {
  const { a, origin, first } = fixture(t)
  const count = join(a, '..', 'runs')
  // The hook moves the registry, as a watcher does while a test suite runs.
  const git_ = `git -C "${origin}"`
  writeFileSync(join(a, '.git/hooks/pre-push'), `#!/bin/sh
echo run >> "${count}"
unset GIT_DIR
tip=$(${git_} rev-parse -q --verify refs/heads/factory-sessions) || exit 0
${git_} update-ref refs/heads/factory-sessions $(${git_} commit-tree "$tip^{tree}" -p $tip -m beat)
`, { mode: 0o755 })
  await first(['release'], (await first(['claim', 'demo-06'])).worktree)
  rmSync(count)
  const { worktree: w } = await first(next)
  assert.equal(readFileSync(count, 'utf8'), 'run\n')
  rmSync(count)
  const head = commitFile(w, 'one.txt')
  await first(['checkpoint'], w)
  assert.equal(git(origin, 'rev-parse', 'agent/demo-02'), head)
  assert.equal(readFileSync(count, 'utf8'), 'run\n')
})

test('a hook rejection publishes nothing', async t => {
  const { a, origin, first } = fixture(t)
  const hook = join(a, '.git/hooks/pre-push')
  const reject = () => writeFileSync(hook, '#!/bin/sh\nexit 1\n', { mode: 0o755 })
  const refs = () => git(origin, 'show-ref')
  reject()
  let before = refs()
  await assert.rejects(first(next), /failed to push/)
  assert.equal(refs(), before)
  rmSync(hook)
  const { worktree: w } = await first(['claim', 'demo-06'])
  reject()
  commitFile(w, 'one.txt')
  before = refs()
  await assert.rejects(first(['checkpoint'], w), /failed to push/)
  assert.equal(refs(), before)
})

const [major, minor] = execFileSync('git', ['version'], { encoding: 'utf8' }).match(/\d+/g).map(Number)
test('a hook defined in Git configuration is not skipped', { skip: major === 2 && minor < 54 && 'needs Git 2.54' }, async t => {
  const { a, origin, first } = fixture(t)
  git(a, 'config', 'hook.gate.command', 'exit 1')
  git(a, 'config', 'hook.gate.event', 'pre-push')
  const before = git(origin, 'show-ref')
  await assert.rejects(first(next), /failed to push/)
  assert.equal(git(origin, 'show-ref'), before)
})

test('race', async (t) => {
  const { origin, first, second } = fixture(t)
  const results = await Promise.all([first(next), second(next)])
  assert.deepEqual(results.map((r) => r.id).sort(), ['demo-02', 'demo-06'])
  for (const r of results) {
    assert.match(
      git(origin, 'show', 'agent/' + r.id + ':.scratch/demo/issues/' + r.id.slice(-2) + '-task.md'),
      /^Status: claimed/
    )
    assert.equal(git(origin, 'rev-parse', 'agent/' + r.id), r.head)
  }
  const rows = await first(['status'])
  assert.deepEqual(rows, await second(['status']))
  assert.equal(rows[0].state, 'blocked')
  assert.equal(rows[4].state, 'unmanaged')
  assert.equal(rows[6].state, 'blocked')
  assert.equal(rows[7].state, 'blocked')
  assert.equal(rows.find((r) => r.id === results[1].id).owner, 'Cursor')
  assert.notEqual(results[0].port, results[1].port)
  assert.notEqual(results[0].database, results[1].database)
})

test('ownership', async (t) => {
  const { first, second, origin, session } = fixture(t)
  const { worktree: w } = await first(next)
  await first(['heartbeat'], w)
  await assert.rejects(second(['checkpoint', 'wrong'], w), /owner/)
  await assert.rejects(second(['takeover', 'demo-02']), /stale/)
  await first(['pause', 'waiting'], w)
  await assert.rejects(first(['checkpoint', 'wrong'], w), /paused/)
  await first(['resume'], w)
  await first(['handoff', 'continue tests'], w)
  const transfer = await second(['takeover', 'demo-02'])
  assert.equal(transfer.note, 'continue tests')
  await assert.rejects(first(['heartbeat'], w), /owner/)
  // Simulate a stale heartbeat through the origin, without a production clock override.
  const state = JSON.parse(git(origin, 'show', 'factory-sessions:claims.json'))
  state.claims['demo-02'].heartbeat = Date.now() - 86400000
  const dir = join(w, '..', 'admin')
  git(w, 'clone', '-b', 'factory-sessions', origin, dir)
  writeFileSync(join(dir, 'claims.json'), JSON.stringify(state))
  git(dir, 'commit', '-am', 'age heartbeat')
  git(dir, 'push', 'origin', 'factory-sessions')
  const c = join(origin, '..', 'c')
  git(w, 'clone', origin, c)
  const third = session(c, '')
  await third(['takeover', 'demo-02'])
  await assert.rejects(second(['checkpoint', 'old'], transfer.worktree), /owner/)
})

test('recovery', async (t) => {
  const { origin, first, second } = fixture(t)
  const { worktree: w } = await first(next)
  git(w, 'commit', '--allow-empty', '-m', 'one')
  const one = git(w, 'rev-parse', 'HEAD')
  await first(['checkpoint', 'slice 1'], w)
  git(w, 'switch', '-c', 'agent/demo-02-p2')
  git(w, 'commit', '--allow-empty', '-m', 'two')
  const two = git(w, 'rev-parse', 'HEAD')
  await first(['release', 'keep commits'], w)
  const r = await second(next)
  assert.equal(r.id, 'demo-02')
  assert.equal(git(r.worktree, 'rev-parse', 'HEAD'), two)
  git(origin, 'merge-base', '--is-ancestor', one, 'agent/demo-02-p2')
  assert.equal(git(origin, 'rev-parse', 'agent/demo-02'), one)
  await assert.rejects(first(['checkpoint', 'old'], w), /owner/)
})

test('isolation', async (t) => {
  const { a, first, second } = fixture(t)
  const r = await first(next)
  assert.notEqual(r.worktree, a)
  assert.equal(git(r.worktree, 'branch', '--show-current'), 'agent/demo-02')
  assert.equal(git(a, 'branch', '--show-current'), 'master')
  await assert.rejects(second(['claim', 'demo-03']), /conflict/)
  await assert.rejects(second(['claim', 'demo-04']), /conflict/)
  assert.equal((await first(['doctor'], r.worktree)).ok, true)
  assert.ok(r.port > 1024 && r.port < 65536)
  assert.match(r.database, /^factory_/)
  const child = await first(
    [
      'run',
      '--',
      process.execPath,
      '-e',
      'console.log(JSON.stringify([process.env.PORT,process.env.FACTORY_TEST_DB,process.env.TMPDIR,process.env.FACTORY_SESSION]))',
      '--',
    ],
    r.worktree
  )
  assert.deepEqual(child.slice(0, 2), [String(r.port), r.database])
  assert.match(child[2], /factory-tmp$/)
  assert.equal(child[3], null)
})

test('offline', async (t) => {
  const { a, first, origin } = fixture(t)
  git(a, 'remote', 'set-url', 'origin', join(a, 'missing'))
  for (const cmd of [next, ['doctor'], ['status']]) await assert.rejects(first(cmd), /origin/)
  assert.doesNotMatch(git(origin, 'branch'), /factory-sessions|demo-02/)
})

test('exactly one explicit claimant wins', async (t) => {
  const { first, second, origin } = fixture(t)
  const results = await Promise.allSettled([first(['claim', 'demo-02']), second(['claim', 'demo-02'])])
  assert.equal(results.filter((r) => r.status === 'fulfilled').length, 1)
  assert.match(results.find((r) => r.status === 'rejected').reason.message, /active/)
  assert.equal(git(origin, 'rev-list', '--count', 'factory-sessions'), '1')
  const owner = results[0].status === 'fulfilled' ? first : second
  await assert.rejects(owner(next), /already owns/)
})

test('failed atomic pushes, malformed registries and dirty transfers fail closed', async (t) => {
  const { first, origin, a } = fixture(t)
  git(origin, 'config', 'receive.advertiseAtomic', 'false')
  await assert.rejects(first(next), /atomic/i)
  assert.doesNotMatch(git(origin, 'branch'), /factory-sessions|demo-02/)
  git(origin, 'config', 'receive.advertiseAtomic', 'true')
  const { worktree: w } = await first(next)
  writeFileSync(join(w, 'local.txt'), 'uncommitted')
  await assert.rejects(first(['release'], w), /Commit local changes/)
  assert.equal((await first(['status']))[1].state, 'active')
  git(a, 'fetch', 'origin', 'factory-sessions')
  git(a, 'switch', '-c', 'registry-edit', 'FETCH_HEAD')
  writeFileSync(join(a, 'claims.json'), '{"version":1,"claims":{"demo-02":{}}}')
  git(a, 'commit', '-am', 'bad registry')
  git(a, 'push', 'origin', 'HEAD:refs/heads/factory-sessions')
  await assert.rejects(first(next), /Invalid registry/)
})

test('remote changes cannot be overwritten by an outdated session', async (t) => {
  const { first, origin, b } = fixture(t)
  const { worktree: w } = await first(next)
  git(b, 'fetch', 'origin', 'agent/demo-02')
  git(b, 'switch', '--detach', 'FETCH_HEAD')
  git(b, 'commit', '--allow-empty', '-m', 'outside change')
  git(b, 'push', 'origin', 'HEAD:refs/heads/agent/demo-02')
  await assert.rejects(first(['checkpoint'], w), /Remote drift/)
  assert.equal(git(origin, 'rev-parse', 'agent/demo-02'), git(b, 'rev-parse', 'HEAD'))
})

test('two IDEs sharing a checkout get independent worktrees', async (t) => {
  const { a, first, session } = fixture(t)
  const other = session(a, 'Claude')
  const [x, y] = await Promise.all([first(next), other(next)])
  assert.notEqual(x.worktree, y.worktree)
  assert.notEqual(x.id, y.id)
  assert.equal(git(a, 'branch', '--show-current'), 'master')
  assert.equal(git(a, 'worktree', 'list', '--porcelain').match(/^worktree /gm).length, 3)
})

test('merged master frees reservations and unblocks dependent tickets', async (t) => {
  const { a, first, second } = fixture(t)
  await first(next)
  const file = join(a, '.scratch/demo/issues/02-task.md')
  writeFileSync(file, 'Status: resolved\n\n# Done\n')
  git(a, 'commit', '-am', 'resolve 02')
  git(a, 'push', 'origin', 'master')
  const rows = await second(['status'])
  assert.equal(rows[1].state, 'resolved')
  assert.equal(rows[2].state, 'available')
  assert.equal(rows[3].state, 'available')
  assert.equal(rows[7].state, 'available')
  assert.equal((await second(next)).id, 'demo-03')
})
