# Save4Two web companion (sketch)

A **review-only** browser sketch for existing iPhone users. It talks to the same CloudKit container the shipping Save4Two iPhone app uses. It is **not** published, **not** verified live against iCloud, and it does **not** change the iOS app.

Open `index.html` from a local static server (see Preview). Do not deploy this to save4two.com until Chris approves it and adds an Apple web API token.

---

## What this sketch does

- Sign in with Apple ID through CloudKit JS (after a web API token is configured)
- Open a paired list with the same 6-digit invite code the iPhone uses
- View items by category, including hearts, notes, links, the primary photo, and extra companion photos
- Add a text item (title / link / notes / category) using only Production-safe CloudKit fields

It does **not** upload photos, delete items, reorder, pair a new couple, or touch SwiftData.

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
| `TDItem` | `item-<uuid>` | List row |
| `TDItem` | `extra-<uuid>` … `extra9-<uuid>` | Extra photos; **not** list rows (`sortOrder` negative, empty title) |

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

From the repo root:

```bash
python3 -m http.server 4173 --directory web-companion
```

Then open `http://127.0.0.1:4173/`. Layout-only chrome (empty lists, **not** iCloud data): `http://127.0.0.1:4173/?preview=ui`. Do not point DNS or Cloudflare Pages at this folder until Chris approves.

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
