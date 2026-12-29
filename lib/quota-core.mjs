// Pure functions: window normalization, and when to ask for the limits again.
// No I/O, so node --test can cover them.

// Window labels by duration (minutes). A window is identified by its duration, not its position.
export function windowLabel(minutes) {
  if (minutes == null || !Number.isFinite(minutes)) return '?';
  if (minutes === 300) return '5h';
  if (minutes === 10080) return '7d';
  if (minutes % 1440 === 0) return `${minutes / 1440}d`;
  if (minutes % 60 === 0) return `${minutes / 60}h`;
  return `${minutes}m`;
}

const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const clampPct = (x) => Math.max(0, Math.min(100, x));

function makeWindow({ id, label, minutes, usedPercent, resetsAt, scope = null }) {
  if (usedPercent == null || !Number.isFinite(Number(usedPercent))) return null;
  const used = clampPct(Number(usedPercent));
  return {
    id,
    label: label ?? windowLabel(minutes),
    minutes: minutes ?? null,
    scope,
    usedPercent: used,
    remainingPercent: Math.round((100 - used) * 10) / 10,
    resetsAt: resetsAt ?? null, // ISO 8601 or null
  };
}

const unixToIso = (s) => (s == null || !Number.isFinite(Number(s)) ? null : new Date(Number(s) * 1000).toISOString());
const isoOrNull = (s) => {
  if (!s) return null;
  const t = Date.parse(s);
  return Number.isNaN(t) ? null : new Date(t).toISOString();
};

// ---- Codex: account/rateLimits/read response from codex app-server ----
export function normalizeCodex(resp) {
  if (!resp || typeof resp !== 'object') return { windows: [], plan: null };
  const buckets = resp.rateLimitsByLimitId && Object.keys(resp.rateLimitsByLimitId).length
    ? Object.entries(resp.rateLimitsByLimitId)
    : resp.rateLimits ? [[resp.rateLimits.limitId ?? 'codex', resp.rateLimits]] : [];
  const windows = [];
  let plan = null;
  for (const [limitId, b] of buckets) {
    if (!b) continue;
    plan ??= b.planType ?? null;
    const scope = limitId && limitId !== 'codex' ? (b.limitName || limitId) : null;
    for (const slot of ['primary', 'secondary']) {
      const w = b[slot];
      if (!w) continue;
      const minutes = w.windowDurationMins ?? null;
      const base = windowLabel(minutes);
      const win = makeWindow({
        id: `${limitId}:${minutes ?? slot}`,
        label: scope ? `${scope} ${base}` : base,
        minutes,
        usedPercent: w.usedPercent,
        resetsAt: unixToIso(w.resetsAt),
        scope,
      });
      if (win) windows.push(win);
    }
  }
  return { windows: sortWindows(dedupe(windows)), plan };
}

// ---- Claude: GET /api/oauth/usage response ----
// Known shapes: { five_hour: {utilization, resets_at}, seven_day: {...}, seven_day_opus: {...}, ... }
// and possibly { limits: [{ kind, utilization, resets_at, scope: { model: { display_name } } }] }.
const CLAUDE_KEY_MINUTES = { five_hour: 300, seven_day: 10080 };

// rate_limits from the Claude Code status line: used_percentage 0..100, resets_at in Unix seconds.
export function claudeStatuslineToUsage(rl) {
  const out = {};
  for (const key of ['five_hour', 'seven_day']) {
    const w = rl?.[key];
    if (!w || typeof w.used_percentage !== 'number') continue;
    out[key] = {
      utilization: w.used_percentage,
      resets_at: typeof w.resets_at === 'number' ? new Date(w.resets_at * 1000).toISOString() : null,
    };
  }
  return out;
}

// Text of `claude -p /usage`: "Current session: 95% used · … · resets Dec 17 at 5:10pm (Asia/Karachi)",
// or "resets Jan 2, 2027 at 7am (Asia/Karachi)" when the reset is in another year.
// The times are in this Mac's time zone and have no year. Returns the same form as claudeStatuslineToUsage.
export function claudeUsageText(text, now = Date.now()) {
  const out = {};
  for (const [key, title] of [['five_hour', 'Current session'], ['seven_day', 'Current week (all models)']]) {
    const line = String(text).split('\n').find((l) => l.startsWith(`${title}:`));
    const used = line?.match(/(\d+(?:\.\d+)?)% used/);
    if (!used) continue;
    let resets_at = null;
    // The year is shown only when the reset falls in another year: "resets Jan 2, 2027 at 7am".
    const r = line.match(/resets ([A-Z][a-z]{2}) (\d{1,2})(?:, (\d{4}))? at (\d{1,2})(?::(\d{2}))?(am|pm)/);
    const month = r ? MONTHS.indexOf(r[1]) : -1;
    if (month >= 0) {
      const year = r[3] ? Number(r[3]) : new Date(now).getFullYear();
      const at = new Date(year, month, Number(r[2]), (Number(r[4]) % 12) + (r[6] === 'pm' ? 12 : 0), Number(r[5] ?? 0));
      if (!r[3] && at.getTime() < now - 86400_000) at.setFullYear(at.getFullYear() + 1);
      resets_at = at.toISOString();
    }
    out[key] = { utilization: Number(used[1]), resets_at };
  }
  return out;
}

