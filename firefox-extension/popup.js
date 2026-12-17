const $ = (id) => document.getElementById(id);

async function ask(command) {
  const reply = await browser.runtime.sendMessage({ command });
  const { total, sleeping } = reply.snapshot;
  const link = reply.connected ? "Connected to PulseHUD" : "PulseHUD not reachable";
  const done = reply.count === null || reply.count === undefined ? "" : ` · ${reply.count} changed`;
  $("status").textContent = `${link} · ${total} tabs, ${sleeping} sleeping${done}`;
}

function parseRules(text) {
  return text.split("\n").flatMap((line) => {
    const [domain, container] = line.split("=").map((part) => part?.trim());
    return domain && container ? [{ domain: domain.toLowerCase(), container }] : [];
  });
}

async function load() {
  const { rules = [], autoSuspend = true } = await browser.storage.local.get(["rules", "autoSuspend"]);
  $("rules").value = rules.map((r) => `${r.domain} = ${r.container}`).join("\n");
  $("auto").checked = autoSuspend;
  await ask();
}

$("suspend").addEventListener("click", () => ask("suspend"));
$("group").addEventListener("click", () => ask("group"));
$("auto").addEventListener("change", () => browser.storage.local.set({ autoSuspend: $("auto").checked }));
$("save").addEventListener("click", async () => {
  const rules = parseRules($("rules").value);
  await browser.storage.local.set({ rules });
  $("status").textContent = `Saved ${rules.length} rules`;
});

load();
