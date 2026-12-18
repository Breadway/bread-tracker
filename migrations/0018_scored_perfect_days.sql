-- TRACK-112: days scored as perfect are persisted once the day has ended, so a later weekday
-- edit, deactivation or delete cannot revoke (or create) a perfect-day bonus.
--
-- `stats_perfect_day` holds only the dates that scored perfect. Whether a date has been scored
-- at all is `stats_state.perfect_through`: every date up to and including it has been evaluated
-- exactly once, so a date at or before the watermark that is absent from this table scored not
-- perfect. Dates after the watermark (today, and ended days no write has evaluated yet) are
-- still scored live from the current item definitions.
--
-- `perfect_seeded` is 0 for accounts that existed before this migration. The server seeds them
-- once at startup from what the pre-TRACK-112 rules compute over retained history, so upgrading
-- changes no existing perfect day; after that the watermark only moves forward. An account
-- created after this migration has no history, so it starts seeded with no watermark and its
-- freeze is maintained by sync writes from the first one.

CREATE TABLE stats_perfect_day (
  user_id INTEGER NOT NULL REFERENCES users (id) ON DELETE CASCADE,
  date    TEXT NOT NULL,                 -- canonical YYYY-MM-DD
  PRIMARY KEY (user_id, date)
);

ALTER TABLE stats_state ADD COLUMN perfect_seeded INTEGER NOT NULL DEFAULT 0 CHECK (perfect_seeded IN (0, 1));
ALTER TABLE stats_state ADD COLUMN perfect_through TEXT;

CREATE TRIGGER users_seed_perfect_days AFTER INSERT ON users
BEGIN
  INSERT INTO stats_state (user_id, built, perfect_seeded, perfect_through)
  VALUES (NEW.id, 1, 1, NULL)
  ON CONFLICT (user_id) DO UPDATE SET perfect_seeded = 1;
END;
