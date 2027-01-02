# Your data: where it lives, backups and restore (as of December 2026)

This page is for people who run Fogdrop on their own Cloudflare account (see [self-hosting.md](self-hosting.md)). It says where your notes are kept, the ways to back them up, and how to bring a backup back. Parts that Fogdrop can't do yet are listed under "Current limits".

## Where your data lives

Everything is on your own Cloudflare account. Fogdrop has no central server of its own.

| Place | What is kept there |
| --- | --- |
| D1 (the database) | Fogs, Drops (titles, aliases, tags), Daily Notes, Drop history, data from sources, saved Mastodon posts, your password (as a hash), browser sign-ins, connected Android devices and posting tokens (as hashes) |
| R2 (the bucket) | Images attached to Fogs and images of saved Mastodon posts. If you serve app updates from R2 (`FOGDROP_APP_UPDATE_SOURCE=r2`), also the APK files |
| Your browser or phone | Drafts you haven't saved yet, and app settings such as the language |

**The text of your notes is stored in D1 as plain text.** It is not encrypted, so anyone who can open your Cloudflare account (or a backup file) can read it. Keep your Cloudflare account protected, for example with two-factor sign-in. Encrypting notes on the server is planned but not built yet.

Passwords and tokens are never stored as they are: D1 keeps only a hash. A Mastodon sign-in is kept sealed (encrypted) in D1.

## Ways to back up

There are three, and they cover different things. Using the first two together is a good habit.

| | What it holds | Includes images | Can be loaded back into a server |
| --- | --- | --- | --- |
| D1 export (`.sql`) | The whole database, including your password hash and connected devices | No | Yes |
| ZIP from the Web app | Your notes, images and saved Mastodon posts, plus each Fog as Markdown | Yes | Yes, merged into what is there (Web app) |
| D1 Time Travel | The database as it was at any minute in the last 7 days (Workers Free) or 30 days (Workers Paid) | No | Yes, in place |

### D1 export (SQL file)

This is the backup that can be loaded back into a server. Run it from the folder you deployed from (the unzipped server bundle, or `server/worker` when you build from source):

```sh
# Server bundle
npx wrangler d1 export <your D1 name> --remote --output fogdrop-backup.sql --config wrangler.jsonc

# Built from source
npx wrangler d1 export fogdrop --remote --output fogdrop-backup.sql --config wrangler.selfhost.jsonc
```

With the server bundle, `npm run setup` also does this by itself before every update, and keeps the files in `backups/`.

The file holds every table, including the password hash and the records of connected devices, so treat it like a password: keep it somewhere private and don't share it. It does not hold the images in R2.

### ZIP from the Web app

In the Web app, open Settings and choose "Download a backup". The ZIP holds:

- `backup.json`: your Fogs, Drops, Daily Notes, Drop history, data from sources and saved Mastodon posts, as JSON
- `images/`: the images of your Fogs and of saved Mastodon posts
- `markdown/fogs/`: each Fog as a Markdown file, which you can read without Fogdrop

It does not hold your password, browser sign-ins, connected devices, posting tokens or your Mastodon sign-in. The ZIP is not encrypted, and it includes followers-only Mastodon posts, so keep it somewhere private.

The ZIP is made in the browser and can be at most 64 MB. It can be made only in the Web app, not in the Android app.

### D1 Time Travel

Cloudflare keeps the history of every D1 database on its own. You don't have to turn anything on. To see the current point (a "bookmark"), or to go back to a moment in time:

```sh
npx wrangler d1 time-travel info <your D1 name> --config wrangler.jsonc
npx wrangler d1 time-travel restore <your D1 name> --timestamp 2026-12-31T09:00:00Z --config wrangler.jsonc
```

A restore replaces the whole database with that moment, so everything written after it is lost. It prints the bookmark from just before the restore, which you can use to undo it (`--bookmark <that bookmark>`). Cloudflare's [Time Travel page](https://developers.cloudflare.com/d1/reference/time-travel/) has the details.

## Restoring

### Go back to a recent moment

If something went wrong in the last few days (for example, notes were deleted by mistake), D1 Time Travel is the quickest way: see the section above.

