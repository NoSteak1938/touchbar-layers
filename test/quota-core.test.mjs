import { test } from 'node:test';
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import {
  windowLabel, normalizeCodex, normalizeClaude, claudeUsageText, claudeSignedOut, claudeStatuslineToUsage, pollDue,
} from '../lib/quota-core.mjs';

test('Claude: text of /usage, with reset times that have no year', () => {
  const text = 'You are currently using your subscription\n\nCurrent session: 95% used · 3h 17m of 5h · resets Dec 17 at 5:10pm (Asia/Karachi)\nCurrent week (all models): 10% used · day 1 of 7 · resets Jan 2 at 12am (Asia/Karachi)\n\nLast 24h · 1609 requests\n  99%  Review sessions';
  const { windows } = normalizeClaude(claudeUsageText(text, Date.parse('2026-12-17T10:00:00Z')));
  assert.deepEqual(windows.map((w) => [w.label, w.remainingPercent]), [['5h', 5], ['7d', 90]]);
  assert.equal(Date.parse(windows[0].resetsAt), new Date(2026, 11, 17, 17, 10).getTime());
  assert.equal(Date.parse(windows[1].resetsAt), new Date(2027, 0, 2).getTime());
  assert.equal(claudeUsageText('Current session: 0% used').five_hour.resets_at, null);
  assert.deepEqual(claudeUsageText('Unknown command: /usage'), {});
});

test('Claude: text of /usage, with a year when the reset is in another year', () => {
  const text = 'Current session: 4% used · 4h 46m of 5h · resets Dec 27 at 11:30pm (Asia/Karachi)\nCurrent week (all models): 7% used · day 2 of 7 · resets Jan 2, 2027 at 7am (Asia/Karachi)\nCurrent week (Fable): 10% used · resets Jan 2, 2027 at 7am (Asia/Karachi)';
  const { windows } = normalizeClaude(claudeUsageText(text, Date.parse('2026-12-27T16:16:00Z')));
  assert.deepEqual(windows.map((w) => [w.label, w.remainingPercent]), [['5h', 96], ['7d', 93]]);
  assert.equal(Date.parse(windows[0].resetsAt), new Date(2026, 11, 27, 23, 30).getTime());
  assert.equal(Date.parse(windows[1].resetsAt), new Date(2027, 0, 2, 7).getTime());
});

test('Claude: an expired sign-in is told apart from an unreadable /usage', () => {
  // What `claude -p /usage` printed on 2026-12-27 while the Claude Code sign-in had expired.
  const signedOut = 'Estimated cost:        $0.0000\nTotal duration (API):  0s\nTotal duration (wall): 0s\nTotal code changes:    0 lines added, 0 lines removed\nUsage:                 0 input, 0 output, 0 cache read, 0 cache write\n';
  assert.equal(claudeSignedOut(signedOut), true);
  assert.deepEqual(normalizeClaude(claudeUsageText(signedOut)).windows, []);
  assert.equal(claudeSignedOut('Your login expired. Sign in again to continue.'), true);
  assert.equal(claudeSignedOut('', { loggedIn: false }), true);
  assert.equal(claudeSignedOut('Current session: 4% used · resets Dec 27 at 11:30pm (Asia/Karachi)'), false);
  assert.equal(claudeSignedOut('Something new that we cannot read', { loggedIn: true }), false);
});

test('window labels by duration', () => {
  assert.equal(windowLabel(300), '5h');
  assert.equal(windowLabel(10080), '7d');
  assert.equal(windowLabel(1440), '1d');
  assert.equal(windowLabel(120), '2h');
  assert.equal(windowLabel(null), '?');
});

test('Codex: real sample from this Mac (weekly window only)', () => {
  const sample = JSON.parse(readFileSync(new URL('../docs/samples/codex-app-server.sanitized.json', import.meta.url)));
  const { windows, plan } = normalizeCodex(sample);
  assert.equal(windows.length, 1);
  assert.equal(windows[0].label, '7d');
  assert.equal(windows[0].remainingPercent, 24);
  assert.equal(plan, 'plus');
  assert.match(windows[0].resetsAt, /^\d{4}-\d\d-\d\dT/);
});

test('Codex: windows are identified by duration, not position', () => {
  const r = normalizeCodex({ rateLimits: { limitId: 'codex', primary: { usedPercent: 90, windowDurationMins: 10080, resetsAt: 1 }, secondary: { usedPercent: 10, windowDurationMins: 300, resetsAt: 2 } } });
  assert.deepEqual(r.windows.map((w) => w.label), ['5h', '7d']);
  assert.equal(r.windows[0].remainingPercent, 90);
});

