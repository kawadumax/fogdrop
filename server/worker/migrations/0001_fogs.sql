CREATE TABLE fogs (
    owner_id TEXT NOT NULL,
    id TEXT NOT NULL,
    body TEXT NOT NULL CHECK(length(CAST(body AS BLOB)) <= 16384),
    create_hash TEXT NOT NULL CHECK(length(create_hash) = 64),
    created_at_ms INTEGER NOT NULL CHECK(created_at_ms >= 0),
    updated_at_ms INTEGER NOT NULL CHECK(updated_at_ms >= created_at_ms),
    revision INTEGER NOT NULL CHECK(revision BETWEEN 1 AND 9007199254740991),
    deleted_at_ms INTEGER,
    CHECK(deleted_at_ms IS NULL OR (deleted_at_ms = updated_at_ms AND body = '')),
    PRIMARY KEY (owner_id, id)
) STRICT;

CREATE INDEX fogs_timeline
ON fogs(owner_id, created_at_ms DESC, id DESC)
WHERE deleted_at_ms IS NULL;
