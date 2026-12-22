/**
 * Save4Two web companion sketch.
 * Talks to the shipping iPhone app's Production public CloudKit database.
 * Does not modify the iOS app. Live iCloud access is not claimed unless a token works.
 */

const CONTAINER_ID = "iCloud.com.chrisfleck.ToDo42";
const ENVIRONMENT = "production";
const TOKEN_KEY = "save4two.ckApiToken";
const PAIR_KEY = "save4two.pair";

/** iOS ItemCategory.defaultTitle — used to ignore factory strings in CloudKit JSON. */
const FACTORY_CATEGORY_TITLES = {
  places: "Bed 4 Two",
  fun: "Fun 4 Two",
  eats: "Table 4 Two",
  projects: "Projects 4 Two",
  recipe: "Recipe 4 Two",
  health: "Health Tips 4 Two",
  vegasTrip: "Vegas Trip 4 Two",
  londonTrip: "London Trip 4 Two",
  dcTrip: "DC Trip 4 Two",
};

const CATEGORIES = [
  { raw: "places", title: "Bed 4 Two", page: 0, color: "var(--places)", icon: "🛏️" },
  { raw: "fun", title: "Fun 4 Two", page: 0, color: "var(--fun)", icon: "⛵" },
  { raw: "eats", title: "Table 4 Two", page: 0, color: "var(--eats)", icon: "🍴" },
  { raw: "projects", title: "Projects 4 Two", page: 1, color: "var(--projects)", icon: "🏠" },
  { raw: "recipe", title: "Recipe 4 Two", page: 1, color: "var(--recipe)", icon: "🍳" },
  { raw: "health", title: "Health Tips 4 Two", page: 1, color: "var(--health)", icon: "❤️" },
  { raw: "vegasTrip", title: "Vegas Trip 4 Two", page: 2, color: "var(--trip)", icon: "✈️" },
  { raw: "londonTrip", title: "Dade City 4 Two", page: 2, color: "var(--trip)", icon: "✈️" },
  { raw: "dcTrip", title: "DC Trip 4 Two", page: 2, color: "var(--trip)", icon: "✈️" },
];

const PAGES = [
  ["places", "fun", "eats"],
  ["projects", "recipe", "health"],
  ["vegasTrip", "londonTrip", "dcTrip"],
];

const state = {
  token: "",
  user: null,
  pairID: "",
  inviteCode: "",
  seat: "deena",
  hostName: "",
  guestName: "",
  categoryTitles: {},
  items: [],
  page: 0,
  category: "places",
  selected: null,
  ckReady: false,
  preview: false,
  publicView: false,
};

/** recordName values with a CloudKit write currently in flight. */
const pendingItemSaves = new Set();

const $ = (id) => document.getElementById(id);

function recordChangeTagOf(record) {
  if (!record || typeof record !== "object") return "";
  const tag =
    record.recordChangeTag ||
    record.changeTag ||
    record._recordChangeTag ||
    (typeof record.getRecordChangeTag === "function" ? record.getRecordChangeTag() : "");
  return tag ? String(tag) : "";
}

function rememberChangeTag(record) {
  const name = record?.recordName;
  const tag = recordChangeTagOf(record);
  if (!name || !tag) return;
  const item = state.items.find((row) => row.recordName === name);
  if (item) item.changeTag = tag;
  if (state.selected?.recordName === name) state.selected.changeTag = tag;
}

function applyServerItemRecord(record) {
  if (!record?.recordName) return;
  rememberChangeTag(record);
  const item = state.items.find((row) => row.recordName === record.recordName);
  if (!item || !record.fields) return;
  if (record.fields.chrisHearted !== undefined) {
    item.chrisHearted = intFlag(fieldValue(record, "chrisHearted"));
  }
  if (record.fields.deenaHearted !== undefined) {
    item.deenaHearted = intFlag(fieldValue(record, "deenaHearted"));
  }
  if (record.fields.isDone !== undefined) {
    item.isDone = intFlag(fieldValue(record, "isDone"));
  }
  if (state.selected?.recordName === item.recordName) {
    state.selected.chrisHearted = item.chrisHearted;
    state.selected.deenaHearted = item.deenaHearted;
    state.selected.isDone = item.isDone;
    state.selected.changeTag = item.changeTag;
  }
}

function show(id) {
  for (const screen of ["setup-screen", "auth-screen", "pair-screen", "public-error-screen", "home-screen"]) {
    $(screen)?.classList.toggle("hidden", screen !== id);
  }
}

function setStatus(id, message, kind = "") {
  const el = $(id);
  el.textContent = message || "";
  el.className = "status" + (kind ? ` ${kind}` : "");
}

function fieldValue(record, name) {
  const field = record?.fields?.[name];
  if (field === undefined || field === null) {
    if (record && record[name] !== undefined && record[name] !== null) return record[name];
    return undefined;
  }
  if (typeof field === "object" && "value" in field) return field.value;
  return field;
}

function intFlag(value) {
  if (value === true || value === 1 || value === "1") return true;
  if (value && typeof value === "object" && "value" in value) {
    return intFlag(value.value);
  }
  const n = Number(value);
  return Number.isFinite(n) && n !== 0;
}

function typedField(key, value) {
  if (value === undefined || value === null) return null;
  if (value instanceof Date) {
    return { value: value.getTime(), type: "TIMESTAMP" };
  }
  if (["chrisHearted", "deenaHearted", "isDone"].includes(key)) {
    return { value: intFlag(value) ? 1 : 0, type: "INT64" };
  }
  if (key === "sortOrder") {
    const n = Number(typeof value === "object" && value && "value" in value ? value.value : value);
    return { value: Number.isFinite(n) ? n : 0, type: "INT64" };
  }
  if (["createdAt", "updatedAt"].includes(key)) {
    const ms = value instanceof Date ? value.getTime() : Number(value);
    if (Number.isFinite(ms) && ms > 0) return { value: ms, type: "TIMESTAMP" };
    return null;
  }
  return { value: value };
}

function heartSVG(filled) {
  const fill = filled ? "#eb4773" : "none";
  const stroke = filled ? "#eb4773" : "#c4c4cc";
  return `<svg class="heart-icon" viewBox="0 0 24 24" aria-hidden="true"><path d="M12.1 21s-6.6-4.35-9.15-8.1C1.2 10.2 1.35 7.05 3.6 5.4 5.55 3.95 8.1 4.35 9.6 6.15L12 8.7l2.4-2.55c1.5-1.8 4.05-2.2 6-0.75 2.25 1.65 2.4 4.8.65 7.5C18.7 16.65 12.1 21 12.1 21z" fill="${fill}" stroke="${stroke}" stroke-width="1.8" stroke-linejoin="round"/></svg>`;
}

