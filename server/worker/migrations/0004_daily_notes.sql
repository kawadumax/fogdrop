CREATE TABLE daily_notes (
    owner_id TEXT NOT NULL,
    local_date TEXT NOT NULL CHECK(local_date GLOB
        '[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]'),
    drop_id TEXT NOT NULL,
    PRIMARY KEY (owner_id, local_date),
    UNIQUE (owner_id, drop_id),
    FOREIGN KEY (owner_id, drop_id) REFERENCES drops(owner_id, id)
) STRICT;
