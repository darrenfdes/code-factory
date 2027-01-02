'use strict'
const { spawnSync } = require('node:child_process')
const { createHash, randomUUID } = require('node:crypto')
const fs = require('node:fs')
const path = require('node:path')
const os = require('node:os')
const net = require('node:net')

const usage = `Usage: ./factory <command> [--json]
  doctor | doctor --coordination [--json] | replay MANIFEST [--live]
  status | status --live | status --json
  claim --next [EFFORT] | claim EFFORT-NN | takeover EFFORT-NN [--abandoned]
  heartbeat | heartbeat --watch | resume | checkpoint [note] | pause [note] | handoff [note] | release [note]
  run -- COMMAND [args...]
Set FACTORY_SESSION to a fresh UUID per IDE session and FACTORY_AGENT_NAME to its name.
Use the returned worktree. Commit first. Checkpoint publishes commits, never stages edits.
See docs/operating.md for resource declarations, recovery and stacked branches.`
const [cmd, ...args] = process.argv.slice(2)
const json = cmd !== 'run' && args.at(-1) === '--json'
if (json) args.pop()
const registry = 'factory-sessions'
// The ID is part of a branch name, where Git forbids "..".
const idPattern = /^(?!.*\.\.)([a-zA-Z0-9][a-zA-Z0-9_.-]*)-(\d{2,})$/
const { metadata, closed, advertisement, parseWorktrees, registryClaims, overlaps, validPath, validResource } = require('./status.cjs')
const digest = (s) => createHash('sha256').update(s).digest('hex')
const stale = (r) => Date.now() - r.heartbeat >= 30 * 60 * 1000
const fail = (message) => {
  throw new Error(message)
}
// Ends heartbeat --watch too: retrying cannot bring ownership back.
const lostOwnership = (message) => {
  throw Object.assign(new Error(message), { ownership: true })
}
const gitEnv = { ...process.env, GIT_TERMINAL_PROMPT: '0', LC_ALL: 'C' }
const token = process.env.FACTORY_SESSION
delete gitEnv.FACTORY_SESSION
delete process.env.FACTORY_SESSION
// The project's own hooks run inside these, and a test suite can take minutes.
const runsHooks = (args) => ['commit', 'worktree', 'switch'].includes(args[0]) ||
  (args[0] === 'push' && !args.includes('--no-verify'))
