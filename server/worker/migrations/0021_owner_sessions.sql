-- Browser sessions for FOGDROP_AUTH_MODE=session (owner password login).
-- Only a SHA-256 digest of each cookie value is stored.
CREATE TABLE owner_sessions (
    token_hash TEXT PRIMARY KEY NOT NULL CHECK (length(token_hash) = 64),
    owner_id TEXT NOT NULL,
    created_at_ms INTEGER NOT NULL,
    expires_at_ms INTEGER NOT NULL
) STRICT;

CREATE INDEX owner_sessions_expiry ON owner_sessions(expires_at_ms);
