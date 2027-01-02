// Touch Bar demo, about 1 min 50 s: every function, with made-up data. Nothing is run or approved for real, and what
// the bar showed before comes back at the end. Usage: node scripts/demo.mjs          every function
//                                                  node scripts/demo.mjs video    a 30 s tour, animated, to be filmed
import net from "node:net";
import { homedir } from "node:os";
import { join } from "node:path";
import { setTimeout as wait } from "node:timers/promises";

const sock = join(homedir(), `Library/Application Support/${process.env.SIDEKICK_FOLDER ?? "touch-bar-ai-sidekick"}/approve.sock`);
const open = (msg) => new Promise((ok, fail) => {
  const c = net.connect(sock, () => { c.write(JSON.stringify(msg)); ok(c); });
  c.on("error", fail);
});
const send = async (event, tool = "", { provider = "claude", session = "demo", ...more } = {}) => {
  const c = await open({ type: "event", provider, session, event, tool, ...more });
  c.end(); c.resume();
  await new Promise((r) => c.on("close", r));
};
const demo = (step) => send("Demo", step);
const say = (s) => console.log(`• ${s}`);

// Real buttons: waits for a tap, or goes on by itself. Two requests also show the count.
async function buttons(tools, provider = "claude", seconds = 7) {
  const conns = [];
  for (const [i, tool] of tools.entries()) {
    const c = await open({ type: "ask", provider, session: "demo", event: "PermissionRequest", tool, call: `demo${i}` });
    let reply = "";
    c.on("data", (d) => (reply += d));
    conns.push(new Promise((r) => c.on("close", () => {
      if (reply) console.log(`    ${tool}: ${reply.startsWith("allow") ? "✓" : "✕"}`);
      r();
    })));
  }
  await Promise.race([Promise.all(conns), wait(seconds * 1000)]);
  await send("Interrupt", "", { provider });
  await wait(600);
}

async function work(provider) {
  await send("UserPromptSubmit", "", { provider });
  await wait(4000);   // one whole light sweep
  for (const tool of ["Read", "Edit", "Bash"]) { await send("PreToolUse", tool, { provider }); await wait(1800); }
}

async function main() {
  say("5h and 7d limits");
  await demo("start"); await demo("page0"); await wait(3000);
  say("5h limit above 80%");
  await demo("alarm"); await wait(3000); await demo("calm");

  say("Activity: thinking, reading, editing, running");
  await work("claude");
  say("Searching and delegating");
  for (const tool of ["WebSearch", "Agent"]) { await send("PreToolUse", tool); await wait(1800); }
  say("Controlling the screen");
  await send("PreToolUse", "mcp__computer-use__app_click"); await wait(4000);
  say("Three tasks at the same time (1/3)");
  for (const session of ["demo2", "demo3"]) { await send("UserPromptSubmit", "", { session }); await send("PreToolUse", "Read", { session }); }
  await wait(3500);
  for (const session of ["demo2", "demo3"]) await send("Interrupt", "", { session });
  say("Done");
  await send("Stop"); await wait(5500);

  say("Your turn: a question or a plan");
  await send("UserPromptSubmit"); await send("PreToolUse", "AskUserQuestion"); await wait(3000);
  say("Approve buttons, with a queue (you can tap them)");
  await buttons(["Bash", "Edit"]);
  say("Error and limit reached");
  await send("StopFailure", "", { error: "server_error" }); await wait(2500);
  await send("StopFailure", "", { error: "rate_limit" }); await wait(2500);
  await send("SessionEnd");
  say("Weekly use and context (tap or swipe)");
  await send("Stop", "", { used: "245000", limit: "400000" }); await wait(1000);
  await demo("context"); await wait(3000); await demo("week"); await wait(1500);
  say("Hidden context above 80%: shown for 5 s");
  await send("Stop", "", { used: "396100", limit: "400000" }); await wait(7000);
  await send("PostCompact");
  say("Hidden weekly use above 80%: shown for 5 s");
  await send("Stop", "", { used: "120000", limit: "400000" });
  await demo("context"); await wait(1500); await demo("weekalarm"); await wait(7000);
  await demo("calm"); await demo("week"); await wait(1000);

  say("Claude and ChatGPT both open: icons, and green for ChatGPT");
  await demo("both"); await wait(2000);
  await work("codex");
  await buttons(["apply_patch"], "codex", 4);
  await send("UserPromptSubmit", "", { provider: "codex" }); await send("Stop", "", { provider: "codex" }); await wait(5500);
  await demo("one");

  say("Languages: Portuguese, Spanish, English");
  for (const lang of ["pt", "es", "en"]) { await demo(lang); await send("UserPromptSubmit"); await send("PreToolUse", "Read"); await wait(1800); }
  await send("Interrupt");

  say("Right corner: date and forecast");
  for (const page of ["page1", "page2", "page0"]) { await demo(page); await wait(2500); }
  say("The other font");
  await demo("font"); await wait(3000); await demo("font"); await wait(1500);
  say("Claude closed");
  await demo("closed"); await wait(3000);
}

