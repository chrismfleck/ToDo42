# Save4Two web companion (sketch)

A **review-only** browser sketch for existing iPhone users. It talks to the same CloudKit container the shipping Save4Two iPhone app uses. It is **not** published, **not** verified live against iCloud, and it does **not** change the iOS app.

Open `index.html` from a local static server (see Preview). Live site is **https://app.save4two.com** (see Redeploy). Leave **https://save4two.com** as the marketing site.

---

## What this sketch does

- **Public creator pages** at `/@handle` (primary) and `/?view=<code>` (fallback)
- Compact single-column row cards (no hearts on public pages), category tabs, App Store **Install** + icon + **Save4Two** button on the same row as `@handle`. Card category pills filter the page to that category.
- Exact-spot handoff at `/save?pair=&item=` or `/save?handle=&item=` (item page row 1: Book/Reserve/Buy + View ↗, or a wide View ↗; row 2: Install Save4Two + Save)
- Private 6-digit pair-code login is tucked behind *Have a pair code? Open on desktop*
- Sign in with Apple ID through CloudKit JS (after a web API token is configured) for private pair lists
- Add a text item (title / link / notes / category) using only Production-safe CloudKit fields

It does **not** upload photos, delete items, reorder, pair a new couple, or touch SwiftData. Do **not** merge this PR or deploy it to Cloudflare until Chris says so.

---

## Public creator URLs

| URL | What it does |
| --- | --- |
| `https://app.save4two.com/@handle` | Strip `/@`, lowercase, fetch `TDCreatorHandle` record `handle-<lowercase>` from Production public DB (`iCloud.com.chrisfleck.ToDo42`), read `publicPairID` (plus optional `handle`, `displayName`, `avatarAsset`, `stay22AID`, `amazonTag`), then load that public pair’s items |
| `https://app.save4two.com/?view=<code>` | Fallback: 6-digit invite code, bare pair UUID, or `pair-<uuid>` |
| `https://app.save4two.com/save?pair=<publicPairID>&item=<publicItemID>` | Universal Link / browser handoff for one spot |
| `https://app.save4two.com/save?handle=<handle>&item=<publicItemID>` | Same, resolved via the creator handle |

Cloudflare Workers Static Assets rewrites (`web-companion/_redirects`) target `/` (not `/index.html`, which 307s to `/` on `delicate-poetry-5019`):

```
/@* / 200
/save / 200
/save/* / 200
```

Apple App Site Association: `web-companion/.well-known/apple-app-site-association` (paths `/save*`, Team ID `Q392X463G9` from `DEVELOPMENT_TEAM`). `_headers` serves that file as `Content-Type: application/json`.

Public pages show no heart icons. Each card’s compact blue **Save** pill (app icon + “Save”) goes to `/save?...`. Coral venue buttons use `TDItem.bookingURL` when set, otherwise the item’s main `urlString` when it is not Instagram/TikTok. Labels (`Reserve Now ↗` / `Book Now ↗` / `Shop ↗` / `View ↗`) come from the URL, category, or an iOS pill.

Creator commissions stay with the creator. If `TDCreatorHandle.amazonTag` is set, Amazon store URLs on coral CTAs get `?tag=` (existing `tag` and `amzn.to` short links are left alone). Auto-filled Amazon **search** URLs (`/s?k=`) replace any `tag` with this page’s creator tag, or drop `tag` when the creator has none — product URLs (`/dp/`) keep a pasted tag. If a booking link is `stay22.com/allez`, its `aid` is set to this page’s `stay22AID`. When that creator has no Stay22 ID, the link becomes the `link=` destination if present, otherwise a Booking.com search for the same place — never another creator’s AID. If `stay22AID` is set, the page also loads Stay22 Let Me Allez (`https://scripts.stay22.com/letmeallez.js` with `window.Stay22.params.aid`) so Booking / Expedia / Hotels / Vrbo / Airbnb / TripAdvisor / GetYourGuide / Viator links attribute to that AID. Neither field falls back to a Save4Two ID.

Without a live CloudKit token, use the demo routes below. Unknown handles show a clean error, not the token-paste screen.

---

## Storage findings (iPhone app)

