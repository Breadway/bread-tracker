//! Sync storage: last-write-wins upserts with a server-assigned change counter.

use std::collections::{BTreeMap, HashMap, HashSet};

use chrono::{Datelike, Duration, NaiveDate};
use sqlx::{Connection, SqliteConnection};

use crate::db::Db;
use crate::family;
use crate::model::{Completion, Item, RefusedItem, SyncResponse};
use crate::xp;

const DAY_MS: i64 = 86_400_000;

/// TRACK-73 policy: how long a tombstone must age, on top of the all-device acknowledgement
/// gate, before its row may be pruned into `deleted_rows`. Ninety days is deliberately long:
/// a phone can stay offline for a school term, storage is already bounded by the per-user row
/// ceilings, and pruning early buys almost nothing. The age basis is the tombstone's own
/// `deleted_at`, so an ancient tombstone becomes eligible as soon as the last device acks.
pub const TOMBSTONE_RETENTION_MS: i64 = 90 * DAY_MS;

/// TRACK-73 policy: how long a compact `deleted_rows` record is kept after pruning. Four
/// hundred days covers a full annual cycle of device replacement and sits well beyond the
/// tombstone floor, so the resurrection guard outlives the data it guards by a wide margin.
/// Expiry only reopens resurrection for pushes older than this window; the per-user horizon
/// in `sync_horizons` never expires and keeps forcing full resyncs below it.
pub const DELETED_SET_RETENTION_MS: i64 = 400 * DAY_MS;

/// The `deleted_rows.row_key` for an item: its id.
fn deleted_item_key(item_id: &str) -> String {
    item_id.to_string()
}

/// The `deleted_rows.row_key` for a completion: item id and date joined by a unit separator,
/// which cannot appear in a uuid or a `YYYY-MM-DD` date.
fn deleted_completion_key(item_id: &str, date: &str) -> String {
    format!("{item_id}\u{1f}{date}")
}

/// TRACK-73: record that a device has applied every change up to `since`. The caller passes
/// the cursor the device presented on a sync request, capped here at the current global
/// counter so a bogus future cursor cannot ack writes it never saw. Monotonic: a stale
/// request never moves the acknowledgement backwards.
pub async fn record_device_ack(db: &Db, device_id: &str, since: i64) -> Result<(), sqlx::Error> {
    sqlx::query(
        "UPDATE devices SET ack_seq = MAX(ack_seq, MIN(?, (SELECT val FROM meta WHERE key = 'seq'))) \
         WHERE id = ?",
    )
    .bind(since)
    .bind(device_id)
    .execute(db)
    .await?;
    Ok(())
}

pub fn now_ms() -> i64 {
    chrono::Utc::now().timestamp_millis()
}

pub(crate) async fn next_seq(conn: &mut SqliteConnection) -> Result<i64, sqlx::Error> {
    sqlx::query_scalar("UPDATE meta SET val = val + 1 WHERE key = 'seq' RETURNING val")
        .fetch_one(conn)
        .await
}

/// The user's current local date, used as the creation date for an item first seen now.
///
/// The date, not a timestamp: perfect-day scheduling is per local date, and an item created in
/// the evening must not be scheduled for that same day. Missing or unparseable settings fall
/// back to UTC, matching the rest of the settings handling.
pub(crate) async fn first_seen_date(
    conn: &mut SqliteConnection,
    user_id: i64,
) -> Result<String, sqlx::Error> {
    let timezone: Option<String> =
        sqlx::query_scalar("SELECT timezone FROM user_settings WHERE user_id = ?")
            .bind(user_id)
            .fetch_optional(&mut *conn)
            .await?;
    let tz: chrono_tz::Tz = timezone
        .as_deref()
        .and_then(|value| value.parse().ok())
        .unwrap_or(chrono_tz::UTC);
    Ok(chrono::Utc::now()
        .with_timezone(&tz)
        .date_naive()
        .format("%Y-%m-%d")
        .to_string())
}

/// Why a push was refused or failed.
#[derive(Debug, thiserror::Error)]
pub enum PushError {
    /// A completion names an item the caller neither has (live or tombstoned) nor sends in the
    /// same batch. Nothing was written.
    #[error("completion references an unknown item")]
    UnknownItem,
    #[error("{0}")]
    LimitReached(String),
    #[error(transparent)]
    Db(#[from] sqlx::Error),
}

pub(crate) const ITEM_COLS: &str =
    "id, kind, name, weekdays, remind_time, points, due_date, sort, active, updated_at, deleted_at, created_on, created_by, permission_override, seq";
pub(crate) const COMPLETION_COLS: &str = "item_id, date, completed_at, updated_at, deleted_at, seq";

fn pull_sql(table: &str, cols: &str) -> String {
    format!("SELECT {cols} FROM {table} WHERE user_id = ? AND seq > ? AND seq <= ? ORDER BY seq")
}

/// The wire fields whose stored value differs from the incoming row. The app pushes whole
/// rows, so a field being present is not a change; comparing values is what keeps an unchanged
/// row from being refused and a genuine edit from slipping through.
fn changed_item_fields(stored: &Item, incoming: &Item) -> Vec<&'static str> {
    let mut changed = Vec::new();
    if stored.kind != incoming.kind {
        changed.push("kind");
    }
    if stored.name != incoming.name.trim() {
        changed.push("name");
    }
    if stored.weekdays != incoming.weekdays {
        changed.push("weekdays");
    }
    if stored.remind_time != incoming.remind_time {
        changed.push("remind_time");
    }
    if stored.points != incoming.points {
        changed.push("points");
    }
    if stored.due_date != incoming.due_date {
        changed.push("due_date");
    }
    if stored.sort != incoming.sort {
        changed.push("sort");
    }
    if stored.active != incoming.active {
        changed.push("active");
    }
    // Deleting or resurrecting is the tombstone transition, not the timestamp value: a client
    // may re-push the same tombstone with a different clock and that is not a new edit.
    if stored.deleted_at.is_some() != incoming.deleted_at.is_some() {
        changed.push("deleted_at");
    }
    changed
}

/// Whether `level` allows changing `field`. The tables mirror DESIGN.md: completions are always
/// allowed separately and are never part of this list. `full` allows every item field.
fn field_allowed(level: &str, field: &str) -> bool {
    match level {
        "full" => true,
        "complete_and_reschedule" => {
            matches!(field, "due_date" | "weekdays" | "remind_time" | "active")
        }
        _ => false,
    }
}

/// The fields of the completion's item that decide its ledger contribution.
type CompletionItemRow = (
    String,
    i64,
    i64,
    bool,
    Option<i64>,
    Option<String>,
    Option<i64>,
);

/// The item fields a statistics ledger update can depend on, captured before an upsert.
#[derive(Debug, Clone, PartialEq, Eq)]
pub(crate) struct LedgerItem {
    pub(crate) kind: String,
    pub(crate) weekdays: i64,
    pub(crate) points: i64,
    pub(crate) active: bool,
    pub(crate) deleted_at: Option<i64>,
    pub(crate) created_on: Option<String>,
}

impl LedgerItem {
    /// The stored contribution fields of an item row.
    pub(crate) fn from_item(item: &Item) -> Self {
        Self {
            kind: item.kind.clone(),
            weekdays: item.weekdays,
            points: item.points,
            active: item.active,
            deleted_at: item.deleted_at,
            created_on: item.created_on.clone(),
        }
    }

    /// The contribution fields a write will store. `created_on` is passed explicitly because
    /// the server keeps the stored value on an existing row instead of trusting the payload.
    pub(crate) fn from_write(item: &Item, created_on: Option<String>) -> Self {
        Self {
            kind: item.kind.clone(),
            weekdays: item.weekdays,
            points: item.points,
            active: item.active,
            deleted_at: item.deleted_at,
            created_on,
        }
    }

    fn live(&self) -> bool {
        self.deleted_at.is_none()
    }

    fn weekday_bits(&self) -> u8 {
        xp::scheduled_weekday_bits(
            &self.kind,
            self.weekdays,
            self.active,
            self.deleted_at.is_some(),
        )
    }

    /// The canonical creation date when the item has a lower bound, or `None` for a legacy
    /// item with no bound. An unparseable value is treated as no bound, exactly like
    /// [`xp::scheduled_on_parts`] treats it.
    fn created_bound(&self) -> Option<String> {
        self.created_on
            .as_deref()
            .and_then(xp::parse)
            .map(|day| day.format("%Y-%m-%d").to_string())
    }

    fn scheduled_on(&self, day: NaiveDate) -> bool {
        xp::scheduled_on_parts(
            &self.kind,
            self.weekdays,
            self.active,
            self.deleted_at.is_some(),
            self.created_on.as_deref(),
            day,
        )
    }
}

/// Add `delta` to this user's base XP (points of live completed item-days). Zero is a no-op.
async fn ledger_xp_add(
    conn: &mut SqliteConnection,
    user_id: i64,
    delta: i64,
) -> Result<(), sqlx::Error> {
    if delta == 0 {
        return Ok(());
    }
    sqlx::query(
        "INSERT INTO stats_user (user_id, xp_base) VALUES (?, ?)
         ON CONFLICT(user_id) DO UPDATE SET xp_base = xp_base + excluded.xp_base",
    )
    .bind(user_id)
    .bind(delta)
    .execute(&mut *conn)
    .await?;
    Ok(())
}

