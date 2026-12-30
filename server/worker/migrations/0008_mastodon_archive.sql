CREATE TABLE IF NOT EXISTS mastodon_archive_settings (
  owner_id TEXT NOT NULL,
  origin TEXT NOT NULL,
  account_id TEXT NOT NULL,
  username TEXT NOT NULL,
  activated_ms INTEGER NOT NULL,
  enabled INTEGER NOT NULL CHECK (enabled IN (0, 1)),
  PRIMARY KEY (owner_id, origin, account_id)
) WITHOUT ROWID;

CREATE TABLE IF NOT EXISTS mastodon_archive (
  owner_id TEXT NOT NULL,
  origin TEXT NOT NULL,
  account_id TEXT NOT NULL,
  post_id TEXT NOT NULL,
  payload TEXT CHECK (payload IS NULL OR json_valid(payload)),
  PRIMARY KEY (owner_id, origin, account_id, post_id)
) WITHOUT ROWID;

CREATE INDEX IF NOT EXISTS mastodon_archive_visible_order
  ON mastodon_archive (owner_id, origin, account_id, length(post_id) DESC, post_id DESC)
  WHERE payload IS NOT NULL;
