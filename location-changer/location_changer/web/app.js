"use strict";

const token = document.querySelector('meta[name="token"]').content;
const $ = (id) => document.getElementById(id);

const HELP = {
  driver: [
    "Install “Apple Devices” from the Microsoft Store, or iTunes from apple.com.",
    "Open it once, then plug in your iPhone.",
  ],
  no_phone: [
    "Use a cable that carries data. Some only charge.",
    "Unlock your iPhone and tap Trust if it asks.",
  ],
  trust: [
    "Unplug your iPhone, plug it back in and unlock it.",
    "Tap Trust and enter your passcode.",
  ],
  locked: ["Unlock your iPhone and leave it on the Home Screen."],
  developer_mode: [
    "On your iPhone, open Settings > Privacy & Security.",
    "Scroll to the bottom, tap Developer Mode and turn it on.",
    "Let the phone restart, unlock it, then tap Turn On.",
  ],
  internet: ["Check that this PC is online. The files come from Apple and GitHub."],
  unsupported: ["Update to iOS 17.4 or later. On iOS 17.0 to 17.3, put the PC and iPhone on the same Wi-Fi."],
  timeout: ["Unlock your iPhone.", "If it keeps happening, restart it and plug it back in."],
  unknown: [
    "Unplug your iPhone, plug it back in and unlock it.",
    "If it keeps happening, send log.txt from %LOCALAPPDATA%\\LocationChanger.",
  ],
};

let chosen = null;
let state = null;
let settingUp = false;

