# Fogdrop backup (Web / D1)

From **Settings → Data management → Export data**, download an unencrypted
ZIP. Save it somewhere private: it can contain followers-only Mastodon posts
and attached images.

- `backup.json` has the format identifier `fogdrop-backup` and format
  version 1. It contains Fog and Drop records, daily-note links, Drop activity,
  retained source entries (such as weather), archived Mastodon posts and their
  archive settings. Deleted note bodies are not included. Deleted Mastodon
  archive entries keep only the identifiers needed for future restore.
- `images/` contains Fog attachments and the **already saved** Mastodon
  thumbnails, with file paths and SHA-256 checksums in the manifest. No contact
  is made with Mastodon and no missing original is fetched. Local-only drafts,
  OAuth credentials, Access identity tokens, and general settings are excluded.
- This is a read-only, paged export. Avoid editing other sessions while the
  export runs; it is not an atomic point-in-time snapshot. If a referenced
  file cannot be read, the browser does not produce a partial ZIP.
- The current implementation caps input at 64 MiB to bound browser memory.
  Larger archives need a future streaming export. Keep existing operator
  backups; use an isolated restore to verify this ZIP.

## Restore into a new local environment

From `server/worker`, with Node 22+ and after `npm ci`:

```sh
npm run backup:restore -- restore /private/backup.zip --dry-run
npm run backup:restore -- restore /private/backup.zip --new-local-state /private/new-fogdrop-state
```

Dry-run checks the version, records, relationships and image checksums
without opening a DB or creating files. The Markdown copies in `markdown/` are
skipped; the restore reads `backup.json` and `images/`, and builds the local
database with every migration in `migrations/`. A real restore refuses any existing
target directory, writes local D1/R2 only, and emits a
`FOGDROP-RESTORE-COMPLETE.json` marker only after it finishes. Do not use a
directory from a failed restore. No cloud credentials or network destination
are accepted. Keep the resulting state directory private too.

Use `npx wrangler dev --local --ip 127.0.0.1 --persist-to /private/new-fogdrop-state`
with the repository's local configuration for a local session. The optional
`--mode access` prepares the state for an isolated Worker with Access
configured (owner ID `access-owner` instead of `local-owner`); it does not
provision Access or upload the state. OAuth sessions are never restored.
Existing Mastodon archive data and validated image bytes are kept, but
ingestion is paused until explicitly enabled after reconnecting.
This is an operator tool for empty **local** environments. To merge a ZIP into
a running server, use **Settings → Data → Import a backup** in the
Web app instead.