// The tool in 30 s: a task with Claude, its context, a task with ChatGPT. Times are in seconds from the start.
async function video() {
  const set = (values, over = 0) => send("Demo", "tween", { over: String(over), ...Object.fromEntries(Object.entries(values).map(([k, v]) => [k, String(v)])) });
  const codex = { provider: "codex" };
  const empty = { "claude.5h": 0, "claude.7d": 0, "claude.5hLeft": 300, "claude.7dLeft": 10080, "codex.5h": 4, "codex.7d": 9, "codex.5hLeft": 270, "codex.7dLeft": 7900 };
  const ask = (provider) => open({ type: "ask", provider, session: "demo", event: "PermissionRequest", tool: "Bash", call: "demo" }).then((c) => c.resume());

  await demo("start"); await demo("en"); await demo("page0"); await set(empty);
  await send("Demo", "speed", { over: "6" });
  for (let i = 5; i > 0; i--) { process.stdout.write(`\rStarting in ${i}...`); await wait(1000); }
  console.log("\rRolling: 30 s");

  const start = Date.now();
  const at = (s, ...steps) => wait(Math.max(0, start + s * 1000 - Date.now())).then(async () => { for (const step of steps) await step(); });

  // Claude: the use grows behind the time marker, and passes it during the task.
  await at(0.3, () => set({ "claude.5h": 34, "claude.7d": 21, "claude.5hLeft": 168, "claude.7dLeft": 6100 }, 2.6));
  await at(3.2, () => send("UserPromptSubmit"));
  await at(5, () => send("PreToolUse", "Edit"), () => set({ "claude.5h": 68, "claude.5hLeft": 156 }, 4));
  await at(8.6, () => ask("claude"));
  await at(10.4, () => demo("press"), () => send("PreToolUse", "mcp__computer-use__app_click"));
  await at(14.2, () => send("Stop"));
  // At rest, on the context page: it fills up to the alarm.
  await at(16.6, () => demo("context"), () => send("SessionEnd"), () => set({ "claude.context": 118000 }));
  await at(17.8, () => set({ "claude.context": 396100 }, 3));
  // ChatGPT wipes in, already at work.
  await at(22.4, () => send("Demo", "both", codex));
  await at(23.6, () => send("PreToolUse", "Bash", codex), () => set({ "codex.5h": 38, "codex.7d": 15, "codex.5hLeft": 196, "codex.7dLeft": 7500 }, 3));
  await at(26.8, () => send("Stop", "", codex));
  await at(30);
}

// scripts/prototype.sh chatgpt: now and then the made-up ChatGPT works and asks for something, until it is stopped.
async function chatgpt() {
  const codex = { provider: "codex" };
  while (!(await send("Interrupt", "", codex).then(() => true, () => false))) await wait(500);   // the app is opening
  for (;;) {
    await wait(40_000);
    say("ChatGPT works, then asks for permission (you can tap the buttons)");
    await work("codex");
    await buttons(["apply_patch"], "codex", 10);
    await send("Stop", "", codex);
  }
}

let ended = false;
async function end() {
  if (ended) return;
  ended = true;
  for (const provider of ["claude", "codex"]) await send("SessionEnd", "", { provider });
  await demo("end");
}
process.on("SIGINT", () => end().finally(() => process.exit(130)));
try {
  await (process.argv[2] === "video" ? video() : process.argv[2] === "chatgpt" ? chatgpt() : main());
  await end();
  console.log("Done.");
} catch (e) {
  if (["ENOENT", "ECONNREFUSED"].includes(e.code)) console.error("Touch Bar AI Sidekick isn't running. Install it with ./scripts/install.sh or open it again.");
  else { await end().catch(() => {}); console.error(e.message); }
  process.exitCode = 1;
}
process.exit();