/** Matches iOS DoneCheckButton: checkmark.circle.fill vs circle. */
function doneMarkSVG(isDone) {
  if (isDone) {
    return `<svg class="done-mark" viewBox="0 0 24 24" aria-hidden="true"><circle cx="12" cy="12" r="10" fill="#7aa2ff"/><path d="M7.2 12.3l3.1 3.2 6.5-6.6" fill="none" stroke="#0b1220" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"/></svg>`;
  }
  return `<svg class="done-mark" viewBox="0 0 24 24" aria-hidden="true"><circle cx="12" cy="12" r="9.1" fill="none" stroke="rgba(196,196,204,0.72)" stroke-width="1.85"/></svg>`;
}

function attachDoneCheck(parent, item, { labeled = false, fromList = false } = {}) {
  const interactive = !state.publicView;
  const el = document.createElement(interactive ? "button" : "div");
  if (interactive) el.type = "button";
  el.className = "done-check" + (item.isDone ? " on" : "") + (fromList ? " compact" : "");
  el.setAttribute("aria-label", "Done");
  el.setAttribute("aria-pressed", item.isDone ? "true" : "false");
  if (!interactive) el.setAttribute("aria-disabled", "true");
  el.innerHTML = `${doneMarkSVG(item.isDone)}${labeled ? `<span class="caption">Done</span>` : ""}`;
  if (interactive && pendingItemSaves.has(item.recordName)) el.disabled = true;
  if (interactive) {
    el.addEventListener("click", (event) => {
      event.preventDefault();
      event.stopPropagation();
      toggleVote(item, "done", { fromList });
    });
  }
  parent.appendChild(el);
  return el;
}

function parseCatalog(raw) {
  const live = [];
  const deleted = new Set();
  for (const part of String(raw || "").split(",")) {
    const token = part.trim();
    if (!token) continue;
    if (token.startsWith("x:")) {
      const id = token.slice(2);
      if (id) deleted.add(id.toUpperCase());
      continue;
    }
    live.push(token);
  }
  return { live, deleted };
}

function classifyRecord(record) {
  const name = record.recordName || "";
  if (/^extra\d?-/.test(name) || name.startsWith("extra-")) return "extraPhoto";
  if (name.startsWith("item-")) return "listItem";
  const title = String(fieldValue(record, "title") || "").trim();
  const sort = Number(fieldValue(record, "sortOrder") ?? 0);
  if (sort < 0 || !title) return "extraPhoto";
  return "listItem";
}

function extraSlotFromName(name) {
  const match = String(name || "").match(/^extra(\d+)?-/i);
  if (!match) return null;
  return match[1] ? Number(match[1]) : 1;
}

function extraRecordNames(itemID) {
  const names = [];
  for (const id of new Set([String(itemID), String(itemID).toUpperCase(), String(itemID).toLowerCase()])) {
    names.push(`extra-${id}`);
    for (let slot = 2; slot <= 9; slot++) names.push(`extra${slot}-${id}`);
  }
  return names;
}

/** CloudKit asset URLs include a `${f}` filename placeholder and are often fully encoded. */
function resolveAssetURL(asset, fileName = "photo.jpg") {
  if (!asset) return "";
  if (typeof asset === "string") {
    let url = asset;
    try {
      if (/%3A%2F%2F/i.test(url) || /%24%7Bf%7D/i.test(url)) url = decodeURIComponent(url);
    } catch {
      // Keep the original string if it is not encoded.
    }
    const name = encodeURIComponent(fileName);
    return url.split("${f}").join(name).replace(/%24%7Bf%7D/gi, name);
  }
  if (typeof asset !== "object") return "";
  const raw = asset.downloadURL || asset.downloadUrl;
  if (typeof raw === "function") {
    try {
      return resolveAssetURL(raw.call(asset), fileName);
    } catch {
      return "";
    }
  }
  if (typeof raw === "string" && raw) return resolveAssetURL(raw, fileName);
  if (asset.value !== undefined) return resolveAssetURL(asset.value, fileName);
  return "";
}

function recordAssetURL(record) {
  const fileName = `${record?.recordName || "photo"}.jpg`;
  const field = record?.fields?.image;
  return (
    resolveAssetURL(field, fileName) ||
    resolveAssetURL(fieldValue(record, "image"), fileName) ||
    resolveAssetURL(record?.fields?.image2, fileName) ||
    resolveAssetURL(fieldValue(record, "image2"), fileName)
  );
}

function uniqueURLs(urls) {
  const seen = new Set();
  const out = [];
  for (const url of urls) {
    if (!url || seen.has(url)) continue;
    seen.add(url);
    out.push(url);
  }
  return out;
}

function photoElement(url, className) {
  const img = document.createElement("img");
  img.className = className;
  img.alt = "";
  img.referrerPolicy = "no-referrer";
  img.decoding = "async";
  img.src = url;
  return img;
}

function itemLink(item) {
  const raw = String(item?.urlString || "").trim();
  if (!raw) return "";
  try {
    const url = new URL(raw, location.href);
    if (url.protocol !== "http:" && url.protocol !== "https:") return "";
    return url.href;
  } catch {
    return "";
  }
}

function wrapPhotoLink(node, item) {
  const href = itemLink(item);
  if (!href || !node) return node;
  const a = document.createElement("a");
  a.href = href;
  a.target = "_blank";
  a.rel = "noopener noreferrer";
  a.className = "photo-link";
  a.addEventListener("click", (event) => event.stopPropagation());
  a.appendChild(node);
  return a;
}

function extraPhotosBeyondPrimary(item) {
  const primary = item.imageURL || "";
  return uniqueURLs(item.extraURLs || []).filter((url) => url && url !== primary);
}

function heartLabelsHTML(item) {
  return `<div class="card-hearts">
    <span class="heart-label">${heartSVG(item.chrisHearted)} ${escapeHTML(primaryName())}</span>
    <span class="heart-label">${heartSVG(item.deenaHearted)} ${escapeHTML(partnerName())}</span>
  </div>`;
}

/** Copy Production-safe fields so a web save cannot drop title/notes/photo. */
function productionItemFields(record, overlay = {}) {
  const keys = [
    "itemID", "pairID", "title", "urlString", "notes", "categoryRaw",
    "chrisHearted", "deenaHearted", "isDone", "sortOrder",
    "createdAt", "updatedAt", "lastEditor", "notifyKind",
  ];
  const fields = {};
  for (const key of keys) {
    const value = overlay[key] !== undefined ? overlay[key] : fieldValue(record, key);
    if (value === undefined || value === null) continue;
    if (key === "image") continue;
    const typed = typedField(key, value);
    if (typed) fields[key] = typed;
  }
  return fields;
}

