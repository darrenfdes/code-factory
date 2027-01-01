function summarize(records) {
    const attempts = records.length;
    const passes = records.filter(r => r.outcome === 'pass').length;
    function total(key) {
        if (!attempts || records.some(r => r[key] == null)) return null;
        return records.reduce((sum, r) => sum + r[key], 0);
    }
    const cost = total('cost');
    return {
        attempts, passes, acceptanceRate: attempts ? passes / attempts : null,
        humanEdits: total('humanEdits'), ciRounds: total('ciRounds'),
        elapsedMs: total('elapsedMs'), cost,
        costPerPass: passes && cost !== null ? cost / passes : null,
    };
}

module.exports = { summarize };

const fs = require('node:fs');
const path = require('node:path');
const os = require('node:os');
const { randomUUID } = require('node:crypto');
const { execFileSync, spawnSync } = require('node:child_process');

function git(...args) {
    return runGit(args, 'pipe');
}

function runGit(args, output) {
    try {
        return execFileSync('git', ['--no-replace-objects', ...args], {
            timeout: 5000, killSignal: 'SIGKILL',
            env: { ...process.env, GIT_NO_LAZY_FETCH: '1' },
            stdio: ['ignore', output, 'pipe'], maxBuffer: 128 * 1024 * 1024,
        });
    } catch (error) {
        throw Error('git ' + args.join(' ') + ': ' + (error.code || error.stderr?.toString().trim() || error.message));
    }
}

function snapshot(revision, work) {
    const entries = new TextDecoder('utf-8', { fatal: true }).decode(git('ls-tree', '--full-tree', '-rz', revision)).split('\0');
    for (const entry of entries) {
        const match = /^(100644|100755) blob ([a-f0-9]+)\t(.+)$/s.exec(entry);
        if (!match) continue;
        const [, mode, oid, name] = match;
        const parts = name.split('/');
        if (parts.some(part => ['.git', '.scratch', 'scenarios'].includes(part.toLowerCase()))) continue;
        if (parts.some(part => !part || part === '.' || part === '..')) throw Error('Invalid tree path');
        const file = path.join(work, name);
        fs.mkdirSync(path.dirname(file), { recursive: true });
        const fd = fs.openSync(file, 'wx', parseInt(mode, 8));
        try {
            runGit(['cat-file', 'blob', oid], fd);
        } finally {
            fs.closeSync(fd);
        }
    }
}

function phase(work, manifest, ticket, live, grading) {
    const { image, argv, timeoutMs } = manifest;
    const name = 'factory-replay-' + randomUUID();
    const args = ['run', '--pull=never', '--name', name, '--workdir', '/work',
        '--network', live && !grading ? 'bridge' : 'none',
        '--mount', 'type=bind,src=' + work + ',dst=/work' + (grading ? ',readonly' : '')];
    // Docker adds proxy URLs from client configuration even without explicit env flags.
    for (const key of ['HTTP_PROXY', 'HTTPS_PROXY', 'NO_PROXY', 'FTP_PROXY', 'ALL_PROXY']) {
        args.push('--env', key + '=', '--env', key.toLowerCase() + '=');
    }
    if (grading) {
        args.push('--mount', 'type=bind,src=' + ticket.grader + ',dst=/grader.sh,readonly',
            '--entrypoint', '/bin/sh', image, '/grader.sh');
    } else {
        args.push('-i', '--entrypoint', argv[0], image, ...argv.slice(1));
    }
    const options = {
        timeout: timeoutMs, killSignal: 'SIGKILL', stdio: ['pipe', 'ignore', 'ignore'],
        input: grading ? '' : ticket.brief,
    };
    const logs = fs.mkdtempSync(path.join(os.tmpdir(), 'replay-log-'));
    let result;
    let fd;
    try {
        fd = fs.openSync(path.join(logs, 'stderr'), 'wx+');
        options.stdio[2] = fd;
        result = spawnSync('docker', args, options);
    } finally {
        const cleanup = spawnSync('docker', ['rm', '-f', '-v', name], {
            timeout: 5000, encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'],
        });
        try {
            const absent = result?.error?.code === 'ETIMEDOUT' && !cleanup.error &&
                /^Error(?: response from daemon)?: No such container: /.test(cleanup.stderr.trim()) &&
                cleanup.stderr.trim().endsWith(name);
            const failed = !absent && (cleanup.error || cleanup.status !== 0 || cleanup.stderr.trim());
            if (failed || result?.error || result?.status !== 0 && !(grading && result?.status === 1)) {
                const tail = Buffer.alloc(1024);
                const size = fs.fstatSync(fd).size;
                const count = fs.readSync(fd, tail, 0, tail.length, Math.max(0, size - tail.length));
                const reason = result?.error?.message ?? 'Docker exited ' + result?.status;
                result.diagnostic = reason + ': ' + tail.toString('utf8', 0, count).trim();
                if (failed) {
                    const detail = cleanup.error?.message || cleanup.stderr.trim() || 'exit ' + cleanup.status;
                    throw Error(result.diagnostic + ', cleanup failed: ' + detail);
                }
            }
        } finally {
            if (fd !== undefined) fs.closeSync(fd);
            fs.rmSync(logs, { recursive: true, force: true });
        }
    }
    if (result.error?.code === 'ETIMEDOUT') return 'timeout';
    if (result.error) throw result.error;
    if (result.status === 0) return 'pass';
    if (grading && result.status === 1) return 'fail';
    throw Error(result.diagnostic);
}

