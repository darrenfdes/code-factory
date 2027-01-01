const assert = require('node:assert/strict');
const test = require('node:test');

test('summary counts failure costs and distinguishes missing measurements from zero', () => {
    const { summarize } = require('../replay.cjs');
    const failure = { outcome: 'fail', cost: 7, elapsedMs: 12, ciRounds: 0 };
    assert.equal(summarize([failure]).costPerPass, null);
    assert.equal(summarize([]).acceptanceRate, null);
    assert.deepEqual(summarize([failure, { outcome: 'pass', elapsedMs: 8, humanEdits: 1, ciRounds: 2, cost: 0 }]), {
        attempts: 2, passes: 1, acceptanceRate: 0.5, cost: 7, costPerPass: 7,
        elapsedMs: 20, humanEdits: null, ciRounds: 2,
    });
    assert.equal(summarize([{ outcome: 'pass' }]).cost, null);
});

const fs = require('node:fs');
const path = require('node:path');
const { execFileSync, spawnSync } = require('node:child_process');
const cli = path.resolve(__dirname, '../../factory');
const image = process.env.REPLAY_TEST_IMAGE;

function fixture(t) {
    assert.ok(image, 'Set REPLAY_TEST_IMAGE to a cached shell image');
    const dir = fs.mkdtempSync('/tmp/replay-test-');
    t.after(() => fs.rmSync(dir, { recursive: true, force: true }));
    const cwd = path.join(dir, 'repo');
    fs.mkdirSync(cwd);
    const git = (...args) => execFileSync('git', ['-c', 'user.name=Replay', '-c', 'user.email=test@example.invalid',
        '-c', 'commit.gpgsign=false', '-c', 'core.hooksPath=/dev/null', ...args], { cwd, encoding: 'utf8' }).trim();
    git('init', '-q');
    for (const name of ['.scratch', 'scenarios']) {
        fs.mkdirSync(path.join(cwd, name));
        fs.writeFileSync(path.join(cwd, name, 'hidden'), 'sentinel');
    }
    fs.symlinkSync('/grader.sh', cwd + '/link');
    fs.writeFileSync(cwd + '/base', 'original', { mode: 0o755 });
    fs.writeFileSync(cwd + '/.gitattributes', 'base export-ignore\n');
    git('add', '-f', '.');
    git('commit', '-qm', 'before');
    const revision = git('rev-parse', 'HEAD');
    fs.writeFileSync(cwd + '/answer', 'later');
    git('add', 'answer');
    git('commit', '-qm', 'after');
    fs.writeFileSync(dir + '/grade', 'echo grading; test "$(cat submitted)" = first && test "$(cat base)" = original\n# sentinel');
    const tickets = ['first', 'second'].map(id => ({ id, revision, brief: id, grader: 'grade' }));
    const manifest = {
        model: 'stub', workflow: 'offline', image, tickets, timeoutMs: 5000,
        argv: ['/bin/sh', '-ec', `
            for item in answer .scratch scenarios .git submitted /grader.sh grade; do test ! -e "$item"; done
            test ! -L link
            test -x base
            test "$1" = '$(false) *'
            test -z "$REPLAY_SECRET"
            if grep -rq sentinel .; then exit 9; fi
            echo running
            cat > submitted
        `, 'stub', '$(false) *'],
    };
    function run(options = {}, ...flags) {
        fs.writeFileSync(dir + '/input', JSON.stringify(manifest));
        return spawnSync(cli, ['replay', '../input', ...flags], {
            cwd, encoding: 'utf8', env: { ...process.env, REPLAY_SECRET: 'private' }, ...options,
        });
    }
    return { manifest, run, dir, git };
}