/// Add `delta` to a date's count of scheduled items that are done. A count that reaches zero
/// removes the row, so `stats_day` holds exactly the dates that can still be perfect.
async fn ledger_day_add(
    conn: &mut SqliteConnection,
    user_id: i64,
    date: &str,
    delta: i64,
) -> Result<(), sqlx::Error> {
    if delta > 0 {
        sqlx::query(
            "INSERT INTO stats_day (user_id, date, done_scheduled) VALUES (?, ?, ?)
             ON CONFLICT(user_id, date) DO UPDATE
               SET done_scheduled = done_scheduled + excluded.done_scheduled",
        )
        .bind(user_id)
        .bind(date)
        .bind(delta)
        .execute(&mut *conn)
        .await?;
    } else if delta < 0 {
        // A row that would reach zero is removed first: `done_scheduled > 0` is also enforced
        // on UPDATE, so decrementing it to zero in place would fail before the cleanup.
        sqlx::query("DELETE FROM stats_day WHERE user_id = ? AND date = ? AND done_scheduled <= ?")
            .bind(user_id)
            .bind(date)
            .bind(-delta)
            .execute(&mut *conn)
            .await?;
        sqlx::query(
            "UPDATE stats_day SET done_scheduled = done_scheduled + ?
             WHERE user_id = ? AND date = ?",
        )
        .bind(delta)
        .bind(user_id)
        .bind(date)
        .execute(&mut *conn)
        .await?;
    }
    Ok(())
}

/// Add `delta` to the count of live scheduled items for one `(weekday, creation date)`.
async fn ledger_schedule_created_add(
    conn: &mut SqliteConnection,
    user_id: i64,
    weekday: i64,
    created_on: &str,
    delta: i64,
) -> Result<(), sqlx::Error> {
    if delta > 0 {
        sqlx::query(
            "INSERT INTO stats_schedule_created (user_id, weekday, created_on, scheduled)
             VALUES (?, ?, ?, ?)
             ON CONFLICT(user_id, weekday, created_on) DO UPDATE
               SET scheduled = scheduled + excluded.scheduled",
        )
        .bind(user_id)
        .bind(weekday)
        .bind(created_on)
        .bind(delta)
        .execute(&mut *conn)
        .await?;
    } else if delta < 0 {
        sqlx::query(
            "DELETE FROM stats_schedule_created
             WHERE user_id = ? AND weekday = ? AND created_on = ? AND scheduled <= ?",
        )
        .bind(user_id)
        .bind(weekday)
        .bind(created_on)
        .bind(-delta)
        .execute(&mut *conn)
        .await?;
        sqlx::query(
            "UPDATE stats_schedule_created SET scheduled = scheduled + ?
             WHERE user_id = ? AND weekday = ? AND created_on = ?",
        )
        .bind(delta)
        .bind(user_id)
        .bind(weekday)
        .bind(created_on)
        .execute(&mut *conn)
        .await?;
    }
    Ok(())
}

/// Adjust the schedule ledger after an item's live membership changes.
///
/// `stats_schedule` keeps the per-weekday count of every live scheduled item, including those
/// with a creation date. `stats_schedule_created` keeps the same count split by creation date,
/// so `/stats` can subtract the items that did not exist yet on a given date. Both are exact:
/// `scheduled(D)` is `stats_schedule[weekday(D)]` minus every `stats_schedule_created` row for
/// that weekday whose creation date is on or after `D`. An item without a creation date has no
/// lower bound and never appears in the second table.
async fn ledger_schedule_delta(
    conn: &mut SqliteConnection,
    user_id: i64,
    previous: Option<&LedgerItem>,
    current: &LedgerItem,
) -> Result<(), sqlx::Error> {
    let old_bits = previous.map(LedgerItem::weekday_bits).unwrap_or(0);
    let new_bits = current.weekday_bits();
    let old_bound = previous.and_then(LedgerItem::created_bound);
    let new_bound = current.created_bound();
    for weekday in 0..7u8 {
        let bit = 1u8 << weekday;
        let was = i64::from(old_bits & bit != 0);
        let now = i64::from(new_bits & bit != 0);
        let delta = now - was;
        if delta > 0 {
            sqlx::query(
                "INSERT INTO stats_schedule (user_id, weekday, scheduled) VALUES (?, ?, ?)
                 ON CONFLICT(user_id, weekday) DO UPDATE
                   SET scheduled = scheduled + excluded.scheduled",
            )
            .bind(user_id)
            .bind(weekday)
            .bind(delta)
            .execute(&mut *conn)
            .await?;
        } else if delta < 0 {
            sqlx::query(
                "UPDATE stats_schedule SET scheduled = scheduled + ?
                 WHERE user_id = ? AND weekday = ?",
            )
            .bind(delta)
            .bind(user_id)
            .bind(weekday)
            .execute(&mut *conn)
            .await?;
            sqlx::query(
                "DELETE FROM stats_schedule WHERE user_id = ? AND weekday = ? AND scheduled <= 0",
            )
            .bind(user_id)
            .bind(weekday)
            .execute(&mut *conn)
            .await?;
        }

        // A creation bound is immutable, so only a membership change can move it. When both
        // sides carry the same bound the two writes cancel, so skip them.
        let old_entry = if was != 0 { old_bound.as_deref() } else { None };
        let new_entry = if now != 0 { new_bound.as_deref() } else { None };
        if old_entry != new_entry {
            if let Some(created) = old_entry {
                ledger_schedule_created_add(conn, user_id, i64::from(weekday), created, -1).await?;
            }
            if let Some(created) = new_entry {
                ledger_schedule_created_add(conn, user_id, i64::from(weekday), created, 1).await?;
            }
        }
    }
    Ok(())
}

/// Move the statistics ledger from `previous` to `current` after an item row was written.
///
/// Shared by the sync upsert and the parent item routes: DESIGN.md requires every writer of
/// `items` to maintain the same aggregates, and using one helper keeps the two paths from
/// drifting. `done_days` comes from `stats_item_date`, so a points change scales the XP already
/// earned by the item's completed dates.
pub(crate) async fn apply_item_ledger(
    conn: &mut SqliteConnection,
    user_id: i64,
    item_id: &str,
    previous: Option<&LedgerItem>,
    current: &LedgerItem,
) -> Result<(), sqlx::Error> {
    let done_days: i64 = sqlx::query_scalar(
        "SELECT COUNT(*) FROM stats_item_date WHERE user_id = ? AND item_id = ?",
    )
    .bind(user_id)
    .bind(item_id)
    .fetch_one(&mut *conn)
    .await?;
    let old_xp = previous
        .filter(|p| p.live())
        .map(|p| p.points * done_days)
        .unwrap_or(0);
    let new_xp = if current.live() {
        current.points * done_days
    } else {
        0
    };
    ledger_xp_add(conn, user_id, new_xp - old_xp).await?;

    let old_bits = previous.map(LedgerItem::weekday_bits).unwrap_or(0);
    let new_bits = current.weekday_bits();
    if old_bits != new_bits
        || previous.and_then(LedgerItem::created_bound) != current.created_bound()
    {
        let dates: Vec<String> = sqlx::query_scalar(
            "SELECT date FROM stats_item_date WHERE user_id = ? AND item_id = ?",
        )
        .bind(user_id)
        .bind(item_id)
        .fetch_all(&mut *conn)
        .await?;
        for date in dates {
            let Some(day) = crate::xp::parse(&date) else {
                continue;
            };
            // Evaluate the full predicate on each side: the creation bound means a weekday bit
            // is not enough to decide whether this date counted.
            let was = previous.is_some_and(|item| item.scheduled_on(day));
            let now = current.scheduled_on(day);
            if was != now {
                ledger_day_add(conn, user_id, &date, if now { 1 } else { -1 }).await?;
            }
        }
        ledger_schedule_delta(conn, user_id, previous, current).await?;
    }
    Ok(())
}

/// TRACK-112 scored state: `(seeded, watermark)` from `stats_state`, or `None` when this
/// database predates migration 0018 (a partial-migrator test database), in which case there is
/// nothing to freeze and every date scores live exactly as before.
async fn scored_watermark_on(
    conn: &mut SqliteConnection,
    user_id: i64,
) -> Result<Option<(bool, Option<NaiveDate>)>, sqlx::Error> {
    let present: bool = sqlx::query_scalar(
        "SELECT EXISTS(SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'stats_perfect_day')",
    )
    .fetch_one(&mut *conn)
    .await?;
    if !present {
        return Ok(None);
    }
    let row: Option<(i64, Option<String>)> =
        sqlx::query_as("SELECT perfect_seeded, perfect_through FROM stats_state WHERE user_id = ?")
            .bind(user_id)
            .fetch_optional(&mut *conn)
            .await?;
    Ok(Some(match row {
        Some((seeded, through)) => (seeded != 0, through.as_deref().and_then(xp::parse)),
        // No state row yet: unseeded, and the freeze below will seed it.
        None => (false, None),
    }))
}

/// The full scored record for one user: seeded flag, watermark and the dates that scored
/// perfect. `None` only on a database without migration 0018.
pub(crate) async fn scored_state_on(
    conn: &mut SqliteConnection,
    user_id: i64,
) -> Result<Option<(bool, Option<NaiveDate>, std::collections::BTreeSet<String>)>, sqlx::Error> {
    let Some((seeded, through)) = scored_watermark_on(conn, user_id).await? else {
        return Ok(None);
    };
    let dates: Vec<String> = sqlx::query_scalar(STATS_PERFECT_SQL)
        .bind(user_id)
        .fetch_all(&mut *conn)
        .await?;
    Ok(Some((seeded, through, dates.into_iter().collect())))
}

/// The scored record as the sync wire sends it: `(through, perfect dates)`, both empty when
/// the account is unseeded or the database predates migration 0018.
pub(crate) async fn scored_response_record(
    conn: &mut SqliteConnection,
    user_id: i64,
) -> Result<(Option<String>, Vec<String>), sqlx::Error> {
    if let Some((true, through, perfect)) = scored_state_on(conn, user_id).await? {
        return Ok((
            through.map(|d| d.format("%Y-%m-%d").to_string()),
            perfect.into_iter().collect(),
        ));
    }
    Ok((None, Vec::new()))
}

