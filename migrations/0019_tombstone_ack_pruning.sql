-- TRACK-73: tombstone pruning gated on per-device sync acknowledgements.
--
-- `devices.ack_seq` is the highest sync cursor the device has presented back to the server.
-- A client only presents a cursor it has already applied locally, so the presented cursor is
-- a crash-safe acknowledgement without any wire change: old clients acknowledge by syncing as
-- they always have. A tombstone row may be pruned only when every device of its user has an
-- ack_seq at or past the tombstone's seq, and the tombstone is also older than the retention
-- floor in store.rs.
--
-- `deleted_rows` is the compact record kept after a tombstone row is pruned: who was deleted
-- and when, without the row payload. A later stale push for the key is refused row-by-row
-- from this record (and the tombstone reinserted so it propagates), so pruning can never
-- silently resurrect a deletion. `row_key` is the item id for items, and
-- item_id || char(31) || date for completions.
--
-- `sync_horizons` remembers, per user, the highest seq ever pruned. A client reconnecting
-- with a stale cursor below the horizon gets a forced full resync instead of an incremental
-- page that would silently omit pruned tombstones. The horizon never moves backwards, even
-- after compact deleted records expire.

ALTER TABLE devices ADD COLUMN ack_seq INTEGER NOT NULL DEFAULT 0;

CREATE TABLE deleted_rows (
  user_id    INTEGER NOT NULL REFERENCES users (id) ON DELETE CASCADE,
  kind       TEXT NOT NULL CHECK (kind IN ('item', 'completion')),
  row_key    TEXT NOT NULL,
  deleted_at INTEGER NOT NULL,
  seq        INTEGER NOT NULL,
  pruned_at  INTEGER NOT NULL,
  PRIMARY KEY (user_id, kind, row_key)
);

CREATE TABLE sync_horizons (
  user_id     INTEGER PRIMARY KEY REFERENCES users (id) ON DELETE CASCADE,
  horizon_seq INTEGER NOT NULL
);