A restore doesn't touch R2. Deleting a Fog also deletes its images from R2, so a Fog you bring back this way comes back without its images. The ZIP from the Web app keeps a copy of them.

### Load an SQL backup into a new database

An SQL backup is loaded into a new, empty D1 database. Loading it into the database you use now fails, because the tables already exist.

1. Create an empty D1 database, for example `fogdrop-restored`:

   ```sh
   npx wrangler d1 create fogdrop-restored
   ```

2. Load the backup into it:

   ```sh
   npx wrangler d1 execute fogdrop-restored --remote --file fogdrop-backup.sql
   ```

3. Point the Worker at the new database.
   - **Server bundle:** in `fogdrop-settings.json`, change `"d1"` to `"fogdrop-restored"` and run `npm run setup`. The setup finds the existing database, applies any newer migrations and deploys.
   - **Built from source:** in your deploy config, change `database_name` and `database_id` to the new database, then apply the migrations and deploy as in [self-hosting.md](self-hosting.md) (steps 4 and 5).

Your password and connected Android devices come back as they were when the backup was made. Images stay in the same R2 bucket, so they keep working as long as you keep that bucket (images of Fogs deleted since the backup are gone, as above). Once everything looks right, you can delete the old database in the Cloudflare dashboard.

### The ZIP from the Web app

In the Web app, open Settings and choose "Import a backup", then pick the ZIP. Fogdrop compares the ZIP with what the server has and shows how many items are new, the same, in conflict, or deleted on this server. Nothing is written until you confirm.

- **Nothing is removed.** Notes on the server that aren't in the ZIP stay as they are.
- **Conflicts:** you choose one rule for all of them: keep the newer version, the server's, or the ZIP's. The other version is kept too, so you can sort it out later: for a Fog, as another Fog tagged `#fogdrop-conflict`; for a Drop, at the end of the Drop's text under a rule, tagged `#fogdrop-conflict`, so the Drop stays one Drop. If one version is empty, the one with text is used and nothing is added.
- **A Drop with the same name** (title or alias, ignoring case and a leading `#`) is treated as the same Drop, whatever its ID.
- **Deleted on this server:** you choose whether to bring them back, and whether to tag them `#fogdrop-restored`. Fog images come back from the ZIP.
- **If the import stops** (a lost connection, or a note edited elsewhere at the same moment), import the same ZIP again: what is already in is recognised, and the rest continues.

Tapping `#fogdrop-conflict` or `#fogdrop-restored` lists what carries the tag; Fogdrop doesn't create Drops for them, and Drop names starting with `fogdrop-` are reserved for these tags.

Saved Mastodon posts come back with their images if the server doesn't have them yet; a post it already has stays as it is. Saving new posts stays paused until you sign in to Mastodon again.

The repository has a developer tool, `npm run backup:restore` in `server/worker`, that loads a ZIP into a fresh local test environment so you can check it. It doesn't write to a deployed server.

## Moving to another Cloudflare account

1. Make an SQL backup on the old account (above).
2. Sign in to the new account (`npx wrangler login`), create an empty D1 database there and load the backup into it, as in steps 1 and 2 of "Load an SQL backup into a new database".
3. Set up Fogdrop on the new account ([self-hosting.md](self-hosting.md)) and give it that database's name. The setup finds the database, applies any newer migrations and deploys. It asks for no new password, because your password came with the backup. (From source, skip `d1 create` in step 1 there and use the new database's ID.)
4. Copy the images from the old R2 bucket to the new one, with a tool that speaks R2's S3-compatible API (such as `rclone`).

The Android app has to be connected again, because the server address changes: in the app's settings, change the server and enter a new connection code.

## Deleting your data

To remove everything, delete the Worker, the D1 database and the R2 bucket in the Cloudflare dashboard. Keep in mind that D1 Time Travel history goes away with the database, and that backup files you saved (SQL or ZIP) stay wherever you put them.

## Current limits

- Only Fogs are written out as Markdown. Drops are in `backup.json` only.
- The ZIP can be at most 64 MB, and only the Web app can make one.
- There is no Fogdrop command that copies the R2 images. Use the ZIP, or a tool for R2's S3-compatible API.
- Notes are stored in D1 as plain text.