/// Whether a write ending on `today` (the user's local date) must freeze ended days first:
/// the account is unseeded, or the watermark has not reached yesterday yet.
pub(crate) async fn scored_freeze_needed(
    conn: &mut SqliteConnection,
    user_id: i64,
    today: NaiveDate,
) -> Result<bool, sqlx::Error> {
    Ok(match scored_watermark_on(conn, user_id).await? {
        Some((seeded, through)) => !seeded || through.is_none_or(|t| t < today - Duration::days(1)),
        None => false,
    })
}

/// Score every ended date after the watermark exactly once and persist the perfect ones
/// (TRACK-112).
///
/// Called at the end of a write transaction, after the batch's completions are in the ledger
/// (late-arriving ticks for an ended day still count) but with item definitions viewed as they
/// were before the write: `pre_write_items` holds the stored rows of items this write changed,
/// and those replace the just-written definitions for the evaluation. A weekday edit,
/// deactivation or delete that arrives after a day ended therefore cannot rescore that day in
/// either direction. Dates with no live completions cannot be perfect and need no evaluation;
/// the watermark jumping past them records that. The cost is one pass over the candidate dates
/// (distinct completion dates after the watermark), paid at most once per day per user because
/// the watermark then sits at yesterday.
pub(crate) async fn freeze_ended_days(
    conn: &mut SqliteConnection,
    user_id: i64,
    today: NaiveDate,
    pre_write_items: &HashMap<String, Item>,
) -> Result<(), sqlx::Error> {
    let Some((seeded, through)) = scored_watermark_on(conn, user_id).await? else {
        return Ok(());
    };
    let yesterday = today - Duration::days(1);
    if seeded && through.is_some_and(|t| t >= yesterday) {
        return Ok(());
    }
    let today_s = today.format("%Y-%m-%d").to_string();
    let mut sql =
        String::from("SELECT DISTINCT date FROM stats_item_date WHERE user_id = ? AND date < ?");
    if let Some(t) = through {
        sql.push_str(" AND date > ?");
        let after = t.format("%Y-%m-%d").to_string();
        let candidates: Vec<String> = sqlx::query_scalar(&sql)
            .bind(user_id)
            .bind(&today_s)
            .bind(after)
            .fetch_all(&mut *conn)
            .await?;
        return freeze_candidates(
            conn,
            user_id,
            seeded,
            yesterday,
            candidates,
            pre_write_items,
        )
        .await;
    }
    let candidates: Vec<String> = sqlx::query_scalar(&sql)
        .bind(user_id)
        .bind(&today_s)
        .fetch_all(&mut *conn)
        .await?;
    freeze_candidates(
        conn,
        user_id,
        seeded,
        yesterday,
        candidates,
        pre_write_items,
    )
    .await
}

async fn freeze_candidates(
    conn: &mut SqliteConnection,
    user_id: i64,
    seeded: bool,
    yesterday: NaiveDate,
    candidates: Vec<String>,
    pre_write_items: &HashMap<String, Item>,
) -> Result<(), sqlx::Error> {
    // Seeding an account that predates the freeze must not seal dates it has no candidates
    // for yet: a fresh database seeds with no history, and the first push can still carry a
    // whole past history. So a seed advances the watermark only to the latest date it actually
    // evaluated (or leaves it unset when there was nothing to evaluate); a normal freeze, by
    // contrast, settles everything up to yesterday because the account is in steady state and
    // an ended day with no completions is settled not-perfect.
    let through_new = if seeded {
        Some(yesterday)
    } else {
        candidates.iter().filter_map(|d| xp::parse(d)).max()
    };
    // The definition view: items as stored now, with the pre-write rows of changed items put
    // back, so this write's own definition edits cannot rescore an ended day.
    let stored: Vec<Item> =
        sqlx::query_as::<_, Item>(&format!("SELECT {ITEM_COLS} FROM items WHERE user_id = ?"))
            .bind(user_id)
            .fetch_all(&mut *conn)
            .await?;
    let mut view: HashMap<String, Item> = stored.into_iter().map(|i| (i.id.clone(), i)).collect();
    for (id, item) in pre_write_items {
        view.insert(id.clone(), item.clone());
    }
    for date_s in candidates {
        let Some(day) = xp::parse(&date_s) else {
            continue;
        };
        let done: HashSet<String> = sqlx::query_scalar(
            "SELECT item_id FROM stats_item_date WHERE user_id = ? AND date = ?",
        )
        .bind(user_id)
        .bind(&date_s)
        .fetch_all(&mut *conn)
        .await?
        .into_iter()
        .collect();
        let scheduled: Vec<&Item> = view
            .values()
            .filter(|i| {
                xp::scheduled_on_parts(
                    &i.kind,
                    i.weekdays,
                    i.active,
                    i.deleted_at.is_some(),
                    i.created_on.as_deref(),
                    day,
                )
            })
            .collect();
        if !scheduled.is_empty() && scheduled.iter().all(|i| done.contains(&i.id)) {
            sqlx::query("INSERT OR IGNORE INTO stats_perfect_day (user_id, date) VALUES (?, ?)")
                .bind(user_id)
                .bind(&date_s)
                .execute(&mut *conn)
                .await?;
        }
    }
    let through_s = through_new.map(|d| d.format("%Y-%m-%d").to_string());
    let updated = sqlx::query(
        "UPDATE stats_state SET perfect_seeded = 1, perfect_through = ?
         WHERE user_id = ?",
    )
    .bind(&through_s)
    .bind(user_id)
    .execute(&mut *conn)
    .await?
    .rows_affected();
    if updated == 0 {
        sqlx::query(
            "INSERT INTO stats_state (user_id, built, perfect_seeded, perfect_through)
             VALUES (?, 0, 1, ?)",
        )
        .bind(user_id)
        .bind(&through_s)
        .execute(&mut *conn)
        .await?;
    }
    Ok(())
}

/// Base XP, day and schedule queries. Kept as constants so `/stats` and its query-plan test
/// execute exactly the same statements.
const STATS_PERFECT_SQL: &str =
    "SELECT date FROM stats_perfect_day WHERE user_id = ? ORDER BY date";
const STATS_XP_SQL: &str = "SELECT COALESCE((SELECT xp_base FROM stats_user WHERE user_id = ?), 0)";
const STATS_DAYS_SQL: &str =
    "SELECT date, done_scheduled FROM stats_day WHERE user_id = ? ORDER BY date";
const STATS_SCHEDULE_SQL: &str = "SELECT weekday, scheduled FROM stats_schedule WHERE user_id = ?";
const STATS_SCHEDULE_CREATED_SQL: &str =
    "SELECT weekday, created_on, scheduled FROM stats_schedule_created WHERE user_id = ?";
const STATS_HABITS_SQL: &str =
    "SELECT id FROM items WHERE user_id = ? AND deleted_at IS NULL AND kind = 'habit' ORDER BY id";
/// Count consecutive completed days ending at the anchor date. The seed row only exists when
/// the anchor is done, so an empty walk returns zero.
const STATS_STREAK_SQL: &str = "WITH RECURSIVE streak(d, n) AS (
        SELECT ?, 1 WHERE EXISTS (
            SELECT 1 FROM stats_item_date WHERE user_id = ? AND item_id = ? AND date = ?
        )
        UNION ALL
        SELECT date(streak.d, '-1 day'), streak.n + 1 FROM streak
        WHERE EXISTS (
            SELECT 1 FROM stats_item_date
            WHERE user_id = ? AND item_id = ? AND date = date(streak.d, '-1 day')
        )
    ) SELECT COALESCE(MAX(n), 0) FROM streak";

/// Storage for one user. Every query on a user-owned table (items, completions,
/// reminders_sent) lives here and binds `user_id`, and the id is private, so a handler cannot
/// run such a query without naming whose data it is. Build one per request from the
/// authenticated caller (`auth::UserId`), never from request input.
#[derive(Clone)]
pub struct UserDb {
    db: Db,
    user_id: i64,
}

impl UserDb {
    pub fn new(db: &Db, user_id: i64) -> Self {
        Self {
            db: db.clone(),
            user_id,
        }
    }

    pub fn user_id(&self) -> i64 {
        self.user_id
    }

    /// Apply client rows. A row only wins when its `updated_at` is newer than the stored one.
    /// Future timestamps are clamped to a day ahead so a bad phone clock cannot freeze a row.
    /// An id that another user also holds is a different row: keys are (user_id, id).
    ///
    /// Completion references are checked against this user's items inside the same write
    /// transaction, before any row is written: a completion may name an item the user has
    /// (live or tombstoned, so an old offline client whose item was deleted on another device
    /// still syncs) or one sent in the same batch. Anything else, including an item that only
    /// another user holds, is refused with [`PushError::UnknownItem`] and nothing is written.
    pub async fn apply_push(
        &self,
        items: &[Item],
        completions: &[Completion],
    ) -> Result<(), PushError> {
        self.apply_push_limited(items, completions, &crate::config::Limits::default())
            .await
            .map(|_| ())
    }

    /// Apply a push, returning the item rows a family permission refused. A refused row is not
    /// written at all and carries the stored server row so the client can revert it. Completions
    /// are never refused: a child may always tick and un-tick any item on their own list.
    pub async fn apply_push_limited(
        &self,
        items: &[Item],
        completions: &[Completion],
        limits: &crate::config::Limits,
    ) -> Result<Vec<RefusedItem>, PushError> {
        // BEGIN IMMEDIATE serializes admission across processes, so normal contention
        // waits instead of upgrading a read snapshot. If SQLite still reports busy after
        // its busy timeout, reuse the shared one-retry policy rather than surfacing an
        // internal error. A retry starts from scratch: neither the counts nor any upsert
        // from the failed attempt can leak into it.
        crate::db::retry_busy(
            |err| matches!(err, PushError::Db(e) if crate::db::is_busy_database_error(e)),
            || self.try_apply_push(items, completions, limits),
        )
        .await
    }

