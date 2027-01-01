# Fogdrop v2 Rust Worker

This Worker provides the Fog, Drop, and official weather APIs for Fogdrop Web. Its application code is Rust compiled to WebAssembly with [Cloudflare workers-rs](https://developers.cloudflare.com/workers/languages/rust/) and takes D1 via the Worker binding, not the legacy native libSQL runtime. Node is used by Wrangler, the generated JS shim, and the test tooling only. The legacy application and database are unchanged.

## Run locally

Requires Node 22.22.0, tools for native compilation, and Rust 1.93.0 (CI versions). From this directory:

```
rustup target add wasm32-unknown-unknown
cargo install worker-build --version 0.9.0 --locked
npm ci
npm run db:local
```

Create **git-ignored** `.dev.vars` with these two keys; generate a fresh token via `node -p "require('node:crypto').randomBytes(32).toString('hex')"`:

```
FOGDROP_LOCAL=1
FOGDROP_LOCAL_TOKEN=<paste generated value>
```

Run `npx wrangler dev --local --ip 127.0.0.1 --port 8787`. Requests use `http://127.0.0.1:8787` (not localhost) and need `Authorization: Bearer <that local token>`. Do not expose this port through a LAN, reverse proxy, tunnel, or Cloudflare deployment. The checked-in Wrangler file has a placeholder database ID and no remote binding, routes, Workers.dev, preview URLs, or auth settings. The local authentication branch only runs when the explicit flag, loopback URL and secret are all valid. It never derives ownership from client identity headers.

`npm run db:local` applies only pending migrations to the local `DB` binding.
It includes the [Drop schema](migrations/0002_drops.sql) and the
[official source schema](migrations/0003_source_entries.sql). It never writes to
preview or Dogfood. Deploying a Worker version does not itself migrate D1.

## Fog API (JSON)

| Method and path | Purpose | Success |
| --- | --- | --- |
| `POST /api/v1/fogs` | Create using `{"id":"<canonical lowercase UUID v4/v7>","body":"..." }`. Generate the ID on the client once and retain it for retries. | 201 + `Location` + `ETag` |
| `GET /api/v1/fogs?limit=30&cursor=...` | Timeline, newest first; cursor optional, limit 1–100. Payload is `{"items":[...],"next_cursor":null}` or a continuation string. | 200 |
| `GET /api/v1/fogs/{id}` | Read one Fog. | 200 + `ETag` |
| `PATCH /api/v1/fogs/{id}` | Replace body using `{"body":"..."}`. Send the latest `ETag` in `If-Match`. | 200 + `ETag` |
| `DELETE /api/v1/fogs/{id}` | Clear body and tombstone the ID. Send latest `ETag` in `If-Match`. | 204 |
| `GET /api/v1/fogs/refs?name=...` | Live Fogs whose current revision refers to the Drop name with `#name` or `[[name]]`, newest first, in timeline pages (`limit`, `cursor`). Names match by the Drop name rule (`src/drop_names.rs`). | 200 |
| `GET /api/v1/fogs/refs/pending?limit=50` | Live Fogs whose names the Worker does not have for their current revision (written before the index, by an older app, or by a posting tool), for the app to read again. | 200 |
| `PUT /api/v1/fogs/{id}/refs` | Set the names a revision refers to with `{"refs":["..."]}` and that revision's `ETag` in `If-Match`. | 204, or 412 if the Fog changed |

`POST` and `PATCH` also take an optional `"refs"` list: the names the body refers to with `#tag` or `[[link]]`, which the app reads from the body. The Worker keeps their name keys (migration `0023_fog_refs.sql`) for that revision only and never parses Fog bodies itself.

A Fog response contains `id`, `body`, `created_at_ms`, `updated_at_ms`, and `revision`. Timestamps are Unix milliseconds set by the server. Body preserves exact text (including line endings and whitespace); blank/NUL text is rejected and body is limited to 16,384 UTF-8 bytes. Mutations with bodies require `Content-Type: application/json`. Errors contain `{"error":{"code":"...","message":"..."}}` and responses are not cacheable.

Repeating the same create returns 200 and the current Fog without restoring old text; reuse of that ID with a different create body returns 409; an exact create retry after deletion returns 410. Edits and deletes compare revisions in D1 atomically; 428 means missing `If-Match` and 412 is a live-row conflict. Repeating an edit at the immediate next revision with identical resulting body is safe without applying twice; if further changes intervened, fetch the current state and resolve the conflict rather than automatically resending. Repeating the successful delete with its original ETag also returns 204. Tombstones intentionally retain the ID and creation fingerprint for retries, not the deleted body. Hard purge, backup retention and offline sync are separate design work.

Pagination uses immutable `(created_at_ms, id)` descending order with a versioned keyset cursor, not a snapshot: edits do not reorder results and new writes newer than a cursor are visible on refresh. Cursor strings are not authorization and all reads/writes are owner-scoped.

## Drop API

The D1-backed Web app stores Drops separately from Fogs. See the
[Drop sync contract](../../documents/drop-sync.md) for request bodies,
revision checks, and browser-local data. Stale saves return a conflict rather
than overwriting a newer edit.

## Backup import API

The Web app imports a backup ZIP into a running server through these calls
(#19). Like the export, they need the owner's browser login (Access or session
mode), `X-Fogdrop-Import: 1` and a same-origin request; paired devices can't
use them. Nothing here removes data.

| Call | Use |
| --- | --- |
| `POST /api/v1/import/check` | `{fogs, drops, names}` (up to 100 each), and `mastodon` (origin, account and post IDs): the server's row for each Fog and Drop ID (a deleted one has `deleted_at_ms` and an empty body; an ID the server never had is left out), the live Drop that owns each name, and which of the posts the archive already has |
| `PUT /api/v1/import/images/fog/{fog}/{sha256}` | One Fog image from the ZIP, as raw JPEG or PNG bytes. Stored once; the ID must be the bytes' SHA-256 |
| `PUT /api/v1/import/images/mastodon/{account}/{post}/{image}/{nonce}?origin=…` | One saved thumbnail of an archived Mastodon post (at most 512 KiB), under the 22-character nonce the `mastodon_post` write names |
| `POST /api/v1/import/apply` | `{ops}` (up to 32), written in one D1 transaction |

Each write names the state it expects, `{"state":"absent"}`,
`{"state":"live","revision":n}` or `{"state":"deleted","revision":n}`, and the
reply gives one result per write: `written`, `stale` (the server no longer
matches; check again), `name_taken`, `image_missing` (upload the images
first), or `kept` (a Daily Note, Drop activity, source entry or Mastodon post the server
already has, which the import never replaces). The writes are `put_fog`,
`put_drop`, `daily_note`, `drop_activity`, `source_entry`, `mastodon_post` and
`mastodon_settings`. A `put_fog` may
carry the Fog's `source_id` and `source_ref` from the export (the posting tool
and its key); a new or restored Fog keeps them, unless another Fog already
has that key. A Drop name
starting with `fogdrop-` is refused, except `fogdrop-conflict` and
`fogdrop-restored`, which the import makes for what it could not merge and
what it brought back.