test('offline replay repeats isolated snapshots and independent grades', t => {
    const { run, manifest, dir } = fixture(t);
    fs.mkdirSync(dir + '/client');
    fs.writeFileSync(dir + '/client/config.json', JSON.stringify({
        proxies: { default: { httpProxy: 'http://private:secret@example.invalid' } },
    }));
    manifest.argv[2] = 'test -z "$HTTP_PROXY$http_proxy"; ' + manifest.argv[2];
    for (let i = 0; i < 2; i++) {
        const result = run({ env: { ...process.env, DOCKER_CONFIG: dir + "/client", REPLAY_SECRET: "private" } });
        assert.equal(result.status, 0, result.stderr + result.stdout);
        const { attempts, summary } = JSON.parse(result.stdout);
        assert.deepEqual(attempts.map(({ elapsedMs, ...record }) => record), manifest.tickets.map(({ id, revision }, index) => ({
            id, revision, model: 'stub', workflow: 'offline', outcome: index ? 'fail' : 'pass',
            cost: null, humanEdits: null, ciRounds: null,
        })));
        assert.deepEqual({ ...summary, elapsedMs: 0 }, {
            attempts: 2, passes: 1, acceptanceRate: 0.5, cost: null, costPerPass: null,
            humanEdits: null, ciRounds: null, elapsedMs: 0,
        });
        assert.ok(summary.elapsedMs > 0);
    }
});

function inspectDocker(dir) {
    fs.writeFileSync(dir + '/docker', '#!/bin/sh\necho "$@" >> ../calls\nexit 0\n', { mode: 0o755 });
    return { env: { ...process.env, PATH: dir + ':' + process.env.PATH } };
}

test('the entire manifest must be valid before invoking Docker', t => {
    const { manifest, run, dir, git } = fixture(t);
    const options = inspectDocker(dir);
    fs.symlinkSync(dir + '/repo/base', dir + '/inside');
    fs.writeFileSync(dir + '/grade,readonly', 'exit 0');
    const original = manifest.tickets[1];
    for (const patch of [
        { revision: 'HEAD' }, { revision: git('rev-parse', 'HEAD:base') }, { revision: '0'.repeat(40) },
        ...(fs.existsSync(dir + '/REPO/base') ? [{ grader: 'REPO/base' }] : []),
        { grader: 'repo/base' }, { grader: 'inside' }, { grader: 'repo' }, { grader: 'grade,readonly' },
        { id: 'first' }, { brief: ' ' }, { cost: -1 }, { humanEdits: 0.1 }, { ciRounds: null },
    ]) {
        manifest.tickets[1] = { ...original, ...patch };
        const result = run(options);
        assert.notEqual(result.status, 0, JSON.stringify(patch));
        assert.match(result.stderr, /manifest/i);
    }
    manifest.tickets[1] = original;
    for (const patch of [{ image: '--privileged' }, { timeoutMs: 0 }, { argv: ['sh', null] }, { model: '' }, { workflow: 0 }, { tickets: [] }]) {
        const saved = { ...manifest };
        Object.assign(manifest, patch);
        assert.notEqual(run(options).status, 0, JSON.stringify(patch));
        Object.assign(manifest, saved);
    }
    assert.equal(fs.existsSync(dir + '/calls'), false);
});

test('only explicit live execution enables agent networking, grading stays offline', t => {
    const { run, dir, manifest } = fixture(t);
    manifest.tickets.pop();
    const options = inspectDocker(dir);
    assert.notEqual(run(options, '--lve').status, 0);
    for (const flags of [[], ['--live']]) {
        const result = run(options, ...flags);
        assert.equal(result.status, 0, result.stderr);
    }
    const calls = fs.readFileSync(dir + '/calls', 'utf8').trim().split('\n');
    assert.deepEqual(calls.filter(line => line.startsWith('run ')).map(line => {
        assert.match(line, /--pull=never/);
        return line.match(/--network (\w+)/)[1];
    }), ['none', 'none', 'bridge', 'none']);
});