    async fn try_apply_push(
        &self,
        items: &[Item],
        completions: &[Completion],
        limits: &crate::config::Limits,
    ) -> Result<Vec<RefusedItem>, PushError> {
        let ceiling = now_ms() + DAY_MS;
        let mut tx = self.db.begin_with("BEGIN IMMEDIATE").await?;
        let mut item_count: i64 =
            sqlx::query_scalar("SELECT COUNT(*) FROM items WHERE user_id = ?")
                .bind(self.user_id)
                .fetch_one(&mut *tx)
                .await?;
        let mut completion_count: i64 =
            sqlx::query_scalar("SELECT COUNT(*) FROM completions WHERE user_id = ?")
                .bind(self.user_id)
                .fetch_one(&mut *tx)
                .await?;

        let incoming: HashSet<&str> = items.iter().map(|i| i.id.as_str()).collect();
        let mut unknown: Vec<&str> = completions
            .iter()
            .map(|c| c.item_id.as_str())
            .filter(|id| !incoming.contains(id))
            .collect::<HashSet<_>>()
            .into_iter()
            .collect();
        if !unknown.is_empty() {
            unknown.sort_unstable();
            let placeholders = vec!["?"; unknown.len()].join(",");
            let sql = format!("SELECT id FROM items WHERE user_id = ? AND id IN ({placeholders})");
            let mut q = sqlx::query_scalar::<_, String>(&sql).bind(self.user_id);
            for id in &unknown {
                q = q.bind(*id);
            }
            let known: HashSet<String> = q.fetch_all(&mut *tx).await?.into_iter().collect();
            // TRACK-73: an item whose tombstone was pruned counts as known-deleted, exactly
            // like a retained tombstone, so an old offline client's completion still syncs
            // instead of rejecting its whole batch. The compact deleted record is the proof.
            let missing: Vec<&str> = unknown
                .iter()
                .copied()
                .filter(|id| !known.contains(*id))
                .collect();
            if !missing.is_empty() {
                let placeholders = vec!["?"; missing.len()].join(",");
                let sql = format!(
                    "SELECT row_key FROM deleted_rows \
                     WHERE user_id = ? AND kind = 'item' AND row_key IN ({placeholders})"
                );
                let mut q = sqlx::query_scalar::<_, String>(&sql).bind(self.user_id);
                for id in &missing {
                    q = q.bind(*id);
                }
                let known_deleted: HashSet<String> =
                    q.fetch_all(&mut *tx).await?.into_iter().collect();
                if missing.iter().any(|id| !known_deleted.contains(*id)) {
                    return Err(PushError::UnknownItem);
                }
            }
        }

        // A new item gets the creation date the client sent, or the user's local date the first
        // time the server sees it. An existing row keeps its stored value forever, including a
        // legacy NULL, so a later push can never move the day an item starts counting toward
        // perfect days and retroactively rescore history.
        let first_seen = first_seen_date(&mut tx, self.user_id).await?;
        // TRACK-112: if this write is the first since a day ended, capture the pre-write item
        // definitions so the ended day can be frozen under them at the end of the transaction,
        // after this batch's completions (possibly late ticks) are in the ledger.
        let scored_today = xp::parse(&first_seen);
        let freeze_needed = match scored_today {
            Some(day) => scored_freeze_needed(&mut tx, self.user_id, day).await?,
            None => false,
        };
        let pre_write_items: HashMap<String, Item> = if freeze_needed {
            let stored: Vec<Item> = sqlx::query_as::<_, Item>(&format!(
                "SELECT {ITEM_COLS} FROM items WHERE user_id = ?"
            ))
            .bind(self.user_id)
            .fetch_all(&mut *tx)
            .await?;
            stored.into_iter().map(|i| (i.id.clone(), i)).collect()
        } else {
            HashMap::new()
        };
        let mut refused = Vec::new();
        // A child may have several active parents; resolve each parent's default once.
        let mut link_defaults: HashMap<i64, Option<String>> = HashMap::new();
        for it in items {
            let updated = it.updated_at.min(ceiling);
            let existing: Option<Item> = sqlx::query_as(&format!(
                "SELECT {ITEM_COLS} FROM items WHERE user_id = ? AND id = ?"
            ))
            .bind(self.user_id)
            .bind(&it.id)
            .fetch_optional(&mut *tx)
            .await?;
            if existing.as_ref().is_some_and(|e| e.updated_at >= updated) {
                continue;
            }

            // TRACK-73: a pruned tombstone survives as a compact deleted record. A push that
            // is not newer than the deletion is stale (an offline or restored client that
            // never saw the delete): refuse it row-by-row by reinserting the tombstone from
            // the incoming fields, so the deletion propagates to every client in this same
            // response instead of resurrecting. A push newer than the deletion is a genuine
            // recreate under last-write-wins and clears the compact record.
            if existing.is_none() {
                let deleted: Option<(i64, i64)> = sqlx::query_as(
                    "SELECT deleted_at, seq FROM deleted_rows \
                     WHERE user_id = ? AND kind = 'item' AND row_key = ?",
                )
                .bind(self.user_id)
                .bind(&it.id)
                .fetch_optional(&mut *tx)
                .await?;
                if let Some((deleted_at, _)) = deleted {
                    if updated > deleted_at {
                        sqlx::query(
                            "DELETE FROM deleted_rows \
                             WHERE user_id = ? AND kind = 'item' AND row_key = ?",
                        )
                        .bind(self.user_id)
                        .bind(&it.id)
                        .execute(&mut *tx)
                        .await?;
                    } else {
                        let seq = next_seq(&mut tx).await?;
                        let created_on =
                            Some(it.created_on.clone().unwrap_or_else(|| first_seen.clone()));
                        sqlx::query(
                            "INSERT INTO items (user_id, id, kind, name, weekdays, remind_time, points, due_date, sort, active, updated_at, deleted_at, created_on, created_by, seq)
                             VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                             ON CONFLICT(user_id, id) DO UPDATE SET
                               kind = excluded.kind, name = excluded.name, weekdays = excluded.weekdays,
                               remind_time = excluded.remind_time, points = excluded.points, due_date = excluded.due_date,
                               sort = excluded.sort, active = excluded.active, updated_at = excluded.updated_at,
                               deleted_at = excluded.deleted_at, seq = excluded.seq",
                        )
                        .bind(self.user_id)
                        .bind(&it.id)
                        .bind(&it.kind)
                        .bind(it.name.trim())
                        .bind(it.weekdays)
                        .bind(&it.remind_time)
                        .bind(it.points)
                        .bind(&it.due_date)
                        .bind(it.sort)
                        .bind(it.active)
                        .bind(deleted_at)
                        .bind(deleted_at)
                        .bind(created_on.clone())
                        .bind(self.user_id)
                        .bind(seq)
                        .execute(&mut *tx)
                        .await?;
                        sqlx::query(
                            "DELETE FROM deleted_rows \
                             WHERE user_id = ? AND kind = 'item' AND row_key = ?",
                        )
                        .bind(self.user_id)
                        .bind(&it.id)
                        .execute(&mut *tx)
                        .await?;
                        let current = LedgerItem {
                            deleted_at: Some(deleted_at),
                            ..LedgerItem::from_write(it, created_on)
                        };
                        apply_item_ledger(&mut tx, self.user_id, &it.id, None, &current).await?;
                        continue;
                    }
                }
            }

            // TRACK-57: an item a parent assigned stays server-enforced per field. The caller
            // owns the row (it lives under their user_id) but the stored `created_by` is the
            // authority, never the payload. Only an active link grants a level; a pending or
            // revoked link grants nothing, so the item behaves as the child's own again.
            if let Some(stored) = &existing {
                if let Some(creator) = stored.created_by.filter(|c| *c != self.user_id) {
                    let default = match link_defaults.get(&creator) {
                        Some(default) => default.clone(),
                        None => {
                            let default: Option<String> = sqlx::query_scalar(
                                "SELECT default_permission FROM family_links
                                 WHERE parent_id = ? AND child_id = ? AND status = 'active'",
                            )
                            .bind(creator)
                            .bind(self.user_id)
                            .fetch_optional(&mut *tx)
                            .await?;
                            link_defaults.insert(creator, default.clone());
                            default
                        }
                    };
                    if let Some(default) = &default {
                        let level = family::effective_permission(
                            stored.permission_override.as_deref(),
                            Some(default.as_str()),
                        )
                        .expect("an active link always yields a level");
                        let disallowed: Vec<String> = changed_item_fields(stored, it)
                            .into_iter()
                            .filter(|field| !field_allowed(&level, field))
                            .map(str::to_string)
                            .collect();
                        if !disallowed.is_empty() {
                            // Refuse the whole row, not just the fields: accepting the allowed
                            // half would silently mix a child's reschedule with an edit the
                            // parent's configuration did not permit.
                            let mut row = stored.clone();
                            row.effective_permission = Some(level);
                            refused.push(RefusedItem {
                                id: it.id.clone(),
                                fields: disallowed,
                                item: Some(row),
                            });
                            continue;
                        }
                    }
                }
            }

            if existing.is_none() {
                if item_count >= limits.max_items {
                    return Err(PushError::LimitReached(format!(
                        "item limit reached ({} per account)",
                        limits.max_items
                    )));
                }
                item_count += 1;
            }
            let created_on = match &existing {
                Some(stored) => stored.created_on.clone(),
                None => Some(it.created_on.clone().unwrap_or_else(|| first_seen.clone())),
            };
            let seq = next_seq(&mut tx).await?;
            sqlx::query(
                "INSERT INTO items (user_id, id, kind, name, weekdays, remind_time, points, due_date, sort, active, updated_at, deleted_at, created_on, created_by, seq)
                 VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                 ON CONFLICT(user_id, id) DO UPDATE SET
                   kind = excluded.kind, name = excluded.name, weekdays = excluded.weekdays,
                   remind_time = excluded.remind_time, points = excluded.points, due_date = excluded.due_date,
                   sort = excluded.sort, active = excluded.active, updated_at = excluded.updated_at,
                   deleted_at = excluded.deleted_at, seq = excluded.seq",
            )
            .bind(self.user_id)
            .bind(&it.id)
            .bind(&it.kind)
            .bind(it.name.trim())
            .bind(it.weekdays)
            .bind(&it.remind_time)
            .bind(it.points)
            .bind(&it.due_date)
            .bind(it.sort)
            .bind(it.active)
            .bind(updated)
            .bind(it.deleted_at)
            .bind(created_on.clone())
            // TRACK-55: provenance is server-set. A normal sync write belongs to the caller, and
            // a conflict keeps the creator already stored. `permission_override` stays NULL
            // until a dedicated family route sets it.
            .bind(self.user_id)
            .bind(seq)
            .execute(&mut *tx)
            .await?;
            // TRACK-72: the item's ledger delta uses only fields that can change its
            // contribution. Points and liveness change base XP; kind, active, weekdays and
            // liveness change which weekday mask applies, and the stored creation date bounds
            // it per date. `created_on` is the persisted value, so an edit that sends a new
            // one cannot move history.
            let previous = existing.as_ref().map(LedgerItem::from_item);
            let current = LedgerItem::from_write(it, created_on);
            apply_item_ledger(&mut tx, self.user_id, &it.id, previous.as_ref(), &current).await?;
        }

        for c in completions {
            let updated = c.updated_at.min(ceiling);
            let existing: Option<(i64, Option<i64>)> = sqlx::query_as(
                "SELECT updated_at, deleted_at FROM completions
                 WHERE user_id = ? AND item_id = ? AND date = ?",
            )
            .bind(self.user_id)
            .bind(&c.item_id)
            .bind(&c.date)
            .fetch_optional(&mut *tx)
            .await?;
            if existing.as_ref().is_some_and(|e| e.0 >= updated) {
                continue;
            }
            // TRACK-73: the completion counterpart of the item guard above. A stale push for
            // a pruned completion tombstone reinserts the tombstone so it propagates in this
            // response; a push newer than the deletion is a genuine re-tick and clears the
            // compact record. Completions are never refused as a batch for this.
            if existing.is_none() {
                let key = deleted_completion_key(&c.item_id, &c.date);
                let deleted: Option<(i64, i64)> = sqlx::query_as(
                    "SELECT deleted_at, seq FROM deleted_rows \
                     WHERE user_id = ? AND kind = 'completion' AND row_key = ?",
                )
                .bind(self.user_id)
                .bind(&key)
                .fetch_optional(&mut *tx)
                .await?;
                if let Some((deleted_at, _)) = deleted {
                    if updated > deleted_at {
                        sqlx::query(
                            "DELETE FROM deleted_rows \
                             WHERE user_id = ? AND kind = 'completion' AND row_key = ?",
                        )
                        .bind(self.user_id)
                        .bind(&key)
                        .execute(&mut *tx)
                        .await?;
                    } else {
                        let seq = next_seq(&mut tx).await?;
                        sqlx::query(
                            "INSERT INTO completions (user_id, item_id, date, completed_at, updated_at, deleted_at, seq)
                             VALUES (?, ?, ?, ?, ?, ?, ?)
                             ON CONFLICT(user_id, item_id, date) DO UPDATE SET
                               completed_at = excluded.completed_at, updated_at = excluded.updated_at,
                               deleted_at = excluded.deleted_at, seq = excluded.seq",
                        )
                        .bind(self.user_id)
                        .bind(&c.item_id)
                        .bind(&c.date)
                        .bind(c.completed_at.min(ceiling))
                        .bind(deleted_at)
                        .bind(deleted_at)
                        .bind(seq)
                        .execute(&mut *tx)
                        .await?;
                        sqlx::query(
                            "DELETE FROM deleted_rows \
                             WHERE user_id = ? AND kind = 'completion' AND row_key = ?",
                        )
                        .bind(self.user_id)
                        .bind(&key)
                        .execute(&mut *tx)
                        .await?;
                        continue;
                    }
                }
            }
            let item: Option<CompletionItemRow> = sqlx::query_as(
                "SELECT kind, weekdays, points, active, deleted_at, created_on, created_by
                 FROM items WHERE user_id = ? AND id = ?",
            )
            .bind(self.user_id)
            .bind(&c.item_id)
            .fetch_optional(&mut *tx)
            .await?;
            // TRACK-73: a completion for a pruned item is known-deleted, like a completion
            // for a retained tombstone. The synthetic row is deleted and contributes no XP
            // or schedule, matching what a rebuild computes for the same stored rows.
            let (kind, weekdays, points, active, item_deleted, created_on, created_by) = match item
            {
                Some(row) => row,
                None => {
                    let known_deleted: Option<i64> = sqlx::query_scalar(
                        "SELECT deleted_at FROM deleted_rows \
                             WHERE user_id = ? AND kind = 'item' AND row_key = ?",
                    )
                    .bind(self.user_id)
                    .bind(&c.item_id)
                    .fetch_optional(&mut *tx)
                    .await?;
                    match known_deleted {
                        Some(deleted_at) => {
                            (String::new(), 0, 0, false, Some(deleted_at), None, None)
                        }
                        None => return Err(PushError::UnknownItem),
                    }
                }
            };
            if existing.is_none() {
                if completion_count >= limits.max_completions {
                    return Err(PushError::LimitReached(format!(
                        "history limit reached ({} entries per account)",
                        limits.max_completions
                    )));
                }
                completion_count += 1;
            }
            let seq = next_seq(&mut tx).await?;
            sqlx::query(
                "INSERT INTO completions (user_id, item_id, date, completed_at, updated_at, deleted_at, seq)
                 VALUES (?, ?, ?, ?, ?, ?, ?)
                 ON CONFLICT(user_id, item_id, date) DO UPDATE SET
                   completed_at = excluded.completed_at, updated_at = excluded.updated_at,
                   deleted_at = excluded.deleted_at, seq = excluded.seq",
            )
            .bind(self.user_id)
            .bind(&c.item_id)
            .bind(&c.date)
            .bind(c.completed_at.min(ceiling))
            .bind(updated)
            .bind(c.deleted_at)
            .bind(seq)
            .execute(&mut *tx)
            .await?;
            // TRACK-72: only a live/tombstone transition changes statistics. A date is counted
            // once however many stored rows encode it, so a second encoding does not add XP.
            let old_live = existing.as_ref().is_some_and(|e| e.1.is_none());
            let new_live = c.deleted_at.is_none();
            if old_live != new_live {
                let Some(day) = crate::xp::parse(&c.date) else {
                    // The shared rules ignore a date they cannot parse; the ledger does too.
                    continue;
                };
                let canonical = day.format("%Y-%m-%d").to_string();
                // TRACK-61: an accepted live completion of a parent-assigned item queues one
                // alert in the same transaction. The gated insert also checks the active link's
                // notify flag, and the unique key makes a retry idempotent. The alert stores the
                // completion identity only; the payload is built from the parent's own item at
                // send time, so nothing of the child's private list can enter it.
                let alert_parent = if new_live {
                    created_by.filter(|creator| *creator != self.user_id)
                } else {
                    None
                };
                if let Some(parent_id) = alert_parent {
                    family::enqueue_completion_alert(
                        &mut tx,
                        parent_id,
                        self.user_id,
                        &c.item_id,
                        &canonical,
                        now_ms(),
                    )
                    .await?;
                }
                let item = LedgerItem {
                    kind,
                    weekdays,
                    points,
                    active,
                    deleted_at: item_deleted,
                    created_on,
                };
                let live_rows: Option<i64> = sqlx::query_scalar(
                    "SELECT live_rows FROM stats_item_date
                     WHERE user_id = ? AND item_id = ? AND date = ?",
                )
                .bind(self.user_id)
                .bind(&c.item_id)
                .bind(&canonical)
                .fetch_optional(&mut *tx)
                .await?;
                if new_live {
                    if live_rows.is_none() {
                        sqlx::query(
                            "INSERT INTO stats_item_date (user_id, item_id, date, live_rows)
                             VALUES (?, ?, ?, 1)",
                        )
                        .bind(self.user_id)
                        .bind(&c.item_id)
                        .bind(&canonical)
                        .execute(&mut *tx)
                        .await?;
                        if item.scheduled_on(day) {
                            ledger_day_add(&mut tx, self.user_id, &canonical, 1).await?;
                        }
                        if item.live() {
                            ledger_xp_add(&mut tx, self.user_id, item.points).await?;
                        }
                    } else {
                        sqlx::query(
                            "UPDATE stats_item_date SET live_rows = live_rows + 1
                             WHERE user_id = ? AND item_id = ? AND date = ?",
                        )
                        .bind(self.user_id)
                        .bind(&c.item_id)
                        .bind(&canonical)
                        .execute(&mut *tx)
                        .await?;
                    }
                } else if let Some(rows) = live_rows {
                    if rows > 1 {
                        sqlx::query(
                            "UPDATE stats_item_date SET live_rows = live_rows - 1
                             WHERE user_id = ? AND item_id = ? AND date = ?",
                        )
                        .bind(self.user_id)
                        .bind(&c.item_id)
                        .bind(&canonical)
                        .execute(&mut *tx)
                        .await?;
                    } else {
                        sqlx::query(
                            "DELETE FROM stats_item_date
                             WHERE user_id = ? AND item_id = ? AND date = ?",
                        )
                        .bind(self.user_id)
                        .bind(&c.item_id)
                        .bind(&canonical)
                        .execute(&mut *tx)
                        .await?;
                        if item.scheduled_on(day) {
                            ledger_day_add(&mut tx, self.user_id, &canonical, -1).await?;
                        }
                        if item.live() {
                            ledger_xp_add(&mut tx, self.user_id, -item.points).await?;
                        }
                    }
                }
            }
        }

        if freeze_needed {
            if let Some(day) = scored_today {
                freeze_ended_days(&mut tx, self.user_id, day, &pre_write_items).await?;
            }
        }
        tx.commit().await?;
        Ok(refused)
    }

