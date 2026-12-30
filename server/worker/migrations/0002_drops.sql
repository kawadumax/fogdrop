CREATE TABLE drops (
    owner_id TEXT NOT NULL,
    id TEXT NOT NULL,
    title TEXT CHECK(title IS NULL OR length(CAST(title AS BLOB)) <= 512),
    body TEXT NOT NULL CHECK(length(CAST(body AS BLOB)) <= 16384),
    tags_json TEXT NOT NULL CHECK(json_valid(tags_json) AND json_type(tags_json) = 'array'),
    is_bookmarked INTEGER NOT NULL CHECK(is_bookmarked IN (0, 1)),
    create_hash TEXT NOT NULL CHECK(length(create_hash) = 64),
    created_at_ms INTEGER NOT NULL CHECK(created_at_ms BETWEEN 0 AND 253402300799999),
    updated_at_ms INTEGER NOT NULL CHECK(updated_at_ms >= 0),
    revision INTEGER NOT NULL CHECK(revision BETWEEN 1 AND 9007199254740991),
    deleted_at_ms INTEGER,
    CHECK(deleted_at_ms IS NULL OR (
        deleted_at_ms = updated_at_ms AND title IS NULL AND body = ''
        AND tags_json = '[]' AND is_bookmarked = 0
    )),
    PRIMARY KEY (owner_id, id)
) STRICT;

CREATE INDEX drops_listing
ON drops(owner_id, created_at_ms DESC, id DESC)
WHERE deleted_at_ms IS NULL;
