-- Owner accounts for FOGDROP_AUTH_MODE=session.
-- No rows are added here. An install that used the secret
-- FOGDROP_OWNER_PASSWORD_HASH moves it into this table on its first
-- successful login; a new install creates its row on /setup with the secret
-- FOGDROP_SETUP_CODE. id is the owner_id used by every data table.
-- setup_code_hash marks the setup code last used, so one code opens /setup
-- only once. It is a salted PBKDF2 hash, never the code itself.
CREATE TABLE users (
    id TEXT PRIMARY KEY NOT NULL,
    password_hash TEXT NOT NULL,
    setup_code_hash TEXT,
    created_at_ms INTEGER NOT NULL,
    updated_at_ms INTEGER NOT NULL
) STRICT;
