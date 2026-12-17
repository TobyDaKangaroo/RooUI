// Bridge between Firefox and PulseHUD. Only counts and container names leave Firefox.
const SERVER = "ws://127.0.0.1:8765";
const IDLE_MS = 30 * 60 * 1000;
const DEFAULT_STORE = "firefox-default";

let socket = null;
let retryDelay = 1000;
let retryTimer = null;
let snapshotTimer = null;

// ---- Connection ----

function connect() {
  if (socket && socket.readyState <= WebSocket.OPEN) return;
  clearTimeout(retryTimer);
  socket = new WebSocket(SERVER);
  socket.onopen = () => {
    retryDelay = 1000;
    sendSnapshot();
  };
  socket.onmessage = async (event) => {
    let message;
    try { message = JSON.parse(event.data); } catch { return; }
    if (message.type !== "command") return;
    const count = await run(message.command);
    if (count !== null) send({ type: "result", command: message.command, count });
    sendSnapshot();
  };
  socket.onclose = () => {
    socket = null;
    // Exponential backoff, capped at half a minute.
    retryTimer = setTimeout(connect, retryDelay);
    retryDelay = Math.min(retryDelay * 2, 30000);
  };
}

function send(message) {
  if (socket?.readyState === WebSocket.OPEN) socket.send(JSON.stringify(message));
}

// Firefox stops an idle background script after about 30 seconds, which would
// close the socket. Calling an extension API regularly keeps it running.
setInterval(() => browser.runtime.getPlatformInfo(), 20000);

// ---- Snapshots ----

async function containers() {
  try {
    return await browser.contextualIdentities.query({});
  } catch {
    return []; // Containers are switched off.
  }
}

async function snapshot() {
  const [tabs, identities] = await Promise.all([browser.tabs.query({}), containers()]);
  const groups = [{ store: DEFAULT_STORE, name: "No Container", color: "#8f8f9d" }]
    .concat(identities.map((c) => ({ store: c.cookieStoreId, name: c.name, color: c.colorCode })))
    .map((group) => {
      const inside = tabs.filter((t) => !t.incognito && t.cookieStoreId === group.store);
      return { name: group.name, color: group.color, tabs: inside.length, sleeping: inside.filter((t) => t.discarded).length };
    });
  const counted = tabs.filter((t) => !t.incognito);
  return {
    type: "snapshot",
    total: counted.length,
    sleeping: counted.filter((t) => t.discarded).length,
    containers: groups.filter((g) => g.tabs > 0),
  };
}

async function sendSnapshot() {
  send(await snapshot());
}

function scheduleSnapshot() {
  connect();
  clearTimeout(snapshotTimer);
  snapshotTimer = setTimeout(sendSnapshot, 250);
}

// ---- Idle Tab Suspender ----

function isSuspendable(tab, idleFor) {
  const sharing = tab.sharingState;
  return !tab.active && !tab.pinned && !tab.audible && !tab.discarded
    && !(sharing && (sharing.camera || sharing.microphone || sharing.screen))
    && Date.now() - tab.lastAccessed >= idleFor;
}

async function suspend(idleFor) {
  const ids = (await browser.tabs.query({})).filter((t) => isSuspendable(t, idleFor)).map((t) => t.id);
  if (ids.length === 0) return 0;
  await browser.tabs.discard(ids);
  const after = await browser.tabs.query({ discarded: true });
  return after.filter((t) => ids.includes(t.id)).length;
}

// ---- Container Organizer ----

function matches(host, domain) {
  return host === domain || host.endsWith("." + domain);
}

// A tab cannot change container, so a matching tab is reopened in the new one.
// Only background tabs with no container are touched, and only for your own rules.
async function assignDomains(identities) {
  const { rules = [] } = await browser.storage.local.get("rules");
  if (rules.length === 0) return 0;
  let moved = 0;
  for (const tab of await browser.tabs.query({ windowType: "normal" })) {
    if (tab.cookieStoreId !== DEFAULT_STORE || tab.active || tab.pinned || tab.audible || tab.incognito) continue;
    let url;
    try { url = new URL(tab.url); } catch { continue; }
    if (url.protocol !== "https:" && url.protocol !== "http:") continue;
    const rule = rules.find((r) => matches(url.hostname, r.domain));
    const container = rule && identities.find((c) => c.name.toLowerCase() === rule.container.toLowerCase());
    if (!container) continue;
    const options = { url: tab.url, cookieStoreId: container.cookieStoreId, windowId: tab.windowId, active: false };
    if (tab.discarded) Object.assign(options, { discarded: true, title: tab.title });
    await browser.tabs.create(options);
    await browser.tabs.remove(tab.id);
    moved += 1;
  }
  return moved;
}

async function organize() {
  const identities = await containers();
  let moved = await assignDomains(identities);
  const order = [DEFAULT_STORE, ...identities.map((c) => c.cookieStoreId)];
  const rank = (tab) => order.indexOf(tab.cookieStoreId);

  for (const window of await browser.windows.getAll({ windowTypes: ["normal"] })) {
    const tabs = await browser.tabs.query({ windowId: window.id });
    const loose = tabs.filter((t) => !t.pinned);
    // Sorting is stable, so tabs keep their order within a container.
    const sorted = [...loose].sort((a, b) => rank(a) - rank(b));
    const changed = sorted.filter((t, i) => t.id !== loose[i].id).length;
    if (changed === 0) continue;
    await browser.tabs.move(sorted.map((t) => t.id), { index: tabs.length - loose.length });
    moved += changed;
  }
  return moved;
}

async function run(command) {
  try {
    if (command === "suspend") return await suspend(0);
    if (command === "group") return await organize();
  } catch (error) {
    console.error("PulseHUD command failed", error);
  }
  return null;
}

// ---- Events ----

browser.tabs.onCreated.addListener(scheduleSnapshot);
browser.tabs.onRemoved.addListener(scheduleSnapshot);
browser.tabs.onActivated.addListener(scheduleSnapshot);
browser.tabs.onAttached.addListener(scheduleSnapshot);
browser.tabs.onUpdated.addListener(scheduleSnapshot, { properties: ["discarded", "status", "pinned", "audible"] });
browser.contextualIdentities.onCreated.addListener(scheduleSnapshot);
browser.contextualIdentities.onUpdated.addListener(scheduleSnapshot);
browser.contextualIdentities.onRemoved.addListener(scheduleSnapshot);

browser.runtime.onStartup.addListener(connect);
browser.runtime.onInstalled.addListener(connect);

// Alarms wake the script again if Firefox did stop it.
browser.alarms.create("reconnect", { periodInMinutes: 1 });
browser.alarms.create("suspend", { periodInMinutes: 5 });
browser.alarms.onAlarm.addListener(async (alarm) => {
  connect();
  if (alarm.name !== "suspend") return;
  const { autoSuspend = true } = await browser.storage.local.get("autoSuspend");
  if (autoSuspend) await suspend(IDLE_MS);
});

browser.runtime.onMessage.addListener(async (message) => {
  connect();
  const count = message.command ? await run(message.command) : null;
  if (message.command) scheduleSnapshot();
  return { connected: socket?.readyState === WebSocket.OPEN, count, snapshot: await snapshot() };
});

connect();
