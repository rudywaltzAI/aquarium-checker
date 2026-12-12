/// The browser page, built into the server so it runs as a single file.
///
/// Plain HTML, CSS and JavaScript: it gets the state over a WebSocket on
/// `/api/events` and sends commands to the JSON API.
const String webPage = r'''<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>Aquarium Checker</title>
<style>
  :root {
    color-scheme: light dark;
    --bg: #f4f7f8; --card: #ffffff; --text: #1b2629; --muted: #5d6e73;
    --line: #dbe3e5; --accent: #0b7a75; --accent-text: #ffffff;
    --soft: #e3f1f0; --warn: #b3261e; --warn-soft: #fbe9e7; --ok: #2e7d32;
  }
  @media (prefers-color-scheme: dark) {
    :root {
      --bg: #0f1719; --card: #182224; --text: #e3ebec; --muted: #97a8ac;
      --line: #2a383b; --accent: #4fc3b9; --accent-text: #00201e;
      --soft: #1f3432; --warn: #ffb4ab; --warn-soft: #3b1c1a; --ok: #8bd08f;
    }
  }
  * { box-sizing: border-box; }
  body {
    margin: 0; background: var(--bg); color: var(--text);
    font: 15px/1.45 -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto,
      sans-serif;
  }
  header {
    display: flex; align-items: center; gap: 12px;
    padding: 14px 20px; border-bottom: 1px solid var(--line);
    background: var(--card); position: sticky; top: 0; z-index: 1;
  }
  header h1 { font-size: 18px; margin: 0; flex: 1; }
  main { max-width: 980px; margin: 0 auto; padding: 20px; }
  h2 { font-size: 16px; margin: 0 0 10px; }
  h3 { font-size: 15px; margin: 0; }
  .card {
    background: var(--card); border: 1px solid var(--line);
    border-radius: 12px; padding: 16px; margin-bottom: 16px;
  }
  .row { display: flex; flex-wrap: wrap; gap: 8px; align-items: center; }
  .spread { justify-content: space-between; }
  .muted { color: var(--muted); }
  .small { font-size: 13px; }
  .badge {
    display: inline-block; padding: 2px 9px; border-radius: 999px;
    font-size: 12px; background: var(--soft); color: var(--text);
  }
  .badge.connected { color: var(--ok); }
  .badge.disconnected { color: var(--warn); background: var(--warn-soft); }
  input[type=text] {
    flex: 1; min-width: 220px; padding: 8px 10px; font: inherit;
    color: var(--text); background: var(--bg);
    border: 1px solid var(--line); border-radius: 8px;
  }
  button {
    font: inherit; padding: 7px 13px; border-radius: 8px; cursor: pointer;
    border: 1px solid var(--accent); background: var(--accent);
    color: var(--accent-text);
  }
  button.secondary { background: transparent; color: var(--accent); }
  button.selected { background: var(--accent); color: var(--accent-text); }
  button.danger { border-color: var(--warn); color: var(--warn);
    background: transparent; }
  button:disabled { opacity: .45; cursor: default; }
  .devices {
    display: grid; gap: 12px; margin-top: 12px;
    grid-template-columns: repeat(auto-fill, minmax(290px, 1fr));
  }
  .device { border: 1px solid var(--line); border-radius: 10px; padding: 14px; }
  .device .head { display: flex; gap: 8px; align-items: start; }
  .device .head > div { flex: 1; }
  .big { font-size: 26px; font-weight: 600; }
  .facts { display: grid; grid-template-columns: auto 1fr; gap: 3px 12px;
    margin: 10px 0; font-size: 14px; }
  .facts dt { color: var(--muted); }
  .facts dd { margin: 0; }
  .section { margin-top: 12px; }
  .section > .label { font-size: 13px; color: var(--muted); margin-bottom: 4px; }
  .alert {
    background: var(--warn-soft); color: var(--warn); border-radius: 8px;
    padding: 8px 10px; margin: 8px 0; font-size: 14px;
  }
  .link { background: none; border: none; color: var(--accent); padding: 0; }
  .chart svg { width: 100%; height: auto; display: block;
    touch-action: none; cursor: crosshair; }
  .chart svg text { font-size: 11px; fill: var(--muted); }
  .chart .grid { stroke: var(--line); stroke-width: 1; }
  .chart .line { stroke: var(--accent); stroke-width: 2; fill: none;
    stroke-linejoin: round; stroke-linecap: round; }
  .chart .dot { fill: var(--accent); }
  .chart .cross { stroke: var(--muted); stroke-width: 1; }
  .chart .ring { fill: var(--card); }
  .readout { display: flex; gap: 10px; align-items: baseline; margin: 6px 0; }
  .readout b { font-size: 20px; }
  .row.tight button { padding: 4px 10px; font-size: 13px; }
  .found { display: flex; flex-wrap: wrap; gap: 8px; align-items: center;
    border-top: 1px solid var(--line); padding: 8px 0; }
  .found > div:first-child { flex: 1; min-width: 200px; }
  select, input[type=range] { font: inherit; }
  select { padding: 6px; border-radius: 8px; border: 1px solid var(--line);
    background: var(--bg); color: var(--text); }
  .slider { margin: 8px 0; }
  .slider input { width: 100%; accent-color: var(--accent); }
  #toast {
    position: fixed; left: 50%; bottom: 20px; transform: translateX(-50%);
    background: var(--text); color: var(--bg); padding: 9px 16px;
    border-radius: 8px; display: none; max-width: 90vw;
  }
</style>
</head>
<body>
<header>
  <h1>Aquarium Checker</h1>
  <span id="live" class="badge">Connecting…</span>
</header>
<main>
  <section class="card">
    <h2>Add an EHEIM network</h2>
    <form id="add-form" class="row">
      <input id="host" type="text" value="eheimdigital.local"
        placeholder="eheimdigital.local or 192.168.1.50" autocomplete="off">
      <button type="submit">Connect</button>
      <button type="button" id="scan" class="secondary">Scan network</button>
    </form>
    <div id="scan-result" class="small muted" style="margin-top:8px"></div>
    <p class="small muted" style="margin-bottom:0">
      All EHEIM digital devices in a home form one network: connecting to any
      of them finds the others. This computer must be on the same Wi-Fi.
    </p>
  </section>
  <div id="networks"></div>
  <section class="card" id="chihiros" hidden>
    <div class="row spread">
      <h2 style="margin:0">Chihiros (Bluetooth)</h2>
      <span id="bt-status" class="badge"></span>
    </div>
    <div id="bt-message"></div>
    <p class="small muted">
      Turn on your Chihiros lights, dosing pumps and CO2 controllers and keep
      this computer nearby. Close the Chihiros app first: a device accepts
      only one connection at a time. Saved devices stay connected while this
      page is open.
    </p>
    <div class="row">
      <button type="button" id="bt-scan" class="secondary">Scan for devices</button>
      <label class="small"><input type="checkbox" id="bt-all">
        Show all Bluetooth devices</label>
    </div>
    <div id="bt-found" style="margin-top:8px"></div>
    <div id="bt-devices" class="devices"></div>
  </section>
</main>
<div id="toast"></div>
<script>
"use strict";
let state = { networks: [] };

const esc = (v) => String(v ?? "").replace(/[&<>"']/g, (c) => ({
  "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;",
}[c]));

function toast(text) {
  const el = document.getElementById("toast");
  el.textContent = text;
  el.style.display = "block";
  clearTimeout(toast.timer);
  toast.timer = setTimeout(() => (el.style.display = "none"), 4000);
}

async function api(method, path, body) {
  const response = await fetch(path, {
    method,
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(body ?? {}),
  });
  const json = await response.json().catch(() => ({}));
  if (!response.ok) throw new Error(json.error || response.statusText);
  return json;
}

const enc = encodeURIComponent;
const command = (host, mac, action, value) =>
  api("POST", `/api/networks/${enc(host)}/devices/${enc(mac)}`,
    { action, value });

// Formatting, as in the app.
const num = (v) => (Number.isInteger(v) ? String(v) : v.toFixed(1));
function minutesText(m) {
  const h = Math.floor(m / 60);
  if (h === 0) return `${m} min`;
  return m % 60 ? `${h} h ${m % 60} min` : `${h} h`;
}
function runningTime(m) {
  const perYear = 365 * 24 * 60;
  const y = Math.floor(m / perYear), rest = m % perYear;
  return [y > 0 ? `${y} y` : null,
    y > 0 || rest >= 60 ? `${Math.floor(rest / 60)} h` : null,
    `${rest % 60} min`].filter(Boolean).join(" ");
}
function dateText(d) {
  return d.toLocaleDateString(undefined,
    { day: "numeric", month: "short", year: "numeric" });
}
function clock(minutes) {
  const two = (n) => String(n).padStart(2, "0");
  return `${two(Math.floor(minutes / 60) % 24)}:${two(minutes % 60)}`;
}

// A button that sends a command; value is JSON.
function btn(label, action, value, opts = {}) {
  const v = value === undefined ? "" : esc(JSON.stringify(value));
  const cls = opts.cls ?? "secondary";
  return `<button class="${cls}" data-action="${action}" data-value="${v}"` +
    `${opts.disabled ? " disabled" : ""}>${esc(label)}</button>`;
}
const segmented = (choices, current, action) =>
  `<div class="row">${choices.map((c) => btn(c.label, action, c.id,
    { cls: c.id === current ? "selected" : "secondary" })).join("")}</div>`;
const stepper = (label, index, count, action) =>
  `<div class="row">${btn("−", action, index - 1, { disabled: index <= 0 })}` +
  `<span style="min-width:90px;text-align:center">${esc(label)}</span>` +
  `${btn("+", action, index + 1, { disabled: index >= count - 1 })}</div>`;
const facts = (rows) => `<dl class="facts">${rows.filter(Boolean).map(
  ([k, v]) => `<dt>${esc(k)}</dt><dd>${esc(v)}</dd>`).join("")}</dl>`;
const section = (label, body) =>
  `<div class="section"><div class="label">${esc(label)}</div>${body}</div>`;

// Flow history: fetched per filter whenever its number of samples changes.
const histories = {}; // mac -> { count, samples: [[minutes, %, l/h]] }
const chartRange = {}; // mac -> range id
const chartPick = {}; // mac -> minutes of the pointed-at sample
const chartMetric = {}; // mac -> whether the filter shows l/h
const RANGES = [
  { id: "week", label: "Week", days: 7 },
  { id: "month", label: "Month", days: 30 },
  { id: "year", label: "Year", days: 365 },
  { id: "all", label: "All", days: null },
];
const W = 360, H = 200, MAX_GAP = 180;

function wantHistory(mac, count) {
  const known = histories[mac];
  if (known && (known.count === count || known.loading)) return;
  histories[mac] = { count: known?.count, samples: known?.samples ?? [],
    loading: true };
  fetch(`/api/flow-history/${enc(mac)}`)
    .then((r) => r.json())
    .then((j) => {
      histories[mac] = { count, samples: j.samples ?? [], loading: false };
      redrawChart(mac);
    })
    .catch(() => { histories[mac].loading = false; });
}

const dayText = (minutes) => new Date(minutes * 60000)
  .toLocaleDateString(undefined, { day: "numeric", month: "short" });
const dateTimeText = (minutes) => {
  const d = new Date(minutes * 60000);
  return `${dateText(d)} ${clock(d.getHours() * 60 + d.getMinutes())}`;
};

function chartView(mac) {
  const all = histories[mac]?.samples ?? [];
  const range = RANGES.find((r) => r.id === (chartRange[mac] ?? "week"));
  const now = Math.floor(Date.now() / 60000);
  const from = range.days === null ? (all[0]?.[0] ?? now)
    : now - range.days * 24 * 60;
  const samples = all.filter((s) => s[0] >= from);
  const buttons = `<div class="row tight">${RANGES.map((r) =>
    `<button class="${r.id === range.id ? "selected" : "secondary"}"` +
    ` data-range="${r.id}">${r.label}</button>`).join("")}</div>`;
  if (!samples.length) {
    return buttons + `<p class="small muted">${all.length
      ? "No readings in this time span."
      : "No readings yet. The first one is recorded as soon as the filter reports its flow."}</p>`;
  }
  // Percent axis as in the app: whole tens around the readings, 20 at least.
  let lo = samples.reduce((m, s) => Math.min(m, s[1]), Infinity);
  let hi = samples.reduce((m, s) => Math.max(m, s[1]), -Infinity);
  lo = Math.max(0, Math.floor((lo - 5) / 10) * 10);
  hi = Math.ceil((hi + 5) / 10) * 10;
  if (hi - lo < 20) hi = lo + 20;
  const step = hi - lo <= 60 ? 10 : hi - lo <= 120 ? 20 : 50;
  const end = Math.max(now, from + 60);
  const L = 40, R = W - 8, T = 8, B = H - 22;
  const x = (m) => L + Math.min(1, Math.max(0, (m - from) / (end - from))) *
    (R - L);
  const y = (p) => B - (p - lo) / (hi - lo) * (B - T);

  let svg = "";
  for (let p = lo; p <= hi; p += step) {
    svg += `<line class="grid" x1="${L}" x2="${R}" y1="${y(p)}" y2="${y(p)}"/>` +
      `<text x="${L - 6}" y="${y(p) + 4}" text-anchor="end">${p} %</text>`;
  }
  const mid = Math.round((from + end) / 2);
  svg += `<text x="${L}" y="${H - 6}">${esc(dayText(from))}</text>` +
    `<text x="${(L + R) / 2}" y="${H - 6}" text-anchor="middle">` +
    `${esc(dayText(mid))}</text>` +
    `<text x="${R}" y="${H - 6}" text-anchor="end">${esc(dayText(end))}</text>`;
  // One path, broken where hours are missing; lone readings as dots.
  let d = "";
  samples.forEach((s, i) => {
    const joined = i > 0 && s[0] - samples[i - 1][0] <= MAX_GAP;
    const joinsNext = i + 1 < samples.length &&
      samples[i + 1][0] - s[0] <= MAX_GAP;
    const px = x(s[0]).toFixed(1), py = y(s[1]).toFixed(1);
    d += `${joined ? "L" : "M"}${px} ${py}`;
    if (!joined && !joinsNext) {
      svg += `<circle class="dot" cx="${px}" cy="${py}" r="3"/>`;
    }
  });
  svg += `<path class="line" d="${d}"/>`;

  const picked = samples.find((s) => s[0] === chartPick[mac]);
  const shown = picked ?? samples[samples.length - 1];
  if (picked) {
    const px = x(picked[0]), py = y(picked[1]);
    svg += `<line class="cross" x1="${px}" x2="${px}" y1="${T}" y2="${B}"/>` +
      `<circle class="ring" cx="${px}" cy="${py}" r="6"/>` +
      `<circle class="dot" cx="${px}" cy="${py}" r="4"/>`;
  }
  const metric = chartMetric[mac] ?? true;
  const flow = metric ? `${shown[2]} l/h`
    : `${Math.round(shown[2] / 3.785411784)} gal/h`;
  return buttons +
    `<div class="readout"><b>${shown[1]} %</b><span class="small muted">` +
    `${esc(flow)} · ${esc(dateTimeText(shown[0]))}</span></div>` +
    `<svg viewBox="0 0 ${W} ${H}" data-from="${from}" data-end="${end}"` +
    ` role="img" aria-label="Flow vs. clean filter: ${samples.length}` +
    ` readings, latest ${samples[samples.length - 1][1]} %">${svg}</svg>`;
}

function historyView(mac, f, metric) {
  chartMetric[mac] = metric;
  wantHistory(mac, f.historySamples);
  return section("Flow history",
    `<div class="small muted" style="margin-bottom:6px">Flow vs. clean ` +
    `filter, recorded once an hour while this server runs and the filter ` +
    `measures its flow (constant flow mode).</div>` +
    (f.notRecording
      ? `<div class="small" style="margin-bottom:6px">` +
        `${esc(f.notRecording)}</div>`
      : "") +
    `<div class="chart" data-chart="${esc(mac)}">${chartView(mac)}</div>`);
}

function redrawChart(mac) {
  document.querySelectorAll(".chart[data-chart]").forEach((el) => {
    if (el.dataset.chart === mac) el.innerHTML = chartView(mac);
  });
}

function pickOnChart(event) {
  const svg = event.target.closest?.(".chart svg");
  if (!svg) return;
  const mac = svg.closest(".chart").dataset.chart;
  const from = Number(svg.dataset.from), end = Number(svg.dataset.end);
  const box = svg.getBoundingClientRect();
  const vx = (event.clientX - box.left) / box.width * W;
  const at = from + (vx - 40) / (W - 48) * (end - from);
  let best = null;
  for (const s of histories[mac]?.samples ?? []) {
    if (s[0] < from) continue;
    if (!best || Math.abs(s[0] - at) < Math.abs(best[0] - at)) best = s;
  }
  if (best && best[0] !== chartPick[mac]) {
    chartPick[mac] = best[0];
    redrawChart(mac);
  }
}
document.addEventListener("pointermove", pickOnChart);
document.addEventListener("pointerdown", pickOnChart);

function filterView(f, mac, metric) {
  const parts = [];
  if (f.error) {
    parts.push(`<div class="alert"><b>${esc(f.error.label)}</b><br>` +
      `${esc(f.error.advice)}</div>`);
  }
  const flow = f.flow
    ? `${f.flow.estimated ? "≈ " : ""}${f.flow.value} ${f.flowUnit}`
    : "–";
  parts.push(`<div class="big">${esc(flow)}</div>`);
  parts.push(`<div class="small muted">${f.flow && f.flow.estimated
    ? "Estimated from the pump speed" : "Flow"}</div>`);
  const service = new Date(Date.now() + f.serviceHours * 3600 * 1000);
  parts.push(facts([
    ["Pump", f.active ? `On, ${num(f.speedHz)} Hz` : "Off"],
    f.efficiencyPercent != null
      ? ["Flow vs. clean filter", `${f.efficiencyPercent} %`] : null,
    ["Next service", f.serviceHours > 0 ? dateText(service) : "Due now"],
    ["Running time", runningTime(f.runTimeMinutes)],
  ]));
  const paused = f.pausedUntil ? new Date(f.pausedUntil) : null;
  if (paused) {
    const left = Math.max(1, Math.ceil((paused - Date.now()) / 60000));
    parts.push(`<div class="alert" style="color:inherit">Paused: turns back ` +
      `on in ${esc(minutesText(left))}. Keep this server running until ` +
      `then, or the filter restarts by itself after a few minutes.</div>`);
    parts.push(btn("Turn on now", "resume", null, { cls: "" }));
  } else {
    parts.push(`<div class="row">${f.active
      ? btn("Turn off", "power", false, { cls: "danger" })
      : btn("Turn on", "power", true, { cls: "" })}</div>`);
    parts.push(section("Pause filter", `<div class="row">${
      [15, 30, 60, 120].map((m) => btn(minutesText(m), "pause", m)).join("")
    }${btn("Custom…", "pause-custom")}</div>`));
  }
  parts.push(section("Mode", segmented(f.modes, f.mode, "mode")));
  if (f.mode === "manual" && f.manualSpeeds) {
    parts.push(section("Pump speed", stepper(
      `${num(f.manualSpeeds[f.manualSpeedIndex])} Hz`, f.manualSpeedIndex,
      f.manualSpeeds.length, "manualSpeed")));
  }
  if (f.mode === "constantFlow" && f.flowSteps) {
    const step = Math.min(f.flowStep, f.flowSteps.length - 1);
    parts.push(section("Flow rate", stepper(
      `${f.flowSteps[step]} ${f.flowUnit}`, step, f.flowSteps.length,
      "flowStep")));
  }
  parts.push(historyView(mac, f, metric));
  return parts.join("");
}

function heaterView(h) {
  const index = h.targetSteps.findIndex((t) => t >= h.target - 0.01);
  const i = index < 0 ? h.targetSteps.length - 1 : index;
  const parts = [
    `<div class="big">${num(h.current)} ${esc(h.unit)}</div>`,
    facts([
      ["Heater", !h.active ? "Off" : h.heating ? "Heating" : "On"],
      ["Target", `${num(h.target)} ${h.unit}`],
      h.mode === "bio" ? ["Day starts", clock(h.dayStartMinutes)] : null,
      h.mode === "bio" ? ["Night starts", clock(h.nightStartMinutes)] : null,
      h.mode === "bio"
        ? ["Night reduction", `${num(h.nightReduction)} ${h.unit}`] : null,
    ]),
    `<div class="row">${h.active
      ? btn("Turn off", "power", false, { cls: "danger" })
      : btn("Turn on", "power", true, { cls: "" })}</div>`,
    section("Target temperature", `<div class="row">` +
      btn("−", "target", h.targetSteps[i - 1], { disabled: i <= 0 }) +
      `<span style="min-width:90px;text-align:center">` +
      `${num(h.targetSteps[i])} ${esc(h.unit)}</span>` +
      btn("+", "target", h.targetSteps[i + 1],
        { disabled: i >= h.targetSteps.length - 1 }) + `</div>`),
    section("Mode", segmented(h.modes, h.mode, "mode")),
  ];
  return parts.join("");
}

function feederView(f) {
  return [
    `<div class="big">${num(f.weightGrams)} g</div>`,
    facts([
      ["Drum", f.drum ?? "–"],
      ["Feeding", f.spinning ? "Feeding now" : "Idle"],
    ]),
    `<div class="row">${btn("Feed now", "feed", null, { cls: "" })}` +
      `${btn("Drum refilled", "drumFull")}</div>`,
    section("Overfeeding protection", segmented([
      { id: true, label: "On" }, { id: false, label: "Off" },
    ], f.overfeedingProtection, "overfeedingProtection")),
    section("Feeding break (one day a week)", segmented([
      { id: true, label: "On" }, { id: false, label: "Off" },
    ], f.feedingBreak, "feedingBreak")),
  ].join("");
}

function deviceView(network, d) {
  let body;
  if (d.filter) body = filterView(d.filter, d.mac, d.metric);
  else if (d.heater) body = heaterView(d.heater);
  else if (d.feeder) body = feederView(d.feeder);
  else if (!d.supported) {
    body = `<p class="small muted">Aquarium Checker cannot control this ` +
      `device yet.</p>`;
  } else {
    body = `<p class="small muted">${network.state === "connected"
      ? "Waiting for status…" : "Not connected"}</p>`;
  }
  const sub = [d.model, d.aquarium].filter(Boolean).join(" · ");
  return `<div class="device" data-host="${esc(network.host)}"` +
    ` data-mac="${esc(d.mac)}">` +
    `<div class="head"><div><h3>${esc(d.title)}</h3>` +
    `<div class="small muted">${esc(sub)}</div></div>` +
    `<button class="link small" data-action="rename"` +
    ` data-value="${esc(JSON.stringify(d.customName ?? ""))}">Rename</button>` +
    `</div>${body}</div>`;
}

function networkView(n) {
  const label = n.state === "connected" ? "Connected"
    : n.state === "connecting" ? "Connecting…"
    : n.reconnecting ? "Reconnecting soon" : "Disconnected";
  return `<section class="card" data-host="${esc(n.host)}">` +
    `<div class="row spread"><div class="row"><h2 style="margin:0">` +
    `${esc(n.host)}</h2><span class="badge ${esc(n.state)}">${label}</span>` +
    `</div><div class="row">` +
    (n.state === "disconnected"
      ? `<button class="secondary" data-net="connect">Connect now</button>`
      : "") +
    `<button class="danger" data-net="forget">Forget</button></div></div>` +
    (n.error ? `<div class="alert">${esc(n.error)}</div>` : "") +
    (n.devices.length
      ? `<div class="devices">${n.devices.map((d) => deviceView(n, d))
        .join("")}</div>`
      : `<p class="small muted">${n.state === "connected"
        ? "Looking for devices…" : "No devices found yet."}</p>`) +
    `</section>`;
}

// Chihiros: the devices come with the state; scan results stay on the page.
let found = [];
let holding = false; // a slider is being dragged: do not redraw it away
const kindOpen = {}; // device id -> whether "Change type" is open
const BT_STATUS = {
  idle: "Starts when needed", starting: "Starting…", on: "On", off: "Off",
  unauthorized: "Not allowed", unsupported: "Not supported",
  unavailable: "Unavailable",
};

function lightControls(d) {
  return `<div class="row">${btn("On", "all", 100, { cls: "" })}` +
    `${btn("Off", "all", 0)}${btn("Follow schedule", "auto")}</div>` +
    d.channels.map((name, i) => {
      const level = d.brightness[i];
      return `<div class="slider"><div class="small">` +
        `<span>${esc(name)}</span>: <span data-level>` +
        `${level == null ? "–" : `${level} %`}</span></div>` +
        `<input type="range" min="0" max="100" step="1"` +
        ` value="${level ?? 0}" data-channel="${i}"` +
        ` aria-label="${esc(name)}"></div>`;
    }).join("") +
    `<p class="small muted">The light does not report its brightness: the ` +
    `sliders show what was last set here. On, Off and the sliders switch ` +
    `the light to manual mode until you choose Follow schedule.</p>` +
    btn("Set the light’s clock to this computer’s", "syncTime");
}

function basicControls(d) {
  return `<p>Connected</p>` +
    btn("Set the clock to this computer’s", "syncTime", null, { cls: "" }) +
    `<p class="small muted">Aquarium Checker cannot show or change the ` +
    `${esc(d.kindLabel.toLowerCase())} settings yet. Use the Chihiros app ` +
    `for them. If this is a light, change its type below.</p>`;
}

function chihirosView(d, kinds) {
  let body;
  if (d.state === "connecting") {
    body = `<p class="small muted">Connecting over Bluetooth…</p>`;
  } else if (d.state !== "connected") {
    body = `<div class="alert">${esc(d.error ?? "Not connected.")}</div>` +
      btn("Reconnect", "connect", null, { cls: "" });
  } else {
    body = (d.error ? `<div class="alert">${esc(d.error)}</div>` : "") +
      (d.kind === "light" ? lightControls(d) : basicControls(d));
  }
  const types = kindOpen[d.id]
    ? section("Device type", segmented(kinds, d.kind, "kind"))
    : "";
  return `<div class="device" data-chihiros="${esc(d.id)}">` +
    `<div class="head"><div><h3>${esc(d.title)}</h3>` +
    `<div class="small muted">${esc(d.model)} · ${esc(d.kindLabel)}</div>` +
    `</div><button class="link small" data-action="rename"` +
    ` data-value="${esc(JSON.stringify(d.customName ?? ""))}">Rename</button>` +
    `</div>` +
    facts([["Bluetooth name", d.advertisedName], ["Address", d.id]]) +
    body + types +
    `<div class="row" style="margin-top:12px">` +
    `<button class="link small" data-bt="types">Change type</button>` +
    `<button class="link small" data-bt="remove">Remove</button></div></div>`;
}

function renderChihiros() {
  const card = document.getElementById("chihiros");
  const c = state.chihiros;
  card.hidden = !c;
  if (!c) return;
  const status = document.getElementById("bt-status");
  status.textContent = `Bluetooth: ${BT_STATUS[c.bluetooth.status] ??
    c.bluetooth.status}`;
  status.className = "badge " + ({ on: "connected", off: "disconnected",
    unauthorized: "disconnected", unsupported: "disconnected",
    unavailable: "disconnected" }[c.bluetooth.status] ?? "");
  document.getElementById("bt-message").innerHTML = c.bluetooth.message
    ? `<div class="alert">${esc(c.bluetooth.message)}</div>` : "";
  if (holding) return;
  document.getElementById("bt-devices").innerHTML =
    c.devices.map((d) => chihirosView(d, c.kinds)).join("");
}

function renderFound() {
  const el = document.getElementById("bt-found");
  if (found === null) {
    el.innerHTML = `<p class="small muted">Looking for Bluetooth devices…</p>`;
    return;
  }
  const all = document.getElementById("bt-all").checked;
  const shown = found.filter((f) => all ? f.name : f.looksLikeChihiros);
  const kinds = state.chihiros?.kinds ?? [];
  el.innerHTML = shown.map((f) =>
    `<div class="found" data-found="${esc(f.id)}"><div>` +
    `<b>${esc(f.looksLikeChihiros ? f.model : f.name)}</b><div class="small ` +
    `muted">${esc([f.name, f.rssi != null ? `${f.rssi} dBm` : null,
      f.saved ? "already added" : null].filter(Boolean).join(" · "))}` +
    `</div></div>` +
    `<select aria-label="What is this device?">${kinds.map((k) =>
      `<option value="${k.id}"${k.id === f.kind ? " selected" : ""}>` +
      `${esc(k.label)}</option>`).join("")}</select>` +
    `<input type="text" placeholder="${esc(f.model)}"` +
    ` aria-label="Name (optional)" style="min-width:140px;flex:0 1 180px">` +
    `<button data-add>Add</button></div>`).join("") ||
    (found.scanned ? `<p class="small muted">No Chihiros device found. ` +
      `Check that the device is powered and not connected to another ` +
      `phone, then scan again.</p>` : "");
}

function render() {
  const el = document.getElementById("networks");
  el.innerHTML = state.networks.length
    ? state.networks.map(networkView).join("")
    : `<p class="muted">No EHEIM network saved yet. Add one above.</p>`;
  renderChihiros();
}

const chihirosApi = (id, action, value) => api("POST",
  `/api/chihiros/devices/${enc(id)}`, { action, value });

document.getElementById("bt-scan").addEventListener("click", async (e) => {
  const button = e.target;
  button.disabled = true;
  found = null;
  renderFound();
  try {
    const { devices } = await api("POST", "/api/chihiros/scan",
      { seconds: 10 });
    found = devices;
  } catch (err) {
    found = [];
    toast(err.message);
  } finally {
    found.scanned = true;
    button.disabled = false;
    renderFound();
  }
});
document.getElementById("bt-all").addEventListener("change", renderFound);

document.getElementById("bt-found").addEventListener("click", async (e) => {
  const button = e.target.closest("button[data-add]");
  if (!button) return;
  const row = button.closest("[data-found]");
  const advert = found.find((f) => f.id === row.dataset.found);
  button.disabled = true;
  try {
    await api("POST", "/api/chihiros/devices", {
      id: advert.id, name: advert.name,
      kind: row.querySelector("select").value,
      customName: row.querySelector("input").value.trim() || null,
    });
    advert.saved = true;
    renderFound();
  } catch (err) {
    toast(err.message);
    button.disabled = false;
  }
});

const devicesEl = document.getElementById("bt-devices");
devicesEl.addEventListener("click", async (e) => {
  const button = e.target.closest("button");
  const card = e.target.closest("[data-chihiros]");
  if (!button || !card) return;
  const id = card.dataset.chihiros;
  try {
    if (button.dataset.bt === "types") {
      kindOpen[id] = !kindOpen[id];
      renderChihiros();
      return;
    }
    if (button.dataset.bt === "remove") {
      if (!confirm("Remove this device from Aquarium Checker?")) return;
      await api("DELETE", `/api/chihiros/devices/${enc(id)}`);
      return;
    }
    let action = button.dataset.action;
    if (!action) return;
    let value = button.dataset.value ? JSON.parse(button.dataset.value) : null;
    if (action === "rename") {
      const name = prompt("Name in Aquarium Checker (empty: the model name)",
        value ?? "");
      if (name === null) return;
      value = name.trim() || null;
    }
    if (action === "kind") kindOpen[id] = false;
    button.disabled = true;
    await chihirosApi(id, action, value);
  } catch (err) {
    toast(err.message);
  } finally {
    button.disabled = false;
  }
});
devicesEl.addEventListener("pointerdown", (e) => {
  if (e.target.matches("input[type=range]")) holding = true;
});
devicesEl.addEventListener("input", (e) => {
  if (!e.target.matches("input[type=range]")) return;
  e.target.closest(".slider").querySelector("[data-level]").textContent =
    `${e.target.value} %`;
});
// Sends only the final value, as in the app.
devicesEl.addEventListener("change", async (e) => {
  if (!e.target.matches("input[type=range]")) return;
  holding = false;
  const id = e.target.closest("[data-chihiros]").dataset.chihiros;
  try {
    await chihirosApi(id, "brightness",
      { channel: Number(e.target.dataset.channel),
        level: Number(e.target.value) });
  } catch (err) {
    toast(err.message);
  }
  renderChihiros();
});
document.addEventListener("pointerup", () => {
  if (!holding) return;
  // "change" follows when the value changed; otherwise redraw now.
  setTimeout(() => {
    if (holding) {
      holding = false;
      renderChihiros();
    }
  }, 300);
});

document.addEventListener("click", (event) => {
  const button = event.target.closest("button[data-range]");
  if (!button) return;
  const mac = button.closest(".chart").dataset.chart;
  chartRange[mac] = button.dataset.range;
  delete chartPick[mac];
  redrawChart(mac);
});

document.addEventListener("click", async (event) => {
  const button = event.target.closest("button[data-action], button[data-net]");
  if (!button || button.closest("[data-chihiros]")) return;
  const card = button.closest("[data-host]");
  const host = card?.dataset.host;
  try {
    if (button.dataset.net === "forget") {
      if (!confirm(`Forget ${host}?`)) return;
      await api("DELETE", `/api/networks/${enc(host)}`);
      return;
    }
    if (button.dataset.net === "connect") {
      await api("POST", `/api/networks/${enc(host)}/connect`);
      return;
    }
    const mac = card.dataset.mac;
    let action = button.dataset.action;
    let value = button.dataset.value ? JSON.parse(button.dataset.value) : null;
    if (action === "rename") {
      const name = prompt("Name in Aquarium Checker (empty: the EHEIM name)",
        value ?? "");
      if (name === null) return;
      value = name.trim() || null;
    } else if (action === "pause-custom") {
      const text = prompt("Pause the filter for how many minutes? (1–1440)",
        "45");
      if (text === null) return;
      action = "pause";
      value = Number(text);
    }
    button.disabled = true;
    await command(host, mac, action, value);
  } catch (e) {
    toast(e.message);
  } finally {
    button.disabled = false;
  }
});

document.getElementById("add-form").addEventListener("submit", async (e) => {
  e.preventDefault();
  const host = document.getElementById("host").value.trim();
  if (!host) return;
  try {
    await api("POST", "/api/networks", { host });
  } catch (err) {
    toast(err.message);
  }
});

document.getElementById("scan").addEventListener("click", async (e) => {
  const button = e.target;
  const result = document.getElementById("scan-result");
  button.disabled = true;
  result.textContent = "Scanning the local network, this takes a minute…";
  try {
    const { hosts } = await api("POST", "/api/scan");
    if (!hosts.length) {
      result.textContent = "No EHEIM device found on this computer's network.";
    } else {
      result.innerHTML = "Found: " + hosts.map((h) =>
        `<button class="link" data-fill="${esc(h)}">${esc(h)}</button>`)
        .join(", ") + " – click one to fill it in.";
    }
  } catch (err) {
    result.textContent = err.message;
  } finally {
    button.disabled = false;
  }
});

document.getElementById("scan-result").addEventListener("click", (e) => {
  const fill = e.target.closest("[data-fill]");
  if (fill) document.getElementById("host").value = fill.dataset.fill;
});

function listen() {
  const live = document.getElementById("live");
  const socket = new WebSocket(`ws://${location.host}/api/events`);
  socket.onopen = () => {
    live.textContent = "Live";
    live.className = "badge connected";
  };
  socket.onmessage = (m) => {
    state = JSON.parse(m.data);
    render();
  };
  socket.onclose = () => {
    live.textContent = "Server not reachable";
    live.className = "badge disconnected";
    setTimeout(listen, 2000);
  };
}

render();
listen();
// Keep "turns back on in …" current between updates.
setInterval(render, 30000);
</script>
</body>
</html>
''';
