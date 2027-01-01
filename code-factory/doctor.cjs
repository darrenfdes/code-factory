const { spawnSync } = require('node:child_process');

function fail(message) {
  console.log('FAIL ' + message);
  process.exitCode = 1;
}

const fs = require('node:fs');
const agents = [
  {
    name: 'Claude Code', file: '.claude/settings.json',
    prefix: '"$CLAUDE_PROJECT_DIR"/', matcher: 'Bash|Read|Edit|Write|MultiEdit|NotebookEdit|Grep|Glob',
    trust: 'accept the folder trust prompt',
  },
  {
    name: 'Codex', file: '.codex/hooks.json',
    prefix: '"$(git rev-parse --show-toplevel)"/', matcher: '*',
    trust: 'trust the project, then open /hooks and approve all three factory hooks after installation or changes',
  },
  {
    name: 'Cursor', file: '.cursor/hooks.json', prefix: '', adapter: 'cursor',
    events: ['preToolUse', 'stop', 'sessionStart'], trust: 'trust the workspace',
  },
  {
    name: 'Gemini CLI', file: '.gemini/settings.json',
    prefix: '"$GEMINI_PROJECT_DIR"/', adapter: 'gemini', matcher: '.*',
    events: ['BeforeTool', 'AfterAgent', 'SessionStart'], trust: 'trust the folder',
  },
];

const scripts = ['guard.sh', 'verify-on-stop.sh', 'session-context.sh'];
const actions = ['guard', 'verify', 'context'];

function checkAgent({ name, file, prefix, adapter, matcher, events = ['PreToolUse', 'Stop', 'SessionStart'], trust }) {
  // A dangling directory symlink also appears absent to existsSync.
  if (!fs.existsSync(file.split('/')[0])) return console.log(`SKIP ${name}: agent not installed`);
  console.log(`MANUAL ${name}: ${trust}`);
  let config;
  try {
    config = JSON.parse(fs.readFileSync(file, 'utf8'));
  } catch (error) {
    return fail(`${name}: restore ${file} (${error.message})`);
  }
  events.forEach((event, index) => {
    const script = 'code-factory/hooks/' + scripts[index];
    const command = prefix + (adapter ? `code-factory/hooks/adapt.sh ${adapter} ${actions[index]}` : script);
    const entries = config?.hooks?.[event];
    const registered = Array.isArray(entries) && entries.some(entry => {
      if (adapter === 'cursor') return entry?.command === command && (index !== 0 || entry.matcher === undefined);
      if (index === 0 && entry?.matcher !== matcher) {
        if (name !== 'Claude Code' || typeof entry?.matcher !== 'string' ||
            entry.matcher.split('|').sort().join('|') !== matcher.split('|').sort().join('|')) return false;
      }
      return Array.isArray(entry?.hooks) && entry.hooks.some(hook =>
        hook?.type === 'command' && hook.command === command);
    });
    if (!registered) {
      let fix = `${name} ${event}: restore ${command} in ${file}`;
      if (index === 0) {
        fix += adapter === 'cursor' ? ' without a matcher' : ' with matcher ' + matcher;
      }
      return fail(fix);
    }
    console.log(`PASS ${name} ${event}`);
  });
}

agents.forEach(checkAgent);

for (const script of [...scripts, 'adapt.sh']) {
  const target = 'code-factory/hooks/' + script;
  try {
    if (!fs.statSync(target).isFile()) {
      fail(`Restore ${target} as a regular file.`);
      continue;
    }
    fs.accessSync(target, fs.constants.X_OK);
    console.log('PASS ' + target);
  } catch (error) {
    fail(`Restore ${target} and run chmod +x ${target} (${error.message})`);
  }
}

function verify() {
  let pkg;
  try {
    pkg = JSON.parse(fs.readFileSync('package.json', 'utf8'));
  } catch (error) {
    return fail(`Restore valid package.json (${error.message})`);
  }
  if (!pkg || typeof pkg !== 'object' || Array.isArray(pkg)) {
    return fail('Use a JSON object in package.json.');
  }
  if (typeof pkg.scripts?.verify !== 'string' || !pkg.scripts.verify.trim()) {
    return fail('Set package.json scripts.verify to a nonblank command.');
  }
  if (!process.argv[2]) return console.log("SKIP verify requires npm");
  const result = spawnSync(process.argv[2], ['run', 'verify'], { stdio: 'inherit' });
  if (result.status !== 0) {
    return fail(`npm run verify failed (${result.error || result.signal || result.status}). Resolve the errors above.`);
  }
  console.log('PASS npm run verify');
}

verify();