function attempt(manifest, ticket, live) {
    const { id, revision, humanEdits = null, ciRounds = null, cost = null } = ticket;
    const record = { id, revision, model: manifest.model, workflow: manifest.workflow, humanEdits, ciRounds, cost };
    const start = performance.now();
    let work;
    let stage = 'export';
    try {
        work = fs.mkdtempSync(path.join(os.tmpdir(), 'factory-replay-'));
        check(!/[,"\r\n]/.test(work), 'temporary bind path');
        snapshot(revision, work);
        stage = 'agent';
        record.outcome = phase(work, manifest, ticket, live, false);
        if (record.outcome === 'pass') {
            stage = 'grader';
            record.outcome = phase(work, manifest, ticket, live, true);
        }
        if (record.outcome === 'timeout') {
            record.phase = stage;
            record.diagnostic = 'Exceeded ' + manifest.timeoutMs + ' ms';
        }
    } catch (error) {
        record.outcome = 'error';
        record.phase = stage;
        record.diagnostic = stage === 'export' ? revision + ': ' + error.message : error.message;
    } finally {
        try {
            if (work) fs.rmSync(work, { recursive: true, force: true });
        } catch (error) {
            record.outcome = 'error';
            record.phase ??= 'cleanup';
            record.diagnostic = [record.diagnostic, 'Workspace cleanup failed: ' + error.message].filter(Boolean).join(', ');
        }
        record.elapsedMs = Math.round(performance.now() - start);
    }
    return record;
}

function check(valid, field) {
    if (!valid) throw Error('Invalid ' + field);
}

function nonblank(value) {
    return typeof value === 'string' && value.trim() && !value.includes('\0');
}

function readManifest(file) {
    const manifest = JSON.parse(fs.readFileSync(file, 'utf8'));
    const { model, workflow, image, argv, timeoutMs, tickets } = manifest;
    check(nonblank(model), 'model');
    check(nonblank(workflow), 'workflow');
    check(nonblank(image) && /^[a-zA-Z0-9][\w./:@-]*$/.test(image), 'image');
    check(Array.isArray(argv) && nonblank(argv[0]) &&
        argv.every(arg => typeof arg === 'string' && !arg.includes('\0')), 'argv');
    check(Number.isSafeInteger(timeoutMs) && timeoutMs > 0, 'timeoutMs');
    check(Array.isArray(tickets) && tickets.length, 'tickets');
    const root = fs.realpathSync.native(git('rev-parse', '--show-toplevel').toString().replace(/\n$/, ''));
    const hashLength = git('rev-parse', '--show-object-format').toString().trim() === 'sha256' ? 64 : 40;
    const ids = new Set();
    for (const ticket of tickets) {
        const { id, revision, brief, grader } = ticket;
        check(nonblank(id) && !ids.has(id), 'ticket id');
        ids.add(id);
        check(nonblank(brief), id + ' brief');
        check(nonblank(revision) && revision.length === hashLength && /^[a-f\d]+$/i.test(revision) &&
            git('cat-file', '-t', revision).toString().trim() === 'commit', id + ' revision');
        for (const field of ['humanEdits', 'ciRounds']) {
            if (field in ticket) check(Number.isSafeInteger(ticket[field]) && ticket[field] >= 0, id + ' ' + field);
        }
        if ('cost' in ticket) check(Number.isFinite(ticket.cost) && ticket.cost >= 0, id + ' cost');
        check(nonblank(grader), id + ' grader');
        const source = fs.realpathSync.native(path.resolve(path.dirname(file), grader));
        check(!source.startsWith(root + path.sep) && !/[,"\r\n]/.test(source) && fs.statSync(source).isFile(),
            id + ' external grader');
        fs.accessSync(source, fs.constants.R_OK);
        ticket.grader = source;
    }
    return manifest;
}

if (require.main === module) {
    try {
        const [, , file, flag, ...extra] = process.argv;
        check(file && (!flag || flag === '--live') && !extra.length, 'arguments');
        const manifest = readManifest(file);
        const attempts = manifest.tickets.map(ticket => attempt(manifest, ticket, flag === '--live'));
        console.log(JSON.stringify({ attempts, summary: summarize(attempts) }));
        if (attempts.some(r => r.outcome === 'error')) process.exitCode = 1;
    } catch (error) {
        console.error('Replay manifest: ' + error.message);
        process.exitCode = 1;
    }
}
