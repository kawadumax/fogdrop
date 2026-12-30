CREATE TABLE IF NOT EXISTS source_settings (
  owner_id TEXT NOT NULL,
  source_id TEXT NOT NULL,
  enabled INTEGER NOT NULL CHECK (enabled IN (0, 1)),
  configuration TEXT NOT NULL CHECK (json_valid(configuration)),
  revision INTEGER NOT NULL CHECK (revision >= 1),
  updated_at_ms INTEGER NOT NULL,
  last_checked_at_ms INTEGER NOT NULL DEFAULT 0,
  PRIMARY KEY (owner_id, source_id)
);
CREATE INDEX IF NOT EXISTS source_settings_schedule
  ON source_settings(source_id, enabled, last_checked_at_ms);

CREATE TABLE IF NOT EXISTS source_entries (
  owner_id TEXT NOT NULL,
  source_id TEXT NOT NULL,
  external_id TEXT NOT NULL,
  day TEXT NOT NULL,
  payload_version INTEGER NOT NULL CHECK (payload_version >= 1),
  payload TEXT NOT NULL CHECK (json_valid(payload)),
  updated_at_ms INTEGER NOT NULL,
  PRIMARY KEY (owner_id, source_id, external_id)
);
CREATE INDEX IF NOT EXISTS source_entries_by_day
  ON source_entries(owner_id, source_id, day);