async function call(path, body) {
  const response = await fetch(path, {
    method: body === undefined ? "GET" : "POST",
    headers: { "X-Token": token, "Content-Type": "application/json" },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  const answer = await response.json();
  if (!response.ok) throw new Error(answer.error || "That didn't work.");
  return answer;
}

// Map

const map = L.map("map", { worldCopyJump: true }).setView([37.3382, -121.8863], 11);
L.tileLayer("https://tile.openstreetmap.org/{z}/{x}/{y}.png", {
  maxZoom: 19,
  attribution: '&copy; <a href="https://www.openstreetmap.org/copyright" target="_blank">OpenStreetMap</a>',
}).addTo(map);
const pin = (kind, size) => L.divIcon({ className: `pin ${kind}`, iconSize: [size, size] });
const chosenPin = L.marker([0, 0], { icon: pin("chosen", 20), draggable: true, title: "Chosen spot", alt: "Chosen spot" });
const livePin = L.marker([0, 0], { icon: pin("live", 18), interactive: false, zIndexOffset: -100 });

function choose(lat, lon, name, move) {
  const spot = L.latLng(lat, lon).wrap();
  chosen = { lat: Number(spot.lat.toFixed(6)), lon: Number(spot.lng.toFixed(6)), name: name || "" };
  chosenPin.setLatLng([chosen.lat, chosen.lon]).addTo(map);
  if (move) map.setView([chosen.lat, chosen.lon], Math.max(map.getZoom(), 15));
  const place = `${chosen.lat.toFixed(5)}, ${chosen.lon.toFixed(5)}`;
  $("spot").textContent = name ? `${name} (${place})` : place;
  $("save").disabled = false;
  draw();
}

map.on("click", (e) => choose(e.latlng.lat, e.latlng.lng));
chosenPin.on("dragend", () => {
  const spot = chosenPin.getLatLng();
  choose(spot.lat, spot.lng);
});

// Status

function draw() {
  if (!state) return;
  const { phase, message, phone, target, applied } = state;
  $("status").dataset.phase = phase;
  $("status-title").textContent = message;
  $("status-detail").textContent = phone ? `${phone.name}, iOS ${phone.ios}` : "";
  const steps = HELP[phase];
  $("help").hidden = !steps;
  if (steps && $("help-steps").dataset.phase !== phase) {
    $("help-steps").dataset.phase = phase;
    $("help-steps").replaceChildren(...steps.map((text) => Object.assign(document.createElement("li"), { textContent: text })));
  }
  const connected = phase === "ready" || phase === "active";
  $("go").disabled = !chosen || !connected;
  $("set-up-app").disabled = !connected || settingUp;
  $("restore").hidden = !target;
  if (applied) livePin.setLatLng(applied).addTo(map);
  else livePin.remove();
}

function showError(text) {
  $("status-title").textContent = text;
}

async function refresh() {
  try {
    state = await call("/api/state");
    draw();
  } catch {
    $("status").dataset.phase = "stopped";
    showError("The app has stopped. Close this window and open it again.");
    $("go").disabled = true;
  }
}

async function act(path, body) {
  try {
    state = await call(path, body);
    draw();
    setTimeout(refresh, 250);
  } catch (error) {
    showError(error.message);
  }
}

$("go").addEventListener("click", () => act("/api/go", { lat: chosen.lat, lon: chosen.lon }));
$("restore").addEventListener("click", () => act("/api/restore", {}));
$("retry").addEventListener("click", () => act("/api/retry", {}));

// The iPhone app

$("set-up-app").addEventListener("click", async () => {
  settingUp = true;
  draw();
  $("app-status").textContent = "Setting up. Keep your iPhone unlocked.";
  try {
    await call("/api/set-up-app", {});
    $("app-status").textContent = "Done. Open Location Changer on your iPhone to finish there.";
  } catch (error) {
    $("app-status").textContent = error.message;
  }
  settingUp = false;
  draw();
});

// Search

function pickRow(text, onPick) {
  const row = document.createElement("li");
  row.className = "pick";
  const button = Object.assign(document.createElement("button"), { type: "button", textContent: text });
  button.addEventListener("click", onPick);
  row.append(button);
  return row;
}

function note(text) {
  const row = Object.assign(document.createElement("li"), { className: "note", textContent: text });
  $("results").replaceChildren(row);
}

$("search").addEventListener("submit", async (event) => {
  event.preventDefault();
  const query = $("query").value.trim();
  if (!query) return;
  const pair = query.match(/^\(?\s*(-?\d+(?:\.\d+)?)\s*[,\s]\s*(-?\d+(?:\.\d+)?)\s*\)?$/);
  if (pair && Math.abs(pair[1]) <= 90 && Math.abs(pair[2]) <= 180) {
    $("results").replaceChildren();
    choose(Number(pair[1]), Number(pair[2]), "", true);
    return;
  }
  note("Searching…");
  try {
    const url = new URL("https://nominatim.openstreetmap.org/search");
    url.search = new URLSearchParams({ q: query, format: "jsonv2", limit: "5" });
    const response = await fetch(url);
    if (!response.ok) throw new Error();
    const found = await response.json();
    if (!found.length) return note("Nothing found. Try adding the city.");
    $("results").replaceChildren(...found.map((place) => pickRow(place.display_name, () => {
      $("results").replaceChildren();
      choose(Number(place.lat), Number(place.lon), place.name || place.display_name.split(",")[0], true);
    })));
  } catch {
    note("Search isn't available right now. You can still click the map.");
  }
});

// Saved places

function drawPlaces(places) {
  $("saved").hidden = !places.length;
  $("places").replaceChildren(...places.map((place) => {
    const row = pickRow(place.name, () => choose(place.lat, place.lon, place.name, true));
    const remove = Object.assign(document.createElement("button"), { type: "button", className: "remove", textContent: "Remove" });
    remove.setAttribute("aria-label", `Remove ${place.name}`);
    remove.addEventListener("click", async () => drawPlaces(await call("/api/places/remove", { name: place.name })));
    row.append(remove);
    return row;
  }));
}

$("save").addEventListener("click", async () => {
  try {
    drawPlaces(await call("/api/places/add", chosen));
  } catch (error) {
    showError(error.message);
  }
});

window.addEventListener("pagehide", () => navigator.sendBeacon("/api/bye", token));
call("/api/places").then(drawPlaces).catch(() => {});
refresh();
setInterval(refresh, 1000);
