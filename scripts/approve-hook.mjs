// Claude Code and Codex hook: shows approve/deny and what the assistant is doing on the Touch Bar. With no answer it
// prints nothing, so the normal prompt on screen decides. Usage: approve-hook.mjs [claude|codex]
import { createHash } from "node:crypto";
import { closeSync, fstatSync, openSync, readFileSync, readSync } from "node:fs";
import net from "node:net";
import { homedir } from "node:os";
import { join } from "node:path";
import { pathToFileURL } from "node:url";

// The same call has the same key when it asks and when it finishes. Codex adds a description only when it asks.
export function callKey(e) {
  const input = e.tool_input ?? {};
  return createHash("sha1").update(JSON.stringify([e.tool_name, typeof input.command === "string" ? input.command : input])).digest("hex").slice(0, 16);
}

// Tokens in the last request of the main conversation. Only the numbers leave this function.
export function usedTokens(lines) {
  for (const line of lines.reverse()) {
    let o;
    try { o = JSON.parse(line); } catch { continue; }
    if (o.subtype === "compact_boundary") return 0;
    const u = o.type === "assistant" && !o.isSidechain && o.message?.usage;
    if (u) {
      const n = (u.input_tokens ?? 0) + (u.cache_read_input_tokens ?? 0) + (u.cache_creation_input_tokens ?? 0);
      if (n) return n;
    }
  }
  return null;
}

// Where Claude Code compacts: the user's own setting, or 400K on models with a 1M window.
export function contextLimit(size, model, settings, env = {}) {
  const num = (v) => {
    const m = /^(\d+(?:\.\d+)?)([km]?)$/i.exec(String(v ?? "").trim());
    return m ? Number(m[1]) * ({ k: 1e3, m: 1e6 }[m[2].toLowerCase()] ?? 1) : 0;
  };
  if (settings.autoCompactEnabled === false) return size;
  const own = num(env.CLAUDE_CODE_AUTO_COMPACT_WINDOW)
    || num(settings.modelSettings?.[String(model ?? "").replace(/\[.*\]$/, "")]?.autoCompactWindow) || num(settings.autoCompactWindow);
  return Math.min(size, own || (size >= 1e6 ? 400_000 : size));
}

function context(e) {
  const size = e.context_window?.context_window_size;
  if (!size || !e.transcript_path) return {};
  try {
    const fd = openSync(e.transcript_path, "r");
    const { size: bytes } = fstatSync(fd);
    const buf = Buffer.alloc(Math.min(bytes, 1 << 20));
    readSync(fd, buf, 0, buf.length, bytes - buf.length);
    closeSync(fd);
    const used = usedTokens(buf.toString("utf8").split("\n"));
    if (used == null) return {};
    let settings = {};
    try { settings = JSON.parse(readFileSync(join(homedir(), ".claude/settings.json"), "utf8")); } catch {}
    return { used: String(used), limit: String(contextLimit(size, e.model, settings, process.env)) };
  } catch { return {}; }
}

async function main() {
  let input = "";
  for await (const chunk of process.stdin) input += chunk;
  let e;
  try { e = JSON.parse(input); } catch { process.exit(0); }

  const provider = process.argv[2] === "codex" ? "codex" : "claude";
  const ask = e.hook_event_name === "PermissionRequest";
  // Questions and plans need more than yes or no.
  if (ask && ["AskUserQuestion", "ExitPlanMode"].includes(e.tool_name)) process.exit(0);

  const done = () => process.exit(0);
  const c = net.connect(join(homedir(), "Library/Application Support/touch-bar-ai-sidekick/approve.sock"));
  c.on("error", done);
  c.on("connect", () => {
    c.write(JSON.stringify({
      type: ask ? "ask" : "event", provider, session: String(e.session_id), event: String(e.hook_event_name),
      tool: String(e.tool_name ?? ""), call: e.tool_name ? callKey(e) : "", subagent: e.agent_id ? "1" : "",
      error: typeof e.error === "string" ? e.error.slice(0, 40) : "",
      ...(provider === "claude" && e.hook_event_name === "Stop" ? context(e) : {}),
    }));
    if (!ask) c.end(done);
  });
  let reply = "";
  c.on("data", (d) => (reply += d));
  c.on("end", () => {
    const [, behavior, message] = /^(allow|deny) ?(.*)/.exec(reply) ?? [];
    if (ask && behavior) {
      const decision = behavior === "allow" ? { behavior } : { behavior, message };
      process.stdout.write(JSON.stringify({ hookSpecificOutput: { hookEventName: "PermissionRequest", decision } }), done);
    } else done();
  });
  setTimeout(done, ask ? 300_000 : 2_000);
}

if (import.meta.url === pathToFileURL(process.argv[1] ?? "").href) main();