function parseItem(record) {
  if (classifyRecord(record) !== "listItem") return null;
  const notify = String(fieldValue(record, "notifyKind") || "").toLowerCase();
  if (notify === "delete") return null;
  const id = String(fieldValue(record, "itemID") || "")
    .replace(/^item-/i, "") || record.recordName.replace(/^item-/i, "");
  const cats = String(fieldValue(record, "categoryRaw") || "places")
    .split(",")
    .map((s) => s.trim())
    .filter(Boolean);
  return {
    id,
    recordName: record.recordName,
    title: String(fieldValue(record, "title") || "").trim(),
    urlString: String(fieldValue(record, "urlString") || "").trim(),
    notes: String(fieldValue(record, "notes") || ""),
    categoryRaw: cats[0] || "places",
    categories: cats.length ? cats : ["places"],
    chrisHearted: intFlag(fieldValue(record, "chrisHearted")),
    deenaHearted: intFlag(fieldValue(record, "deenaHearted")),
    isDone: intFlag(fieldValue(record, "isDone")),
    sortOrder: Number(fieldValue(record, "sortOrder") ?? 0),
    createdAt: fieldValue(record, "createdAt") || record.createdAt || 0,
    updatedAt: fieldValue(record, "updatedAt") || record.modifiedAt || 0,
    lastEditor: String(fieldValue(record, "lastEditor") || ""),
    imageURL: recordAssetURL(record),
    extraURLs: [],
    changeTag: recordChangeTagOf(record),
  };
}

function heartCount(item) {
  return (item.chrisHearted ? 1 : 0) + (item.deenaHearted ? 1 : 0);
}

function ranked(items) {
  return [...items].sort((a, b) => {
    if (a.isDone !== b.isDone) return a.isDone ? 1 : -1;
    const ha = heartCount(a);
    const hb = heartCount(b);
    if (ha !== hb) return hb - ha;
    const sa = Number(a.sortOrder);
    const sb = Number(b.sortOrder);
    if (Number.isFinite(sa) && Number.isFinite(sb) && sa !== sb) return sa - sb;
    const ca = new Date(a.createdAt).getTime() || 0;
    const cb = new Date(b.createdAt).getTime() || 0;
    if (ca !== cb) return cb - ca;
    return String(a.id).localeCompare(String(b.id));
  });
}

function categoryTitle(raw) {
  const custom = state.categoryTitles[raw];
  if (custom) return custom;
  return CATEGORIES.find((c) => c.raw === raw)?.title || raw;
}

function primaryName() {
  return state.hostName || "Primary";
}

function partnerName() {
  return state.guestName || "Partner";
}

function applyConfigText(text) {
  try {
    new Function(text)();
  } catch {
    const match = String(text || "").match(/apiToken\s*:\s*"([\s\S]*?)"/);
    if (!match) return false;
    window.SAVE4TWO_CLOUDKIT = {
      containerIdentifier: window.SAVE4TWO_CLOUDKIT?.containerIdentifier || CONTAINER_ID,
      environment: window.SAVE4TWO_CLOUDKIT?.environment || ENVIRONMENT,
      apiToken: match[1],
    };
  }
  const token = sanitizeToken(window.SAVE4TWO_CLOUDKIT?.apiToken);
  if (!token || token === "PASTE_WEB_API_TOKEN") {
    if (window.SAVE4TWO_CLOUDKIT) window.SAVE4TWO_CLOUDKIT.apiToken = "";
    return false;
  }
  window.SAVE4TWO_CLOUDKIT.apiToken = token;
  return true;
}

async function loadConfigFile(name) {
  try {
    const res = await fetch(name, { cache: "no-store" });
    if (!res.ok) return false;
    return applyConfigText(await res.text());
  } catch {
    return false;
  }
}

async function loadLocalConfig() {
  await loadConfigFile("config.js");
  if (!sanitizeToken(window.SAVE4TWO_CLOUDKIT?.apiToken)) {
    await loadConfigFile("config.local.js");
  }
}

function hasBakedToken() {
  return Boolean(sanitizeToken(window.SAVE4TWO_CLOUDKIT?.apiToken));
}

function readToken() {
  const fromWindow = sanitizeToken(window.SAVE4TWO_CLOUDKIT?.apiToken);
  if (fromWindow && fromWindow !== "PASTE_WEB_API_TOKEN") return fromWindow;
  return sanitizeToken(sessionStorage.getItem(TOKEN_KEY));
}

function ck() {
  const container = window.CloudKit.getDefaultContainer();
  return {
    container,
    db: container.publicCloudDatabase,
  };
}

function loadCloudKitScript() {
  return new Promise((resolve, reject) => {
    if (window.CloudKit) {
      resolve();
      return;
    }
    const script = document.createElement("script");
    script.src = "https://cdn.apple-cloudkit.com/ck/2/cloudkit.js";
    script.async = true;
    window.addEventListener("cloudkitloaded", () => resolve(), { once: true });
    script.onerror = () => reject(new Error("Could not load CloudKit JS from Apple."));
    document.head.appendChild(script);
  });
}

