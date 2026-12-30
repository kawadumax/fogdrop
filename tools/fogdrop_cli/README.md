# Fogdrop CLI

An optional command-line importer for developers and power users, independent
of the Flutter app. It runs on Windows, Linux and macOS with Dart 3.9 or later.

## Preview locally (default)

From the repository root:

```text
cd tools/fogdrop_cli
dart pub get
dart run bin/fogdrop.dart import logseq --graph "PATH TO YOUR LOGSEQ GRAPH" --limit 10
```

Use the graph folder containing `pages/` and/or `journals/`, **not** its
`logseq/` settings folder. The preview lists source paths and titles and does
not contact Fogdrop, need credentials, or modify your graph. Use
`--section pages` or `--section journals` to narrow the import.

Each Markdown file becomes one Drop with a `logseq` tag. The body, nesting and
wiki-links are kept as Markdown, not rewritten. A valid `YYYY_MM_DD` journal uses
an ISO date for its title; this does not backdate the creation timestamp or
enable any future Daily Note plugin. Page-level `title::` is used when present;
otherwise the filename is used, with `___` interpreted as a namespace separator.
This release does not support Logseq DB graphs, block-ID resolution, or
uploading local attachments; references remain as they were. It reports
duplicate titles, malformed text, and files exceeding 16 KiB instead of
truncating them. Symbolic links are not followed.

## Using the CLI with an assistant

Run `dart run bin/fogdrop.dart import logseq --help` to see examples,
supported formats, how to authenticate, side effects, and exit status.
Have the assistant dry-run and show its intended target and any skips
before authorizing `--apply`. A failed batch can already have created
some Drops; retry with the same ID, never with a fresh graph ID.

## Import a few into a hosted preview

First install [cloudflared](https://developers.cloudflare.com/cloudflare-one/tutorials/cli/)
and sign into **your intended Fogdrop preview**, using its existing Only Me
account:

```text
cloudflared access login https://YOUR-PREVIEW-ORIGIN
dart run bin/fogdrop.dart import logseq --graph "PATH TO YOUR GRAPH" --graph-id "my-logseq" --target "https://YOUR-PREVIEW-ORIGIN" --limit 3 --apply
```

Replace placeholders with actual paths/URLs. No Cloudflare API key or new
admin token is needed, and do not paste credentials into chat. The CLI reads a
short-lived Access token from the installed cloudflared session, or
`FOGDROP_ACCESS_TOKEN` from the process environment when intentionally set. It
uses HTTPS, does not follow redirects, and sends the token only to the exact
origin you specify. Reuse the **same graph ID** for the same graph on every
machine and later retries. A changed path is a new source. An exact retry
will not duplicate a Drop; a conflict, including a changed source at an
already imported path, will not overwrite or resurrect an existing Drop.
Files reported by the plan block writes unless you explicitly add
`--skip-invalid`. A failed network request stops the run; rerun with the same
graph ID. The original Logseq files are never modified.

For local development only, `--local --target http://127.0.0.1:8787` uses
`FOGDROP_LOCAL_TOKEN` and the Worker’s existing loopback-only auth. It is not
a way to bypass Access on a hosted origin.

## Test / compile

```text
dart analyze
dart run test/smoke_test.dart
dart compile exe bin/fogdrop.dart
```

Compile on the platform you want to run on; on Windows, name the output
`fogdrop.exe` with `-o` if desired. No Flutter installation is required.
