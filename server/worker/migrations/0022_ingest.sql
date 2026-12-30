-- Append-only posting from outside tools (for example an AI routine that posts
-- a daily summary). Each post is an ordinary Fog that remembers its source.
-- A NULL source_id is the owner's own Fog.
ALTER TABLE fogs ADD COLUMN source_id TEXT;
-- Caller-chosen key that keeps a retried post from creating a second Fog.
ALTER TABLE fogs ADD COLUMN source_ref TEXT;

CREATE UNIQUE INDEX fogs_source_ref
ON fogs(owner_id, source_id, source_ref)
WHERE source_ref IS NOT NULL;

CREATE INDEX fogs_source_timeline
ON fogs(owner_id, source_id, created_at_ms DESC, id DESC)
WHERE deleted_at_ms IS NULL AND source_id IS NOT NULL;

-- Posting tokens. Only a SHA-256 digest of each token is stored. A token can
-- add Fogs to its one source and nothing else. Revoked rows are kept so the
-- settings screen can show what was revoked; they never authorize again.
CREATE TABLE ingest_tokens (
    id TEXT PRIMARY KEY NOT NULL,
    owner_id TEXT NOT NULL,
    source_id TEXT NOT NULL CHECK (length(source_id) <= 64),
    label TEXT NOT NULL CHECK (length(CAST(label AS BLOB)) <= 128),
    token_hash TEXT NOT NULL UNIQUE CHECK (length(token_hash) = 64),
    created_at_ms INTEGER NOT NULL,
    expires_at_ms INTEGER,
    last_used_at_ms INTEGER,
    revoked_at_ms INTEGER
) STRICT;

CREATE INDEX ingest_tokens_owner ON ingest_tokens(owner_id, created_at_ms DESC);