function sanitizeToken(raw) {
  return String(raw || "")
    .replace(/\s+/g, "")
    .replace(/^['"]|['"]$/g, "");
}

async function configureCloudKit(token, options = {}) {
  await loadCloudKitScript();
  if (state.ckReady && window.CloudKit?.getDefaultContainer) {
    return;
  }
  const apiTokenAuth = {
    apiToken: token,
    persist: !options.publicView,
  };
  if (!options.publicView) {
    apiTokenAuth.signInButton = { id: "apple-sign-in-button", theme: "black" };
    apiTokenAuth.signOutButton = { id: "apple-sign-out-button", theme: "black" };
  }
  window.CloudKit.configure({
    containers: [
      {
        containerIdentifier: window.SAVE4TWO_CLOUDKIT?.containerIdentifier || CONTAINER_ID,
        apiTokenAuth,
        environment: window.SAVE4TWO_CLOUDKIT?.environment || ENVIRONMENT,
      },
    ],
  });
  state.ckReady = true;
}

function publicViewParam() {
  return new URLSearchParams(location.search).get("view");
}

function publicViewTitleParam() {
  const title = new URLSearchParams(location.search).get("title");
  return title ? title.trim() : "";
}

/** Accept a 6-digit invite code, a bare UUID, or `pair-<uuid>`. */
function parseViewTarget(raw) {
  const value = String(raw || "").trim();
  if (!value) return null;
  const compact = value.replace(/\s+/g, "");
  const digits = compact.replace(/\D/g, "");
  if (/^\d{6}$/.test(compact) || (digits.length === 6 && compact.length <= 8)) {
    return { kind: "code", code: digits.slice(0, 6) };
  }
  const pairID = compact.replace(/^pair-/i, "");
  return pairID ? { kind: "pair", pairID } : null;
}

function cleanPairName(raw) {
  const name = String(raw || "").trim();
  if (!name) return "";
  if (/^public list$/i.test(name)) return "";
  return name;
}

function publicListNames() {
  const host = cleanPairName(state.hostName);
  const guest = cleanPairName(state.guestName);
  if (host && guest) return `${host} & ${guest}`;
  const custom = cleanPairName(
    String(publicViewTitleParam() || "").replace(/\s*public list\s*$/i, "").trim()
  );
  if (custom) return custom;
  if (host) return host;
  if (guest) return guest;
  return "";
}

function publicListTitle() {
  const names = publicListNames();
  if (!names) return "Public list";
  if (/\bpublic list\b/i.test(names)) return names;
  return `${names} public list`;
}

function publicCategoryRaws() {
  const present = new Set();
  for (const item of state.items) {
    for (const raw of item.categories || []) present.add(raw);
    if (item.categoryRaw) present.add(item.categoryRaw);
  }
  const knownOrder = PAGES.flat();
  const known = knownOrder.filter((raw) => present.has(raw));
  const extras = [...present].filter((raw) => !knownOrder.includes(raw));
  extras.sort((a, b) => categoryTitle(a).localeCompare(categoryTitle(b)));
  const ordered = [...known, ...extras];
  return ordered.length ? ordered : knownOrder.slice(0, 3);
}

function publicViewLink() {
  const url = new URL(location.href);
  url.search = "";
  const view = state.inviteCode || state.pairID;
  if (view) url.searchParams.set("view", view);
  const title = publicViewTitleParam();
  if (title) url.searchParams.set("title", title);
  return url.toString();
}

async function fetchRecords(names) {
  const { db } = ck();
  const unique = [...new Set(names.filter(Boolean))];
  const records = [];
  for (let i = 0; i < unique.length; i += 40) {
    const slice = unique.slice(i, i + 40);
    const response = await db.fetchRecords(slice);
    const rows = response.records || response || [];
    for (const row of rows) {
      if (row && !row.serverErrorCode && row.recordName) {
        rememberChangeTag(row);
        records.push(row);
      }
    }
  }
  return records;
}

async function fetchOne(recordName) {
  const rows = await fetchRecords([recordName]);
  if (!rows.length) {
    throw new Error(`CloudKit has no record named ${recordName}.`);
  }
  return rows[0];
}

async function performQuery(query) {
  const { db } = ck();
  const response = await db.performQuery(query);
  const rows = response.records || [];
  return rows.filter((row) => {
    if (!row || row.serverErrorCode || !row.recordName) return false;
    rememberChangeTag(row);
    return true;
  });
}

async function lookupPairRecord(pairID) {
  const id = String(pairID || "").replace(/^pair-/i, "").trim();
  if (!id) throw new Error("Missing list id.");
  const names = [...new Set([`pair-${id}`, `pair-${id.toUpperCase()}`, `pair-${id.toLowerCase()}`])];
  const rows = await fetchRecords(names);
  if (rows.length) return rows[0];
  try {
    const queried = await performQuery({
      recordType: "TDPair",
      resultsLimit: 1,
      filterBy: [
        {
          comparator: "EQUALS",
          fieldName: "recordName",
          fieldValue: { value: `pair-${id}` },
        },
      ],
    });
    if (queried.length) return queried[0];
  } catch {
    // pairID field query is the next fallback.
  }
  throw new Error(`No shared list found for ${id}.`);
}

async function queryItemsByPairID(pairID) {
  try {
    return await performQuery({
      recordType: "TDItem",
      filterBy: [
        {
          comparator: "EQUALS",
          fieldName: "pairID",
          fieldValue: { value: pairID },
        },
      ],
    });
  } catch {
    return [];
  }
}

function factoryCategoryTitle(raw) {
  return FACTORY_CATEGORY_TITLES[raw] || CATEGORIES.find((c) => c.raw === raw)?.title || "";
}

function parseCategoryTitlesMap(raw) {
  if (!raw) return {};
  let payload = raw;
  if (typeof raw === "string") {
    const trimmed = raw.trim();
    if (!trimmed) return {};
    try {
      payload = JSON.parse(trimmed);
    } catch {
      return {};
    }
  }
  if (!payload || typeof payload !== "object" || Array.isArray(payload)) return {};
  const titles = payload.titles && typeof payload.titles === "object" && !Array.isArray(payload.titles)
    ? payload.titles
    : payload;
  const out = {};
  for (const [key, value] of Object.entries(titles)) {
    if (key === "updatedAt" || key === "titles") continue;
    const title = String(value ?? "").trim();
    if (!title) continue;
    // Same rule as iOS CategoryNames.applyRemoteJSON: factory strings are not renames.
    if (title === factoryCategoryTitle(key)) continue;
    out[key] = title;
  }
  return out;
}

function applyCategoryJSON(raw) {
  state.categoryTitles = parseCategoryTitlesMap(raw);
}

async function openPairByCode(code) {
  const trimmed = String(code || "").replace(/\D/g, "");
  if (trimmed.length !== 6) throw new Error("Enter the 6-digit invite code from the iPhone.");
  const codeRecord = await fetchOne(`code-${trimmed}`);
  const pairID = fieldValue(codeRecord, "pairID");
  if (!pairID) throw new Error("That code has no pairID.");
  await loadPair(pairID, trimmed);
}

async function loadPair(pairID, inviteCode) {
  const id = String(pairID || "").replace(/^pair-/i, "").trim();
  const pair = await lookupPairRecord(id);
  const catalog = parseCatalog(fieldValue(pair, "itemIDs"));
  applyCategoryJSON(
    fieldValue(pair, "categoryTitlesJSON") ||
      fieldValue(pair, "categoryTitles") ||
      ""
  );
  const extraDeleted = String(fieldValue(pair, "deletedIDs") || "")
    .split(",")
    .map((s) => s.trim().toUpperCase())
    .filter(Boolean);
  extraDeleted.forEach((deletedID) => catalog.deleted.add(deletedID));

  const names = catalog.live.flatMap((itemID) => {
    const itemUUID = String(itemID || "").replace(/^item-/i, "");
    if (!itemUUID) return [];
    const prefixed = String(itemID).startsWith("item-") ? String(itemID) : `item-${itemUUID}`;
    return [...new Set([
      prefixed,
      `item-${itemUUID}`,
      `item-${itemUUID.toUpperCase()}`,
      `item-${itemUUID.toLowerCase()}`,
    ])];
  });
  // Always merge a pairID query. If the catalog is stale, new-category clones
  // can exist in CloudKit and still be missing from pair.itemIDs.
  const [records, queried] = await Promise.all([
    fetchRecords(names),
    queryItemsByPairID(id),
  ]);
  const byID = new Map();
  for (const record of [...records, ...queried]) {
    const item = parseItem(record);
    if (!item || catalog.deleted.has(item.id.toUpperCase())) continue;
    byID.set(item.id.toUpperCase(), item);
  }

  state.pairID = id;
  state.inviteCode = inviteCode || state.inviteCode;
  state.hostName = String(fieldValue(pair, "hostName") || "").trim();
  state.guestName = String(fieldValue(pair, "guestName") || "").trim();
  state.items = [...byID.values()];
  if (!state.publicView) {
    sessionStorage.setItem(
      PAIR_KEY,
      JSON.stringify({
        pairID: id,
        inviteCode: state.inviteCode,
        seat: state.seat,
      })
    );
  }
}

function renderTabs() {
  const tabs = $("tabs");
  tabs.innerHTML = "";
  const raws = state.publicView ? publicCategoryRaws() : PAGES[state.page];
  if (state.publicView && !raws.includes(state.category)) {
    state.category = raws[0];
  }
  for (const raw of raws) {
    const btn = document.createElement("button");
    btn.className = "tab" + (raw === state.category ? " active" : "");
    btn.type = "button";
    btn.textContent = categoryTitle(raw);
    btn.addEventListener("click", () => {
      state.category = raw;
      renderHome();
    });
    tabs.appendChild(btn);
  }
  const dots = $("dots");
  dots.innerHTML = "";
  if (state.publicView) return;
  PAGES.forEach((_, index) => {
    const dot = document.createElement("button");
    dot.className = "dot" + (index === state.page ? " active" : "");
    dot.type = "button";
    dot.setAttribute("aria-label", `Category page ${index + 1}`);
    dot.addEventListener("click", () => {
      state.page = index;
      state.category = PAGES[index][0];
      renderHome();
    });
    dots.appendChild(dot);
  });
}

function categoryIcon(raw) {
  return CATEGORIES.find((c) => c.raw === raw)?.icon || "♡";
}

function renderList() {
  const list = $("list");
  list.innerHTML = "";
  const rows = ranked(
    state.items.filter((item) => item.categories.includes(state.category) || item.categoryRaw === state.category)
  );
  if (!rows.length) {
    const empty = document.createElement("div");
    empty.className = "empty";
    empty.textContent = state.publicView
      ? "This shared list doesn’t have items yet."
      : "No items on this list yet. Add one, or pull to refresh after the iPhone syncs.";
    list.appendChild(empty);
    return;
  }
  for (const item of rows) {
    const card = document.createElement("article");
    card.className = "card" + (item.isDone ? " done" : "");
    card.tabIndex = 0;
    card.setAttribute("role", "button");
    if (item.imageURL) {
      card.appendChild(wrapPhotoLink(photoElement(item.imageURL, "thumb"), item));
    } else {
      const fallback = document.createElement("div");
      fallback.className = "thumb-fallback";
      fallback.setAttribute("aria-hidden", "true");
      fallback.textContent = categoryIcon(item.categoryRaw);
      card.appendChild(fallback);
    }
    const body = document.createElement("div");
    body.className = "card-body";
    body.innerHTML = `
      <div class="card-title">${escapeHTML(item.title || "Untitled")}</div>
      ${item.notes ? `<div class="card-notes">${escapeHTML(item.notes)}</div>` : ""}
      ${heartLabelsHTML(item)}`;
    card.appendChild(body);
    attachDoneCheck(card, item, { labeled: false, fromList: true });
    card.addEventListener("click", () => openDetail(item.id));
    card.addEventListener("keydown", (event) => {
      if (event.key === "Enter" || event.key === " ") {
        event.preventDefault();
        openDetail(item.id);
      }
    });
    list.appendChild(card);
  }
}

function renderHome() {
  show("home-screen");
  document.body.classList.toggle("public-view", state.publicView);
  $("share-footer")?.classList.toggle("hidden", !state.publicView);
  $("copy-public-link")?.classList.toggle("hidden", state.publicView || !state.pairID);
  $("add-btn")?.classList.toggle("hidden", state.publicView);
  $("switch-pair")?.classList.toggle("hidden", state.publicView);
  if (state.publicView) {
    const title = publicListTitle();
    document.title = title;
    $("public-heading").classList.remove("hidden");
    $("public-heading").textContent = title;
    $("pair-meta").textContent = "";
  } else {
    document.title = "Save 4 Two";
    $("public-heading")?.classList.add("hidden");
    const seatLabel = state.seat === "chris" ? "Primary seat" : "Partner seat";
    $("pair-meta").innerHTML = `<span class="pair-person">${escapeHTML(primaryName())} ${heartSVG(true)}</span><span class="pair-person">${escapeHTML(partnerName())} ${heartSVG(true)}</span><br>${escapeHTML(seatLabel)} · code ${escapeHTML(state.inviteCode || "saved")}`;
  }
  renderTabs();
  renderList();
}

async function fetchExtraPhotoURLs(itemID) {
  const records = await fetchRecords(extraRecordNames(itemID));
  return records
    .map((record) => ({
      slot: extraSlotFromName(record.recordName) || 99,
      url: recordAssetURL(record),
    }))
    .filter((row) => row.url)
    .sort((a, b) => a.slot - b.slot)
    .map((row) => row.url);
}

function renderDetail(item) {
  const body = $("detail-body");
  const extrasOnly = extraPhotosBeyondPrimary(item);
  const primaryURL = item.imageURL || "";
  const heroURL = primaryURL || extrasOnly[0] || "";
  const memoryURLs = primaryURL ? extrasOnly : extrasOnly.slice(1);
  const photo = heroURL
    ? `<div class="hero-gallery">
         <div id="detail-photo-main"></div>
         ${memoryURLs.length ? `<div class="memories-block">
           <hr class="memories-rule" />
           <p class="memories-label">Memories</p>
         </div>
         <div id="detail-photo-extras"></div>` : ""}
       </div>`
    : `<div class="hero-empty">${categoryIcon(item.categoryRaw)}</div>`;
  const href = itemLink(item);
  const link = href
    ? `<a class="link-out" href="${escapeAttr(href)}" target="_blank" rel="noopener noreferrer">Open link</a>`
    : "";
  const notes = item.notes
    ? `<div class="notes-block"><h3>Notes</h3><p>${escapeHTML(item.notes)}</p></div>`
    : "";
  const hint = state.publicView
    ? ""
    : `<p class="hint">Tap the heart under your name. This tab is the ${state.seat === "chris" ? "primary" : "partner"} seat, so it saves that person’s heart only — same as the iPhone.</p>`;
  const votes = state.publicView
    ? `<div class="votes">${heartLabelsHTML(item)}<div id="detail-done"></div></div>`
    : `<div class="votes">
      <button type="button" class="vote ${item.chrisHearted ? "on-heart" : ""}" data-vote="chris">
        <span class="glyph">${heartSVG(item.chrisHearted)}</span>
        <span class="caption">${escapeHTML(primaryName())}</span>
      </button>
      <button type="button" class="vote ${item.deenaHearted ? "on-heart" : ""}" data-vote="deena">
        <span class="glyph">${heartSVG(item.deenaHearted)}</span>
        <span class="caption">${escapeHTML(partnerName())}</span>
      </button>
      <div id="detail-done"></div>
    </div>
    ${hint}`;
  body.innerHTML = `
    ${photo}
    <h2 class="detail-title">${escapeHTML(item.title || "Untitled")}</h2>
    ${votes}
    ${link}
    ${notes}
    <p class="status" id="detail-status"></p>
  `;
  const main = body.querySelector("#detail-photo-main");
  const extras = body.querySelector("#detail-photo-extras");
  if (main && heroURL) {
    main.appendChild(wrapPhotoLink(photoElement(heroURL, "hero-photo"), item));
  }
  if (extras) {
    memoryURLs.forEach((url) => {
      extras.appendChild(wrapPhotoLink(photoElement(url, "extra-photo"), item));
    });
  }
  const doneSlot = body.querySelector("#detail-done");
  if (doneSlot) attachDoneCheck(doneSlot, item, { labeled: true, fromList: false });
  if (!state.publicView) {
    body.querySelectorAll("[data-vote]").forEach((btn) => {
      if (pendingItemSaves.has(item.recordName)) btn.disabled = true;
      btn.addEventListener("click", () => toggleVote(item, btn.getAttribute("data-vote")));
    });
  }
}

async function openDetail(id) {
  const item = state.items.find((row) => row.id === id);
  if (!item) return;
  state.selected = item;
  renderDetail(item);
  $("detail-sheet").classList.remove("hidden");
  if (state.preview || !state.ckReady || item.extrasLoaded) return;
  try {
    const extras = await fetchExtraPhotoURLs(item.id);
    item.extraURLs = extras;
    item.extrasLoaded = true;
    if (!item.imageURL && extras[0]) {
      item.imageURL = extras[0];
      renderList();
    }
    if (state.selected?.id === item.id) renderDetail(item);
  } catch (error) {
    console.warn("Extra photos", error);
  }
}

function escapeHTML(value) {
  return String(value)
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;");
}

function escapeAttr(value) {
  return escapeHTML(value);
}

function recordsFromResponse(response) {
  if (!response) return [];
  if (Array.isArray(response.records)) return response.records;
  if (Array.isArray(response)) return response;
  if (response.recordName) return [response];
  return [];
}

function isConflictError(error) {
  if (!error) return false;
  const code = String(error.ckErrorCode || error.serverErrorCode || error.code || "").toUpperCase();
  const status = Number(error.status || error.httpStatus || error.statusCode);
  const text = String(error.reason || error.message || error);
  return code === "CONFLICT" || status === 409 || /oplock|\bCONFLICT\b/i.test(text);
}

function serverRecordFromError(error) {
  const record = error?.serverRecord || error?.redirectedRecord;
  return record?.recordName ? record : null;
}

function errorFromCloudKitRow(row) {
  const inner = row._serverError || row.error;
  const code = row.serverErrorCode || row.ckErrorCode || inner?.ckErrorCode || inner?.serverErrorCode;
  const err = inner instanceof Error ? inner : new Error(row.reason || inner?.reason || inner?.message || code || "CloudKit save failed");
  err.ckErrorCode = code || inner?.ckErrorCode;
  err.serverErrorCode = code || inner?.serverErrorCode;
  err.reason = row.reason || inner?.reason || err.message;
  err.recordName = row.recordName || inner?.recordName;
  err.serverRecord = row.serverRecord || inner?.serverRecord || serverRecordFromError(inner);
  return err;
}

function throwIfCloudKitSaveFailed(response) {
  for (const row of recordsFromResponse(response)) {
    if (row && (row.serverErrorCode || row._serverError)) {
      throw errorFromCloudKitRow(row);
    }
  }
  if (response?.hasErrors && response.errors?.length) {
    const err = response.errors[0];
    if (err && !err.ckErrorCode && err.serverErrorCode) err.ckErrorCode = err.serverErrorCode;
    throw err;
  }
}

function mutationOverlay(kind, item) {
  const overlay = {
    updatedAt: Date.now(),
    lastEditor: state.seat,
    notifyKind: kind === "done" ? "edit" : "heart",
  };
  if (kind === "chris") overlay.chrisHearted = item.chrisHearted ? 1 : 0;
  else if (kind === "deena") overlay.deenaHearted = item.deenaHearted ? 1 : 0;
  else overlay.isDone = item.isDone ? 1 : 0;
  return overlay;
}

async function saveTDItemRecord(existing, overlay, fallbackTag) {
  const { db } = ck();
  // Prefer the tag this tab last stored from a successful modify. CloudKit JS
  // lookup can return a cached record whose recordChangeTag is already stale.
  const tag = fallbackTag || recordChangeTagOf(existing) || "";
  const payload = {
    recordName: existing.recordName,
    recordType: "TDItem",
    fields: productionItemFields(existing, overlay),
  };
  if (tag) payload.recordChangeTag = tag;
  let response;
  try {
    response = await db.saveRecords(payload);
  } catch (error) {
    throwIfCloudKitSaveFailed(error);
    throw error;
  }
  throwIfCloudKitSaveFailed(response);
  const saved = recordsFromResponse(response).find((row) => row && row.recordName && !row.serverErrorCode);
  if (saved) rememberChangeTag(saved);
  return saved || existing;
}

async function modifyTDItem(recordName, overlay, fallbackTag) {
  const existing = await fetchOne(recordName);
  try {
    const saved = await saveTDItemRecord(existing, overlay, fallbackTag || recordChangeTagOf(existing));
    if (!recordChangeTagOf(saved)) {
      const confirmed = await fetchOne(recordName);
      rememberChangeTag(confirmed);
      return confirmed;
    }
    return saved;
  } catch (error) {
    if (!isConflictError(error)) throw error;
    const latest = serverRecordFromError(error) || (await fetchOne(recordName));
    rememberChangeTag(latest);
    const retried = await saveTDItemRecord(latest, overlay, recordChangeTagOf(latest));
    if (!recordChangeTagOf(retried)) {
      const confirmed = await fetchOne(recordName);
      rememberChangeTag(confirmed);
      return confirmed;
    }
    return retried;
  }
}

function voteBusyMessage(kind) {
  if (kind === "done") return "Saving done mark to iCloud…";
  return "Saving heart to iCloud…";
}

function voteSavedMessage(kind, item) {
  if (kind === "done") return item.isDone ? "Marked done in iCloud." : "Marked not done in iCloud.";
  return "Heart saved to iCloud. Pull to refresh on the iPhone if it doesn’t show yet.";
}

async function toggleVote(item, kind, options = {}) {
  if (state.publicView) return;
  const fromList = Boolean(options.fromList);
  if (kind === "chris" && state.seat !== "chris") {
    setStatus("detail-status", `Tap ${partnerName()}'s heart — this tab is the partner seat.`, "error");
    return;
  }
  if (kind === "deena" && state.seat !== "deena") {
    setStatus("detail-status", `Tap ${primaryName()}'s heart — this tab is the primary seat. Use “Switch list” and set I am to Partner to heart as ${partnerName()}.`, "error");
    return;
  }
  if (pendingItemSaves.has(item.recordName)) return;
  pendingItemSaves.add(item.recordName);
  const previous = { chrisHearted: item.chrisHearted, deenaHearted: item.deenaHearted, isDone: item.isDone };
  if (kind === "chris") item.chrisHearted = !item.chrisHearted;
  else if (kind === "deena") item.deenaHearted = !item.deenaHearted;
  else item.isDone = !item.isDone;
  const overlay = mutationOverlay(kind, item);
  renderHome();
  if (!fromList) {
    openDetail(item.id);
    setStatus("detail-status", voteBusyMessage(kind));
  } else {
    setStatus("home-status", voteBusyMessage(kind));
  }
  try {
    const saved = await modifyTDItem(item.recordName, overlay, item.changeTag);
    applyServerItemRecord(saved);
    const live = state.items.find((row) => row.recordName === item.recordName) || item;
    pendingItemSaves.delete(item.recordName);
    renderHome();
    if (fromList) {
      setStatus("home-status", voteSavedMessage(kind, live), "ok");
      return;
    }
    openDetail(live.id);
    setStatus("detail-status", voteSavedMessage(kind, live), "ok");
  } catch (error) {
    item.chrisHearted = previous.chrisHearted;
    item.deenaHearted = previous.deenaHearted;
    item.isDone = previous.isDone;
    pendingItemSaves.delete(item.recordName);
    renderHome();
    if (fromList) {
      setStatus("home-status", friendlyError(error), "error");
      return;
    }
    openDetail(item.id);
    setStatus("detail-status", friendlyError(error), "error");
  } finally {
    pendingItemSaves.delete(item.recordName);
  }
}

function fillAddCategories() {
  const select = $("add-category");
  select.innerHTML = CATEGORIES.map(
    (cat) => `<option value="${cat.raw}">${escapeHTML(categoryTitle(cat.raw))}</option>`
  ).join("");
  select.value = state.category;
}

function openAdd() {
  if (state.publicView) return;
  $("add-title").value = "";
  $("add-url").value = "";
  $("add-notes").value = "";
  fillAddCategories();
  setStatus("add-status", "");
  $("add-sheet").classList.remove("hidden");
  $("add-title").focus();
}

function recordFieldsForNewItem(item) {
  return {
    itemID: { value: item.id },
    pairID: { value: state.pairID },
    title: { value: item.title },
    urlString: { value: item.urlString },
    notes: { value: item.notes },
    categoryRaw: { value: item.categoryRaw },
    chrisHearted: { value: 0 },
    deenaHearted: { value: 0 },
    isDone: { value: 0 },
    sortOrder: { value: item.sortOrder },
    createdAt: { value: item.createdAt },
    updatedAt: { value: item.createdAt },
    lastEditor: { value: state.seat },
    notifyKind: { value: "add" },
  };
}

async function registerItemID(itemID) {
  const { db } = ck();
  const pair = await fetchOne(`pair-${state.pairID}`);
  const current = String(fieldValue(pair, "itemIDs") || "");
  const catalog = parseCatalog(current);
  if (catalog.live.includes(itemID) || catalog.deleted.has(itemID.toUpperCase())) return;
  const live = [...catalog.live, itemID].filter(Boolean).sort();
  const marks = [...catalog.deleted].map((id) => `x:${id}`);
  const next = [...live, ...marks].join(",");
  const fields = {};
  for (const key of ["itemIDs", "hostName", "guestName", "createdAt"]) {
    const value = key === "itemIDs" ? next : fieldValue(pair, key);
    if (value === undefined || value === null) continue;
    fields[key] = { value };
  }
  await db.saveRecords({
    recordName: pair.recordName,
    recordChangeTag: pair.recordChangeTag,
    recordType: "TDPair",
    fields,
  });
}

async function saveNewItem() {
  if (state.publicView) return;
  if (state.preview || !state.ckReady) {
    setStatus("add-status", "Not connected to iCloud. Add is disabled until Apple ID sign-in works.", "error");
    return;
  }
  const title = $("add-title").value.trim();
  if (!title) {
    setStatus("add-status", "Title is required.", "error");
    return;
  }
  const id = crypto.randomUUID().toUpperCase();
  const now = Date.now();
  const minSort = state.items
    .filter((row) => row.categories.includes($("add-category").value))
    .reduce((min, row) => Math.min(min, row.sortOrder), 0);
  const item = {
    id,
    recordName: `item-${id}`,
    title,
    urlString: $("add-url").value.trim(),
    notes: $("add-notes").value.trim(),
    categoryRaw: $("add-category").value,
    categories: [$("add-category").value],
    chrisHearted: false,
    deenaHearted: false,
    isDone: false,
    sortOrder: minSort - 1,
    createdAt: now,
    updatedAt: now,
    lastEditor: state.seat,
    imageURL: "",
    extraURLs: [],
  };
  setStatus("add-status", "Saving to iCloud…");
  try {
    const { db } = ck();
    const created = await db.saveRecords({
      recordType: "TDItem",
      recordName: item.recordName,
      fields: recordFieldsForNewItem(item),
    });
    throwIfCloudKitSaveFailed(created);
    const saved = recordsFromResponse(created).find((row) => row && row.recordName && !row.serverErrorCode);
    if (saved) item.changeTag = recordChangeTagOf(saved) || item.changeTag;
    let catalogNote = "";
    try {
      await registerItemID(item.id);
    } catch (error) {
      catalogNote =
        " Item row saved; updating the pair catalog was rejected (common if only the host can write TDPair). The iPhone can still see notifyKind=add for a while.";
      console.warn(error);
    }
    state.items.unshift(item);
    $("add-sheet").classList.add("hidden");
    state.category = item.categoryRaw;
    state.page = CATEGORIES.find((c) => c.raw === item.categoryRaw)?.page || 0;
    renderHome();
    setStatus("home-status", "Added on iCloud." + catalogNote, "ok");
  } catch (error) {
    setStatus("add-status", friendlyError(error), "error");
  }
}

function friendlyError(error) {
  const message = error?.reason || error?.message || error?.ckErrorCode || String(error);
  const code = error?.ckErrorCode ? ` (${error.ckErrorCode})` : "";
  if (/already configured|configure/i.test(message)) {
    return "CloudKit was already started in this tab. Reload the page, then paste the token once on the first screen.";
  }
  if (/AUTHENTICATION_FAILED|correct API Token/i.test(message)) {
    return `Apple did not accept this token for ${CONTAINER_ID} (${ENVIRONMENT}). Copy the token from Tokens & Keys while Production is selected, Save Changes, then try a private window.${code} ${message}`;
  }
  if (/origin/i.test(message)) {
    return `Apple rejected this page’s origin (${location.origin}). In Tokens & Keys use Post Message and Any Domain, Save, then reload.${code} ${message}`;
  }
  if (/unknown item|NOT_FOUND|not found/i.test(message)) {
    return "That record was not in iCloud. Check the invite code, and that this token is on the Production container.";
  }
  if (/ACCESS_DENIED|permission|AUTHENTICATE/i.test(message)) {
    return "CloudKit denied the write. Public records are often creator-only — the iPhone already hits this for some partner edits.";
  }
  if (isConflictError(error) || /oplock|CONFLICT/i.test(message)) {
    return "iCloud had a newer copy of this item. Pull to refresh, then try the heart or Done mark again.";
  }
  if (/Could not load CloudKit/i.test(message)) {
    return message;
  }
  return `CloudKit: ${message}${code}`;
}

async function startAuth() {
  show("auth-screen");
  setStatus("auth-status", "Starting Apple ID sign-in…");
  try {
    await configureCloudKit(state.token);
    const { container } = ck();
    const identity = await container.setUpAuth();
    if (identity) {
      state.user = identity;
      show("pair-screen");
      setStatus("pair-status", "Signed in. Enter the iPhone invite code.");
      return;
    }
    setStatus(
      "auth-status",
      `Tap Sign in with Apple. This page is ${location.origin} · ${CONTAINER_ID} · ${ENVIRONMENT}.`
    );
    container.whenUserSignsIn().then((user) => {
      state.user = user;
      show("pair-screen");
      setStatus("pair-status", "Signed in. Enter the iPhone invite code.");
    });
    container.whenUserSignsOut().then(() => {
      state.user = null;
      show("auth-screen");
    });
  } catch (error) {
    setStatus("auth-status", friendlyError(error), "error");
  }
}

function wire() {
  $("save-token").addEventListener("click", async () => {
    const token = sanitizeToken($("api-token").value);
    if (!token) {
      setStatus("setup-status", "Paste the CloudKit web API token into the box above, then Continue. Do not paste it into Change API token.", "error");
      return;
    }
    sessionStorage.setItem(TOKEN_KEY, token);
    state.token = token;
    await startAuth();
  });
  $("change-token").addEventListener("click", () => {
    sessionStorage.removeItem(TOKEN_KEY);
    state.token = "";
    state.ckReady = false;
    location.reload();
  });
  $("open-pair").addEventListener("click", async () => {
    state.seat = $("seat").value;
    $("open-pair").disabled = true;
    setStatus("pair-status", "Looking up the public pair records…");
    try {
      await openPairByCode($("pair-code").value);
      renderHome();
      setStatus("home-status", `Loaded ${state.items.length} items from the public database. Not a live push subscription.`);
    } catch (error) {
      setStatus("pair-status", friendlyError(error), "error");
    } finally {
      $("open-pair").disabled = false;
    }
  });
  $("add-btn").addEventListener("click", () => {
    if (state.preview) {
      openAdd();
      setStatus("add-status", "Layout preview — Save will not write to iCloud without a token.", "error");
      return;
    }
    openAdd();
  });
  $("add-cancel").addEventListener("click", () => $("add-sheet").classList.add("hidden"));
  $("add-save").addEventListener("click", saveNewItem);
  $("detail-back").addEventListener("click", () => $("detail-sheet").classList.add("hidden"));
  $("refresh-btn").addEventListener("click", async () => {
    if (state.publicView) {
      if (!state.ckReady || !state.pairID) return;
      setStatus("home-status", "Refreshing…");
      try {
        await loadPair(state.pairID, state.inviteCode);
        renderHome();
        setStatus("home-status", "");
      } catch (error) {
        setStatus("home-status", friendlyError(error), "error");
      }
      return;
    }
    if (state.preview || !state.ckReady) {
      setStatus("home-status", "Not connected to iCloud. Refresh needs Apple ID sign-in.", "error");
      return;
    }
    setStatus("home-status", "Refreshing from iCloud…");
    try {
      await loadPair(state.pairID, state.inviteCode);
      renderHome();
      setStatus("home-status", `Loaded ${state.items.length} items.`);
    } catch (error) {
      setStatus("home-status", friendlyError(error), "error");
    }
  });
  $("switch-pair").addEventListener("click", () => {
    if (state.publicView) return;
    show("pair-screen");
  });
  $("copy-public-link").addEventListener("click", async () => {
    if (!state.pairID) return;
    const link = publicViewLink();
    try {
      await navigator.clipboard.writeText(link);
      setStatus("home-status", "Public view link copied.", "ok");
    } catch {
      setStatus("home-status", `Copy this link: ${link}`, "ok");
    }
  });
  $("pair-code").addEventListener("input", (event) => {
    event.target.value = event.target.value.replace(/\D/g, "").slice(0, 6);
  });
}

function showPublicError(message) {
  document.body.classList.add("public-view");
  document.title = publicListTitle();
  show("public-error-screen");
  setStatus("public-error-status", message, "error");
}

async function hydratePublicPhotos() {
  await Promise.all(
    state.items.map(async (item) => {
      if (item.extrasLoaded) return;
      try {
        const extras = await fetchExtraPhotoURLs(item.id);
        item.extraURLs = extras;
        item.extrasLoaded = true;
        if (!item.imageURL && extras[0]) item.imageURL = extras[0];
      } catch {
        // Primary photo still shows when extras are missing.
      }
    })
  );
}

async function startPublicView(raw) {
  state.publicView = true;
  document.body.classList.add("public-view");
  applyBakedChrome();
  const titleHint = publicViewTitleParam();
  if (titleHint) document.title = titleHint;

  if (!state.token) {
    showPublicError(
      "This shared list isn’t available yet: the host still needs a CloudKit web API token in config.js. No Apple ID sign-in is used for public view."
    );
    return;
  }

  const target = parseViewTarget(raw);
  if (!target) {
    showPublicError("This shared-list link is missing a list id or 6-digit invite code.");
    return;
  }

  try {
    await configureCloudKit(state.token, { publicView: true });
    try {
      await ck().container.setUpAuth();
    } catch {
      // Public database reads can proceed without an Apple ID.
    }
    if (target.kind === "code") {
      await openPairByCode(target.code);
    } else {
      await loadPair(target.pairID, "");
    }
    if (state.publicView && publicCategoryRaws()[0]) {
      state.category = publicCategoryRaws()[0];
      state.page = CATEGORIES.find((c) => c.raw === state.category)?.page || 0;
    }
    renderHome();
    setStatus("home-status", "", "");
    hydratePublicPhotos().then(() => {
      if (state.publicView) renderHome();
    });
  } catch (error) {
    const message = friendlyError(error);
    if (/not found|no record|no shared list/i.test(message) || /NOT_FOUND/i.test(String(error?.ckErrorCode || ""))) {
      showPublicError("This shared list was not found. Check the link, or ask the owner for a new invite code.");
      return;
    }
    showPublicError(message);
  }
}

function layoutPreviewRequested() {
  const preview = new URLSearchParams(location.search).get("preview");
  return preview === "ui" || preview === "public";
}

function showLayoutPreview() {
  state.preview = true;
  state.hostName = "Chris";
  state.guestName = "Deena";
  state.inviteCode = "preview";
  state.items = [];
  if (new URLSearchParams(location.search).get("preview") === "public") {
    state.publicView = true;
  }
  renderHome();
  setStatus(
    "home-status",
    "Layout preview only — this is not iCloud data. Add still requires a CloudKit token and Apple ID."
  );
  const banner = document.querySelector(".sketch-banner");
  if (banner) {
    banner.classList.remove("hidden");
    banner.textContent = "Layout preview · not iCloud · not published";
  }
}

function applyBakedChrome() {
  document.querySelector(".sketch-banner")?.classList.add("hidden");
  $("change-token")?.classList.add("hidden");
}

async function boot() {
  await loadLocalConfig();
  wire();
  fillAddCategories();
  if (hasBakedToken()) applyBakedChrome();
  state.token = sanitizeToken(readToken());
  if (publicViewParam()) {
    await startPublicView(publicViewParam());
    return;
  }
  if (layoutPreviewRequested()) {
    showLayoutPreview();
    return;
  }
  if (new URLSearchParams(location.search).get("setup") === "1") {
    show("setup-screen");
    return;
  }
  if (state.token) {
    await startAuth();
  } else {
    show("setup-screen");
    setStatus(
      "setup-status",
      "Missing config.js with a CloudKit web API token. Copy config.example.js to config.js, paste the token, and deploy again."
    );
  }
}

boot();
