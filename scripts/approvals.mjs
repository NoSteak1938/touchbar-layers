// Connects the Touch Bar (activity and approval buttons) to Claude Code and Codex, or disconnects it.
// Usage: node scripts/approvals.mjs on|off [claude|codex]   (without a name: Claude, and Codex if it is on this Mac)
import { copyFileSync, existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const home = homedir();
const [mode, only] = process.argv.slice(2);
if (!["on", "off"].includes(mode) || (only && !["claude", "codex"].includes(only))) {
  console.log("Usage: node scripts/approvals.mjs on|off [claude|codex]");
  process.exit(1);
}
const common = ["PermissionRequest", "PreToolUse", "PostToolUse", "Stop", "UserPromptSubmit", "Interrupt", "SessionEnd", "PostCompact"];
const targets = {
  claude: { file: process.env.SIDEKICK_SETTINGS ?? join(home, ".claude/settings.json"), events: [...common, "PostToolUseFailure", "StopFailure"] },
  codex: { file: process.env.SIDEKICK_CODEX_HOOKS ?? join(home, ".codex/hooks.json"), events: common },
};
// Also the hooks from when the app was called TouchBar Layers.
const ours = /(touch-bar-ai-sidekick|touchbar-layers)\/bin\/approve-hook\.mjs/;
const hook = join(home, "Library/Application Support/touch-bar-ai-sidekick/bin/approve-hook.mjs");
// A path without the version in it: Homebrew deletes the versioned folder when Node is updated.
const node = [join(home, ".local/node/bin/node"), "/opt/homebrew/bin/node", "/usr/local/bin/node"].find((p) => existsSync(p)) ?? process.execPath;

if (mode === "on") {
  mkdirSync(dirname(hook), { recursive: true });
  copyFileSync(join(dirname(fileURLToPath(import.meta.url)), "approve-hook.mjs"), hook);
}
for (const [name, { file, events }] of Object.entries(targets)) {
  if (only ? only !== name : name === "codex" && !existsSync(dirname(file))) continue;
  if (mode === "off" && !existsSync(file)) continue;
  const data = existsSync(file) ? JSON.parse(readFileSync(file, "utf8")) : {};
  // Running it again must not replace the copy with a file that already has our hooks.
  if (existsSync(file) && !ours.test(JSON.stringify(data))) copyFileSync(file, file + ".before-touch-bar-ai-sidekick");
  data.hooks ??= {};
  for (const event of new Set([...events, ...Object.keys(data.hooks)])) {
    const list = (data.hooks[event] ?? [])
      .map((g) => (g.hooks ? { ...g, hooks: g.hooks.filter((h) => !ours.test(h.command ?? "")) } : g))
      .filter((g) => !g.hooks || g.hooks.length);
    if (mode === "on" && events.includes(event)) {
      const timeout = event === "PermissionRequest" ? 310 : ["Interrupt", "SessionEnd"].includes(event) ? 3 : 5;
      // Does nothing, without an error, if Node or the hook is gone.
      list.push({ hooks: [{ type: "command", command: `[ ! -x "${node}" ] || [ ! -f "${hook}" ] || "${node}" "${hook}" ${name}`, timeout }] });
    }
    if (list.length) data.hooks[event] = list; else delete data.hooks[event];
  }
  if (!Object.keys(data.hooks).length) delete data.hooks;
  mkdirSync(dirname(file), { recursive: true });
  writeFileSync(file, JSON.stringify(data, null, 2) + "\n");
  console.log(`${name}: ${mode}`);
  if (mode === "on" && name === "codex") console.log("Codex: open /hooks and trust the new hooks, or they will not run.");
}
