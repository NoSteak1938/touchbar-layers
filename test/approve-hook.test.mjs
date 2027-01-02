import { test } from 'node:test';
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdtempSync, readFileSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { callKey, contextLimit, usedTokens } from '../scripts/approve-hook.mjs';

test('a request and its result share the key, another command does not', () => {
  const ask = { tool_name: 'Bash', tool_input: { command: 'ls', description: 'needs access' } };
  assert.equal(callKey(ask), callKey({ tool_name: 'Bash', tool_input: { command: 'ls' } }));
  assert.notEqual(callKey(ask), callKey({ tool_name: 'Bash', tool_input: { command: 'pwd' } }));
});

test('context: last main request, reset by a compaction', () => {
  const a = (n, extra) => JSON.stringify({ type: 'assistant', message: { usage: { input_tokens: 1, cache_read_input_tokens: n } }, ...extra });
  assert.equal(usedTokens([a(10), a(99), a(500, { isSidechain: true }), 'cut {']), 100);
  assert.equal(usedTokens([a(10), JSON.stringify({ subtype: 'compact_boundary' })]), 0);
  assert.equal(usedTokens(['']), null);
});

test('context limit: 400K on 1M models unless the user set another', () => {
  assert.equal(contextLimit(1_000_000, 'm', {}), 400_000);
  assert.equal(contextLimit(200_000, 'm', {}), 200_000);
  assert.equal(contextLimit(1_000_000, 'm[1m]', { autoCompactWindow: 300_000, modelSettings: { m: { autoCompactWindow: 500_000 } } }), 500_000);
  assert.equal(contextLimit(1_000_000, 'm', { autoCompactEnabled: false }), 1_000_000);
  assert.equal(contextLimit(1_000_000, 'm', {}, { CLAUDE_CODE_AUTO_COMPACT_WINDOW: '250k' }), 250_000);
});

test('on then off leaves the other hooks as they were', () => {
  const dir = mkdtempSync(join(tmpdir(), 'tbl-'));
  const before = { model: 'x', hooks: { Stop: [{ hooks: [{ type: 'command', command: 'mine' }] }] } };
  const env = { ...process.env, HOME: dir, SIDEKICK_SETTINGS: join(dir, 's.json'), SIDEKICK_CODEX_HOOKS: join(dir, 'h.json') };
  for (const f of ['s.json', 'h.json']) writeFileSync(join(dir, f), JSON.stringify(before));
  const run = (mode) => execFileSync(process.execPath, ['scripts/approvals.mjs', mode], { env });
  const read = (f) => JSON.parse(readFileSync(join(dir, f), 'utf8'));
  run('on'); run('on');
  assert.equal(read('s.json').hooks.Stop.length, 2);
  assert.ok(read('h.json').hooks.PermissionRequest[0].hooks[0].command.endsWith(' codex'));
  assert.equal(read('h.json').hooks.StopFailure, undefined);
  run('off');
  assert.deepEqual(read('s.json'), before);
  assert.deepEqual(read('h.json'), before);
});
