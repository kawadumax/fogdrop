# Fogdrop server (prebuilt)

This folder runs Fogdrop on your own Cloudflare account. The Worker (API) and the Web app are already built, so you need no Rust or Flutter. One Worker serves both; notes go into D1 and images into R2.

## What you need

- A Cloudflare account that can use Workers, D1 and R2
- Node.js 22 or newer

## Set up

In this folder:

```sh
npm ci
npm run setup
```

The setup:

1. Signs in to Cloudflare (a browser window opens the first time).
2. Asks for the Worker, D1 and R2 names (press Enter for the defaults) and the address you will use. Leave the address empty to use the `workers.dev` address; the setup finds it.
3. Creates the D1 database and the R2 bucket, applies the D1 migrations and deploys.
4. Prints a one-time **setup code**. Open `https://<your address>/setup`, enter the code and a password of 12 characters or more.

The code works once. Afterwards you can delete the secret `FOGDROP_SETUP_CODE` in the dashboard (the Worker's Settings → Variables and Secrets).

Your answers are saved in `fogdrop-settings.json` and the Wrangler config in `wrangler.jsonc`. Neither holds a password, but they hold your account's IDs, so don't publish them.

To use your own domain, give it as the address (`npm run setup -- --origin https://notes.example.org`). The domain's zone has to be on the same Cloudflare account.

## Update

1. Unzip the new `fogdrop-server-<version>.zip`.
2. Copy `fogdrop-settings.json` from the old folder into the new one.
3. Run `npm ci` and `npm run setup` in the new folder.

An update first saves a backup of D1 in `backups/`, then applies new migrations and deploys. Your data and your password stay as they are.

To restore one of those backups, and for other ways to back up, see [Your data: backups and restore](https://github.com/kawadumax/fogdrop/blob/main/documents/backup-and-data.md).

## Connect the Android app

Install the APK from the same GitHub Release. On first start the app asks for your server's address. Then, in the Web app, open Settings → "Connect Android" to get a connection code and enter it in the app.

## If you forget your password

```sh
npm run setup -- --new-setup-code
```

Then open `/setup` and enter the new code and a new password. This signs out every browser; your data and connected devices stay.

## Options

`npm run setup -- --help` lists them: `--origin`, `--name`, `--d1`, `--r2`, `--account` (if you have more than one Cloudflare account), `--new-setup-code`, and `--check` (a dry run that needs no account).

Mastodon and the other optional settings are described in `documents/self-hosting.md` in the source repository. Variables you add in the dashboard stay after each update.

## Check the download

Each release has `fogdrop-server-<version>.zip.sha256` next to the zip:

```sh
sha256sum -c fogdrop-server-<version>.zip.sha256
```

`bundle.json` names the version and the source commit it was built from. The release workflow builds everything from that commit, from scratch.