## Verification

From this directory, `cargo fmt --check && cargo test --locked` checks the
Rust contract helpers. After the setup above, `npm run test:integration`
starts a local Worker with its own temporary D1 database and runs the Fog and
Drop HTTP tests, including concurrent edits, pagination, and persistence after
restart. It does not use your regular local database or a Cloudflare account.

## Full Flutter Web shell with local D1

The full shell has a separate build entry point. This does not replace the old
browser-only demo or the native launch flow. From the repository root:

```
cd app
flutter pub get
flutter test test/shell_navigation_test.dart test/simple_editor_test.dart test/d1_fogs_provider_test.dart
flutter build web --release --no-web-resources-cdn --no-wasm-dry-run --pwa-strategy=none --target lib/main_web_d1.dart
```

Open two terminals in `server/worker`. Configure the D1 development settings in
`.dev.vars` and run the Worker as described above on port 8787. In the other
terminal, set the **same** local token in the child process environment only and
run `node serve-web-local.mjs`. For example, PowerShell from this directory:

```powershell
$env:FOGDROP_LOCAL_TOKEN = (Get-Content .dev.vars | Where-Object { $_ -match '^FOGDROP_LOCAL_TOKEN=' }) -replace '^FOGDROP_LOCAL_TOKEN=', ''
node serve-web-local.mjs
```

Open **http://127.0.0.1:8799/**. The loopback proxy serves the real Web bundle and
adds the local bearer token on its server-side request to the local Worker. The
browser sees only a same-origin API. Do not forward either port to a network.
Set `FOGDROP_WEB_PORT` and `FOGDROP_API_PORT` when needed.

