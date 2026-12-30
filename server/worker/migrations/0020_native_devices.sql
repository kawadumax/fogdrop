CREATE TABLE native_devices (
    id TEXT PRIMARY KEY NOT NULL,
    owner_id TEXT NOT NULL,
    created_at_ms INTEGER NOT NULL,
    pair_hash TEXT UNIQUE CHECK (pair_hash IS NULL OR length(pair_hash) = 64),
    pair_expires_at_ms INTEGER NOT NULL,
    token_hash TEXT UNIQUE CHECK (token_hash IS NULL OR length(token_hash) = 64),
    token_expires_at_ms INTEGER,
    CHECK (
        (pair_hash IS NOT NULL AND token_hash IS NULL AND token_expires_at_ms IS NULL)
        OR (pair_hash IS NULL AND token_hash IS NOT NULL AND token_expires_at_ms IS NOT NULL)
    )
) STRICT;

CREATE INDEX native_devices_owner ON native_devices(owner_id, created_at_ms DESC);
