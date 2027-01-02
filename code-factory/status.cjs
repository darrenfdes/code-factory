const fs = require('node:fs')
const { execFileSync } = require('node:child_process')

const warnings = new Set()
function probe(tool, ...args) {
  try {
    return execFileSync(tool, args, {
      encoding: 'utf8', timeout: 10000, maxBuffer: 8 * 1024 * 1024,
      stdio: ['ignore', 'pipe', 'pipe'],
      env: { ...process.env, GIT_NO_LAZY_FETCH: '1', GIT_TERMINAL_PROMPT: '0', GH_PROMPT_DISABLED: '1' },
    })
  } catch (error) {
    if (!error.code && error.status === undefined) throw error
    const reason = /^E[A-Z0-9]+$/.test(error.code) ? error.code : error.status ? 'exit ' + error.status : 'unavailable'
    const message = String(error.stderr)
    let category = ''
    if (/authentication|permission denied|unauthorized|bad credentials|HTTP 40[13]/i.test(message))
      category = ' authentication'
    else if (/could not resolve|connection refused|network|timed out|dial tcp|no such host/i.test(message))
      category = ' network'
    else if (/bad object|invalid object|missing blob|does not exist in|not a valid object/i.test(message))
      category = ' missing object'
    const ticket = args[1]?.match(/:[.]scratch\/([\w-]+)\/issues\/(\d+)-/)
    const operation = args[0] === 'show'
      ? (args[1].endsWith(':claims.json') ? 'show registry' : 'show ticket ' + (ticket ? ticket[1] + '-' + ticket[2] : 'unknown'))
      : args[0]
    warnings.add(tool + ' ' + operation + ' ' + reason + category)
    return null
  }
}

function parse(raw) {
  try {
    return JSON.parse(raw)
  } catch (error) {
    if (!(error instanceof SyntaxError)) throw error
    return null
  }
}

const git = (...args) => probe('git', ...args)
const validPath = p => /^[\w.@+/-]+$/.test(p) && !p.split('/').some(s => !s || s === '.' || s === '..')

