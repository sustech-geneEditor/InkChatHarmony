// Usage: node tests/run-offline.mjs (Node 24+, no package installation).
import { spawnSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { existsSync } from 'node:fs';
import { join } from 'node:path';
const cwd = fileURLToPath(new URL('../', import.meta.url));
const folder = process.env.INKCHAT_OFFICE_FIXTURES;
const device = folder && existsSync(join(folder, 'inkchat-fixtures.json')) ? ['tests/device-fixtures.test.mjs'] : [];
const suites = [
  ['check.mjs'],
  ['--test','--test-reporter=spec','tests/memory.test.mjs','tests/session.test.mjs','tests/proposals.test.mjs',
    'tests/connection.test.mjs','tests/search.test.mjs','tests/v2.test.mjs','tests/agent-memory.test.mjs','tests/formula.test.mjs','tests/tasks.test.mjs','tests/pet.test.mjs',
    'tests/rails.test.mjs','tests/squid.test.mjs','tests/files.test.mjs','tests/file-agent.test.mjs',
    'tests/document-jobs.test.mjs','tests/media.test.mjs','tests/redesign.test.mjs','tests/office.test.mjs',
    'tests/finance.test.mjs','tests/time-context.test.mjs', ...device],
  ['tests/experiment.mjs'],
  ['tests/validation.mjs'],
  ['tests/topics-experiment.mjs'],
  ['tests/recall-experiment.mjs']
];
for (const args of suites) {
  const result = spawnSync(process.execPath, ['--no-warnings', ...args], { cwd, stdio:'inherit', windowsHide:true });
  if (result.error) throw result.error;
  if (result.status !== 0) process.exit(result.status ?? 1);
}
console.log('PASS: offline memory, credential, tool, queue, background, attachment, reading and pet checks complete');