    /// This user's rows changed after `since`, read from one snapshot together with the new
    /// cursor. The cursor is the global change counter, so it also advances when other users
    /// write; their rows are never returned and the gaps are harmless. Both reads search the
    /// `(user_id, seq)` index; see [`UserDb::pull_query_plans`].
    ///
    /// A `since` above the current cursor means the caller's database was restored to an
    /// older copy. Reading from 0 returns everything in the same snapshot instead of an empty
    /// page that would leave the caller stuck until new writes pushed `seq` past its cursor.
    /// Nothing is written, so this cannot mask a restore by advancing `seq` first.
    pub async fn pull(&self, since: i64) -> Result<SyncResponse, sqlx::Error> {
        let mut tx = self.db.begin().await?;
        let cursor: i64 = sqlx::query_scalar("SELECT val FROM meta WHERE key = 'seq'")
            .fetch_one(&mut *tx)
            .await?;
        // TRACK-73: a cursor below the pruning horizon would silently skip tombstones pruned
        // from the retained rows, so it takes the same whole-snapshot path as a cursor above
        // the counter, flagged full_resync. A zero cursor is a fresh or re-paired client and
        // already receives everything retained, so it is not flagged.
        let horizon: i64 =
            sqlx::query_scalar("SELECT horizon_seq FROM sync_horizons WHERE user_id = ?")
                .bind(self.user_id)
                .fetch_optional(&mut *tx)
                .await?
                .unwrap_or(0);
        let stale_cursor = since > 0 && since < horizon;
        let full_resync = stale_cursor || since > cursor;
        let since = if full_resync { 0 } else { since };
        let mut items = sqlx::query_as::<_, Item>(&pull_sql("items", ITEM_COLS))
            .bind(self.user_id)
            .bind(since)
            .bind(cursor)
            .fetch_all(&mut *tx)
            .await?;
        // TRACK-58: effective permission is derived after the indexed pull, not joined into it,
        // so the `(user_id, seq)` plan is unchanged. The lookup is scoped to this child and
        // runs in the same read snapshot as the rows.
        family::apply_effective_permissions(&mut tx, self.user_id, &mut items).await?;
        let completions =
            sqlx::query_as::<_, Completion>(&pull_sql("completions", COMPLETION_COLS))
                .bind(self.user_id)
                .bind(since)
                .bind(cursor)
                .fetch_all(&mut *tx)
                .await?;
        // TRACK-112: the scored record rides every response in the same snapshot, so the
        // client settles past days exactly as the server does. Unseeded accounts send no
        // watermark and the client keeps scoring live, as with a pre-freeze server.
        let (scored_through, scored_perfect_days) =
            scored_response_record(&mut tx, self.user_id).await?;
        tx.commit().await?;
        Ok(SyncResponse {
            epoch: None,
            cursor,
            items,
            completions,
            refused: Vec::new(),
            scored_through,
            scored_perfect_days,
            full_resync,
            horizon: (horizon > 0).then_some(horizon),
            server_time: now_ms(),
        })
    }

