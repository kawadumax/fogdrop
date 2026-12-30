CREATE TABLE drop_activity (
  event_id TEXT NOT NULL,
  owner_id TEXT NOT NULL,
  drop_id TEXT NOT NULL,
  kind TEXT NOT NULL CHECK (kind IN ('created', 'updated')),
  occurred_at_ms INTEGER NOT NULL CHECK (occurred_at_ms >= 0),
  PRIMARY KEY (owner_id, event_id),
  FOREIGN KEY (owner_id, drop_id) REFERENCES drops(owner_id, id)
) STRICT;

CREATE INDEX drop_activity_owner_order ON drop_activity(owner_id, occurred_at_ms DESC, event_id DESC);
CREATE INDEX drop_activity_drop ON drop_activity(owner_id, drop_id, kind);

-- Store only the fact of an action, not a copy of the title or note contents.
-- These triggers participate in the same transaction as the Drop write.
CREATE TRIGGER drop_activity_create AFTER INSERT ON drops
WHEN NEW.deleted_at_ms IS NULL AND EXISTS (
  SELECT 1 FROM source_settings
  WHERE owner_id = NEW.owner_id AND source_id = 'drop_activity' AND enabled = 1
)
BEGIN
  INSERT INTO drop_activity(event_id, owner_id, drop_id, kind, occurred_at_ms)
  VALUES (lower(hex(randomblob(4)) || '-' || hex(randomblob(2)) || '-4' || substr(hex(randomblob(2)), 2) || '-8' || substr(hex(randomblob(2)), 2) || '-' || hex(randomblob(6))), NEW.owner_id, NEW.id, 'created', NEW.updated_at_ms);
END;

CREATE TRIGGER drop_activity_edit AFTER UPDATE ON drops
WHEN OLD.deleted_at_ms IS NULL AND NEW.deleted_at_ms IS NULL
  AND (OLD.title IS NOT NEW.title OR OLD.body IS NOT NEW.body OR OLD.tags_json IS NOT NEW.tags_json)
  AND EXISTS (
    SELECT 1 FROM source_settings
    WHERE owner_id = NEW.owner_id AND source_id = 'drop_activity' AND enabled = 1
  )
  -- Opening a new empty Daily Note and immediately starting to write are one activity.
  AND NOT EXISTS (
    SELECT 1 FROM daily_notes n JOIN drop_activity a
      ON a.owner_id = n.owner_id AND a.drop_id = n.drop_id AND a.kind = 'created'
    WHERE n.owner_id = NEW.owner_id AND n.drop_id = NEW.id
      AND a.occurred_at_ms BETWEEN NEW.updated_at_ms - 300000 AND NEW.updated_at_ms
  )
BEGIN
  INSERT INTO drop_activity(event_id, owner_id, drop_id, kind, occurred_at_ms)
  VALUES (lower(hex(randomblob(4)) || '-' || hex(randomblob(2)) || '-4' || substr(hex(randomblob(2)), 2) || '-8' || substr(hex(randomblob(2)), 2) || '-' || hex(randomblob(6))), NEW.owner_id, NEW.id, 'updated', NEW.updated_at_ms);
END;

CREATE TRIGGER drop_activity_delete AFTER UPDATE OF deleted_at_ms ON drops
WHEN OLD.deleted_at_ms IS NULL AND NEW.deleted_at_ms IS NOT NULL
BEGIN
  DELETE FROM drop_activity WHERE owner_id = NEW.owner_id AND drop_id = NEW.id;
END;
