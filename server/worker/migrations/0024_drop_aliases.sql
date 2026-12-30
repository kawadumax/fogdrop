-- Other names of a Drop (#181). A Drop's title and aliases are its names:
-- `#name` and `[[name]]` with any of them refer to it, and no two live Drops
-- share a name. The Worker checks that rule (src/drop_names.rs), since SQL
-- cannot fold case beyond ASCII.
ALTER TABLE drops ADD COLUMN aliases_json TEXT NOT NULL DEFAULT '[]'
    CHECK(json_valid(aliases_json) AND json_type(aliases_json) = 'array');