function git(args, cwd = process.cwd(), input, raw = false) {
  const p = spawnSync('git', args, {
    cwd,
    input,
    env: gitEnv,
    encoding: 'utf8',
    timeout: runsHooks(args) ? 30 * 60 * 1000
      : Math.min(120000, Math.max(100, Number(process.env.FACTORY_GIT_TIMEOUT_MS) || 30000)),
    killSignal: 'SIGKILL',
    maxBuffer: 32 * 1024 * 1024,
  })
  if (p.error?.code === 'ETIMEDOUT')
    fail('git ' + args[0] + (runsHooks(args) ? ' timeout: it or its hook ran over 30 minutes' : ' timeout contacting repository'))
  if (p.error) throw p.error
  if (p.status !== 0) {
    // Git prints this when a hook or the server refused a push, whatever words it used.
    const refused = /failed to push some refs/.test(p.stderr)
    const category = refused ? 'ref rejected'
      : /authentication|permission denied/i.test(p.stderr) ? 'authentication'
      : /resolve|network|connection|timed out/i.test(p.stderr) ? 'network'
      : /rejected|stale info/i.test(p.stderr) ? 'ref rejected' : 'check repository and configuration'
    const operation = args[0] + (args.includes('origin') ? ' origin' : '')
    // A hook or server rule explains itself on stderr. Auth and network errors can carry URLs.
    const detail = ['authentication', 'network'].includes(category) ? '' : p.stderr
      .replace(/[a-z][\w+.-]*:\/\/\S+|\S+@[\w.-]+:\S*/gi, '<url>').trim().split('\n').slice(-5).join('\n')
    fail('git ' + operation + ' failed (exit ' + p.status + ', ' + category + ')' + (args.includes('--atomic') ? ' (check atomic push support and permissions)' : '') + (detail && '\n' + detail))
  }
  return raw ? p.stdout : p.stdout.replace(/\n$/, '')
}
const g = (...args) => git(args)
const lines = (s) => (s ? s.split('\n') : [])
function remoteRefs() {
  const raw = git(['ls-remote', '--heads', 'origin', 'refs/heads/master', 'refs/heads/' + registry, 'refs/heads/agent/*'], process.cwd(), undefined, true)
  return advertisement(raw) || fail('Invalid origin advertisement')
}
function fetchObjects(...ids) {
  const need = ids.filter(Boolean)
  if (need.length) g('fetch', '--quiet', '--no-tags', '--no-write-fetch-head', 'origin', ...need)
}
function readClaims(sha) {
  if (!sha) return {}
  let state
  try {
    state = JSON.parse(g('show', sha + ':claims.json'))
  } catch {
    fail('Invalid registry: cannot read claims.json')
  }
  const claims = registryClaims(state)
  if (!claims) fail('Invalid registry format')
  return Object.fromEntries(claims)
}
// A bad ticket is marked invalid. It must not stop work on the others.
function tickets(master) {
  const result = new Map()
  for (const file of g('ls-tree', '-rz', '--name-only', master, '--', '.scratch').split('\0')) {
    const match = file.match(/^\.scratch\/([^/]+)\/issues\/(\d{2,})-[^/]+\.md$/)
    if (!match) continue
    const [, effort, number] = match,
      id = effort + '-' + number
    if (result.has(id)) {
      Object.assign(result.get(id), { status: '', invalid: 'Duplicate ticket ' + id })
      continue
    }
    const body = g('show', master + ':' + file).replace(/\r\n/g, '\n')
    const header = metadata(body)
    let invalid = idPattern.test(id) ? '' : 'Invalid effort name ' + effort
    function field(key) {
      const values = header.filter((s) => s.startsWith(key + ':'))
      if (values.length > 1) invalid ||= 'Duplicate ' + key + ' in ' + file
      return values.length ? values[0].slice(key.length + 1).trim() : ''
    }
    function list(key, check) {
      const value = field(key)
      if (!value) return []
      const items = value.split(',').map((s) => s.trim())
      if (!items.every(check)) invalid ||= 'Invalid ' + key + ' in ' + file
      return items.filter(check)
    }
    const criteria = body.split(/^## Acceptance criteria[ \t]*$/m)[1]?.split(/^## /m)[0]
    const ticket = {
      id,
      effort,
      number,
      file,
      status: field('Status'),
      ready: /^[-*] \[ \] \S/m.test(criteria || ''),
      paths: list('Paths', validPath),
      resources: list('Resources', validResource),
      deps: list('Blocked by', (s) => /^\d{2,}$/.test(s)).map((n) => effort + '-' + n),
    }
    result.set(id, { ...ticket, invalid })
  }
  return result
}
const branch = (id, n) => 'agent/' + id + (n > 1 ? '-p' + n : '')
function snapshot() {
  const refs = remoteRefs(),
    base = refs.get('master'),
    rev = refs.get(registry)
  fetchObjects(base, rev)
  const claims = readClaims(rev),
    all = tickets(base)
  const busy = new Map()
  for (const [id, r] of Object.entries(claims)) {
    if (closed(all.get(id))) {
      delete claims[id]
      continue
    }
    if (r.state !== 'released') busy.set(id, r)
  }
  for (const name of refs.keys()) {
    if (!name.startsWith('agent/')) continue
    const id = name.slice(6).replace(/-p\d+$/, '')
    if (!claims[id] && all.has(id) && !closed(all.get(id))) busy.set(id, all.get(id))
  }
  for (const id of busy.keys()) {
    if (!all.has(id)) all.set(id, { id, effort: idPattern.exec(id)[1], number: idPattern.exec(id)[2] })
  }
  function describe(t) {
    const r = claims[t.id]
    if (t.status === 'resolved') return { state: 'resolved' }
    if (!t.file) return { state: r.state, reason: 'ticket missing on master' }
    if (r && (cmd === 'status' || cmd === 'claim' && args[0] === '--next')) {
      try {
        assertStack({ refs, base }, t.id, r)
      } catch (error) {
        return { state: 'drift', reason: error.message }
      }
    }
    if (busy.has(t.id))
      return { state: r ? (stale(r) && r.state === 'active' ? 'stale' : r.state) : 'unmanaged' }
    if (t.invalid) return { state: 'invalid', reason: t.invalid }
    // Merging an early slice puts "claimed" on master. A release reopens the rest.
    if (!(r?.state === 'released' && t.status === 'claimed')) {
      if (t.status !== 'ready-for-agent')
        return { state: 'ineligible', reason: t.status ? 'Status: ' + t.status : 'no Status line' }
      if (!t.ready) return { state: 'ineligible', reason: 'no open acceptance criteria' }
    }
    const deps = t.deps.filter((id) => all.get(id)?.status !== 'resolved')
    if (deps.length) return { state: 'blocked', reason: deps.join(',') }
    const conflict = [...busy].find(([, other]) =>
      overlaps(t.paths, other.paths) || t.resources.some(resource => other.resources.includes(resource)))
    return conflict ? { state: 'conflict', reason: conflict[0] } : { state: 'available' }
  }
  const rows = [...all.values()]
    .sort((a, b) => a.effort === b.effort ? a.number - b.number : a.effort < b.effort ? -1 : 1)
    .map((t) => ({ id: t.id, ...(busy.has(t.id) && claims[t.id]), ...describe(t) }))
  return { refs, base, rev, claims, all, rows }
}

// Code already accepted by the pre-push hooks, by branch, tree and parents.
const checked = new Set()
// Hooks can take minutes, so they run in a dry run, apart from the leased write.
// Git decides which hooks exist: they can be files or configuration.
// False means something moved: read the registry again, then publish.
function checkCode(s, [name, sha]) {
  // Accepted risk: a message-only amend made while the hook runs is not re-checked.
  const key = name + ' ' + g('show', '-s', '--format=%T %P', sha)
  if (checked.has(key)) return true
  let failure
  try {
    g('push', '--dry-run', 'origin', sha + ':refs/heads/' + name)
  } catch (error) {
    failure = error
  }
  let now
  try {
    now = remoteRefs()
  } catch (probe) {
    fail((failure ? failure.message + '. Publication uncertain: ' : '') + probe.message)
  }
  if (failure) {
    if (now.get(name) === s.refs.get(name)) throw failure
    return false // another session pushed this branch first
  }
  checked.add(key)
  return ['master', registry, name].every((ref) => now.get(ref) === s.refs.get(ref))
}

// Even two heartbeats in the same millisecond need distinct commit IDs.
function publish(s, id, update) {
  if (update) {
    if (!checkCode(s, update)) return false
    s.claims[id].heartbeat = Date.now() // the hooks may have taken minutes
  }
  const blob = git(
    ['hash-object', '-w', '--stdin'],
    undefined,
    JSON.stringify({ version: 1, claims: s.claims }, null, 2) + '\n'
  )
  const tree = git(['mktree'], undefined, '100644 blob ' + blob + '\tclaims.json\n')
  const commit = g(
    'commit-tree',
    tree,
    ...(s.rev ? ['-p', s.rev] : []),
    '-m',
    cmd + ' ' + id + ' ' + randomUUID()
  )
  const changes = [[registry, commit]]
  if (update) changes.push(update)
  const leases = changes.map(
    ([name]) => '--force-with-lease=refs/heads/' + name + ':' + (s.refs.get(name) || '')
  )
  try {
    g(
      'push',
      '--atomic',
      // checkCode ran the pre-push hooks. A registry-only push carries no code.
      '--no-verify',
      ...leases,
      'origin',
      ...changes.map(([name, sha]) => sha + ':refs/heads/' + name)
    )
    return true
  } catch (error) {
    let latest
    try {
      latest = remoteRefs().get(registry)
    } catch (probe) {
      fail(error.message + '. Publication uncertain: ' + probe.message)
    }
    if (latest === commit) return true
    if (!latest || latest === s.rev) throw error
    // Check for a lost acknowledgement before retrying a contested write.
    fetchObjects(latest)
    return lines(g('rev-list', latest, ...(s.rev ? ['^' + s.rev] : []))).includes(commit)
  }
}

function freePort(claims) {
  const used = new Set(Object.values(claims).map((r) => r.port))
  return new Promise((resolve, reject) => {
    const server = net.createServer()
    server.on('error', (error) => {
      if (error.code !== 'EPERM' && error.code !== 'EACCES') return reject(error)
      console.error('Port probe blocked. Reserving an unverified port in the registry only.')
      for (let port = 41000; port < 65536; port++) if (!used.has(port)) return resolve(port)
      reject(new Error('No free factory ports'))
    })
    server.listen(0, '127.0.0.1', () => {
      const port = server.address().port
      server.close(() => resolve(used.has(port) ? freePort(claims) : port))
    })
  })
}
function report(value) {
  if (json) return console.log(JSON.stringify(value, (key, v) => key === 'session' ? undefined : v))
  if (value.ok) return console.log('OK  origin/master, registry, Git identity and worktree support')
  const rows = Array.isArray(value) ? value : [value]
  if (!rows.length) console.log('No tickets on origin/master')
  for (const r of rows) {
    const age = r.heartbeat ? Math.max(0, Math.floor((Date.now() - r.heartbeat) / 60000)) + 'm' : ''
    console.log(
      [
        r.id.padEnd(20),
        r.state.padEnd(12),
        r.owner && r.owner + '@' + r.host,
        age,
        r.reason,
        r.note,
      ]
        .filter(Boolean)
        .join('  ')
    )
    if (r.worktree)
      console.log(
        'Worktree  ' +
          r.worktree +
          '\nBranch    ' +
          r.branch +
          '\nPort      ' +
          r.port +
          '\nDatabase  ' +
          r.database
      )
  }
}
// True when master holds this commit's work: merged, squashed or rebased.
// A failed lookup throws, so it is not reported as drift.
function merged(base, sha) {
  // Accepted risk: git cherry ignores whitespace-only differences.
  const applied = (tip) => {
    const marks = lines(g('cherry', base, tip))
    return marks.length > 0 && marks.every((m) => m.startsWith('-'))
  }
  let squashed
  try {
    if (spawnSync('git', ['cat-file', '-e', sha + '^{commit}'], { env: gitEnv }).status !== 0)
      fetchObjects(sha)
    const fork = g('merge-base', base, sha)
    if (fork === sha) return true
    squashed = g('commit-tree', sha + '^{tree}', '-p', fork, '-m', 'squashed')
  } catch (error) {
    fail('Cannot check whether the deleted slice ' + sha.slice(0, 8) + ' was merged: ' + error.message)
  }
  // cherry skips merge commits, which can carry their own edits.
  if (applied(squashed) || (!g('rev-list', '--merges', base + '..' + sha) && applied(sha))) return true
  try {
    return g('merge-tree', '--write-tree', base, sha) === g('rev-parse', base + '^{tree}')
  } catch {
    return false // a conflict
  }
}
function assertStack(s, id, r) {
  const expected = new Set(r.heads.map((_, i) => branch(id, i + 1)))
  for (const name of s.refs.keys()) {
    if (name.replace(/-p\d+$/, '') === branch(id, 1) && !expected.has(name))
      fail('Remote drift: unexpected branch ' + name)
  }
  for (const [i, sha] of r.heads.entries()) {
    const name = branch(id, i + 1),
      actual = s.refs.get(name)
    // Slices disappear when a human merges them, the newest one included.
    if (!actual && merged(s.base, sha)) continue
    if (actual !== sha) fail('Remote drift on ' + name + '. Reconcile the branch before continuing.')
  }
}
async function acquire(s, session) {
  const next = cmd === 'claim' && args[0] === '--next'
  const abandoned = cmd === 'takeover' && args[1] === '--abandoned'
  if (args.length !== 1 && !((next || abandoned) && args.length === 2)) fail(usage)
  const held = Object.entries(s.claims).find(
    ([, r]) => r.session === session && ['active', 'paused'].includes(r.state)
  )
  if (held) fail('Session already owns ' + held[0] + '. Continue in its existing worktree.')
  function assertStartable(id) {
    const old = s.claims[id]
    if (old?.session === session) fail('Use a fresh session for transfer')
    if (old) assertStack(s, id, old)
    const name = branch(id, old?.heads.length || 1)
    if (g('branch', '--list', name))
      fail('Local branch ' + name + ' exists. Preserve it and use a fresh clone.')
  }
  let row
  if (next) {
    const skipped = []
    for (const r of s.rows) {
      if (args[1] && s.all.get(r.id).effort !== args[1]) continue
      if (r.state === 'drift') skipped.push('\nSkipped ' + r.id + ': ' + r.reason)
      if (r.state !== 'available') continue
      try {
        assertStartable(r.id)
        row = r
        break
      } catch (error) {
        skipped.push('\nSkipped ' + r.id + ': ' + error.message)
      }
    }
    if (!row) fail('No available ticket in ' + (args[1] || 'origin/master') + skipped.join(''))
    if (skipped.length) console.error(skipped.join('').trim())
  } else {
    row = s.rows.find((r) => r.id === args[0])
    if (!row) fail('Unknown ticket ' + args[0])
  }
  const { id } = row,
    t = s.all.get(id),
    old = s.claims[id]
  if (!t.file) fail('Ticket missing on master')
  if (cmd === 'takeover') {
    const lost = old?.state === 'paused' && stale(old)
    if (lost && !abandoned)
      fail(id + ' is paused. If a human confirms its session is lost, add --abandoned.')
    if (!old || !(old.state === 'handoff' || row.state === 'stale' || lost))
      fail('Requires handoff or stale active session')
  } else if (row.state !== 'available') fail(id + ' ' + row.state + ' ' + (row.reason || ''))
  if (!next) assertStartable(id)
  if (old) fetchObjects(old.heads.at(-1))
  const name = branch(id, old?.heads.length || 1)
  const port = await freePort(s.claims)
  const root = g('rev-parse', '--show-toplevel')
  const w = path.join(
    process.env.FACTORY_WORKTREE_ROOT || path.dirname(root),
    path.basename(root) + '-' + id + '-' + randomUUID().slice(0, 8)
  )
  const wg = (...params) => git(params, w)
  gitEnv.FACTORY_AGENT = '1'
  // Metrics and reviews diff against origin/master, so match the base used here.
  g('update-ref', 'refs/remotes/origin/master', s.base)
  g('worktree', 'add', '--detach', w, old?.heads.at(-1) || s.base)
  try {
    if (!old) {
      const file = path.join(w, t.file)
      if (!fs.lstatSync(file).isFile()) fail('Expected regular ticket')
      const body = fs.readFileSync(file, 'utf8').replace(/^Status:.*$/m, 'Status: claimed')
      fs.writeFileSync(file, body + (/^## Progress\s*$/m.test(body) ? '' : '\n## Progress\n'))
      wg('add', '--', t.file)
      wg('commit', '-m', 'Claim ' + t.effort + ' #' + t.number, '--', t.file)
    }
    const head = wg('rev-parse', 'HEAD')
    const r = (s.claims[id] = {
      owner: process.env.FACTORY_AGENT_NAME || g('var', 'GIT_AUTHOR_IDENT').split(' <')[0],
      host: os.hostname(),
      session,
      started: Date.now(),
      heartbeat: Date.now(),
      state: 'active',
      note: old?.note || '',
      heads: old?.heads || [head],
      port,
      database: 'factory_' + digest(randomUUID()).slice(0, 16),
      paths: cmd === 'takeover' ? old.paths : t.paths,
      resources: cmd === 'takeover' ? old.resources : t.resources,
    })
    if (!publish(s, id, old ? null : [name, head])) {
      g('worktree', 'remove', w)
      return false
    }
    wg('switch', '-c', name)
    if (old && !s.refs.has(name))
      console.error(name + ' is already merged. Start the next slice: git switch -c ' + branch(id, old.heads.length + 1))
    report({ id, ...r, branch: name, head, worktree: w })
    return true
  } catch (e) {
    fail(e.message + '\nCheck factory status before retrying. Preserved worktree ' + w)
  }
}

function operate(s, session) {
  const name = g('branch', '--show-current')
  const match = name.match(/^agent\/(.+-\d{2,})(?:-p([1-9]\d*))?$/)
  if (!match) fail('Run inside the claimed agent worktree')
  const [, id, slice] = match,
    n = Number(slice || 1),
    r = s.claims[id]
  if (!r || r.session !== session || !['active', 'paused'].includes(r.state))
    lostOwnership('Not the current owner of ' + id)
  if (r.state === 'paused' && cmd !== 'resume') lostOwnership('Session paused. Use resume.')
  assertStack(s, id, r)
  if (name !== branch(id, n) || n > r.heads.length + 1) fail('Expected a published or next slice')
  if (cmd === 'run') {
    // Outside .git, and short enough for the sockets that tools create in it.
    const root = fs.mkdtempSync(path.join(os.tmpdir(), 'f-'))
    const tmp = path.join(root, 'factory-tmp')
    fs.mkdirSync(tmp, { mode: 0o700 })
    const result = spawnSync(args[1], args.slice(2), {
      stdio: 'inherit',
      env: {
        ...process.env,
        PORT: String(r.port),
        FACTORY_TEST_DB: r.database,
        TMPDIR: tmp,
        TMP: tmp,
        TEMP: tmp,
      },
    })
    try {
      fs.rmSync(root, { recursive: true, force: true })
    } catch (error) {
      console.error('factory: could not remove ' + root + ': ' + error.code)
    }
    if (result.error) throw result.error
    process.exitCode = result.status ?? 1
    return true
  }
  let update
  if (['heartbeat', 'resume'].includes(cmd)) {
    r.state = 'active'
  } else {
    if (cmd !== 'checkpoint' && n < r.heads.length)
      fail('Switch to ' + branch(id, r.heads.length) + ', the newest slice, before ' + cmd)
    if (g('status', '--porcelain')) fail('Commit local changes before ' + cmd)
    const head = g('rev-parse', 'HEAD')
    if (n > r.heads.length && s.refs.has(name)) fail('Existing remote slice ' + name)
    const previous = r.heads[n - 1] || r.heads.at(-1)
    if (g('merge-base', previous, head) !== previous) fail('Checkpoint must descend from published work')
    if (n <= r.heads.length && !s.refs.has(name)) {
      // Merged and deleted. Pushing would bring the branch back.
      if (head !== previous) fail(name + ' is already merged. Commit on the next slice instead.')
    } else if (s.refs.get(name) !== head) update = [name, head]
    r.heads[n - 1] = head
    r.state = { pause: 'paused', release: 'released', handoff: 'handoff', checkpoint: 'active' }[cmd]
    if (args.length) r.note = args[0]
  }
  r.heartbeat = Date.now()
  if (!publish(s, id, update)) return false
  report({ id, ...r, branch: name, head: r.heads[n - 1] || r.heads.at(-1) })
  return true
}

async function main() {
  if (!cmd || cmd === '--help' || cmd === 'help') {
    if (args.length || json) fail(usage)
    return console.log(usage)
  }
  if (
    ![
      'status',
      'doctor',
      'claim',
      'takeover',
      'heartbeat',
      'resume',
      'checkpoint',
      'pause',
      'handoff',
      'release',
      'run',
    ].includes(cmd)
  )
    fail(usage)
  if (cmd === 'status' && !(json ? !args.length : args.length === 1 && args[0] === '--live')) fail(usage)
  if (cmd === 'doctor' && !(json && !args.length || args.length === 1 && args[0] === '--coordination')) fail(usage)
  if (cmd === 'claim' && args[0] === '--next') {
    if (args.length > 2 || (args.length === 2 && !/^[a-zA-Z0-9][\w.-]*$/.test(args[1]))) fail(usage)
  } else if (cmd === 'claim' && (args.length !== 1 || !idPattern.test(args[0]))) fail(usage)
  if (cmd === 'takeover' && (!idPattern.test(args[0] || '') ||
      !(args.length === 1 || args.length === 2 && args[1] === '--abandoned'))) fail(usage)
  if (cmd === 'run' && (args[0] !== '--' || !args[1])) fail(usage)
  if (cmd === 'resume' && args.length) fail(usage)
  if (cmd === 'heartbeat' && args.length && (args.length !== 1 || args[0] !== '--watch')) fail(usage)
  if (['checkpoint', 'pause', 'handoff', 'release'].includes(cmd) &&
      (args.length > 1 || args[0]?.startsWith('--'))) fail(usage)
  process.chdir(g('rev-parse', '--show-toplevel'))
  const url = g('remote', 'get-url', '--all', 'origin')
  if (url.includes('\n') || url !== g('remote', 'get-url', '--push', '--all', 'origin'))
    fail('Use a single matching fetch and push URL for origin')
  if (cmd === 'status' || cmd === 'doctor') {
    const s = snapshot()
    if (cmd === 'status') {
      if (json) for (const row of s.rows) {
        if (row.state === 'stale') row.state = 'active'
      }
      return report(s.rows)
    }
    g('var', 'GIT_COMMITTER_IDENT')
    g('var', 'GIT_AUTHOR_IDENT')
    const trees = parseWorktrees(g('worktree', 'list', '--porcelain', '-z'))
    // Detached checkouts have no branch entry, so an empty map is healthy.
    if (!trees) fail('Check Git worktree registration')
    g('push', '--atomic', '--dry-run', '--no-verify', 'origin', (s.rev || s.base) + ':refs/heads/' + registry)
    fs.accessSync(g('rev-parse', '--git-common-dir'), fs.constants.W_OK)
    for (const [id, r] of Object.entries(s.claims)) assertStack(s, id, r)
    return report({ ok: true, tickets: s.rows.length })
  }
  if (!token || token.length < 32) fail('Set FACTORY_SESSION to a fresh UUID per IDE session')
  const session = digest(token)
  for (let attempt = 0; attempt < 8; attempt++) {
    const s = snapshot()
    const done = ['claim', 'takeover'].includes(cmd) ? await acquire(s, session) : operate(s, session)
    if (done) {
      if (cmd === 'heartbeat' && args[0] === '--watch') {
        watching = true
        refreshed = Date.now()
        setTimeout(start, 5 * 60 * 1000)
      }
      return
    }
    await new Promise((resolve) => setTimeout(resolve, 30 + Math.random() * 100))
  }
  fail('Registry busy. Retry after checking status.')
}
const home = process.cwd()
let watching = false
let refreshed = 0
function start() {
  main().catch((e) => {
    console.error('factory: ' + e.message)
    // One failed refresh, such as a network drop or a rebase, must not end the watch.
    if (watching && !e.ownership && fs.existsSync(home)) {
      if (stale({ heartbeat: refreshed }))
        console.error('factory: no refresh for 30 minutes. The claim is stale and can be taken over.')
      console.error('factory: heartbeat will retry in one minute')
      return setTimeout(start, 60 * 1000)
    }
    process.exitCode = 1
  })
}
start()
