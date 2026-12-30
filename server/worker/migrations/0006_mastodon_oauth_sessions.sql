CREATE TABLE IF NOT EXISTS mastodon_oauth_sessions (
  owner_id TEXT NOT NULL,
  session_hash TEXT NOT NULL,
  sealed_session TEXT NOT NULL,
  expires_s INTEGER NOT NULL,
  PRIMARY KEY (owner_id, session_hash)
) STRICT;
