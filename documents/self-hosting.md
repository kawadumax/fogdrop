# Self-hosting (as of December 2026)

These steps run the Fogdrop Worker and the Web app on your own Cloudflare account. They cover only what the current code needs. Parts that are not finished yet are listed under "Current limits".

Everything runs in one Worker. The Rust Worker serves the API and also serves the Flutter Web files (static assets). Data goes into D1 and images into R2.

There are two ways to set it up:

- **The prebuilt server bundle (recommended).** Each [GitHub Release](https://github.com/kawadumax/fogdrop/releases/latest) has `fogdrop-server-<version>.zip` with the Worker and the Web app already built. You need only Node.js 22 and a Cloudflare account. See the next section.
- **Building from source.** You need Rust, `worker-build` and Flutter. See "Build from source" below.

## Current limits

- Both ways use Wrangler (the command line). There is no "Deploy to Cloudflare" button yet.
- `server/worker/wrangler.toml` in the repository is for local development only.
- The password is the one thing you don't set on the command line. You choose it in the browser at `/setup`.

## Set up with the prebuilt server bundle

1. Download `fogdrop-server-<version>.zip` (and its `.sha256` file, to check it with `sha256sum -c`) from the latest release and unzip it.
2. In the unzipped folder, run `npm ci` and then `npm run setup`.
3. The setup signs in to Cloudflare, asks for the names (Enter keeps the defaults) and the address, creates D1 and R2, applies the migrations, deploys, and prints a one-time setup code.
4. Open `/setup` at your address and enter the setup code and your password (step 6 below).

Leave the address empty to use the Worker's `workers.dev` address; the setup finds it after the first deploy. For your own domain, pass it as `npm run setup -- --origin https://notes.example.org` (the domain's zone has to be on the same account).

The setup keeps your answers in `fogdrop-settings.json` and writes `wrangler.jsonc`. To update, unzip the new version, copy `fogdrop-settings.json` into it, and run `npm ci` and `npm run setup` again: it backs up D1 into `backups/`, applies new migrations and deploys. `npm run setup -- --new-setup-code` sets a new setup code if you forget your password. The bundle's `README.md` has the details.

The release workflow builds the bundle from scratch from the release's commit. `bundle.json` in the zip names that commit.

## Build from source

### What you need

- A Cloudflare account (Workers, D1 and R2)
- Node.js 22, Rust 1.93 with the `wasm32-unknown-unknown` target, and `worker-build` 0.9.0
- Flutter, to build the Web app

```sh
rustup target add wasm32-unknown-unknown
cargo install worker-build --version 0.9.0 --locked
cd server/worker
npm ci
npx wrangler login
```

### 1. Create D1 and R2

Run these in `server/worker`. The names are up to you.

```sh
npx wrangler d1 create fogdrop
npx wrangler r2 bucket create fogdrop-images
```

Note the `database_id` that `d1 create` prints.

### 2. Build the Web app

From the repository root:

```sh
cd app
flutter pub get
flutter build web --release --no-web-resources-cdn --no-wasm-dry-run --pwa-strategy=none --target lib/main_web_d1.dart
```

This creates `app/build/web`.

### 3. Write a deploy config

Create a file such as `server/worker/wrangler.selfhost.jsonc`. It holds your account's IDs, so don't commit it.

```jsonc
{
  "name": "fogdrop",
  "main": "build/worker/shim.mjs",
  "compatibility_date": "2026-12-04",
  "build": { "command": "worker-build --release" },
  "workers_dev": true,
  "preview_urls": false,
  "vars": {
    "FOGDROP_AUTH_MODE": "session",
    "FOGDROP_ORIGIN": "https://fogdrop.<your-subdomain>.workers.dev",
    "FOGDROP_DEVICE_INGRESS": "combined_path",
    "FOGDROP_UNIFIED_API": "1"
  },
  "assets": { "directory": "../../app/build/web", "binding": "WEB", "run_worker_first": true },
  "d1_databases": [
    { "binding": "DB", "database_name": "fogdrop", "database_id": "<the database_id you noted>", "migrations_dir": "migrations" }
  ],
  "r2_buckets": [{ "binding": "IMAGES", "bucket_name": "fogdrop-images" }],
  "ratelimits": [
    { "name": "LOGIN_LIMIT", "namespace_id": "1001", "simple": { "limit": 10, "period": 60 } },
    { "name": "DEVICE_PAIR_LIMIT", "namespace_id": "1002", "simple": { "limit": 12, "period": 60 } },
    { "name": "DEVICE_API_LIMIT", "namespace_id": "1003", "simple": { "limit": 120, "period": 60 } }
  ]
}
```

- `FOGDROP_ORIGIN` is the `https://…` part of the URL you open in the browser, with no trailing `/`. You can find your workers.dev subdomain on the Workers page of the dashboard. With a custom domain, use that domain. Requests from any other URL are refused.
- Any `namespace_id` works for `ratelimits`, as long as it doesn't clash with another one in your account. Without `LOGIN_LIMIT`, neither sign-in nor setting the password works.
- `combined_path` and `FOGDROP_UNIFIED_API` let the Android app connect to the same URL (see "Connect the Android app" below).

### 4. Create the tables in D1

```sh
npx wrangler d1 migrations apply fogdrop --remote --config wrangler.selfhost.jsonc
```

Deploying the Worker doesn't change D1 by itself. Run this command again whenever a new version includes migrations.

