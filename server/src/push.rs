//! Reminders: decide what is due (pure), send it through FCM HTTP v1, and run the scheduler.

use std::collections::{HashMap, HashSet};
use std::path::Path;
use std::sync::Mutex;
use std::time::{Duration, Instant};

use anyhow::Context;
use async_trait::async_trait;
use chrono::{
    DateTime, Datelike, Duration as ChronoDuration, NaiveDateTime, NaiveTime, TimeZone, Utc,
};
use chrono_tz::Tz;
use jsonwebtoken::{Algorithm, EncodingKey, Header};
use serde::{Deserialize, Serialize};

use crate::model::{Completion, Item};
use crate::store::{self, now_ms, UserDb};
use crate::AppState;

#[derive(Debug, Clone, PartialEq)]
pub struct Message {
    pub token: String,
    pub title: String,
    pub body: String,
    pub data: HashMap<String, String>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SendOutcome {
    Sent,
    /// The device token is dead and should be forgotten.
    Unregistered,
}

#[async_trait]
pub trait PushSender: Send + Sync {
    fn enabled(&self) -> bool;
    async fn send(&self, msg: &Message) -> anyhow::Result<SendOutcome>;
}

/// Used when no service account is configured; reminders are simply not sent.
pub struct NoPush;

#[async_trait]
impl PushSender for NoPush {
    fn enabled(&self) -> bool {
        false
    }
    async fn send(&self, _msg: &Message) -> anyhow::Result<SendOutcome> {
        anyhow::bail!("push is not configured")
    }
}

/// Records messages instead of sending them. Used by tests.
#[derive(Default)]
pub struct MockSender {
    pub sent: Mutex<Vec<Message>>,
    pub dead_tokens: Mutex<HashSet<String>>,
}

#[async_trait]
impl PushSender for MockSender {
    fn enabled(&self) -> bool {
        true
    }
    async fn send(&self, msg: &Message) -> anyhow::Result<SendOutcome> {
        if self.dead_tokens.lock().unwrap().contains(&msg.token) {
            return Ok(SendOutcome::Unregistered);
        }
        self.sent.lock().unwrap().push(msg.clone());
        Ok(SendOutcome::Sent)
    }
}

// ---------- FCM HTTP v1 ----------

#[derive(Deserialize)]
struct ServiceAccount {
    project_id: String,
    client_email: String,
    private_key: String,
    #[serde(default = "default_token_uri")]
    token_uri: String,
}

fn default_token_uri() -> String {
    "https://oauth2.googleapis.com/token".into()
}

#[derive(Serialize)]
struct JwtClaims<'a> {
    iss: &'a str,
    scope: &'a str,
    aud: &'a str,
    iat: i64,
    exp: i64,
}

/// How reminders are delivered.
/// `Notification`: FCM carries a notification block, so Android shows it itself even when the
/// app is not running (no action buttons possible). `Data`: data only; the app builds the
/// notification in a background handler so it can offer a Mark done action.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Default)]
pub enum PushMode {
    #[default]
    Notification,
    Data,
}

impl PushMode {
    pub fn parse(s: &str) -> Option<Self> {
        match s.trim().to_ascii_lowercase().as_str() {
            "notification" => Some(Self::Notification),
            "data" => Some(Self::Data),
            _ => None,
        }
    }
}

pub const CHANNEL_ID: &str = "reminders";

/// Mirrors the app's `ReminderPayload.fromData` shape check: the app only builds a reminder
/// from data with a non-empty `item_id` and `date` and a `kind` other than `test`.
fn is_reminder_data(data: &HashMap<String, String>) -> bool {
    let non_empty = |key: &str| data.get(key).is_some_and(|value| !value.is_empty());
    non_empty("item_id") && non_empty("date") && data.get("kind").is_some_and(|kind| kind != "test")
}

