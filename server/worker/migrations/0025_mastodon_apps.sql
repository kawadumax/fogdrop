-- The Mastodon app this Worker registered on an instance (#149). Used when
-- FOGDROP_MASTODON_CLIENT_ID and FOGDROP_MASTODON_CLIENT_SECRET are not set:
-- the first sign-in calls POST /api/v1/apps and keeps the client here. The
-- client secret is sealed with FOGDROP_DATA_KEY. A new FOGDROP_ORIGIN means a
-- new callback, so it gets an app of its own.
CREATE TABLE IF NOT EXISTS mastodon_apps (
  origin TEXT NOT NULL,
  redirect_uri TEXT NOT NULL,
  client_id TEXT NOT NULL,
  sealed_secret TEXT NOT NULL,
  created_ms INTEGER NOT NULL,
  PRIMARY KEY (origin, redirect_uri)
) STRICT;