`main` in this repo is the original local-only ToDo42 (PRs #1–#9). Existing App Store users are on later **unmerged** branches, currently **1.0.10 (Build 218)** on `cursor/sauerkraut-recipe-category-5503`. That is the data model this sketch targets.

### Local store (SwiftData — not CloudKit-mirrored)

- `ToDo42App.swift` creates `ModelConfiguration(cloudKitDatabase: .none)` so SwiftData stays on the phone.
- `TodoItem` is the only SwiftData model (`ToDo42/ToDoItem.swift`).
- Pairing state, names, deleted-item ledger, and desktop-inbox tokens live in `UserDefaults` / App Group `group.com.chrisfleck.ToDo42`. A browser cannot read any of that.

### CloudKit

| | |
| --- | --- |
| Container | `iCloud.com.chrisfleck.ToDo42` |
| Environment | **Production** (entitlements pin this even for Debug) |
| Database | **Public** only (`container.publicCloudDatabase`) |
| Private DB | unused |
| Shared DB | unused (no `CKShare`, no CloudKit Sharing UI) |
| SwiftData↔CloudKit | **no** — custom sync in `CloudSync.swift` |

Record types and names:

| Type | Record name | Role |
| --- | --- | --- |
| `TDPairCode` | `code-<6 digits>` | Invite lookup → `pairID` |
| `TDPair` | `pair-<uuid>` | Shared catalog: `itemIDs`, `hostName`, `guestName`, `createdAt`. Optional `categoryTitlesJSON`, `deletedIDs` (may be rejected on Production). |
| `TDItem` | `item-<uuid>` | List row. Optional public fields: `bookingURL`, `bookingLabel`, `location` |
| `TDItem` | `extra-<uuid>` … `extra9-<uuid>` | Extra photos; **not** list rows (`sortOrder` negative, empty title) |
| `TDCreatorHandle` | `handle-<lowercase>` | Public creator URL → `publicPairID`, plus optional `handle`, `displayName`, `avatarAsset`, `stay22AID`, `amazonTag` |

Production-safe `TDItem` fields (from `CloudSync.productionItemKeys`):

`itemID`, `pairID`, `title`, `urlString`, `notes`, `categoryRaw`, `chrisHearted`, `deenaHearted`, `isDone`, `sortOrder`, `createdAt`, `updatedAt`, `lastEditor`, `notifyKind`, `image`

Do **not** write `notifyText` or extra image fields — Production has rejected them.

Sharing is **not** CloudKit Sharing. Two phones pair with a public invite code. Votes are `chrisHearted` / `deenaHearted` on each `TDItem` (seats labeled primary / partner). Catalog membership is the comma-separated `itemIDs` string on `TDPair`; deletes are `x:<uuid>` marks in that string plus a local ledger the browser cannot see.

Photos: primary JPEG as `TDItem.image` (`CKAsset`); extras as companion `TDItem` rows that reuse `image`. Bundled sample assets (`BarnLoft`, etc.) exist only in the iOS catalog.

Share-from-Safari/Instagram uses the App Group inbox, not CloudKit. The Chrome “desktop inbox” (`desktop-api/`, `api.save4two.com`) stores pending URLs in Cloudflare KV — it is **not** the shared list.

### What a browser cannot access

- The on-device SwiftData store
- App Group share drafts and partner phone number
- Headshot photos (local only)
- Push subscriptions / `save4two://` notification deep links
- Private or shared CloudKit databases (the app does not use them)
- Sample image assets unless copied into this folder

---

## Same-iCloud web companion: feasibility

**Architecturally yes**, because the iPhone already stores the shared list in the **public** CloudKit database with stable record names. CloudKit JS is built for that: public reads can work with an API token; writes need Apple ID sign-in.

**Not verified live.** This sketch was not signed into iCloud and did not read or write Chris’s Production records.

| | Verdict |
| --- | --- |
| Read pair + items after invite code | Likely, if the token’s origin is allowed and public records are readable |
| Show primary photos | CloudKit JS `downloadURL`, with `${f}` replaced by a filename and `referrerpolicy=no-referrer` so cvws.icloud-content.com will serve the JPEG |
| Add a text item | Likely if Authenticated users may create `TDItem` rows (the partner iPhone already does this) |
| Register the new id on `TDPair.itemIDs` | **Uncertain** — public records are often creator-write-only; iOS has retries for this. The iPhone can still pick up `notifyKind=add` rows by `pairID` for a while even if catalog registration fails |
| Partner heart on someone else’s item | **Uncertain** — same creator-write rule; iOS already hits `permissionFailure` in some cases |
| Extra photos, deletes, reorder | Out of scope (easy to corrupt the iPhone’s tombstone / catalog protocol) |
| Sign in without a web API token | No |

Apple steps Chris must do in [CloudKit Dashboard](https://icloud.developer.apple.com/) before this can talk to real lists:

1. Container `iCloud.com.chrisfleck.ToDo42` → **Schema** → Production has `TDPair`, `TDPairCode`, `TDItem` (already used by the iPhone).
2. **API Access** → create a **web API token** for this container.
3. Restrict the token to **allowed origins** (for local review: `http://127.0.0.1:4173` and `http://localhost:4173`; later a real HTTPS origin).
4. Leave the environment as **Production** to match the iPhone entitlements.
5. Confirm security roles: Authenticated should at least **read** public `TDPair` / `TDItem` / `TDPairCode`. Write of `TDItem` (and ideally `TDPair.itemIDs`) must match whatever already allows the partner iPhone to add items.
6. Paste the token only into the companion’s setup field or `config.local.js` (gitignored). Never commit it.

Invite codes are 6 digits in the **public** database. Treat the API token like a secret and origin-lock it.

---

## What already existed

| Work | Where | Reuse |
| --- | --- | --- |
| Marketing site | `website/` on `cursor/website-cloudflare-deploy-folder-47ed` and later app branches; live at save4two.com | Look: Caveat wordmark, DM Sans, dark canvas, brand blue. Copied app icon / wordmark / balcony photo |
| Cloudflare website PR | [#39](https://github.com/chrismfleck/ToDo42/pull/39) merged; privacy page [#32](https://github.com/chrismfleck/ToDo42/pull/32) | Branding only |
| Desktop inbox | `desktop-api/`, `desktop-extension/chrome/`, `docs/desktop-inbox.md` | One-way URL drop to the phone via KV. **Not** list sync. Not used here |
| Desktop task prototype | `cursor/narrow-desktop-column-d019`, `cursor/iphone-phase1-prototype-e23c` (PRs #47, #48) | Separate Cloudflare D1 task lists (P / AX / TG / B). **Disconnected from Save4Two iCloud.** Not reused |

---

## Preview (not public)

`/@*` and `/save*` need the rewrite server (plain `python3 -m http.server` will 404 those paths):

```bash
python3 web-companion/preview-server.py
```

If 4173 is already in use, the script picks the next free port and prints the URLs. To force a port: `python3 web-companion/preview-server.py 8787`.

Affiliate helpers: `node web-companion/test_affiliate.js`. Public-vs-private pair gate: `node web-companion/test_pair_privacy.js`. Item-page Book/View rules: `node web-companion/test_save_item_actions.js`.

Then:

```
http://127.0.0.1:4173/
http://127.0.0.1:4173/?preview=creator
http://127.0.0.1:4173/@preview
http://127.0.0.1:4173/save?handle=preview&item=demo-1
http://127.0.0.1:4173/@missing-handle
```

`/@preview` and `/?preview=creator` load six demo spots with no CloudKit token. `/@missing-handle` is the clean unknown-handle error. `/` is the public landing page; the 6-digit pair-code screen is behind *Have a pair code? Open on desktop*. Private signed-in chrome (empty lists, **not** iCloud): `http://127.0.0.1:4173/?preview=ui`. Emergency token paste: `/?setup=1`.

### Public read-only view (`?view=`)

Anyone with the link can open a **public** list **without** Sign in with Apple. Private pair codes and private pair IDs show the not-found page and do **not** load items. The signed-in *Have a pair code? Open on desktop* flow is unchanged.

Public lists are the hidden Option A pairs from iOS (`PublicPairIdentity` UUID **version 5**). Private pairs from `createInvite()` are UUID **version 4**. `/save?pair=` uses the same public-only gate. `/@handle` still loads `TDCreatorHandle.publicPairID`.

Local URLs:

```
http://127.0.0.1:4173/?view=<PUBLIC_INVITE_CODE>
http://127.0.0.1:4173/?view=pair-<PUBLIC_PAIR_UUID>
http://127.0.0.1:4173/?view=<PUBLIC_PAIR_UUID>
http://127.0.0.1:4173/?view=<PUBLIC_INVITE_CODE>&title=Our%20Trip
```

- `view` accepts a 6-digit **public** invite code (`TDPairCode` → public `pairID`), a bare public pair UUID, or `pair-<uuid>`.
- `title` is optional; otherwise the heading is `hostName & guestName` or **Shared Save4Two List**.

If the token is missing you get a read-only error, not the paste-token or Apple sign-in screens. If the code/id is unknown or private: “This shared list was not found.”

---

## Config

Copy `config.example.js` to `config.js` (gitignored) and paste the CloudKit web API token. The live site loads `config.js` automatically so visitors only Sign in with Apple. Never commit `config.js`.

```js
window.SAVE4TWO_CLOUDKIT = {
  containerIdentifier: "iCloud.com.chrisfleck.ToDo42",
  environment: "production",
  apiToken: "PASTE_TOKEN"
};
```

Emergency fallback: `?setup=1` shows the paste-token screen.

---

## Redeploy to app.save4two.com

Use this after every `web-companion/` fix. Do **not** create a new Cloudflare project. Do **not** upload to the marketing site at save4two.com.

| | |
| --- | --- |
| Live URL | https://app.save4two.com |
| Cloudflare project | **delicate-poetry-5019** |
| Zip must include | `index.html`, `app.js`, `affiliate.js`, `pair-privacy.js`, `save-item-actions.js`, `styles.css`, **`config.js`**, `assets/`, `_redirects`, `_headers`, `.well-known/` |

**1. Pull**

```bash
cd /Users/chris/ToDo42
git pull
```

**2. Confirm the token file is still on this Mac**

```bash
cd /Users/chris/ToDo42/web-companion
ls config.js
```

You should see `config.js`. Recreate it only if that file is missing (`cp config.example.js config.js`, paste the CloudKit web API token on one line, save). Never commit `config.js`.

**3. Zip**

```bash
cd /Users/chris/ToDo42/web-companion
zip -r ~/Desktop/save4two-web.zip index.html app.js affiliate.js pair-privacy.js save-item-actions.js styles.css config.js assets _redirects _headers .well-known
```

**4. Replace the live site**

1. [Cloudflare dashboard](https://dash.cloudflare.com/) → **Workers & Pages**
2. Open **delicate-poetry-5019**
3. Top right: **New deployment**
4. Upload **save4two-web.zip** from the Desktop
5. Deploy

**5. Check**

Private window → https://app.save4two.com → hard-refresh.