/// The FCM HTTP v1 request body for one message.
pub fn fcm_payload(msg: &Message, mode: PushMode) -> serde_json::Value {
    match mode {
        PushMode::Notification => serde_json::json!({
            "message": {
                "token": msg.token,
                "notification": { "title": msg.title, "body": msg.body },
                "data": msg.data,
                "android": { "priority": "HIGH", "notification": { "channel_id": CHANNEL_ID } }
            }
        }),
        PushMode::Data => {
            // Data values must be strings. The app turns reminder data into a notification
            // itself so it can add the Mark done action. Payloads that fail its reminder
            // shape check (test notifications, family alerts with empty data) would be
            // dropped without a notification block, so keep the block for non-reminders:
            // Android shows it directly and the foreground handler mirrors it without a
            // reminder payload or tap action.
            let mut data = msg.data.clone();
            data.insert("title".into(), msg.title.clone());
            data.insert("body".into(), msg.body.clone());
            data.insert("channel_id".into(), CHANNEL_ID.into());
            if is_reminder_data(&msg.data) {
                serde_json::json!({
                    "message": {
                        "token": msg.token,
                        "data": data,
                        "android": { "priority": "HIGH" }
                    }
                })
            } else {
                serde_json::json!({
                    "message": {
                        "token": msg.token,
                        "notification": { "title": msg.title, "body": msg.body },
                        "data": data,
                        "android": {
                            "priority": "HIGH",
                            "notification": { "channel_id": CHANNEL_ID }
                        }
                    }
                })
            }
        }
    }
}

pub struct Fcm {
    client: reqwest::Client,
    project_id: String,
    client_email: String,
    key: EncodingKey,
    token_uri: String,
    mode: PushMode,
    cached: tokio::sync::Mutex<Option<(String, Instant)>>,
}

impl Fcm {
    pub fn from_file(path: &Path, mode: PushMode) -> anyhow::Result<Self> {
        let raw =
            std::fs::read_to_string(path).with_context(|| format!("reading {}", path.display()))?;
        let sa: ServiceAccount =
            serde_json::from_str(&raw).context("parsing service account json")?;
        Ok(Self {
            mode,
            client: reqwest::Client::builder()
                .timeout(Duration::from_secs(20))
                .build()?,
            key: EncodingKey::from_rsa_pem(sa.private_key.as_bytes())
                .context("service account private key")?,
            project_id: sa.project_id,
            client_email: sa.client_email,
            token_uri: sa.token_uri,
            cached: tokio::sync::Mutex::new(None),
        })
    }

    async fn access_token(&self) -> anyhow::Result<String> {
        let mut cached = self.cached.lock().await;
        if let Some((tok, exp)) = cached.as_ref() {
            if Instant::now() < *exp {
                return Ok(tok.clone());
            }
        }
        let now = Utc::now().timestamp();
        let claims = JwtClaims {
            iss: &self.client_email,
            scope: "https://www.googleapis.com/auth/firebase.messaging",
            aud: &self.token_uri,
            iat: now,
            exp: now + 3600,
        };
        let jwt = jsonwebtoken::encode(&Header::new(Algorithm::RS256), &claims, &self.key)?;
        let body = format!(
            "grant_type=urn%3Aietf%3Aparams%3Aoauth%3Agrant-type%3Ajwt-bearer&assertion={jwt}"
        );
        let resp = self
            .client
            .post(&self.token_uri)
            .header("content-type", "application/x-www-form-urlencoded")
            .body(body)
            .send()
            .await?;
        if !resp.status().is_success() {
            anyhow::bail!("fcm token exchange failed: {}", resp.status());
        }
        #[derive(Deserialize)]
        struct Tok {
            access_token: String,
            expires_in: u64,
        }
        let t: Tok = resp.json().await?;
        let exp = Instant::now() + Duration::from_secs(t.expires_in.saturating_sub(120));
        *cached = Some((t.access_token.clone(), exp));
        Ok(t.access_token)
    }
}