// Fields sit above the title, or directly below it when none of them is above.
function metadata(body) {
  const all = body.split('\n')
  const title = all.findIndex((l) => l.startsWith('#'))
  if (title < 0) return all
  const above = all.slice(0, title)
  if (above.some((l) => l.startsWith('Status:')) || !/^# /.test(all[title])) return above
  const below = all.slice(title + 1)
  const end = below.findIndex((l) => l.trim() && !/^[A-Z][\w -]*:/.test(l))
  return above.concat(end < 0 ? below : below.slice(0, end))
}
const closed = (t) => ['resolved', 'wontfix'].includes(t?.status)

function tickets() {
  const rows = new Map()
  for (const effort of fs.readdirSync('.scratch')) {
    const dir = '.scratch/' + effort + '/issues'
    if (!fs.existsSync(dir)) continue
    for (const name of fs.readdirSync(dir)) {
      const number = name.match(/^(\d{2,})-.+\.md$/)?.[1]
      if (!number) continue
      const id = effort + '-' + number
      const file = dir + '/' + name
      const body = fs.readFileSync(file, 'utf8').replaceAll('\r\n', '\n')
      const header = metadata(body)
      function field(key) {
        const lines = header.filter(line => line.startsWith(key + ':'))
        return lines.length > 1 ? '?' : lines[0]?.slice(key.length + 1).trim() || ''
      }
      const list = key => field(key) ? field(key).split(',').map(s => s.trim()) : []
      const criteria = body.split(/^## Acceptance criteria[ \t]*$/m)[1]?.split(/^## /m)[0]
      if (rows.has(id)) {
        rows.get(id).status = 'duplicate'
        continue
      }
      rows.set(id, {
        id, file, status: field('Status'), paths: list('Paths'), resources: list('Resources'),
        ready: /^[-*] \[ \] \S/m.test(criteria || ''),
        deps: list('Blocked by').map(n => effort + '-' + n),
      })
    }
  }
  return rows
}

function classify(row, busy) {
  if (!row.file && !busy) return 'unknown'
  if (row.status === 'duplicate') return 'unknown (duplicate ticket)'
  if (closed(row)) return row.status
  if (row.status === 'ready-for-human') return 'waiting for human'
  if (busy) return 'claimed'
  if (row.status === 'claimed') return 'claimed (ownership unknown)'
  if (row.status !== 'ready-for-agent' || !row.ready) return 'blocked (check status and criteria)'
  return row.blockers.length ? 'blocked' : 'ready'
}

function overlaps(a, b) {
  return a.some(x => b.some(y => x === y || x.startsWith(y + '/') || y.startsWith(x + '/')))
}

const oid = /^(?:[a-f0-9]{40}|[a-f0-9]{64})$/
function validOid(s) {
  return typeof s === 'string' && oid.test(s) && !/^0+$/.test(s)
}

function validBranch(name) {
  return typeof name === 'string' && name && !name.startsWith('.') && !name.startsWith('/') && !/[\s~^:?*\\\[\x00-\x1f\x7f]|\.\.|\/\/|@\{|\/\.|[/.]$|\.lock(\/|$)/.test(name)
}

function origin() {
  const raw = git('ls-remote', '--heads', 'origin', 'master', 'factory-sessions', 'agent/*')
  return advertisement(raw, true)
}

function advertisement(raw, suffixes = false) {
  const seen = new Set()
  if (!raw?.endsWith('\n')) return null
  const refs = new Map()
  for (const line of raw.slice(0, -1).split('\n')) {
    const [sha, ref, ...extra] = line.split('\t')
    if (!validOid(sha) || extra.length || !ref?.startsWith('refs/heads/')) return null
    const name = ref.slice(11)
    if (seen.has(name) || !validBranch(name)) return null
    seen.add(name)
    // Unqualified ls-remote patterns also match nested branch suffixes.
    if (suffixes && !name.startsWith('agent/') && /\/(master|factory-sessions|agent\/.+)$/.test(name)) continue
    if (!(name === 'master' || name === 'factory-sessions' || name.startsWith('agent/'))) return null
    refs.set(name, sha)
  }
  return refs.has('master') ? refs : null
}

function worktrees() {
  const raw = git('worktree', 'list', '--porcelain', '-z')
  return parseWorktrees(raw)
}

function parseWorktrees(raw) {
  if (!raw?.endsWith('\0\0')) return null
  const trees = new Map()
  for (const record of raw.slice(0, -2).split('\0\0')) {
    const [path, head, branch, ...rest] = record.split('\0')
    if (!/^worktree .+$/s.test(path)) return null
    if (head === 'bare' && !branch) continue
    if (!head?.startsWith('HEAD ') || !validOid(head.slice(5))) return null
    if (!rest.every(s => /^(locked|prunable)( |$)/.test(s))) return null
    if (branch === 'detached') continue
    if (!branch?.startsWith('branch refs/heads/') || !validBranch(branch.slice(18))) return null
    if (trees.has(branch.slice(18))) return null
    trees.set(branch.slice(18), { path, sha: head.slice(5), prunable: rest.some(s => s.startsWith('prunable')) })
  }
  return trees
}

function repository(remote) {
  const match = remote.match(/^(?:https:\/\/(?:[^/]+@)?|ssh:\/\/git@|git@)([a-zA-Z0-9.-]+)[/:]([\w.-]+\/[\w.-]+)$/)
  if (!match) return null
  const project = match[2].replace(/\.git$/, '')
  if (project.split('/').some(part => !part || part === '.' || part === '..')) return null
  return match[1] + '/' + project
}

function pullRequests() {
  const remote = git('remote', 'get-url', 'origin')?.replace(/\n$/, '')
  if (!remote) return null
  const repo = repository(remote)
  if (!repo && !remote.startsWith('/')) return null
  const prs = parse(probe('gh', 'pr', 'list', '--repo', repo || remote, '--state', 'open', '--limit', '100',
    '--json', 'number,headRefName,headRefOid,statusCheckRollup,isCrossRepository'))
  if (!repo || !Array.isArray(prs) || prs.length >= 100) return null
  if (!prs.every(p => p && Number.isSafeInteger(p.number) && p.number > 0 && validOid(p.headRefOid)
    && validBranch(p.headRefName))) return null
  return prs
}

function check(c) {
  if (c?.__typename === 'StatusContext' && typeof c.context === 'string' && c.context) {
    if (c.state === 'SUCCESS') return 'passing'
    if (['ERROR', 'FAILURE'].includes(c.state)) return 'failing'
    if (['PENDING', 'EXPECTED'].includes(c.state)) return 'pending'
  }
  if (c?.__typename !== 'CheckRun' || typeof c.name !== 'string' || !c.name) return 'unknown'
  if (c.status === 'COMPLETED') {
    if (['SUCCESS', 'NEUTRAL', 'SKIPPED'].includes(c.conclusion)) return 'passing'
    if (['FAILURE', 'ACTION_REQUIRED', 'CANCELLED', 'TIMED_OUT', 'STALE', 'STARTUP_FAILURE'].includes(c.conclusion))
      return 'failing'
  }
  if (['QUEUED', 'IN_PROGRESS', 'PENDING', 'WAITING', 'REQUESTED'].includes(c.status)
      && (c.conclusion === null || c.conclusion === '')) return 'pending'
  return 'unknown'
}

function checks(pr, sha) {
  const rollup = pr.statusCheckRollup
  if (pr.isCrossRepository !== false || sha !== pr.headRefOid || !Array.isArray(rollup) || !rollup.length || rollup.length >= 100) return 'unknown'
  const results = rollup.map(check)
  return ['unknown', 'failing', 'pending', 'passing'].find(result => results.includes(result))
}

function matchesBranch(name, id) {
  return name.replace(/-p\d+$/, '') === 'agent/' + id
}

function branches(source, id) {
  return [...(source?.keys() || [])].filter(name => matchesBranch(name, id))
}

const validResource = (r) => /^[\w.:+-]+$/.test(r)
const listOf = (list, check) =>
  Array.isArray(list) && list.every((s) => typeof s === 'string' && check(s))
function readClaims(sha) {
  if (!sha) return new Map()
  const state = parse(git('show', sha + ':claims.json'))
  return registryClaims(state)
}

function registryClaims(state) {
  if (
    state?.version !== 1 ||
    !state.claims ||
    typeof state.claims !== 'object' ||
    Array.isArray(state.claims)
  )
    return null
  for (const [id, r] of Object.entries(state.claims)) {
    if (
      !/^(?!.*\.\.)[a-zA-Z0-9][a-zA-Z0-9_.-]*-\d{2,}$/.test(id) ||
      !r ||
      !['active', 'paused', 'handoff', 'released'].includes(r.state) ||
      !Number.isSafeInteger(r.heartbeat) ||
      !Number.isSafeInteger(r.started) ||
      !Number.isInteger(r.port) ||
      r.port < 1024 ||
      r.port > 65535 ||
      typeof r.session !== 'string' || !/^[a-f0-9]{64}$/.test(r.session) ||
      !listOf(r.paths, validPath) ||
      !listOf(r.resources, validResource) ||
      !listOf(r.heads, validOid) ||
      !r.heads.length ||
      ![r.owner, r.host, r.note, r.database].every((s) => typeof s === 'string') ||
      !/^factory_[a-f0-9]{16}$/.test(r.database)
    )
      return null
  }
  return new Map(Object.entries(state.claims))
}

function reservation(row, claim, names, refs) {
  if (!claim || closed(row)) return
  row.notes.push(claim.state)
  if (claim.state === 'released') return
  row.paths.push(...claim.paths)
  row.resources.push(...claim.resources)
  const matches = names.length === claim.heads.length && claim.heads.every((sha, i) =>
    refs.get('agent/' + row.id + (i ? '-p' + (i + 1) : '')) === sha)
  const age = Date.now() - claim.heartbeat
  if (!matches || (claim.state === 'active' && (age < 0 || age >= 30 * 60 * 1000)))
    row.notes.push('freshness unknown')
  else if (claim.state === 'active') row.notes.push('fresh')
  row.notes.push(claim.owner + '@' + claim.host, Math.max(0, Math.floor((Date.now() - claim.heartbeat) / 60000)) + 'm')
}

module.exports = { metadata, closed, advertisement, parseWorktrees, registryClaims, overlaps, validPath, validResource }

function queue() {
  const rows = tickets()
  const refs = origin()
  const claims = refs && readClaims(refs.get('factory-sessions'))
  for (const row of rows.values()) {
    row.current = refs && git('show', refs.get('master') + ':' + row.file) === fs.readFileSync(row.file, 'utf8')
  }
  const candidates = new Set(claims?.keys())
  for (const name of refs?.keys() || []) {
    const id = name.match(/^agent\/([a-zA-Z0-9][a-zA-Z0-9_.-]*-\d{2,})(?:-p\d+)?$/)?.[1]
    if (id) candidates.add(id)
  }
  for (const id of candidates) {
    const claim = claims?.get(id)
    if (!rows.has(id) && claim?.state !== 'released')
      rows.set(id, { id, paths: [], resources: [], deps: [], status: 'reservation' })
  }
  const trees = worktrees()
  const prs = pullRequests()
  for (const row of rows.values()) {
    row.blockers = []
    for (const id of row.deps) {
      const dep = rows.get(id)
      if (!dep || !dep.file) row.blockers.push(id + ' missing')
      else if (dep.status !== 'resolved') row.blockers.push(id + ' unresolved')
      else if (!dep.current) row.blockers.push(id + ' unknown')
    }
    const names = branches(refs, row.id)
    const claim = claims?.get(row.id)
    row.state = classify(row, claim ? claim.state !== 'released' : names.length && (claims || row.file))
    row.busy = !closed(row) && (row.state.startsWith('claimed') || row.state === 'waiting for human')
    row.notes = []
    if (!row.file) row.notes.push('ticket unknown')
    if (!row.paths.length || !row.paths.every(validPath)) row.notes.push('scope unknown')
    if (!row.resources.every(validResource)) row.notes.push('resources unknown')
    reservation(row, claim, names, refs)
    if (!claims) row.notes.push('ownership unknown')
    if (!refs) row.notes.push('origin unknown')
    if (!row.current)
      row.notes.push('master unknown')
    if (!trees) row.notes.push('worktrees unknown')
    for (const name of branches(trees, row.id)) {
      const tree = trees.get(name)
      row.notes.push(tree.path + (!tree.prunable && tree.sha === refs?.get(name) ? '' : ' head unknown'))
    }
    if (!prs) row.notes.push('PR checks unknown')
    for (const pr of prs || []) {
      if (matchesBranch(pr.headRefName, row.id))
        row.notes.push('PR #' + pr.number + ' checks ' + checks(pr, refs?.get(pr.headRefName)))
    }
  }
  for (const id of [...rows.keys()].sort()) {
    const row = rows.get(id)
    for (const other of rows.values()) {
      if (other === row || !(other.busy || other.state === 'ready')) continue
      if (row.resources.some(resource => validResource(resource) && other.resources.includes(resource)))
        row.notes.push('resource conflict ' + other.id)
      if (overlaps(row.paths, other.paths))
        row.notes.push('overlap ' + other.id)
    }
    console.log([id, row.state, ...row.blockers, ...row.notes].join(' '))
  }
  for (const warning of warnings) console.error('status: ' + warning)
}

if (require.main === module) queue()
