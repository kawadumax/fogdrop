-- The Drops each Fog refers to with `#tag` or `[[link]]` (#181), stored as
-- name keys (see src/drop_names.rs). The app reads the names from the body
-- and sends them with the Fog; the Worker never parses Fog bodies.
CREATE TABLE fog_refs (
    owner_id TEXT NOT NULL,
    fog_id TEXT NOT NULL,
    name_key TEXT NOT NULL CHECK(
        length(name_key) > 0 AND length(CAST(name_key AS BLOB)) <= 512
    ),
    PRIMARY KEY (owner_id, name_key, fog_id),
    FOREIGN KEY (owner_id, fog_id) REFERENCES fogs(owner_id, id)
) STRICT;

CREATE INDEX fog_refs_fog ON fog_refs(owner_id, fog_id);

-- Which revision of each Fog the names above belong to. A Fog with no row,
-- or a row for an older revision, has not been read yet: it was written
-- before this table, by an older app, or by a posting tool.
CREATE TABLE fog_ref_state (
    owner_id TEXT NOT NULL,
    fog_id TEXT NOT NULL,
    revision INTEGER NOT NULL CHECK(revision >= 1),
    PRIMARY KEY (owner_id, fog_id),
    FOREIGN KEY (owner_id, fog_id) REFERENCES fogs(owner_id, id)
) STRICT;