#[async_trait]
impl PushSender for Fcm {
    fn enabled(&self) -> bool {
        true
    }

    async fn send(&self, msg: &Message) -> anyhow::Result<SendOutcome> {
        let access = self.access_token().await?;
        let payload = fcm_payload(msg, self.mode);
        let url = format!(
            "https://fcm.googleapis.com/v1/projects/{}/messages:send",
            self.project_id
        );
        let resp = self
            .client
            .post(url)
            .bearer_auth(access)
            .json(&payload)
            .send()
            .await?;
        let status = resp.status();
        if status.is_success() {
            return Ok(SendOutcome::Sent);
        }
        let text = resp.text().await.unwrap_or_default();
        if text.contains("UNREGISTERED") || text.contains("not a valid FCM registration token") {
            return Ok(SendOutcome::Unregistered);
        }
        anyhow::bail!("fcm send failed: {status}: {text}")
    }
}

// ---------- what is due ----------

#[derive(Debug, Clone, PartialEq)]
pub struct Due {
    pub item_id: String,
    pub name: String,
    pub kind: String,
    pub date: String,
}

pub fn in_quiet_hours(now: NaiveTime, quiet: Option<(NaiveTime, NaiveTime)>) -> bool {
    match quiet {
        None => false,
        Some((s, e)) if s <= e => now >= s && now < e,
        Some((s, e)) => now >= s || now < e, // wraps midnight
    }
}

/// When a reminder at `at` may first be sent: `at` itself, or the end of the quiet window
/// it fell inside (it is held back during quiet hours and released when they end).
fn release_time(at: NaiveDateTime, quiet: Option<(NaiveTime, NaiveTime)>) -> NaiveDateTime {
    let Some((s, e)) = quiet else { return at };
    if !in_quiet_hours(at.time(), quiet) {
        return at;
    }
    let day = at.date();
    if s <= e || at.time() < e {
        day.and_time(e)
    } else {
        (day + ChronoDuration::days(1)).and_time(e) // window wraps midnight and we are before it
    }
}

/// Reminders that should go out now. A reminder is due once its local time has passed,
/// until `grace_mins` later. A reminder whose time falls inside quiet hours is held until
/// the quiet window ends and then gets its full grace from that moment, so a long quiet
/// window cannot swallow it. Yesterday's held reminders are considered too, because they
/// are released the next morning. Skipped when done or already sent.
pub fn due_reminders(
    now: DateTime<Tz>,
    items: &[Item],
    completions: &[Completion],
    sent: &HashSet<(String, String)>,
    grace_mins: i64,
    quiet: Option<(NaiveTime, NaiveTime)>,
) -> Vec<Due> {
    let local = now.naive_local();
    if in_quiet_hours(local.time(), quiet) {
        return Vec::new();
    }
    let today = local.date();
    // Chores and habits are done per day. A to-do is done once, on whichever day it was
    // ticked (the app records the tick date, which can be before the due date).
    let todo_ids: HashSet<&str> = items
        .iter()
        .filter(|i| i.kind == "todo")
        .map(|i| i.id.as_str())
        .collect();
    let mut out = Vec::new();
    for day in [today - ChronoDuration::days(1), today] {
        let date = day.format("%Y-%m-%d").to_string();
        let done: HashSet<&str> = completions
            .iter()
            .filter(|c| {
                c.deleted_at.is_none() && (c.date == date || todo_ids.contains(c.item_id.as_str()))
            })
            .map(|c| c.item_id.as_str())
            .collect();
        for it in items.iter().filter(|i| i.active && i.deleted_at.is_none()) {
            let Some(rt) = it
                .remind_time
                .as_deref()
                .and_then(|t| NaiveTime::parse_from_str(t, "%H:%M").ok())
            else {
                continue;
            };
            let applies = match it.kind.as_str() {
                "chore" | "habit" => it.weekdays & (1 << day.weekday().num_days_from_monday()) != 0,
                "todo" => it.due_date.as_deref() == Some(date.as_str()),
                _ => false,
            };
            if !applies
                || done.contains(it.id.as_str())
                || sent.contains(&(it.id.clone(), date.clone()))
            {
                continue;
            }
            let at = day.and_time(rt);
            let from = release_time(at, quiet);
            // Yesterday's reminders only matter when quiet hours held them over midnight;
            // an ordinary missed one is still dropped at the day boundary.
            if day < today && from == at {
                continue;
            }
            let late = (local - from).num_minutes();
            if late < 0 || late > grace_mins {
                continue;
            }
            out.push(Due {
                item_id: it.id.clone(),
                name: it.name.clone(),
                kind: it.kind.clone(),
                date: date.clone(),
            });
        }
    }
    out
}