// Signed out of Claude Code: `claude -p /usage` then prints only this session's cost summary
// ("Estimated cost: … Total duration … Usage: 0 input, 0 output…") instead of the limits,
// or asks to log in. `authStatus` is the parsed JSON of `claude auth status`, if we have it.
export function claudeSignedOut(text, authStatus = null) {
  if (authStatus && authStatus.loggedIn === false) return true;
  const t = String(text ?? '');
  if (/^Current session:/m.test(t)) return false;
  return /^Estimated cost:/m.test(t) || /not logged in|log ?in again|login expired|please run \/login/i.test(t);
}

export function normalizeClaude(resp) {
  if (!resp || typeof resp !== 'object') return { windows: [] };
  const windows = [];
  for (const [key, v] of Object.entries(resp)) {
    if (!v || typeof v !== 'object' || Array.isArray(v)) continue;
    if (!('utilization' in v)) continue;
    let minutes = CLAUDE_KEY_MINUTES[key] ?? null;
    let scope = null;
    const m = key.match(/^(five_hour|seven_day)_(.+)$/);
    if (m) { minutes = CLAUDE_KEY_MINUTES[m[1]]; scope = m[2]; }
    if (minutes == null && !m) {
      // Unknown key with utilization: keep it so that no limit is lost.
      scope = key;
    }
    const win = makeWindow({
      id: `claude:${key}`,
      label: scope ? `${prettyScope(scope)} ${windowLabel(minutes)}`.trim() : windowLabel(minutes),
      minutes,
      usedPercent: v.utilization,
      resetsAt: isoOrNull(v.resets_at),
      scope,
    });
    if (win) windows.push(win);
  }
  if (Array.isArray(resp.limits)) {
    for (const [i, l] of resp.limits.entries()) {
      if (!l || typeof l !== 'object') continue;
      const used = l.utilization ?? l.used_percentage ?? l.usedPercent;
      const minutes = l.window_minutes ?? l.windowMinutes
        ?? (/(session|five_hour|5h)/i.test(l.kind ?? '') ? 300 : /(week|seven_day|7d)/i.test(l.kind ?? '') ? 10080 : null);
      const model = l.scope?.model?.display_name ?? l.scope?.model?.name ?? null;
      const win = makeWindow({
        id: `claude:limits:${l.kind ?? i}:${model ?? ''}`,
        label: model ? `${model} ${windowLabel(minutes)}` : windowLabel(minutes),
        minutes,
        usedPercent: used,
        resetsAt: isoOrNull(l.resets_at ?? l.resetsAt),
        scope: model,
      });
      if (win) windows.push(win);
    }
  }
  return { windows: sortWindows(dedupe(windows)) };
}

function prettyScope(s) {
  return String(s).replace(/_/g, ' ').replace(/\b\w/g, (c) => c.toUpperCase());
}

function dedupe(ws) {
  const seen = new Set();
  return ws.filter((w) => (seen.has(w.id) ? false : (seen.add(w.id), true)));
}

// General windows (no scope) first, then by duration.
function sortWindows(ws) {
  return [...ws].sort((a, b) => (a.scope ? 1 : 0) - (b.scope ? 1 : 0) || (a.minutes ?? 1e12) - (b.minutes ?? 1e12));
}

// Called every 3 minutes: is it worth asking for the limits again? Yes if an assistant worked since the last poll, the numbers
// are moving, a limit was reset, or the poll failed. Otherwise every 20 minutes, before the data counts as stale (30).
export function pollDue(last, now, activeAt = 0) {
  if (!last || now - last.at >= 20 * 60_000 || activeAt > last.at) return true;
  const used = (providers) => JSON.stringify(Object.values(providers ?? {}).map((p) => (p.windows ?? []).map((w) => w.usedPercent)));
  if (used(last.before) !== used(last.after)) return true;
  return Object.values(last.after ?? {}).some((p) => (p.error && !p.error.endsWith('_not_found'))
    || (p.windows ?? []).some((w) => { const t = Date.parse(w.resetsAt); return t > last.at && t <= now; }));
}