    /// Query plans of the two statements `pull` runs, so a test can prove they use the per-user
    /// sequence indexes instead of scanning and sorting every user's rows.
    pub async fn pull_query_plans(&self) -> Result<Vec<String>, sqlx::Error> {
        let mut plans = Vec::new();
        for (table, cols) in [("items", ITEM_COLS), ("completions", COMPLETION_COLS)] {
            let rows: Vec<(i64, i64, i64, String)> =
                sqlx::query_as(&format!("EXPLAIN QUERY PLAN {}", pull_sql(table, cols)))
                    .bind(self.user_id)
                    .bind(0_i64)
                    .bind(i64::MAX)
                    .fetch_all(&self.db)
                    .await?;
            plans.extend(rows.into_iter().map(|r| r.3));
        }
        Ok(plans)
    }

    pub async fn all_items(&self) -> Result<Vec<Item>, sqlx::Error> {
        sqlx::query_as::<_, Item>(&format!("SELECT {ITEM_COLS} FROM items WHERE user_id = ?"))
            .bind(self.user_id)
            .fetch_all(&self.db)
            .await
    }

    pub async fn all_completions(&self) -> Result<Vec<Completion>, sqlx::Error> {
        sqlx::query_as::<_, Completion>(&format!(
            "SELECT {COMPLETION_COLS} FROM completions WHERE user_id = ?"
        ))
        .bind(self.user_id)
        .fetch_all(&self.db)
        .await
    }

    /// Exact statistics from the incremental ledger, without loading retained completions.
    ///
    /// All reads run in one deferred transaction so base XP, perfect days, schedule counts and
    /// streaks come from the same committed snapshot even while a sync writes. Work is
    /// proportional to live perfect-day candidates, live habits and the length of each current
    /// streak, not to the number of retained completions.
    pub async fn stats(&self, today: NaiveDate) -> Result<xp::Stats, sqlx::Error> {
        let mut conn = self.db.acquire().await?;
        self.stats_on(&mut conn, today).await
    }

    /// [`UserDb::stats`] on a caller-held connection, so a measurement test can count the work
    /// of exactly the production statements.
    pub async fn stats_on(
        &self,
        conn: &mut SqliteConnection,
        today: NaiveDate,
    ) -> Result<xp::Stats, sqlx::Error> {
        let mut tx = conn.begin_with("BEGIN DEFERRED").await?;
        let xp_base: i64 = sqlx::query_scalar(STATS_XP_SQL)
            .bind(self.user_id)
            .fetch_one(&mut *tx)
            .await?;
        let days: Vec<(String, i64)> = sqlx::query_as(STATS_DAYS_SQL)
            .bind(self.user_id)
            .fetch_all(&mut *tx)
            .await?;
        let entries: Vec<(i64, i64)> = sqlx::query_as(STATS_SCHEDULE_SQL)
            .bind(self.user_id)
            .fetch_all(&mut *tx)
            .await?;
        let mut scheduled = [0i64; 7];
        for (weekday, count) in entries {
            if let Some(slot) = scheduled.get_mut(weekday as usize) {
                *slot = count;
            }
        }
        // TRACK-65/TRACK-72: an item only counts toward a date after its creation date, so the
        // per-weekday total is corrected by the live items created on or after that date. This
        // table has one row per (weekday, creation date), not per completion or per item, so
        // the read stays proportional to live schedule bounds, never to retained history.
        let created_entries: Vec<(i64, String, i64)> = sqlx::query_as(STATS_SCHEDULE_CREATED_SQL)
            .bind(self.user_id)
            .fetch_all(&mut *tx)
            .await?;
        let mut bound: Vec<Vec<(NaiveDate, i64)>> = vec![Vec::new(); 7];
        for (weekday, date, count) in created_entries {
            let Some(day) = xp::parse(&date) else {
                continue;
            };
            if let Some(slot) = bound.get_mut(weekday as usize) {
                slot.push((day, count));
            }
        }
        // Ascending creation dates plus a suffix sum: `excluded(D)` is the suffix sum from the
        // first creation date on or after D.
        let mut excluded_suffix: Vec<Vec<i64>> = Vec::with_capacity(7);
        for entries in bound.iter_mut() {
            entries.sort_by_key(|(day, _)| *day);
            let mut suffix = vec![0i64; entries.len() + 1];
            for index in (0..entries.len()).rev() {
                suffix[index] = suffix[index + 1] + entries[index].1;
            }
            excluded_suffix.push(suffix);
        }
        let excluded_on = |weekday: usize, day: NaiveDate| -> i64 {
            let entries = &bound[weekday];
            let first = entries.partition_point(|(created, _)| *created < day);
            excluded_suffix[weekday][first]
        };
        let habits: Vec<String> = sqlx::query_scalar(STATS_HABITS_SQL)
            .bind(self.user_id)
            .fetch_all(&mut *tx)
            .await?;

        // TRACK-112: dates at or before the scored watermark are settled by the persisted
        // record, never by the current schedule ledger, so an edit after the day ended cannot
        // revoke or create the bonus. An unseeded account (before the one-time seed) scores
        // live, exactly as it did before the upgrade.
        let (scored_seeded, scored_through, scored_perfect) =
            scored_state_on(&mut tx, self.user_id)
                .await?
                .unwrap_or_default();
        let mut perfect_days = Vec::new();
        for (date, done) in days {
            let Some(day) = xp::parse(&date) else {
                continue;
            };
            let settled = scored_seeded && scored_through.is_some_and(|through| day <= through);
            let perfect = if settled {
                scored_perfect.contains(&date)
            } else {
                let weekday = day.weekday().num_days_from_monday() as usize;
                let on_date = scheduled[weekday] - excluded_on(weekday, day);
                done > 0 && done == on_date
            };
            if perfect {
                perfect_days.push(date);
            }
        }
        if scored_seeded {
            // A scored perfect day can outlive its ledger candidate row (its item was
            // deleted), so union the persisted set in.
            for date in &scored_perfect {
                if !perfect_days.contains(date) {
                    perfect_days.push(date.clone());
                }
            }
            perfect_days.sort();
        }

        let mut streaks = BTreeMap::new();
        for habit in habits {
            let streak = self.streak_on(&mut tx, &habit, today).await?;
            streaks.insert(habit, streak);
        }
        tx.commit().await?;
        Ok(xp::Stats::from_parts(
            xp_base + xp::PERFECT_DAY_BONUS * perfect_days.len() as i64,
            perfect_days,
            streaks,
        ))
    }