fn body_for(kind: &str) -> &'static str {
    match kind {
        "chore" => "Chore due now",
        "habit" => "Habit check-in",
        _ => "To-do due today",
    }
}

fn parse_quiet(start: &str, end: &str) -> Option<(NaiveTime, NaiveTime)> {
    let s = NaiveTime::parse_from_str(start, "%H:%M").ok()?;
    let e = NaiveTime::parse_from_str(end, "%H:%M").ok()?;
    Some((s, e))
}

/// One scheduler pass over every user. Returns the number of messages sent: reminders to their
/// own owners plus batched family completion alerts to parents.
///
/// Each user's timezone, quiet hours, enabled switch, rows and devices are scoped independently.
/// An error for one user is logged and never prevents the next user's pass.
pub async fn tick(st: &AppState, now_utc: DateTime<Utc>) -> anyhow::Result<usize> {
    if !st.push.enabled() {
        return Ok(0);
    }
    let users: Vec<i64> =
        sqlx::query_scalar("SELECT id FROM users WHERE disabled_at IS NULL ORDER BY id")
            .fetch_all(&st.db)
            .await?;
    let mut count = 0;
    for uid in users {
        match tick_user(st, UserDb::new(&st.db, uid), now_utc).await {
            Ok(n) => count += n,
            Err(e) => tracing::error!(user = uid, error = ?e, "reminder tick failed for user"),
        }
    }
    // TRACK-61: the parent alert pass runs alongside reminders, in the same 30 second tick.
    // A failure there is logged and never stops reminder delivery.
    match tick_family_alerts(st, now_utc).await {
        Ok(n) => count += n,
        Err(e) => tracing::error!(error = ?e, "family alert tick failed"),
    }
    Ok(count)
}