test('Codex: several buckets, rateLimitsByLimitId takes priority', () => {
  const r = normalizeCodex({
    rateLimits: { limitId: 'codex', primary: { usedPercent: 1, windowDurationMins: 300 } },
    rateLimitsByLimitId: {
      codex: { limitId: 'codex', primary: { usedPercent: 20, windowDurationMins: 300 } },
      spark: { limitId: 'spark', limitName: 'Spark', primary: { usedPercent: 50, windowDurationMins: 10080 } },
    },
  });
  assert.deepEqual(r.windows.map((w) => w.label), ['5h', 'Spark 7d']);
});

test('Codex: an empty or broken response gives no windows', () => {
  assert.deepEqual(normalizeCodex(null).windows, []);
  assert.deepEqual(normalizeCodex({ rateLimits: { primary: null, secondary: null } }).windows, []);
  assert.deepEqual(normalizeCodex({ rateLimits: { primary: { windowDurationMins: 300 } } }).windows, []);
});

test('Claude: classic shape with a model limit', () => {
  const r = normalizeClaude({
    five_hour: { utilization: 12.5, resets_at: '2026-12-08T18:00:00+00:00' },
    seven_day: { utilization: 40, resets_at: '2026-12-12T00:00:00Z' },
    seven_day_opus: { utilization: 70, resets_at: '2026-12-12T00:00:00Z' },
    seven_day_sonnet: null,
    extra_usage: { is_enabled: false },
  });
  assert.deepEqual(r.windows.map((w) => w.label), ['5h', '7d', 'Opus 7d']);
  assert.equal(r.windows[0].remainingPercent, 87.5);
  assert.equal(r.windows[0].resetsAt, '2026-12-08T18:00:00.000Z');
});

test('Claude: null utilization is skipped, not turned into 100%', () => {
  const r = normalizeClaude({ five_hour: { utilization: null, resets_at: null }, seven_day: { utilization: 5, resets_at: null } });
  assert.deepEqual(r.windows.map((w) => w.label), ['7d']);
});

test('Claude: shape with a limits array', () => {
  const r = normalizeClaude({ limits: [
    { kind: 'session', utilization: 30, resets_at: '2026-12-08T20:00:00Z' },
    { kind: 'weekly_scoped', utilization: 55, resets_at: '2026-12-10T00:00:00Z', scope: { model: { display_name: 'Fable' } } },
  ] });
  assert.deepEqual(r.windows.map((w) => w.label), ['5h', 'Fable 7d']);
});

test('statusline rate_limits → Claude windows with the amount left', () => {
  const u = claudeStatuslineToUsage({ five_hour: { used_percentage: 23.5, resets_at: 1738425600 }, seven_day: { used_percentage: 41.2, resets_at: 1738857600 } });
  assert.equal(u.five_hour.utilization, 23.5);
  assert.equal(u.five_hour.resets_at, '2025-02-01T16:00:00.000Z');
  const { windows } = normalizeClaude(u);
  assert.equal(windows.length, 2);
  assert.deepEqual(claudeStatuslineToUsage({}), {});
});

test('limits are asked for only when they may have changed', () => {
  const min = 60_000, at = Date.parse('2026-01-01T12:00:00Z');
  const p = (usedPercent, more = {}, resetsAt = '2026-01-01T15:00:00Z') => ({ claude: { windows: [{ usedPercent, resetsAt }], error: null, ...more } });
  const last = (before, after) => ({ at, before, after });
  const still = last(p(36), p(36));
  assert.equal(pollDue(null, at), true, 'first time');
  assert.equal(pollDue(still, at + 3 * min, at - min), false, 'nothing happened');
  assert.equal(pollDue(still, at + 20 * min), true, 'at most 20 minutes');
  assert.equal(pollDue(still, at + 3 * min, at + min), true, 'an assistant worked');
  assert.equal(pollDue(last(p(36), p(37)), at + 3 * min), true, 'numbers moving');
  assert.equal(pollDue(last(p(36), p(36, {}, '2026-01-01T12:02:00Z')), at + 3 * min), true, 'limit reset');
  assert.equal(pollDue(last(p(36), p(36, { error: 'no_answer' })), at + 3 * min), true, 'failed');
  assert.equal(pollDue(last(p(36), p(36, { error: 'codex_not_found' })), at + 3 * min), false, 'not installed');
});
