# Drop sync

- Drops live in their own `drops` table, separate from Fogs. Older Drops kept in a browser are never moved or deleted automatically.
- A Drop's ID, title, body, tags, bookmark, created and updated times and revision number are shared between devices.
- Nothing is locked while a Drop is open. Saving and deleting send the revision the Drop had when it was opened in `If-Match`, and the database checks and updates it in one SQL statement. On a conflict (412) the text being edited is kept. The revision number is not a history of changes.

## Worker API

These use the same-origin sign-in. Every row belongs to the signed-in user, and a Drop is a separate resource even if it shares a UUID with a Fog.

- `GET /api/v1/drops?limit=30&cursor=…`: `items` and `next_cursor`.
- `POST /api/v1/drops`: `{"id":"…","content":{"title":"…","body":"…","tags":[],"is_bookmarked":false}}`. A new Drop needs a title; the body may be empty. Retrying a create with the same ID and content returns the current revision without writing the first content back.
- `GET /api/v1/drops/{id}`: the content, the revision and an `ETag`.
- `PATCH /api/v1/drops/{id}`: `{"content":{…},"created_at_ms":123}` with `If-Match`. The created time is optional. A change against an old revision is refused. If the response to an update is lost, the app doesn't overwrite automatically.
- `DELETE /api/v1/drops/{id}`: `If-Match` is required. Only a deletion mark and what retries need are kept.

## Names (#181)

- A Drop's title is its name, and `#name` and `[[name]]` both refer to it. Names match ignoring case, surrounding spaces and one leading `#`; full-width and half-width characters stay different. The rule is in `server/worker/src/drop_names.rs` and `app/lib/editor/drop_names.dart`, which are tested against the same cases in `server/worker/src/drop_name_cases.json`.
- Creating or changing a Drop with the name of another live Drop fails with `409 duplicate_drop_title`. A change that keeps the Drop's own name is fine. Responses carry `name_key`, the title normalised by the rule (left out when there is no title). It isn't stored; it is derived from the title each time.
- A Drop's `content` may hold up to 16 `aliases`, other names for it (migration `0024_drop_aliases.sql`). Titles and aliases share one namespace: a name another live Drop has as its title or alias fails with `409 duplicate_drop_title`, and an alias that repeats the Drop's own title or another of its aliases fails with `422 invalid_aliases`. A change that leaves out `aliases` keeps the stored ones, so an older app that doesn't know aliases never deletes them. Responses carry `aliases` and the normalised `alias_keys` only when there are aliases.
- When a Drop is renamed, the app finds the Fogs that refer to the old name through the reference index, and the loaded Drops that do, and asks whether to rewrite them to the new name. Only `#old` and `[[old]]` in bodies are rewritten; code and links stay as written. The app does the rewriting, and each Fog is a `PATCH` at its own revision, which fails if it changed meanwhile. If you don't rewrite, or some references can't be rewritten (Mastodon posts, Fogs the index hasn't read yet, bodies in an old format, failed writes), the old name is kept as an alias so old references still lead to the Drop. With no references at all, the Drop is renamed without asking and no alias is added. Daily notes are left out.

## Migrations

Building or CI never applies D1 migrations to a running deployment. Local tests apply the migrations to a temporary D1 and check both the Fog paths and Drop conflict handling. Apply migrations to each deployment yourself (see [self-hosting](self-hosting.md)).