async fn tick_user(st: &AppState, user: UserDb, now_utc: DateTime<Utc>) -> anyhow::Result<usize> {
    let settings = user.settings().await?;
    if !settings.reminders_enabled {
        return Ok(0);
    }
    let quiet = parse_quiet(&settings.quiet_start, &settings.quiet_end);
    let now = settings.tz().from_utc_datetime(&now_utc.naive_utc());
    let date = now.format("%Y-%m-%d").to_string();
    let yesterday = (now.date_naive() - ChronoDuration::days(1))
        .format("%Y-%m-%d")
        .to_string();

    let items = user.reminder_items().await?;
    let completions = user.reminder_completions(&date, &yesterday).await?;
    let sent = user.sent_reminders(&date, &yesterday).await?;

    let due = due_reminders(
        now,
        &items,
        &completions,
        &sent,
        st.config.reminder_grace_mins,
        quiet,
    );
    if due.is_empty() {
        return Ok(0);
    }
    let devices: Vec<(String, String)> = sqlx::query_as(
        "SELECT id, fcm_token FROM devices WHERE user_id = ? AND fcm_token IS NOT NULL AND fcm_token != ''",
    )
    .bind(user.user_id())
    .fetch_all(&st.db)
    .await?;
    if devices.is_empty() {
        return Ok(0); // not marked sent, so it can still go out after a device registers
    }

    let mut count = 0;
    for d in due {
        let mut delivered = false;
        for (device_id, token) in &devices {
            let msg = Message {
                token: token.clone(),
                title: d.name.clone(),
                body: body_for(&d.kind).into(),
                data: HashMap::from([
                    ("item_id".to_string(), d.item_id.clone()),
                    ("date".to_string(), d.date.clone()),
                    ("kind".to_string(), d.kind.clone()),
                ]),
            };
            match st.push.send(&msg).await {
                Ok(SendOutcome::Sent) => delivered = true,
                Ok(SendOutcome::Unregistered) => {
                    tracing::info!(user = user.user_id(), device = %device_id, "fcm token unregistered, clearing");
                    // Clear only the token FCM rejected: a delayed answer must not wipe a
                    // newer token the device registered while the send was in flight.
                    sqlx::query(
                        "UPDATE devices SET fcm_token = NULL WHERE id = ? AND user_id = ? AND fcm_token = ?",
                    )
                    .bind(device_id)
                    .bind(user.user_id())
                    .bind(token)
                    .execute(&st.db)
                    .await?;
                }
                Err(e) => tracing::warn!(
                    user = user.user_id(),
                    error = ?e,
                    item = %d.item_id,
                    "reminder send failed"
                ),
            }
        }
        if delivered {
            user.mark_reminder_sent(&d.item_id, &d.date).await?;
            count += 1;
        }
    }
    Ok(count)
}

/// Ticks between cleanup passes (30 s each, so about an hour).
const PRUNE_EVERY_TICKS: u64 = 120;

/// A completion alert waits this long before a tick may send it, so the completions of one
/// sync (or a few quick syncs) coalesce into one message. It covers two 30 second ticks.
pub const ALERT_BATCH_WINDOW_MS: i64 = 60_000;

/// How many assigned item names one message may carry. A larger backlog is sent over several
/// ticks, which keeps an FCM payload well inside its 4 KB limit.
const MAX_ALERTS_PER_MESSAGE: i64 = 10;

fn alert_text(names: &[String]) -> (String, String) {
    match names {
        [one] => (one.clone(), "Assigned item completed".to_string()),
        _ => (format!("{} items completed", names.len()), names.join(", ")),
    }
}

/// One family completion-alert pass. Returns the number of messages sent.
pub async fn tick_family_alerts(st: &AppState, now_utc: DateTime<Utc>) -> anyhow::Result<usize> {
    if !st.push.enabled() {
        return Ok(0);
    }
    let cutoff = now_utc.timestamp_millis() - ALERT_BATCH_WINDOW_MS;
    let parents: Vec<i64> = sqlx::query_scalar(
        "SELECT DISTINCT parent_id FROM family_alerts WHERE sent_at IS NULL ORDER BY parent_id",
    )
    .fetch_all(&st.db)
    .await?;
    let mut count = 0;
    for parent in parents {
        match tick_alerts_for(st, parent, now_utc, cutoff).await {
            Ok(n) => count += n,
            Err(e) => {
                tracing::error!(user = parent, error = ?e, "family alert tick failed for user")
            }
        }
    }
    Ok(count)
}

/// Resolve every pending alert for one parent without sending it. Used when the parent's own
/// settings or account state mean nothing may go out: the suppression is final, never deferred.
async fn resolve_pending_alerts(
    db: &crate::db::Db,
    parent_id: i64,
    now: i64,
) -> Result<u64, sqlx::Error> {
    Ok(
        sqlx::query("UPDATE family_alerts SET sent_at = ? WHERE parent_id = ? AND sent_at IS NULL")
            .bind(now)
            .bind(parent_id)
            .execute(db)
            .await?
            .rows_affected(),
    )
}