    /// Consecutive completed days for one habit, ending today or yesterday when today is not
    /// done. Walks the ledger's canonical dates, so the cost is the streak length.
    async fn streak_on(
        &self,
        conn: &mut SqliteConnection,
        item_id: &str,
        today: NaiveDate,
    ) -> Result<i64, sqlx::Error> {
        let today_s = today.format("%Y-%m-%d").to_string();
        let done_today: bool = sqlx::query_scalar(
            "SELECT EXISTS(SELECT 1 FROM stats_item_date
             WHERE user_id = ? AND item_id = ? AND date = ?)",
        )
        .bind(self.user_id)
        .bind(item_id)
        .bind(&today_s)
        .fetch_one(&mut *conn)
        .await?;
        let anchor = if done_today {
            today
        } else {
            today - Duration::days(1)
        };
        let anchor_s = anchor.format("%Y-%m-%d").to_string();
        sqlx::query_scalar(STATS_STREAK_SQL)
            .bind(&anchor_s)
            .bind(self.user_id)
            .bind(item_id)
            .bind(&anchor_s)
            .bind(self.user_id)
            .bind(item_id)
            .fetch_one(conn)
            .await
    }

    /// Plans of every statement `/stats` runs, for the bounded-work regression test.
    pub async fn stats_query_plans(&self) -> Result<Vec<String>, sqlx::Error> {
        let mut plans = Vec::new();
        for sql in [
            STATS_XP_SQL,
            STATS_DAYS_SQL,
            STATS_SCHEDULE_SQL,
            STATS_SCHEDULE_CREATED_SQL,
            STATS_HABITS_SQL,
            STATS_PERFECT_SQL,
        ] {
            let rows: Vec<(i64, i64, i64, String)> =
                sqlx::query_as(&format!("EXPLAIN QUERY PLAN {sql}"))
                    .bind(self.user_id)
                    .fetch_all(&self.db)
                    .await?;
            plans.extend(rows.into_iter().map(|row| row.3));
        }
        let rows: Vec<(i64, i64, i64, String)> =
            sqlx::query_as(&format!("EXPLAIN QUERY PLAN {STATS_STREAK_SQL}"))
                .bind("2000-01-01")
                .bind(self.user_id)
                .bind("habit")
                .bind("2000-01-01")
                .bind(self.user_id)
                .bind("habit")
                .fetch_all(&self.db)
                .await?;
        plans.extend(rows.into_iter().map(|row| row.3));
        Ok(plans)
    }

    /// Rebuild this user's ledger from retained history, replacing it atomically.
    ///
    /// Used once per account by the upgrade backfill and available as the repair path if an
    /// aggregate is ever suspected to be wrong. It reads history and writes only the ledger;
    /// nothing user-visible is changed or deleted. Marks the account built in the same
    /// transaction, so an interruption leaves it pending for the next attempt.
    pub async fn rebuild_stats(&self) -> Result<(), sqlx::Error> {
        let mut tx = self.db.begin_with("BEGIN IMMEDIATE").await?;
        let exists: bool = sqlx::query_scalar("SELECT EXISTS(SELECT 1 FROM users WHERE id = ?)")
            .bind(self.user_id)
            .fetch_one(&mut *tx)
            .await?;
        if !exists {
            tx.rollback().await?;
            return Ok(());
        }
        let items: Vec<Item> =
            sqlx::query_as::<_, Item>(&format!("SELECT {ITEM_COLS} FROM items WHERE user_id = ?"))
                .bind(self.user_id)
                .fetch_all(&mut *tx)
                .await?;
        let completions: Vec<Completion> = sqlx::query_as::<_, Completion>(&format!(
            "SELECT {COMPLETION_COLS} FROM completions WHERE user_id = ?"
        ))
        .bind(self.user_id)
        .fetch_all(&mut *tx)
        .await?;
        let snapshot = crate::stats::snapshot(&items, &completions);

        for table in [
            "stats_item_date",
            "stats_day",
            "stats_schedule",
            "stats_schedule_created",
            "stats_user",
        ] {
            sqlx::query(&format!("DELETE FROM {table} WHERE user_id = ?"))
                .bind(self.user_id)
                .execute(&mut *tx)
                .await?;
        }
        for ((item_id, date), live_rows) in &snapshot.item_date_live_rows {
            sqlx::query(
                "INSERT INTO stats_item_date (user_id, item_id, date, live_rows)
                 VALUES (?, ?, ?, ?)",
            )
            .bind(self.user_id)
            .bind(item_id)
            .bind(date)
            .bind(live_rows)
            .execute(&mut *tx)
            .await?;
        }
        for (date, done) in &snapshot.day_done_scheduled {
            sqlx::query("INSERT INTO stats_day (user_id, date, done_scheduled) VALUES (?, ?, ?)")
                .bind(self.user_id)
                .bind(date)
                .bind(done)
                .execute(&mut *tx)
                .await?;
        }
        for (weekday, count) in snapshot.schedule_weekdays.iter().enumerate() {
            sqlx::query(
                "INSERT INTO stats_schedule (user_id, weekday, scheduled) VALUES (?, ?, ?)",
            )
            .bind(self.user_id)
            .bind(weekday as i64)
            .bind(count)
            .execute(&mut *tx)
            .await?;
        }
        for ((weekday, created_on), count) in &snapshot.schedule_created {
            sqlx::query(
                "INSERT INTO stats_schedule_created (user_id, weekday, created_on, scheduled)
                 VALUES (?, ?, ?, ?)",
            )
            .bind(self.user_id)
            .bind(weekday)
            .bind(created_on)
            .bind(count)
            .execute(&mut *tx)
            .await?;
        }
        sqlx::query("INSERT INTO stats_user (user_id, xp_base) VALUES (?, ?)")
            .bind(self.user_id)
            .bind(snapshot.xp_base)
            .execute(&mut *tx)
            .await?;
        sqlx::query(
            "INSERT INTO stats_state (user_id, built) VALUES (?, 1)
             ON CONFLICT(user_id) DO UPDATE SET built = 1",
        )
        .bind(self.user_id)
        .execute(&mut *tx)
        .await?;
        // TRACK-112: a rebuild recomputes the live ledger but never rewrites scored days.
        // Dates no write has frozen yet are scored now under the current definitions, which
        // is also the one-time seed for an account that predates migration 0018.
        let today_s = first_seen_date(&mut tx, self.user_id).await?;
        if let Some(day) = xp::parse(&today_s) {
            freeze_ended_days(&mut tx, self.user_id, day, &HashMap::new()).await?;
        }
        tx.commit().await
    }

    /// Seed (or advance) this user's scored perfect days from retained history.
    ///
    /// The one-time upgrade path: every ended date is evaluated under the definitions stored
    /// right now, which is exactly what the pre-TRACK-112 rules computed, so seeding changes
    /// no existing score. Already-scored dates are untouched, so this is a no-op for an
    /// account whose watermark is current.
    pub async fn seed_scored_perfect_days(&self) -> Result<(), sqlx::Error> {
        let mut tx = self.db.begin_with("BEGIN IMMEDIATE").await?;
        let exists: bool = sqlx::query_scalar("SELECT EXISTS(SELECT 1 FROM users WHERE id = ?)")
            .bind(self.user_id)
            .fetch_one(&mut *tx)
            .await?;
        if !exists {
            tx.rollback().await?;
            return Ok(());
        }
        let today_s = first_seen_date(&mut tx, self.user_id).await?;
        if let Some(day) = xp::parse(&today_s) {
            freeze_ended_days(&mut tx, self.user_id, day, &HashMap::new()).await?;
        }
        tx.commit().await
    }

    /// This user's scored record `(through, perfect dates)` for tests and exports.
    /// `(None, [])` on a database without migration 0018 or before seeding.
    pub async fn scored_record(&self) -> Result<(Option<String>, Vec<String>), sqlx::Error> {
        let mut conn = self.db.acquire().await?;
        scored_response_record(&mut conn, self.user_id).await
    }

    /// Items the scheduler can remind about, instead of loading every row each tick.
    ///
    /// `INDEXED BY` keeps the partial index from migration 0003 (restored by 0005 after the
    /// users rebuild) in use. Without it the extra `user_id` filter makes SQLite prefer
    /// `items_user_seq` and walk every row of the user on each tick. The index holds only
    /// reminder candidates, and `user_id` is applied to those rows.
    pub async fn reminder_items(&self) -> Result<Vec<Item>, sqlx::Error> {
        sqlx::query_as::<_, Item>(&scheduler_items_sql())
            .bind(self.user_id)
            .fetch_all(&self.db)
            .await
    }

    /// Representative query plan for the scheduler's item selection. Kept as a testable
    /// statement because the partial index must keep serving the scheduler predicate.
    pub async fn reminder_items_query_plan(
        &self,
    ) -> Result<Vec<(i64, i64, i64, String)>, sqlx::Error> {
        sqlx::query_as(
            "EXPLAIN QUERY PLAN SELECT id FROM items INDEXED BY items_user_reminder_candidates
             WHERE user_id = ? AND active = 1 AND deleted_at IS NULL AND remind_time IS NOT NULL",
        )
        .bind(self.user_id)
        .fetch_all(&self.db)
        .await
    }

    /// Completions the scheduler needs: everything dated `date` or `yesterday`, plus every
    /// completion of a to-do (a to-do ticked on an earlier day is still done on its due date).
    pub async fn reminder_completions(
        &self,
        date: &str,
        yesterday: &str,
    ) -> Result<Vec<Completion>, sqlx::Error> {
        sqlx::query_as::<_, Completion>(&scheduler_completions_sql())
            .bind(self.user_id)
            .bind(date)
            .bind(yesterday)
            .bind(self.user_id)
            .bind(self.user_id)
            .fetch_all(&self.db)
            .await
    }

    /// (item_id, date) of reminders already sent on either of two dates.
    pub async fn sent_reminders(
        &self,
        d1: &str,
        d2: &str,
    ) -> Result<HashSet<(String, String)>, sqlx::Error> {
        Ok(sqlx::query_as::<_, (String, String)>(SCHEDULER_SENT_SQL)
            .bind(self.user_id)
            .bind(d1)
            .bind(d2)
            .fetch_all(&self.db)
            .await?
            .into_iter()
            .collect())
    }

    pub async fn settings(&self) -> Result<UserSettings, sqlx::Error> {
        sqlx::query_as("SELECT timezone, quiet_start, quiet_end, reminders_enabled FROM user_settings WHERE user_id = ?")
            .bind(self.user_id).fetch_one(&self.db).await
    }

    pub async fn mark_reminder_sent(&self, item_id: &str, date: &str) -> Result<(), sqlx::Error> {
        sqlx::query(
            "INSERT OR IGNORE INTO reminders_sent (user_id, item_id, date, sent_at) VALUES (?, ?, ?, ?)",
        )
        .bind(self.user_id)
        .bind(item_id)
        .bind(date)
        .bind(now_ms())
        .execute(&self.db)
        .await?;
        Ok(())
    }
}

