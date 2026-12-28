/**
 * Save4Two web companion sketch.
 * Talks to the shipping iPhone app's Production public CloudKit database.
 * Does not modify the iOS app. Live iCloud access is not claimed unless a token works.
 */

const CONTAINER_ID = "iCloud.com.chrisfleck.ToDo42";
const ENVIRONMENT = "production";
const TOKEN_KEY = "save4two.ckApiToken";
const PAIR_KEY = "save4two.pair";
const APP_STORE_URL = "https://apps.apple.com/us/app/save4two/id6806054108";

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
  creator: null,
  creatorCategory: "all",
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
  const screens = [
    "landing-screen",
    "creator-screen",
    "save-screen",
    "setup-screen",
    "auth-screen",
    "pair-screen",
    "public-error-screen",
    "home-screen",
  ];
  for (const screen of screens) {
    $(screen)?.classList.toggle("hidden", screen !== id);
  }
  document.body.classList.toggle(
    "creator-mode",
    id === "creator-screen" || id === "save-screen" || id === "landing-screen"
  );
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

function hrefDestinationKey(url) {
  try {
    const parsed = new URL(String(url || ""), "https://example.com");
    if (parsed.protocol !== "http:" && parsed.protocol !== "https:") return "";
    const host = parsed.hostname.replace(/^www\./i, "").toLowerCase();
    let path = parsed.pathname || "/";
    if (path.length > 1 && path.endsWith("/")) path = path.slice(0, -1);
    return `${host}${path}`;
  } catch {
    return String(url || "").trim().toLowerCase();
  }
}