async fn tick_alerts_for(
    st: &AppState,
    parent_id: i64,
    now_utc: DateTime<Utc>,
    cutoff: i64,
) -> anyhow::Result<usize> {
    let disabled: Option<Option<i64>> =
        sqlx::query_scalar("SELECT disabled_at FROM users WHERE id = ?")
            .bind(parent_id)
            .fetch_optional(&st.db)
            .await?;
    let Some(disabled_at) = disabled else {
        // The account is gone; its rows cascade, but a stale pass can still see one.
        resolve_pending_alerts(&st.db, parent_id, now_ms()).await?;
        return Ok(0);
    };
    let settings = UserDb::new(&st.db, parent_id).settings().await?;
    let now = settings.tz().from_utc_datetime(&now_utc.naive_utc());
    let quiet = parse_quiet(&settings.quiet_start, &settings.quiet_end);
    if disabled_at.is_some() || !settings.reminders_enabled || in_quiet_hours(now.time(), quiet) {
        resolve_pending_alerts(&st.db, parent_id, now_ms()).await?;
        return Ok(0);
    }

    // Sent-time recheck: a row is only deliverable while its link is active with alerts on and
    // the item is still a live item that parent assigned. Anything else is resolved without a
    // message, so a revoke, a toggle off or a deleted item cannot be undone and replayed.
    sqlx::query(
        "UPDATE family_alerts SET sent_at = ?
         WHERE parent_id = ? AND sent_at IS NULL AND NOT EXISTS (
             SELECT 1 FROM family_links l
             JOIN items i ON i.user_id = family_alerts.child_id AND i.id = family_alerts.item_id
             WHERE l.parent_id = family_alerts.parent_id
               AND l.child_id = family_alerts.child_id
               AND l.status = 'active' AND l.notify_on_complete = 1
               AND i.created_by = family_alerts.parent_id AND i.deleted_at IS NULL
         )",
    )
    .bind(now_ms())
    .bind(parent_id)
    .execute(&st.db)
    .await?;

    let pending: Vec<(i64, String)> = sqlx::query_as(
        "SELECT a.id, i.name FROM family_alerts a
         JOIN family_links l
           ON l.parent_id = a.parent_id AND l.child_id = a.child_id
          AND l.status = 'active' AND l.notify_on_complete = 1
         JOIN items i
           ON i.user_id = a.child_id AND i.id = a.item_id
          AND i.created_by = a.parent_id AND i.deleted_at IS NULL
         WHERE a.parent_id = ? AND a.sent_at IS NULL AND a.created_at <= ?
         ORDER BY a.created_at, a.id
         LIMIT ?",
    )
    .bind(parent_id)
    .bind(cutoff)
    .bind(MAX_ALERTS_PER_MESSAGE)
    .fetch_all(&st.db)
    .await?;
    if pending.is_empty() {
        return Ok(0);
    }

    let devices: Vec<(String, String)> = sqlx::query_as(
        "SELECT id, fcm_token FROM devices WHERE user_id = ? AND fcm_token IS NOT NULL AND fcm_token != ''",
    )
    .bind(parent_id)
    .fetch_all(&st.db)
    .await?;
    if devices.is_empty() {
        return Ok(0); // left pending, so it still goes out after a device registers
    }

    let names: Vec<String> = pending.iter().map(|(_, name)| name.clone()).collect();
    let (title, body) = alert_text(&names);
    let mut delivered = false;
    for (device_id, token) in &devices {
        // No item ids, counts, child details or tokens in the payload: only the assigned
        // item's name reaches the parent's own devices.
        let msg = Message {
            token: token.clone(),
            title: title.clone(),
            body: body.clone(),
            data: HashMap::new(),
        };
        match st.push.send(&msg).await {
            Ok(SendOutcome::Sent) => delivered = true,
            Ok(SendOutcome::Unregistered) => {
                tracing::info!(user = parent_id, device = %device_id, "fcm token unregistered, clearing");
                sqlx::query(
                    "UPDATE devices SET fcm_token = NULL WHERE id = ? AND user_id = ? AND fcm_token = ?",
                )
                .bind(device_id)
                .bind(parent_id)
                .bind(token)
                .execute(&st.db)
                .await?;
            }
            Err(e) => tracing::warn!(
                user = parent_id,
                error = ?e,
                "family alert send failed"
            ),
        }
    }
    if !delivered {
        return Ok(0); // every send failed or every token was dead; retry next tick
    }

    let ids: Vec<i64> = pending.iter().map(|(id, _)| *id).collect();
    let placeholders = vec!["?"; ids.len()].join(",");
    let sql = format!(
        "UPDATE family_alerts SET sent_at = ? WHERE sent_at IS NULL AND id IN ({placeholders})"
    );
    let mut q = sqlx::query(&sql).bind(now_ms());
    for id in ids {
        q = q.bind(id);
    }
    q.execute(&st.db).await?;
    Ok(1)
}