test('deadlines and errors identify the phase and release containers and workspaces', t => {
    const { manifest, run, dir } = fixture(t);
    manifest.tickets.pop();
    manifest.timeoutMs = 1500;
    const docker = execFileSync('which', ['docker'], { encoding: 'utf8' }).trim();
    fs.writeFileSync(dir + '/docker', `#!/bin/sh
if [ "$1" = run ]; then
    for arg; do
        case "$arg" in factory-replay-*) echo "$arg" >> ../names ;; esac
    done
fi
exec "$REAL_DOCKER" "$@"
`, { mode: 0o755 });
    const workspaces = () => fs.readdirSync(dir).filter(name => name.startsWith('factory-replay-'));

    for (const [agent, grader, phase, outcome] of [
        ['true', 'exit 0', undefined, 'pass'],
        ['sleep 10', 'exit 0', 'agent', 'timeout'],
        ['true', 'sleep 10', 'grader', 'timeout'],
        ['exit 1', 'exit 0', 'agent', 'error'],
        ['true', 'exit 2', 'grader', 'error'],
        ['echo diagnostic >&2; exit 8', 'exit 0', 'agent', 'error'],
    ]) {
        manifest.argv = ['/bin/sh', '-c', agent];
        fs.writeFileSync(dir + '/grade', grader);
        const result = run({ env: { ...process.env, TMPDIR: dir, REAL_DOCKER: docker, PATH: dir + ":" + process.env.PATH } });
        assert.equal(result.status, outcome === 'error' ? 1 : 0, result.stderr + result.stdout);
        const [record] = JSON.parse(result.stdout).attempts;
        assert.equal(record.phase, phase);
        assert.equal(record.outcome, outcome);
        if (phase) assert.ok(record.diagnostic);
        const names = fs.readFileSync(dir + '/names', 'utf8').trim().split('\n');
        for (const name of names) {
            assert.equal(execFileSync('docker', ['ps', '-aq', '--filter', 'name=^/' + name + '$']).length, 0);
        }
        fs.unlinkSync(dir + '/names');
        assert.deepEqual(workspaces(), []);
    }
});

test('a cleanup failure is reported alongside the original error', t => {
    const { manifest, run, dir } = fixture(t);
    manifest.tickets.pop();
    const options = inspectDocker(dir);
    fs.writeFileSync(dir + '/docker', '#!/bin/sh\nif [ "$1" = run ]; then head -c 1200000 /dev/zero >&2; echo detail >&2; exit 7; fi\nexit 3\n');
    const result = run(options);
    assert.equal(result.status, 1);
    const [record] = JSON.parse(result.stdout).attempts;
    assert.match(record.diagnostic, /7.*detail.*cleanup/is);
});

test('deadline before container creation stays a timeout', t => {
    const { manifest, run, dir } = fixture(t);
    manifest.tickets.pop();
    manifest.timeoutMs = 30;
    const options = inspectDocker(dir);
    fs.writeFileSync(dir + '/docker', '#!/bin/sh\nif [ "$1" = run ]; then exec sleep 5; fi\necho "Error: No such container: $4" >&2; exit 1\n');
    const result = run(options);
    assert.equal(result.status, 0, result.stdout);
    assert.equal(JSON.parse(result.stdout).attempts[0].outcome, 'timeout');
});

test('a stalled blob export reports the revision and operation', t => {
    const { manifest, run, dir } = fixture(t);
    manifest.tickets.pop();
    const options = inspectDocker(dir);
    options.env.REAL_GIT = execFileSync('which', ['git'], { encoding: 'utf8' }).trim();
    fs.writeFileSync(dir + '/git', '#!/bin/sh\ncase "$*" in *"cat-file blob"*) exec sleep 12;; esac\nexec "$REAL_GIT" "$@"\n', { mode: 0o755 });
    const result = run(options);
    assert.equal(result.status, 1);
    const [record] = JSON.parse(result.stdout).attempts;
    assert.match(record.diagnostic, /cat-file.*blob/);
    assert.ok(record.diagnostic.includes(record.revision));
    assert.equal(fs.existsSync(dir + '/calls'), false);
});
