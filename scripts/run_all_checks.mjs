import { spawnSync } from 'node:child_process';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..');
let failures = 0;

function run(label, command, args) {
  console.log(`\n▶ ${label}`);
  const result = spawnSync(command, args, { cwd: root, stdio: 'inherit', shell: false });
  if (result.status !== 0) {
    console.error(`✗ ${label} FAILED`);
    failures++;
  }
}

run('Shared spec parity', process.execPath, ['scripts/check_shared_spec.mjs']);

const testFiles = (await import('node:fs'))
  .readdirSync(resolve(root, 'server/test'))
  .filter((f) => f.endsWith('.test.js'))
  .map((f) => `server/test/${f}`);
run('Server core & HTTP tests', process.execPath, ['--test', ...testFiles]);

const pythonCandidates = [
  'C:\\Users\\kadup\\AppData\\Local\\Python\\bin\\python.exe',
  'python',
  'python3',
];
const python = pythonCandidates.find((candidate) =>
  spawnSync(candidate, ['--version'], { stdio: 'ignore' }).status === 0,
);
if (python) {
  run('Dart static sanity', python, ['scripts/validate_dart.py']);
} else {
  console.log('! Python not available — skipped Dart static sanity');
}

console.log(failures === 0
  ? '\n✓ All available Phase 1 checks passed. (flutter analyze/test require the Flutter SDK.)'
  : `\n✗ ${failures} check group(s) failed.`);
process.exitCode = failures === 0 ? 0 : 1;