pub fn spawn_scheduler(st: AppState) {
    tokio::spawn(async move {
        let mut interval = tokio::time::interval(Duration::from_secs(30));
        let mut n: u64 = 0;
        loop {
            interval.tick().await;
            if let Err(e) = tick(&st, Utc::now()).await {
                tracing::error!(error = ?e, "reminder tick failed");
            }
            if n.is_multiple_of(PRUNE_EVERY_TICKS) {
                match store::prune(&st.db, now_ms()).await {
                    Ok(p) if p != store::Pruned::default() => tracing::info!(?p, "pruned old rows"),
                    Ok(_) => {}
                    Err(e) => tracing::error!(error = ?e, "cleanup failed"),
                }
            }
            n = n.wrapping_add(1);
        }
    });
}

#[cfg(test)]
mod tests {
    use super::*;

    fn msg() -> Message {
        Message {
            token: "tok".into(),
            title: "Recycling".into(),
            body: "Chore due now".into(),
            data: HashMap::from([
                ("item_id".to_string(), "i1".to_string()),
                ("date".to_string(), "2026-10-19".to_string()),
                ("kind".to_string(), "chore".to_string()),
            ]),
        }
    }

    #[test]
    fn notification_mode_keeps_the_existing_payload() {
        let v = fcm_payload(&msg(), PushMode::Notification);
        assert_eq!(v["message"]["notification"]["title"], "Recycling");
        assert_eq!(v["message"]["notification"]["body"], "Chore due now");
        assert_eq!(v["message"]["data"]["item_id"], "i1");
        assert_eq!(v["message"]["android"]["priority"], "HIGH");
        assert_eq!(
            v["message"]["android"]["notification"]["channel_id"],
            "reminders"
        );
    }

    #[test]
    fn data_mode_has_no_notification_block_and_carries_the_text_as_data() {
        let v = fcm_payload(&msg(), PushMode::Data);
        assert!(
            v["message"].get("notification").is_none(),
            "a notification block would make Android show it itself"
        );
        let d = &v["message"]["data"];
        assert_eq!(
            (d["title"].as_str(), d["body"].as_str()),
            (Some("Recycling"), Some("Chore due now"))
        );
        assert_eq!(
            (
                d["item_id"].as_str(),
                d["date"].as_str(),
                d["kind"].as_str()
            ),
            (Some("i1"), Some("2026-10-19"), Some("chore"))
        );
        assert_eq!(
            v["message"]["android"]["priority"], "HIGH",
            "high priority so it wakes the app"
        );
        assert!(
            d.as_object().unwrap().values().all(|x| x.is_string()),
            "FCM data values must be strings"
        );
    }

    fn test_msg() -> Message {
        Message {
            token: "tok".into(),
            title: "Bread Tracker".into(),
            body: "Test notification".into(),
            data: HashMap::from([("kind".to_string(), "test".to_string())]),
        }
    }