function sameDestination(a, b) {
  const left = hrefDestinationKey(a);
  const right = hrefDestinationKey(b);
  return Boolean(left) && left === right;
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
    bookingURL: String(fieldValue(record, "bookingURL") || "").trim(),
    bookingLabel: String(fieldValue(record, "bookingLabel") || "").trim(),
    location: String(fieldValue(record, "location") || fieldValue(record, "placeLocality") || "").trim(),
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

function publicListTitle() {
  const custom = publicViewTitleParam();
  if (custom) return custom;
  if (state.hostName && state.guestName) return `${state.hostName} & ${state.guestName}`;
  if (state.hostName) return state.hostName;
  return "Shared Save4Two List";
}

function publicCategoryRaws() {
  const present = new Set();
  for (const item of state.items) {
    for (const raw of item.categories || []) present.add(raw);
    if (item.categoryRaw) present.add(item.categoryRaw);
  }
  const ordered = PAGES.flat().filter((raw) => present.has(raw));
  return ordered.length ? ordered : PAGES[0];
}

function assertAnonymousPublicPair(pairID) {
  const privacy = globalThis.Save4TwoPairPrivacy;
  if (privacy && privacy.allowsAnonymousPublicAccess(pairID)) return;
  const err = new Error("No shared list found.");
  throw err;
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

async function lookupInvitePairID(code) {
  const trimmed = String(code || "").replace(/\D/g, "");
  if (trimmed.length !== 6) throw new Error("Enter the 6-digit invite code from the iPhone.");
  const codeRecord = await fetchOne(`code-${trimmed}`);
  const pairID = fieldValue(codeRecord, "pairID");
  if (!pairID) throw new Error("That code has no pairID.");
  return { pairID, code: trimmed };
}

async function openPairByCode(code) {
  const looked = await lookupInvitePairID(code);
  await loadPair(looked.pairID, looked.code);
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

  const names = catalog.live.map((itemID) => (itemID.startsWith("item-") ? itemID : `item-${itemID}`));
  const records = await fetchRecords(names);
  const byID = new Map();
  for (const record of records) {
    const item = parseItem(record);
    if (!item || catalog.deleted.has(item.id.toUpperCase())) continue;
    byID.set(item.id.toUpperCase(), item);
  }
  if (!byID.size) {
    const queried = await queryItemsByPairID(id);
    for (const record of queried) {
      const item = parseItem(record);
      if (!item || catalog.deleted.has(item.id.toUpperCase())) continue;
      byID.set(item.id.toUpperCase(), item);
    }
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

function normalizeHandle(raw) {
  return String(raw || "")
    .trim()
    .replace(/^\/+/, "")
    .replace(/^@+/, "")
    .toLowerCase();
}

function creatorHandleFromPath() {
  const path = decodeURIComponent(location.pathname || "/");
  const match = path.match(/\/@([^/]+)/);
  return match ? normalizeHandle(match[1]) : "";
}

function isSaveRoute() {
  const path = location.pathname.replace(/\/+$/, "") || "/";
  return path === "/save";
}

function isDemoHandle(handle) {
  return normalizeHandle(handle) === "preview";
}

function creatorPreviewRequested() {
  return new URLSearchParams(location.search).get("preview") === "creator";
}

function demoCreator() {
  return {
    handle: "preview",
    displayName: "Preview",
    publicPairID: "demo-pair",
    stay22AID: "",
    amazonTag: "",
    avatarURL: "assets/app-icon.png",
  };
}

function demoItems() {
  const photo = "assets/app-background.jpg";
  return [
    {
      id: "demo-1",
      title: "Loft dinner downtown",
      urlString: "https://www.instagram.com/reel/preview1/",
      notes: "Corner table if you can get it",
      categoryRaw: "eats",
      categories: ["eats"],
      location: "Downtown loft · 8pm",
      imageURL: photo,
      bookingURL: "https://www.opentable.com/",
      bookingLabel: "Reserve Now",
      sortOrder: 1,
    },
    {
      id: "demo-2",
      title: "Beach cottage weekend",
      urlString: "https://www.instagram.com/p/preview2/",
      notes: "Walk to the water",
      categoryRaw: "places",
      categories: ["places"],
      location: "Anna Maria Island",
      imageURL: photo,
      bookingURL: "https://www.airbnb.com/",
      bookingLabel: "Book Now",
      sortOrder: 2,
    },
    {
      id: "demo-3",
      title: "Sunset sail",
      urlString: "https://www.instagram.com/reel/preview3/",
      notes: "Bring a light jacket",
      categoryRaw: "fun",
      categories: ["fun"],
      location: "St. Pete pier",
      imageURL: photo,
      bookingURL: "",
      bookingLabel: "",
      sortOrder: 3,
    },
    {
      id: "demo-4",
      title: "Weekend project kit",
      urlString: "https://www.amazon.com/",
      notes: "Everything in one box",
      categoryRaw: "projects",
      categories: ["projects"],
      location: "Home",
      imageURL: photo,
      bookingURL: "",
      bookingLabel: "",
      sortOrder: 4,
    },
    {
      id: "demo-5",
      title: "Pasta night",
      urlString: "https://www.seriouseats.com/",
      notes: "Sunday gravy, extra garlic",
      categoryRaw: "recipe",
      categories: ["recipe"],
      location: "Sunday gravy, extra garlic",
      imageURL: photo,
      bookingURL: "",
      bookingLabel: "",
      sortOrder: 5,
    },
    {
      id: "demo-6",
      title: "Spa morning",
      urlString: "https://www.instagram.com/reel/preview6/",
      notes: "Book the couple’s room",
      categoryRaw: "health",
      categories: ["health"],
      location: "Hyde Park",
      imageURL: photo,
      bookingURL: "https://example.com/spa",
      bookingLabel: "View",
      sortOrder: 6,
    },
    {
      id: "demo-7",
      title: "Tiny home in the trees",
      urlString: "https://www.airbnb.com/rooms/preview-tiny",
      notes: "Sleeps four, outdoor shower",
      categoryRaw: "places",
      categories: ["places"],
      location: "Forest cabin",
      imageURL: photo,
      bookingURL: "",
      bookingLabel: "",
      sortOrder: 7,
    },
    {
      id: "demo-8",
      title: "Friday night market",
      urlString: "https://www.facebook.com/preview-market",
      notes: "Food trucks until 10",
      categoryRaw: "fun",
      categories: ["fun"],
      location: "Downtown lot",
      imageURL: photo,
      bookingURL: "",
      bookingLabel: "",
      sortOrder: 8,
    },
  ].map((item) => ({
    ...item,
    chrisHearted: false,
    deenaHearted: false,
    isDone: false,
    extraURLs: [],
    recordName: `item-${item.id}`,
  }));
}

function applyDemoCreator() {
  state.preview = true;
  state.publicView = true;
  state.creator = demoCreator();
  state.items = demoItems();
  state.pairID = "demo-pair";
  state.hostName = "Preview";
  state.guestName = "";
  state.creatorCategory = "all";
}

function parseCreatorHandle(record) {
  const handle = normalizeHandle(
    fieldValue(record, "handle") || String(record?.recordName || "").replace(/^handle-/i, "")
  );
  const publicPairID = String(fieldValue(record, "publicPairID") || fieldValue(record, "pairID") || "")
    .replace(/^pair-/i, "")
    .trim();
  const avatar =
    resolveAssetURL(record?.fields?.avatarAsset, `${record?.recordName || "avatar"}.jpg`) ||
    resolveAssetURL(fieldValue(record, "avatarAsset"), `${record?.recordName || "avatar"}.jpg`) ||
    "";
  return {
    handle,
    displayName: String(fieldValue(record, "displayName") || "").trim(),
    publicPairID,
    stay22AID: String(fieldValue(record, "stay22AID") || "").trim(),
    amazonTag: String(fieldValue(record, "amazonTag") || "").trim(),
    avatarURL: avatar,
  };
}

function creatorDisplayName() {
  if (state.creator?.displayName) return state.creator.displayName;
  if (state.creator?.handle) return `@${state.creator.handle}`;
  return publicListTitle();
}

function creatorHandleLabel() {
  return state.creator?.handle ? `@${state.creator.handle}` : creatorDisplayName();
}

function categoryPill(raw) {
  return categoryTitle(raw).replace(/\s*4 Two$/i, "").trim() || categoryTitle(raw);
}

function isReelURL(url) {
  return /(?:instagram\.com|instagram\.com\/stories)\/(?:reel|reels)\b|\/reel\//i.test(String(url || ""));
}

function isSocialURL(url) {
  const raw = String(url || "").trim();
  if (!raw) return false;
  try {
    const host = new URL(raw, "https://example.com").hostname.replace(/^www\./i, "").toLowerCase();
    return (
      host === "instagram.com" ||
      host.endsWith(".instagram.com") ||
      host === "instagr.am" ||
      host.endsWith(".instagr.am") ||
      host === "tiktok.com" ||
      host.endsWith(".tiktok.com")
    );
  } catch {
    return /(?:^|\/\/)(?:www\.)?(?:instagram\.com|instagr\.am|tiktok\.com)\b/i.test(raw);
  }
}

function inferVenueLabel(url, category) {
  const u = String(url || "").toLowerCase();
  if (/amazon|shop|store|etsy/.test(u) || category === "projects") return "Shop";
  if (/opentable|resy|tock|reserve/.test(u) || category === "eats") return "Reserve";
  if (/booking|hotels|airbnb|stay22|expedia|vrbo/.test(u) || category === "places") return "Book";
  return "View";
}

function venueAction(item) {
  const booking = String(item?.bookingURL || "").trim();
  let url = booking;
  if (!url) {
    const fallback = itemLink(item);
    if (fallback && !isSocialURL(fallback)) url = fallback;
  }
  if (!url) return null;
  const tagged = (globalThis.Save4TwoAffiliate || {}).applyAmazonTag
    ? globalThis.Save4TwoAffiliate.applyAmazonTag(url, state.creator?.amazonTag)
    : url;
  const base = String(item.bookingLabel || inferVenueLabel(url, item.categoryRaw)).replace(/\s*↗\s*$/u, "").trim() || "View";
  return { url: tagged, label: `${base} ↗` };
}

function savePageBookingAction(item) {
  const helpers = globalThis.Save4TwoSaveItemActions;
  if (!helpers || typeof helpers.resolveSavePageBooking !== "function") return null;
  const resolved = helpers.resolveSavePageBooking({
    bookingURL: item?.bookingURL,
    bookingLabel: item?.bookingLabel,
    fallbackURL: itemLink(item),
    infer: (url) => inferVenueLabel(url, item?.categoryRaw),
  });
  if (!resolved?.url || !resolved.label) return null;
  const tagged = (globalThis.Save4TwoAffiliate || {}).applyAmazonTag
    ? globalThis.Save4TwoAffiliate.applyAmazonTag(resolved.url, state.creator?.amazonTag)
    : resolved.url;
  return { url: tagged, label: resolved.label };
}

function syncCreatorStay22() {
  const affiliate = globalThis.Save4TwoAffiliate;
  if (!affiliate || typeof affiliate.syncStay22Loader !== "function") return;
  affiliate.syncStay22Loader(window, document, state.creator?.stay22AID);
}

function spotLine(item) {
  return String(item.location || item.notes || "")
    .replace(/\s+/g, " ")
    .trim();
}

function saveHandoffURL(item) {
  const params = new URLSearchParams();
  if (state.creator?.handle) params.set("handle", state.creator.handle);
  else if (state.pairID) params.set("pair", state.pairID);
  params.set("item", String(item.id || "").replace(/^item-/i, ""));
  return `/save?${params.toString()}`;
}

function creatorBackHref() {
  if (state.creator?.handle) return `/@${encodeURIComponent(state.creator.handle)}`;
  if (state.inviteCode || state.pairID) {
    const url = new URL("/", location.origin);
    url.searchParams.set("view", state.inviteCode || state.pairID);
    const title = publicViewTitleParam();
    if (title) url.searchParams.set("title", title);
    return `${url.pathname}${url.search}`;
  }
  return "/";
}

function creatorCategories() {
  const present = new Set();
  for (const item of state.items) {
    for (const raw of item.categories || []) present.add(raw);
    if (item.categoryRaw) present.add(item.categoryRaw);
  }
  return PAGES.flat().filter((raw) => present.has(raw));
}

function filteredCreatorItems() {
  const cat = state.creatorCategory || "all";
  const rows = ranked(state.items);
  if (cat === "all") return rows;
  return rows.filter((item) => item.categories.includes(cat) || item.categoryRaw === cat);
}

function applyCreatorCategory(raw) {
  const next = raw || "all";
  if (state.creatorCategory === next) return;
  state.creatorCategory = next;
  renderCreator();
  $("creator-tabs")?.querySelector(".creator-tab.active")?.focus();
}

function renderCreatorTabs() {
  const tabs = $("creator-tabs");
  if (!tabs) return;
  tabs.innerHTML = "";
  const cats = ["all", ...creatorCategories()];
  if (state.creatorCategory !== "all" && !cats.includes(state.creatorCategory)) {
    state.creatorCategory = "all";
  }
  for (const raw of cats) {
    const btn = document.createElement("button");
    btn.type = "button";
    btn.className = "creator-tab" + (raw === state.creatorCategory ? " active" : "");
    btn.textContent = raw === "all" ? "All" : categoryPill(raw);
    btn.setAttribute("aria-pressed", raw === state.creatorCategory ? "true" : "false");
    btn.addEventListener("click", () => applyCreatorCategory(raw));
    tabs.appendChild(btn);
  }
}

function renderSpotCard(item) {
  const card = document.createElement("article");
  card.className = "spot-card";
  const href = itemLink(item);
  const thumbTag = href ? "a" : "div";
  const thumb = document.createElement(thumbTag);
  thumb.className = "spot-thumb";
  if (href) {
    thumb.href = href;
    thumb.target = "_blank";
    thumb.rel = "noopener noreferrer";
  }
  if (item.imageURL) {
    const img = photoElement(item.imageURL, "");
    img.alt = item.title || "";
    thumb.appendChild(img);
  } else {
    const fallback = document.createElement("div");
    fallback.className = "thumb-fallback";
    fallback.textContent = categoryIcon(item.categoryRaw);
    thumb.appendChild(fallback);
  }
  if (isReelURL(item.urlString || href)) {
    const pill = document.createElement("span");
    pill.className = "reel-pill";
    pill.textContent = "▶ Reel";
    thumb.appendChild(pill);
  }
  card.appendChild(thumb);

  const body = document.createElement("div");
  body.className = "spot-body";
  const venue = venueAction(item);
  const line = spotLine(item);
  const top = document.createElement("div");
  top.className = "spot-top";
  const title = document.createElement("div");
  title.className = "spot-title";
  title.textContent = item.title || "Untitled";
  const catLabel = categoryPill(item.categoryRaw);
  const catBtn = document.createElement("button");
  catBtn.type = "button";
  catBtn.className = "spot-cat";
  catBtn.textContent = catLabel;
  catBtn.style.background = CATEGORIES.find((c) => c.raw === item.categoryRaw)?.color || "var(--blue-deep)";
  catBtn.setAttribute("aria-label", `Show ${catLabel} spots`);
  catBtn.setAttribute("aria-pressed", item.categoryRaw === state.creatorCategory ? "true" : "false");
  catBtn.addEventListener("click", (event) => {
    event.preventDefault();
    event.stopPropagation();
    applyCreatorCategory(item.categoryRaw);
  });
  top.append(title, catBtn);
  const lineEl = document.createElement("p");
  lineEl.className = "spot-line";
  lineEl.textContent = line;
  const actions = document.createElement("div");
  actions.className = "spot-actions";
  if (venue) {
    const venueLink = document.createElement("a");
    venueLink.className = "btn-coral";
    venueLink.href = venue.url;
    venueLink.target = "_blank";
    venueLink.rel = "noopener noreferrer";
    venueLink.textContent = venue.label;
    actions.appendChild(venueLink);
  }
  const saveLink = document.createElement("a");
  saveLink.className = "btn-s42";
  saveLink.href = saveHandoffURL(item);
  saveLink.setAttribute("aria-label", "Save to Save4Two");
  saveLink.innerHTML = `<img src="/assets/app-icon.png" alt="" width="22" height="22">Save`;
  actions.appendChild(saveLink);
  body.append(top, lineEl, actions);
  card.appendChild(body);
  return card;
}

function renderCreator() {
  state.publicView = true;
  show("creator-screen");
  document.body.classList.add("public-view");
  syncCreatorStay22();
  const handle = creatorHandleLabel();
  document.title = handle;
  $("creator-handle").textContent = handle;
  const avatar = $("creator-avatar");
  avatar.src = state.creator?.avatarURL || "assets/app-icon.png";
  avatar.alt = handle;
  const rows = filteredCreatorItems();
  const count = rows.length;
  $("creator-spots").textContent = `${count} spot${count === 1 ? "" : "s"}`;
  renderCreatorTabs();
  const list = $("creator-list");
  list.innerHTML = "";
  if (!rows.length) {
    const empty = document.createElement("p");
    empty.className = "creator-empty";
    empty.textContent = "No public spots yet.";
    list.appendChild(empty);
  } else {
    for (const item of rows) list.appendChild(renderSpotCard(item));
  }
  const claimHandle = state.creator?.handle ? `@${state.creator.handle}` : "Save4Two";
  $("creator-claim").innerHTML = `Saved with <a href="https://save4two.com" rel="noreferrer">Save4Two</a>`;
  $("creator-ftc").textContent = state.creator?.handle
    ? `Some links may earn ${claimHandle} a commission at no extra cost to you.`
    : "Some links may earn a commission at no extra cost to you.";
}

function renderSaveHandoff(item) {
  show("save-screen");
  document.body.classList.add("public-view");
  syncCreatorStay22();
  document.title = item.title ? `${item.title} · Save4Two` : "Save4Two";
  $("save-back").href = creatorBackHref();
  const photo = $("save-photo");
  const wrap = photo.closest(".save-photo-wrap");
  if (item.imageURL) {
    photo.src = item.imageURL;
    photo.alt = item.title || "";
    wrap?.classList.remove("hidden");
  } else {
    photo.removeAttribute("src");
    wrap?.classList.add("hidden");
  }
  $("save-cat").textContent = categoryTitle(item.categoryRaw);
  $("save-title").textContent = item.title || "Untitled";
  $("save-line").textContent = spotLine(item);
  $("save-credit").textContent = `From ${creatorHandleLabel()}`;
  const venue = savePageBookingAction(item);
  const post = itemLink(item);
  const showVenue = Boolean(venue?.url);
  const showPost = Boolean(post) && !(showVenue && sameDestination(venue.url, post));
  const actions = $("save-item-actions");
  actions.classList.toggle("has-links", showVenue || showPost);
  actions.classList.toggle("venue-only", showVenue && !showPost);
  actions.classList.toggle("post-only", !showVenue && showPost);
  const venueEl = $("save-venue");
  if (showVenue) {
    venueEl.href = venue.url;
    venueEl.textContent = venue.label;
    venueEl.hidden = false;
  } else {
    venueEl.removeAttribute("href");
    venueEl.textContent = "";
    venueEl.hidden = true;
  }
  const postEl = $("save-open-post");
  if (showPost) {
    postEl.href = post;
    postEl.textContent = "View ↗";
    postEl.hidden = false;
  } else {
    postEl.removeAttribute("href");
    postEl.hidden = true;
  }
  $("save-install").href = APP_STORE_URL;
  const params = new URLSearchParams();
  if (state.creator?.handle) params.set("handle", state.creator.handle);
  else if (state.pairID) params.set("pair", state.pairID);
  params.set("item", String(item.id || "").replace(/^item-/i, ""));
  $("save-open-app").href = `save4two://save?${params.toString()}`;
}

function showCreatorError(title, message) {
  document.body.classList.remove("creator-mode");
  document.body.classList.add("public-view");
  document.title = title || "Save4Two";
  const heading = $("public-error-heading");
  if (heading) heading.textContent = title || "Creator page";
  const lede = $("public-error-lede");
  if (lede) lede.textContent = "This is a public Save4Two page. No Apple ID is required.";
  show("public-error-screen");
  setStatus("public-error-status", message, "error");
}

function showLanding() {
  state.publicView = false;
  document.title = "Save4Two";
  show("landing-screen");
}

function openPairCodeFlow() {
  document.body.classList.remove("creator-mode", "public-view");
  if (state.token) {
    startAuth();
    return;
  }
  show("pair-screen");
  setStatus("pair-status", "");
}

async function ensurePublicCloudKit() {
  if (!state.token) {
    const err = new Error("NO_TOKEN");
    throw err;
  }
  await configureCloudKit(state.token, { publicView: true });
  try {
    await ck().container.setUpAuth();
  } catch {
    // Public database reads can proceed without an Apple ID.
  }
}

async function loadCreatorByHandle(handle) {
  const key = normalizeHandle(handle);
  if (isDemoHandle(key)) {
    applyDemoCreator();
    return;
  }
  await ensurePublicCloudKit();
  const record = await fetchOne(`handle-${key}`);
  const creator = parseCreatorHandle(record);
  if (!creator.publicPairID) {
    throw new Error("This creator has no public list yet.");
  }
  assertAnonymousPublicPair(creator.publicPairID);
  state.creator = creator;
  await loadPair(creator.publicPairID, "");
}

async function startCreatorPage(handle) {
  state.publicView = true;
  applyBakedChrome();
  const key = normalizeHandle(handle);
  document.title = key ? `@${key}` : "Save4Two";
  if (isDemoHandle(key) || creatorPreviewRequested()) {
    applyDemoCreator();
    renderCreator();
    return;
  }
  try {
    await loadCreatorByHandle(key);
    renderCreator();
    hydratePublicPhotos().then(() => {
      if (state.publicView) renderCreator();
    });
  } catch (error) {
    if (error?.message === "NO_TOKEN" || !state.token) {
      showCreatorError(
        `@${key}`,
        `No public page for @${key} is available yet. Check the link, or try again later.`
      );
      return;
    }
    const message = friendlyError(error);
    if (/not found|no record|NOT_FOUND/i.test(message) || /NOT_FOUND/i.test(String(error?.ckErrorCode || ""))) {
      showCreatorError(`@${key}`, `No creator found for @${key}.`);
      return;
    }
    showCreatorError(`@${key}`, message);
  }
}

async function startSaveHandoff() {
  applyBakedChrome();
  const params = new URLSearchParams(location.search);
  const handle = normalizeHandle(params.get("handle") || "");
  const pair = String(params.get("pair") || "").replace(/^pair-/i, "").trim();
  const itemID = String(params.get("item") || "").replace(/^item-/i, "").trim();
  if (!itemID) {
    showCreatorError("Save4Two", "This save link is missing an item.");
    return;
  }
  try {
    if (isDemoHandle(handle) || pair === "demo-pair" || creatorPreviewRequested()) {
      applyDemoCreator();
    } else if (handle) {
      await loadCreatorByHandle(handle);
    } else if (pair) {
      assertAnonymousPublicPair(pair);
      await ensurePublicCloudKit();
      state.creator = { handle: "", displayName: "", publicPairID: pair, avatarURL: "assets/app-icon.png" };
      await loadPair(pair, "");
    } else {
      showCreatorError("Save4Two", "This save link needs a handle or pair id.");
      return;
    }
    const item = state.items.find((row) => String(row.id).replace(/^item-/i, "") === itemID);
    if (!item) {
      showCreatorError("Save4Two", "That spot was not found on this public list.");
      return;
    }
    renderSaveHandoff(item);
  } catch (error) {
    if (/no shared list found|not found|no record|NOT_FOUND/i.test(String(error?.message || error?.ckErrorCode || ""))) {
      showCreatorError("Save4Two", "That spot was not found on this public list.");
      return;
    }
    if (error?.message === "NO_TOKEN" || !state.token) {
      showCreatorError(
        "Save4Two",
        "This save link can’t load the spot in the browser yet. Get Save4Two on the App Store, or try /@preview."
      );
      return;
    }
    showCreatorError("Save4Two", friendlyError(error));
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
    const code = String($("pair-code").value || "").replace(/\D/g, "");
    if (code.length !== 6) {
      setStatus("pair-status", "Enter the 6-digit invite code from the iPhone.", "error");
      return;
    }
    if (!state.token) {
      setStatus(
        "pair-status",
        "This private list isn’t available in this browser yet. Public creator pages don’t need a pair code.",
        "error"
      );
      return;
    }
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
  $("pair-code").addEventListener("input", (event) => {
    event.target.value = event.target.value.replace(/\D/g, "").slice(0, 6);
  });
  document.querySelectorAll(".js-open-pair-code").forEach((btn) => {
    btn.addEventListener("click", openPairCodeFlow);
  });
}

function showPublicError(message) {
  document.body.classList.add("public-view");
  document.title = publicViewTitleParam() || "Shared Save4Two List";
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
    showPublicError("This shared list isn’t available. Check the link, or ask the owner for a new one.");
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
      const looked = await lookupInvitePairID(target.code);
      assertAnonymousPublicPair(looked.pairID);
      await loadPair(looked.pairID, looked.code);
    } else {
      assertAnonymousPublicPair(target.pairID);
      await loadPair(target.pairID, "");
    }
    if (state.publicView && publicCategoryRaws()[0]) {
      state.category = publicCategoryRaws()[0];
      state.page = CATEGORIES.find((c) => c.raw === state.category)?.page || 0;
    }
    state.creator = state.creator || {
      handle: "",
      displayName: publicListTitle(),
      publicPairID: state.pairID,
      avatarURL: "assets/app-icon.png",
    };
    state.creatorCategory = "all";
    renderCreator();
    hydratePublicPhotos().then(() => {
      if (state.publicView) renderCreator();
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
  return new URLSearchParams(location.search).get("preview") === "ui";
}

function showLayoutPreview() {
  state.preview = true;
  state.hostName = "Chris";
  state.guestName = "Deena";
  state.inviteCode = "preview";
  state.items = [];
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
  if (isSaveRoute()) {
    await startSaveHandoff();
    return;
  }
  const pathHandle = creatorHandleFromPath();
  if (pathHandle || creatorPreviewRequested()) {
    await startCreatorPage(pathHandle || "preview");
    return;
  }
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
  showLanding();
}

boot();