### 5. Set the setup code and deploy

The setup code (the secret `FOGDROP_SETUP_CODE`) is a string of 16 characters or more that you use once, to choose your password. Add it in the Cloudflare dashboard as a **secret** under the Worker's "Settings → Variables and Secrets". Type the value on that screen and don't show it to anyone. The Worker has to exist first, so the order is:

```sh
npx wrangler deploy --config wrangler.selfhost.jsonc
```

After deploying, add `FOGDROP_SETUP_CODE` in the dashboard.

### 6. Choose your password

Opening the `FOGDROP_ORIGIN` URL takes you to `/setup`. Enter the setup code and a password of 12 characters or more twice. The password is saved in D1 and you are signed in. Only a hash of the password is stored.

Once that's done, you can delete `FOGDROP_SETUP_CODE`. Without it, `/setup` does nothing.

## 7. Connect the Android app (#146)

1. Install the APK from the latest [GitHub Release](https://github.com/kawadumax/fogdrop/releases/latest). On first start, the Android app asks for your server's URL. Enter the `FOGDROP_ORIGIN` value, such as `https://fogdrop.<your-subdomain>.workers.dev`. Only `https://` is accepted, except `http://localhost` and `http://127.0.0.1` for local testing.
2. The app checks the address with `GET /api/v1/instance`, which answers `{"service":"fogdrop","device_pairing":true}` when the Worker accepts app connections. That needs an owner mode, `FOGDROP_DEVICE_INGRESS` set to `combined_path`, `FOGDROP_UNIFIED_API` set to `1`, and the request coming to `FOGDROP_ORIGIN`.
3. In the Web app, open Settings and choose "Connect Android" to issue a connection code, then enter it in the app.

You can change the server later in the app's settings. The app then signs out and asks for a new connection code.

## If you forget your password

1. In the dashboard, set `FOGDROP_SETUP_CODE` to a **value you haven't used before** (add it again if you deleted it).
2. Open `/setup` and enter the new setup code and a new password.

A setup code that was already used can't reset the password. A reset signs out every browser. Your data stays as it is.

## Updating

With the prebuilt bundle, see "Set up with the prebuilt server bundle" above. From source:

1. Build the Web app again from the new code (step 2).
2. Apply the migrations (step 4).
3. Deploy (`npx wrangler deploy --config wrangler.selfhost.jsonc`).

It's safest to back up D1 first (`npx wrangler d1 export fogdrop --remote --output fogdrop-backup.sql --config wrangler.selfhost.jsonc`).

For what to back up, how to restore and where your data is kept, see [backup-and-data.md](backup-and-data.md).

## Where the Android app checks for updates (#111)

When the Android app checks for an update from its settings, it first asks the connected Worker where to look, at `GET /api/v1/app/update`. The Worker variable `FOGDROP_APP_UPDATE_SOURCE` chooses:

| Value | What happens |
| --- | --- |
| Not set | The app's build-time default (`--dart-define=FOGDROP_UPDATE_SOURCE=...`) |
| `github:<owner>/<repo>` | The latest release of that public repository. APKs are named `fogdrop-android-<versionCode>.apk` |
| `r2` | The Worker serves `app-updates/android/latest.json` and `app-updates/android/<versionCode>.apk` from the image bucket (for people who build the app themselves) |
| `off` | No update check |

`latest.json` looks like `{"package":"…","version_code":2011,"version_name":"2011","sha256":"<64 lowercase hex digits>","size":<bytes>}`. Upload the APK first and write `latest.json` last. The app checks the SHA-256 and the size before it opens Android's install screen.

## Connect Mastodon (optional)

Fogdrop can show and save your own posts from one Mastodon instance. You don't need to register an app on Mastodon: the first time you connect, the Worker registers one on the instance (`POST /api/v1/apps`, with only the scopes `read:accounts read:statuses`) and keeps it in D1.

1. Apply the migrations (step 4, or `npm run setup` with the bundle). The app is kept in the table from `0025_mastodon_apps.sql`.
2. In the dashboard, under the Worker's "Settings → Variables and Secrets", add the variable `FOGDROP_MASTODON_ORIGIN`, such as `https://mastodon.social` (`https://` and the host only), and the secret `FOGDROP_DATA_KEY`, 32 random bytes in unpadded base64url. You can make one with `node -e "console.log(require('crypto').randomBytes(32).toString('base64url'))"`. Type it on that screen, and keep a copy somewhere safe: without the same key, Fogdrop can't read the Mastodon connection and you connect again.
3. In Fogdrop, open Settings → Official Plugins → Mastodon and choose **Connect**.

If you'd rather register the app yourself, set the secrets `FOGDROP_MASTODON_CLIENT_ID` and `FOGDROP_MASTODON_CLIENT_SECRET`. The Worker then uses them and registers nothing. The details are in [app/docs/mastodon-oauth.md](../app/docs/mastodon-oauth.md).

## Settings you can skip

- Mastodon is optional (see "Connect Mastodon" above).
- `FOGDROP_LOCAL` and `FOGDROP_LOCAL_TOKEN` are for local development. Never put them on a deployed Worker.
- `FOGDROP_OWNER_PASSWORD_HASH` is the secret from the older setup. New installs don't use it. On a Worker that already has it, the first sign-in moves the value into D1, and the secret isn't read after that.

Details such as the public sign-in paths and cookies are in [server/worker/README.md](../server/worker/README.md).