    fn family_alert_msg() -> Message {
        Message {
            token: "tok".into(),
            title: "Recycling".into(),
            body: "Assigned item completed".into(),
            data: HashMap::new(),
        }
    }

    #[test]
    fn data_mode_test_notification_keeps_the_notification_block() {
        let v = fcm_payload(&test_msg(), PushMode::Data);
        assert_eq!(v["message"]["notification"]["title"], "Bread Tracker");
        assert_eq!(v["message"]["notification"]["body"], "Test notification");
        assert_eq!(v["message"]["data"]["kind"], "test");
        assert_eq!(
            v["message"]["android"]["notification"]["channel_id"],
            "reminders"
        );
        assert_eq!(v["message"]["android"]["priority"], "HIGH");
    }

    #[test]
    fn data_mode_family_alert_keeps_the_notification_block() {
        let v = fcm_payload(&family_alert_msg(), PushMode::Data);
        assert_eq!(v["message"]["notification"]["title"], "Recycling");
        assert_eq!(
            v["message"]["notification"]["body"],
            "Assigned item completed"
        );
        assert_eq!(
            v["message"]["android"]["notification"]["channel_id"],
            "reminders"
        );
        assert_eq!(v["message"]["android"]["priority"], "HIGH");
        let d = &v["message"]["data"];
        assert_eq!(d["title"], "Recycling");
        assert_eq!(d["body"], "Assigned item completed");
        assert_eq!(d["channel_id"], "reminders");
        assert!(d.get("item_id").is_none());
        assert!(d.get("date").is_none());
        assert!(d.get("kind").is_none());
        assert!(
            d.as_object().unwrap().values().all(|x| x.is_string()),
            "FCM data values must be strings"
        );
    }

    #[test]
    fn data_mode_non_reminder_shapes_keep_the_notification_block() {
        // These fail the app's ReminderPayload.fromData check just like test pushes do.
        let shapes = [
            HashMap::from([
                ("item_id".to_string(), "i1".to_string()),
                ("date".to_string(), "2026-10-19".to_string()),
            ]),
            HashMap::from([
                ("item_id".to_string(), "i1".to_string()),
                ("date".to_string(), "2026-10-19".to_string()),
                ("kind".to_string(), "test".to_string()),
            ]),
            HashMap::from([
                ("item_id".to_string(), String::new()),
                ("date".to_string(), "2026-10-19".to_string()),
                ("kind".to_string(), "chore".to_string()),
            ]),
            HashMap::from([("kind".to_string(), "test".to_string())]),
        ];
        for data in shapes {
            let m = Message {
                token: "tok".into(),
                title: "Title".into(),
                body: "Body".into(),
                data,
            };
            let v = fcm_payload(&m, PushMode::Data);
            assert_eq!(v["message"]["notification"]["title"], "Title");
            assert_eq!(v["message"]["notification"]["body"], "Body");
            assert_eq!(
                v["message"]["android"]["notification"]["channel_id"],
                "reminders"
            );
        }
    }

    #[test]
    fn notification_mode_is_unchanged_for_every_shape() {
        for m in [msg(), test_msg(), family_alert_msg()] {
            let v = fcm_payload(&m, PushMode::Notification);
            let expected = serde_json::json!({
                "message": {
                    "token": m.token,
                    "notification": { "title": m.title, "body": m.body },
                    "data": m.data,
                    "android": {
                        "priority": "HIGH",
                        "notification": { "channel_id": CHANNEL_ID }
                    }
                }
            });
            assert_eq!(v, expected);
        }
    }

    #[test]
    fn push_mode_parsing() {
        assert_eq!(PushMode::parse("DATA"), Some(PushMode::Data));
        assert_eq!(
            PushMode::parse(" notification "),
            Some(PushMode::Notification)
        );
        assert_eq!(PushMode::parse("both"), None);
        assert_eq!(PushMode::default(), PushMode::Notification);
    }
}