The Cloudflare deployment does not use this proxy. In the D1 Web entry point,
Fogs and Drops are stored in D1. The browser-only demo is separate, and its
local data is not imported automatically. Reopen or refresh to see another
session's changes; there is no live push. Stale saves leave the draft intact.

## Owner login without Cloudflare Access (session mode)

`FOGDROP_AUTH_MODE=session` lets a self-hosted install run without a Cloudflare
Access application. The Worker serves its own login page and keeps the owner's
browser sessions in D1. Access mode stays the default; nothing changes for an
existing deployment until its config says `session`.

What is public in session mode:

| Path | Use |
| --- | --- |
| `GET /login` | Login form (no scripts; fixed text only) |
| `POST /api/v1/session` | Form login: `password=…` |
| `POST /api/v1/session/logout` | Ends the current browser session |
| `GET /setup` | First setup and password reset form |
| `POST /api/v1/setup` | `code=…&password=…&confirm=…` |
| `/device/...`, `Authorization: Bearer …` | Paired Android devices, as before |

Everything else needs the `__Host-fogdrop-owner` cookie (HttpOnly, Secure,
SameSite=Lax, 30 days). A page load without it is sent to `/login`; an API call
without it gets 401. Unsafe methods must carry `Origin: FOGDROP_ORIGIN`, as in
Access mode. Data stays under the same owner ID as Access mode, so switching
modes needs no data migration. Mastodon sign-in, backup export and device
management work in both modes.

The owner's password is kept in D1 (`users`, migration `0022_users.sql`) as a
salted PBKDF2-SHA256 hash (100,000 rounds). Nobody passes it on the command line.

Setup for a new deployment that uses session mode (the full self-hosting
walkthrough, in Japanese, is [documents/self-hosting.md](../../documents/self-hosting.md)):

1. Apply the migrations, including `0021_owner_sessions.sql` and
   `0022_users.sql`.
2. Add a rate limit binding named `LOGIN_LIMIT` (for example 10 per 60 s). The
   Worker refuses logins and setup if it is missing.
3. Set `FOGDROP_AUTH_MODE=session` and `FOGDROP_ORIGIN`, and add a secret
   `FOGDROP_SETUP_CODE` with a setup code of 16 characters or more (in the
   Cloudflare dashboard, or when the deploy asks for secrets).
4. Open `/setup`, type the setup code and the new password (12 characters or
   more). This creates the owner and logs in. Then remove any Access
   application for that hostname.

Forgot the password: change `FOGDROP_SETUP_CODE` to a new value and open
`/setup` again. Each setup code works once, so the same value cannot reset the
password twice. A reset logs out every browser; data and paired devices stay.
Without `FOGDROP_SETUP_CODE`, `/setup` does nothing once a password exists, so
the secret can be removed after setup.

Deployments that used the older secret `FOGDROP_OWNER_PASSWORD_HASH` keep
working: the first successful login copies that hash into D1, and the secret is
ignored from then on. `npm run owner:password` still makes
such a hash (`--print` prints it instead of setting the secret), but new
deployments should use `/setup`.

Changing the password with `/setup` ends every browser session. Otherwise, log
out on each browser, or delete rows from `owner_sessions`.

## CI

Pull requests and pushes run the Flutter tests and the Worker's local checks on
GitHub-hosted runners. No Cloudflare credentials or remote D1 are used.

## Official weather source

The Rust Worker uses [Open-Meteo](https://open-meteo.com/), whose free API is
for non-commercial use under its [terms](https://open-meteo.com/en/terms).
Apply `migrations/0003_source_entries.sql` to the target D1 before enabling
this Worker version, using Wrangler's D1 migration ledger. Reconcile
previously hand-applied baseline definitions before applying the migration.

In Settings → Official plugins → Weather, select a supported Japanese city
and opt in. This syncs settings through D1; no device location is collected.
No Cron Trigger or background request is needed. When a day is opened, Fogdrop
asks the Worker to read it first from D1. Only a missing record makes an
upstream request; it then saves under the owner's source and JST date.
Saved entries do not change on later visits or when a new city is selected.
New historical lookups use the region in effect that date and are labeled
model estimates. Today's saved value remains labeled a forecast. No backfill
before opt-in or through a disabled interval. Disabling hides entries without
deleting them, and stops external requests. Unavailable dates can be retried
on a later visit. No third-party HTML or external posting token is involved.