/// How many rows a cleanup pass removed.
#[derive(Debug, Default, PartialEq, Eq)]
pub struct Pruned {
    pub reminders: u64,
    pub items: u64,
    pub completions: u64,
    pub pairing_codes: u64,
    pub family_alerts: u64,
    /// TRACK-73: compact deleted records expired this pass.
    pub deleted_rows: u64,
}

/// Delete expired pairing and reminder bookkeeping, plus resolved family alerts older than the
/// dedupe horizon. Tombstones are pruned only under the TRACK-73 gate in
/// [`prune_tombstones`]: every device of the user must have acknowledged past the tombstone
/// and it must be older than [`TOMBSTONE_RETENTION_MS`].
pub async fn prune(db: &Db, now: i64) -> Result<Pruned, sqlx::Error> {
    let day_before_yesterday = (chrono::DateTime::from_timestamp_millis(now)
        .unwrap_or_default()
        .date_naive()
        - chrono::Duration::days(2))
    .format("%Y-%m-%d")
    .to_string();
    // reminders_sent.date is a local date in the user's zone, so keep a margin of days.
    let reminders = sqlx::query("DELETE FROM reminders_sent WHERE date < ?")
        .bind(day_before_yesterday)
        .execute(db)
        .await?
        .rows_affected();
    let pairing_codes = sqlx::query("DELETE FROM pairing_codes WHERE expires_at < ?")
        .bind(now)
        .execute(db)
        .await?
        .rows_affected();
    let family_alerts =
        sqlx::query("DELETE FROM family_alerts WHERE sent_at IS NOT NULL AND created_at < ?")
            .bind(now - 90 * DAY_MS)
            .execute(db)
            .await?
            .rows_affected();
    let (items, completions, deleted_rows) = prune_tombstones(db, now).await?;
    Ok(Pruned {
        reminders,
        pairing_codes,
        family_alerts,
        items,
        completions,
        deleted_rows,
    })
}

/// TRACK-73 tombstone pruning, in one write transaction so a compact deleted record, the row
/// deletion, and the horizon update commit or roll back together. Per user, the gate is the
/// minimum device acknowledgement in `devices.ack_seq` (0 when the user has a device that has
/// never presented a cursor, or no devices at all, which blocks every tombstone seq): only
/// tombstones at or below that minimum and older than [`TOMBSTONE_RETENTION_MS`] are pruned.
/// Pruned rows leave a compact record in `deleted_rows`, counted by the `items` and
/// `completions` return values; records themselves expire after
/// [`DELETED_SET_RETENTION_MS`] while the horizon in `sync_horizons` is kept forever.
/// Statistics are untouched: tombstone rows contribute nothing to the ledger, live rows and
/// the scored perfect-day record are never selected here.
async fn prune_tombstones(db: &Db, now: i64) -> Result<(u64, u64, u64), sqlx::Error> {
    let mut tx = db.begin_with("BEGIN IMMEDIATE").await?;
    let user_ids: Vec<i64> = sqlx::query_scalar("SELECT id FROM users ORDER BY id")
        .fetch_all(&mut *tx)
        .await?;
    let mut pruned_items = 0u64;
    let mut pruned_completions = 0u64;
    let cutoff = now - TOMBSTONE_RETENTION_MS;
    for user_id in user_ids {
        let min_ack: i64 =
            sqlx::query_scalar("SELECT COALESCE(MIN(ack_seq), 0) FROM devices WHERE user_id = ?")
                .bind(user_id)
                .fetch_one(&mut *tx)
                .await?;
        if min_ack == 0 {
            continue;
        }
        let mut horizon = 0i64;
        let dead_items: Vec<(String, i64, i64)> = sqlx::query_as(
            "SELECT id, deleted_at, seq FROM items \
             WHERE user_id = ? AND deleted_at IS NOT NULL AND seq <= ? AND deleted_at <= ?",
        )
        .bind(user_id)
        .bind(min_ack)
        .bind(cutoff)
        .fetch_all(&mut *tx)
        .await?;
        for (id, deleted_at, seq) in &dead_items {
            sqlx::query(
                "INSERT INTO deleted_rows (user_id, kind, row_key, deleted_at, seq, pruned_at) \
                 VALUES (?, 'item', ?, ?, ?, ?) \
                 ON CONFLICT(user_id, kind, row_key) DO UPDATE SET \
                   deleted_at = excluded.deleted_at, seq = excluded.seq, \
                   pruned_at = excluded.pruned_at",
            )
            .bind(user_id)
            .bind(deleted_item_key(id))
            .bind(deleted_at)
            .bind(seq)
            .bind(now)
            .execute(&mut *tx)
            .await?;
            horizon = horizon.max(*seq);
        }
        if !dead_items.is_empty() {
            sqlx::query(
                "DELETE FROM items \
                 WHERE user_id = ? AND deleted_at IS NOT NULL AND seq <= ? AND deleted_at <= ?",
            )
            .bind(user_id)
            .bind(min_ack)
            .bind(cutoff)
            .execute(&mut *tx)
            .await?;
            pruned_items += dead_items.len() as u64;
        }
        let dead_completions: Vec<(String, String, i64, i64)> = sqlx::query_as(
            "SELECT item_id, date, deleted_at, seq FROM completions \
             WHERE user_id = ? AND deleted_at IS NOT NULL AND seq <= ? AND deleted_at <= ?",
        )
        .bind(user_id)
        .bind(min_ack)
        .bind(cutoff)
        .fetch_all(&mut *tx)
        .await?;
        for (item_id, date, deleted_at, seq) in &dead_completions {
            sqlx::query(
                "INSERT INTO deleted_rows (user_id, kind, row_key, deleted_at, seq, pruned_at) \
                 VALUES (?, 'completion', ?, ?, ?, ?) \
                 ON CONFLICT(user_id, kind, row_key) DO UPDATE SET \
                   deleted_at = excluded.deleted_at, seq = excluded.seq, \
                   pruned_at = excluded.pruned_at",
            )
            .bind(user_id)
            .bind(deleted_completion_key(item_id, date))
            .bind(deleted_at)
            .bind(seq)
            .bind(now)
            .execute(&mut *tx)
            .await?;
            horizon = horizon.max(*seq);
        }
        if !dead_completions.is_empty() {
            sqlx::query(
                "DELETE FROM completions \
                 WHERE user_id = ? AND deleted_at IS NOT NULL AND seq <= ? AND deleted_at <= ?",
            )
            .bind(user_id)
            .bind(min_ack)
            .bind(cutoff)
            .execute(&mut *tx)
            .await?;
            pruned_completions += dead_completions.len() as u64;
        }
        if horizon > 0 {
            sqlx::query(
                "INSERT INTO sync_horizons (user_id, horizon_seq) VALUES (?, ?) \
                 ON CONFLICT(user_id) DO UPDATE SET \
                   horizon_seq = MAX(horizon_seq, excluded.horizon_seq)",
            )
            .bind(user_id)
            .bind(horizon)
            .execute(&mut *tx)
            .await?;
        }
    }
    let deleted_rows = sqlx::query("DELETE FROM deleted_rows WHERE pruned_at < ?")
        .bind(now - DELETED_SET_RETENTION_MS)
        .execute(&mut *tx)
        .await?
        .rows_affected();
    tx.commit().await?;
    Ok((pruned_items, pruned_completions, deleted_rows))
}

/// Per-user reminder preferences. Unknown stored timezone falls back to neutral UTC.
#[derive(Debug, Clone, PartialEq, Eq, sqlx::FromRow)]
pub struct UserSettings {
    pub timezone: String,
    pub quiet_start: String,
    pub quiet_end: String,
    pub reminders_enabled: bool,
}
impl UserSettings {
    pub fn tz(&self) -> chrono_tz::Tz {
        std::str::FromStr::from_str(&self.timezone).unwrap_or(chrono_tz::UTC)
    }
}

/// Actual scheduler SQL, exposed for populated EXPLAIN/VM-step regression tests.
pub fn scheduler_items_sql() -> String {
    format!("SELECT {ITEM_COLS} FROM items INDEXED BY items_user_reminder_candidates WHERE user_id = ? AND active = 1 AND deleted_at IS NULL AND remind_time IS NOT NULL")
}
pub fn scheduler_completions_sql() -> String {
    format!("SELECT {COMPLETION_COLS} FROM completions WHERE user_id = ? AND date IN (?, ?) UNION SELECT {COMPLETION_COLS} FROM completions WHERE user_id = ? AND item_id IN (SELECT id FROM items WHERE user_id = ? AND kind = 'todo')")
}
pub const SCHEDULER_SENT_SQL: &str =
    "SELECT item_id, date FROM reminders_sent WHERE user_id = ? AND date IN (?, ?)";
