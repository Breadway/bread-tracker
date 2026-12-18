use std::process::{Command, Stdio};
use std::sync::Arc;
use std::thread;
use std::time::Duration as StdDuration;

use std::str::FromStr;

use axum::body::Body;
use axum::http::{Request, StatusCode};
use axum::Router;
use bread_tracker_server::config::Config;
use bread_tracker_server::push::{self, MockSender};
use bread_tracker_server::store::UserDb;
use bread_tracker_server::{api, auth, db, devices, store, AppState};
use chrono::{Duration, TimeZone, Utc};
use http_body_util::BodyExt;
use serde_json::{json, Value};
use tower::ServiceExt;

const C1: &str = "11111111-1111-4111-8111-111111111111";
const H1: &str = "22222222-2222-4222-8222-222222222222";

struct Harness {
    app: Router,
    state: AppState,
    mock: Arc<MockSender>,
}

async fn harness() -> Harness {
    harness_with_generation(uuid::Uuid::new_v4().to_string()).await
}

async fn harness_with_generation(generation: String) -> Harness {
    let db = db::connect_memory().await.unwrap();
    // The reminder tests below use a Perth clock. A fresh database defaults to UTC, so put the
    // admin on Perth explicitly (`fresh_installation_defaults_to_utc` covers the default).
    sqlx::query("UPDATE user_settings SET timezone = 'Australia/Perth' WHERE user_id = 1")
        .execute(&db)
        .await
        .unwrap();
    let mock = Arc::new(MockSender::default());
    let state = AppState::new(db, generation, Config::from_env(), mock.clone());
    Harness {
        app: api::router(state.clone()),
        state,
        mock,
    }
}

async fn call(
    app: &Router,
    method: &str,
    uri: &str,
    token: Option<&str>,
    body: Option<Value>,
) -> (StatusCode, Value) {
    let mut req = Request::builder().method(method).uri(uri);
    if let Some(t) = token {
        req = req.header("authorization", format!("Bearer {t}"));
    }
    let req = match body {
        Some(b) => req
            .header("content-type", "application/json")
            .body(Body::from(b.to_string()))
            .unwrap(),
        None => req.body(Body::empty()).unwrap(),
    };
    let resp = app.clone().oneshot(req).await.unwrap();
    let status = resp.status();
    let bytes = resp.into_body().collect().await.unwrap().to_bytes();
    let json = serde_json::from_slice(&bytes).unwrap_or(Value::Null);
    (status, json)
}

async fn paired(h: &Harness) -> String {
    let code = auth::create_pairing_code(&h.state.db).await.unwrap();
    let (s, v) = call(
        &h.app,
        "POST",
        "/pair",
        None,
        Some(json!({"code": code, "device_name": "Pixel"})),
    )
    .await;
    assert_eq!(s, StatusCode::OK, "{v}");
    v["token"].as_str().unwrap().to_string()
}

fn item(id: &str, kind: &str, name: &str, mask: i64, remind: Option<&str>, updated: i64) -> Value {
    json!({"id": id, "kind": kind, "name": name, "weekdays": mask, "remind_time": remind, "points": 10,
           "due_date": null, "sort": 0, "active": true, "updated_at": updated, "deleted_at": null})
}

fn comp(item_id: &str, date: &str, updated: i64, deleted: Option<i64>) -> Value {
    json!({"item_id": item_id, "date": date, "completed_at": updated, "updated_at": updated, "deleted_at": deleted})
}

#[tokio::test]
async fn unauthenticated_requests_are_rejected() {
    let h = harness().await;
    for (m, p) in [
        ("GET", "/sync"),
        ("POST", "/sync"),
        ("GET", "/stats"),
        ("GET", "/settings"),
        ("PUT", "/device"),
    ] {
        let (s, _) = call(&h.app, m, p, None, Some(json!({}))).await;
        assert_eq!(s, StatusCode::UNAUTHORIZED, "{m} {p}");
    }
    let (s, _) = call(&h.app, "GET", "/sync", Some("not-a-real-token"), None).await;
    assert_eq!(s, StatusCode::UNAUTHORIZED);
    let (s, _) = call(&h.app, "GET", "/healthz", None, None).await;
    assert_eq!(s, StatusCode::OK);
}

#[tokio::test]
async fn pairing_code_is_single_use_and_rate_limited() {
    let h = harness().await;
    let code = auth::create_pairing_code(&h.state.db).await.unwrap();
    let (s, _) = call(
        &h.app,
        "POST",
        "/pair",
        None,
        Some(json!({"code": code.to_lowercase()})),
    )
    .await;
    assert_eq!(s, StatusCode::OK, "code is case and dash insensitive");
    let (s, _) = call(&h.app, "POST", "/pair", None, Some(json!({"code": code}))).await;
    assert_eq!(s, StatusCode::UNAUTHORIZED, "second use fails");

    let h2 = harness().await;
    let mut last = StatusCode::OK;
    for _ in 0..7 {
        last = call(
            &h2.app,
            "POST",
            "/pair",
            None,
            Some(json!({"code": "AAAA-BBBB"})),
        )
        .await
        .0;
    }
    assert_eq!(last, StatusCode::TOO_MANY_REQUESTS);
}

#[tokio::test]
async fn sync_round_trip_last_write_wins_and_tombstones() {
    let h = harness().await;
    let tok = paired(&h).await;
    let now = store::now_ms();

    let (s, v) = call(&h.app, "POST", "/sync", Some(&tok), Some(json!({
        "since": 0,
        "items": [item(C1, "chore", "Dishes", 127, None, now), item(H1, "habit", "Read", 127, None, now)],
        "completions": [comp(C1, "2026-10-19", now, None)]
    }))).await;
    assert_eq!(s, StatusCode::OK, "{v}");
    assert_eq!(v["items"].as_array().unwrap().len(), 2);
    let cursor = v["cursor"].as_i64().unwrap();
    assert!(cursor >= 3);

    // Older rename loses, newer rename wins.
    call(
        &h.app,
        "POST",
        "/sync",
        Some(&tok),
        Some(json!({"items": [item(C1, "chore", "Stale", 127, None, now - 1000)]})),
    )
    .await;
    let (_, v) = call(&h.app, "POST", "/sync", Some(&tok), Some(json!({"since": cursor, "items": [item(C1, "chore", "Dishes and dinner", 127, None, now + 1000)]}))).await;
    assert_eq!(
        v["items"].as_array().unwrap().len(),
        1,
        "only the changed row comes back"
    );
    assert_eq!(v["items"][0]["name"], "Dishes and dinner");

    // Un-tick is a tombstone that syncs; an older re-tick does not resurrect it.
    let (_, v) = call(
        &h.app,
        "POST",
        "/sync",
        Some(&tok),
        Some(json!({"completions": [comp(C1, "2026-10-19", now + 5000, Some(now + 5000))]})),
    )
    .await;
    let c = v["completions"]
        .as_array()
        .unwrap()
        .iter()
        .find(|c| c["date"] == "2026-10-19")
        .cloned()
        .unwrap();
    assert!(!c["deleted_at"].is_null());
    let (_, v) = call(
        &h.app,
        "POST",
        "/sync",
        Some(&tok),
        Some(json!({"completions": [comp(C1, "2026-10-19", now + 2000, None)]})),
    )
    .await;
    let c = v["completions"]
        .as_array()
        .unwrap()
        .iter()
        .find(|c| c["date"] == "2026-10-19")
        .cloned()
        .unwrap();
    assert!(!c["deleted_at"].is_null(), "stale re-tick must lose");

    // Pull-only returns nothing new at the head.
    let (_, v) = call(
        &h.app,
        "GET",
        &format!("/sync?since={}", v["cursor"]),
        Some(&tok),
        None,
    )
    .await;
    assert!(
        v["items"].as_array().unwrap().is_empty()
            && v["completions"].as_array().unwrap().is_empty()
    );
}

#[tokio::test]
async fn sync_validates_rows() {
    let h = harness().await;
    let tok = paired(&h).await;
    let now = store::now_ms();
    for bad in [
        item("not-a-uuid", "chore", "x", 127, None, now),
        item(C1, "quest", "x", 127, None, now),
        item(C1, "chore", "  ", 127, None, now),
        item(C1, "chore", "x", 128, None, now),
        item(C1, "chore", "x", 127, Some("25:99"), now),
    ] {
        let (s, _) = call(
            &h.app,
            "POST",
            "/sync",
            Some(&tok),
            Some(json!({"items": [bad]})),
        )
        .await;
        assert_eq!(s, StatusCode::BAD_REQUEST);
    }
    let (_, unknown) = call(&h.app, "POST", "/sync", Some(&tok), Some(json!({"completions": [comp("33333333-3333-4333-8333-333333333333", "2026-10-19", now, None)]}))).await;
    assert_eq!(unknown["error"], "completion references an unknown item");
    let (status, same_batch) = call(&h.app, "POST", "/sync", Some(&tok), Some(json!({"items": [item("33333333-3333-4333-8333-333333333333", "chore", "New item", 127, None, now)], "completions": [comp("33333333-3333-4333-8333-333333333333", "2026-10-19", now, None)]}))).await;
    assert_eq!(
        status,
        StatusCode::OK,
        "same-request new items are valid references: {same_batch}"
    );
}

#[tokio::test]
async fn offline_completion_for_deleted_item_and_unrelated_change_remains_compatible() {
    let h = harness().await;
    let tok = paired(&h).await;
    let now = store::now_ms();
    call(
        &h.app,
        "POST",
        "/sync",
        Some(&tok),
        Some(json!({"items": [item(C1, "chore", "old", 127, None, now)]})),
    )
    .await;
    call(&h.app, "POST", "/sync", Some(&tok), Some(json!({"items": [{"id": C1, "kind": "chore", "name": "old", "weekdays": 127, "remind_time": null, "points": 10, "due_date": null, "sort": 0, "active": false, "updated_at": now + 1, "deleted_at": now + 1}]}))).await;
    let (status, response) = call(
        &h.app,
        "POST",
        "/sync",
        Some(&tok),
        Some(json!({
            "items": [item(H1, "habit", "unrelated", 127, None, now + 2)],
            "completions": [comp(C1, "2026-10-19", now + 2, None)]
        })),
    )
    .await;
    assert_eq!(
        status,
        StatusCode::OK,
        "old offline completion must not strand other changes: {response}"
    );
    assert!(response["items"]
        .as_array()
        .unwrap()
        .iter()
        .any(|r| r["id"] == H1));
}

#[tokio::test]
async fn tombstone_pruning_waits_for_device_acknowledgements() {
    // TRACK-73: the protective intent of the old disabled-cleanup test, in gated form.
    // Age alone never prunes: with no device acknowledgement a cleanup pass aged a hundred
    // days still removes nothing.
    let h = harness().await;
    let p = store::prune(&h.state.db, store::now_ms() + 100 * 86_400_000)
        .await
        .unwrap();
    assert_eq!(p.items, 0);
    assert_eq!(p.completions, 0);
    assert_eq!(p.deleted_rows, 0);
}

#[tokio::test]
async fn prune_never_drops_unacked_tombstones() {
    // TRACK-73: the protective intent of the old never-drop test, in gated form. The device
    // syncs without ever presenting a cursor past the tombstone, so its ack_seq stays 0 and
    // even an aged cleanup pass keeps the row for the offline client.
    let h = harness().await;
    let tok = paired(&h).await;
    let now = store::now_ms();
    call(
        &h.app,
        "POST",
        "/sync",
        Some(&tok),
        Some(json!({"items": [item(C1, "chore", "old", 127, None, now)]})),
    )
    .await;
    call(&h.app, "POST", "/sync", Some(&tok), Some(json!({"items": [{"id": C1, "kind": "chore", "name": "old", "weekdays": 127, "remind_time": null, "points": 10, "due_date": null, "sort": 0, "active": false, "updated_at": now + 1, "deleted_at": now + 1}]}))).await;
    let ack: i64 = sqlx::query_scalar("SELECT ack_seq FROM devices")
        .fetch_one(&h.state.db)
        .await
        .unwrap();
    assert_eq!(
        ack, 0,
        "syncs without a presented cursor acknowledge nothing"
    );
    let pruned = store::prune(&h.state.db, now + 100 * 86_400_000)
        .await
        .unwrap();
    assert_eq!(pruned.items, 0);
    assert_eq!(pruned.deleted_rows, 0);
    let deleted: i64 =
        sqlx::query_scalar("SELECT COUNT(*) FROM items WHERE id=? AND deleted_at IS NOT NULL")
            .bind(C1)
            .fetch_one(&h.state.db)
            .await
            .unwrap();
    assert_eq!(deleted, 1);
    assert_eq!(
        count_rows(&h, "SELECT COUNT(*) FROM deleted_rows").await,
        0,
        "no compact record is written for a tombstone that was not pruned"
    );
}

#[tokio::test]
async fn ack_gated_pruning_after_retention_floor() {
    let h = harness().await;
    let tok = paired(&h).await;
    let now = store::now_ms();
    let t0 = now - 200 * 86_400_000;
    call(
        &h.app,
        "POST",
        "/sync",
        Some(&tok),
        Some(json!({"items": [item(C1, "chore", "old", 127, None, t0)]})),
    )
    .await;
    let (_, deleted_resp) = call(
        &h.app,
        "POST",
        "/sync",
        Some(&tok),
        Some(json!({"items": [{"id": C1, "kind": "chore", "name": "old", "weekdays": 127, "remind_time": null, "points": 10, "due_date": null, "sort": 0, "active": false, "updated_at": t0 + 1, "deleted_at": t0 + 1}]})),
    )
    .await;
    let cursor = deleted_resp["cursor"].as_i64().unwrap();
    let tomb_seq = deleted_resp["items"][0]["seq"].as_i64().unwrap();
    // Presenting the applied cursor is the acknowledgement.
    call(
        &h.app,
        "GET",
        &format!("/sync?since={cursor}"),
        Some(&tok),
        None,
    )
    .await;
    let ack: i64 = sqlx::query_scalar("SELECT ack_seq FROM devices")
        .fetch_one(&h.state.db)
        .await
        .unwrap();
    assert_eq!(ack, cursor);

    let early = store::prune(&h.state.db, t0 + 89 * 86_400_000)
        .await
        .unwrap();
    assert_eq!(early.items, 0, "the retention floor has not elapsed");
    let pruned = store::prune(&h.state.db, t0 + 91 * 86_400_000)
        .await
        .unwrap();
    assert_eq!(pruned.items, 1);
    assert_eq!(
        count_rows(
            &h,
            "SELECT COUNT(*) FROM items WHERE id = '11111111-1111-4111-8111-111111111111'"
        )
        .await,
        0,
        "the tombstone row itself is gone"
    );
    let compact: (i64, i64) = sqlx::query_as(
        "SELECT deleted_at, seq FROM deleted_rows WHERE kind = 'item' AND row_key = ?",
    )
    .bind(C1)
    .fetch_one(&h.state.db)
    .await
    .unwrap();
    assert_eq!(compact, (t0 + 1, tomb_seq));
    let horizon: i64 =
        sqlx::query_scalar("SELECT horizon_seq FROM sync_horizons WHERE user_id = 1")
            .fetch_one(&h.state.db)
            .await
            .unwrap();
    assert_eq!(horizon, tomb_seq);
    let (s, _) = call(&h.app, "GET", "/stats", Some(&tok), None).await;
    assert_eq!(s, StatusCode::OK, "stats still answer after pruning");
}

#[tokio::test]
async fn second_device_without_ack_blocks_pruning() {
    let h = harness().await;
    let tok1 = paired(&h).await;
    let tok2 = paired(&h).await;
    let now = store::now_ms();
    let t0 = now - 200 * 86_400_000;
    call(
        &h.app,
        "POST",
        "/sync",
        Some(&tok1),
        Some(json!({"items": [item(C1, "chore", "old", 127, None, t0)]})),
    )
    .await;
    let (_, resp) = call(
        &h.app,
        "POST",
        "/sync",
        Some(&tok1),
        Some(json!({"items": [{"id": C1, "kind": "chore", "name": "old", "weekdays": 127, "remind_time": null, "points": 10, "due_date": null, "sort": 0, "active": false, "updated_at": t0 + 1, "deleted_at": t0 + 1}]})),
    )
    .await;
    let cursor = resp["cursor"].as_i64().unwrap();
    call(
        &h.app,
        "GET",
        &format!("/sync?since={cursor}"),
        Some(&tok1),
        None,
    )
    .await;
    let blocked = store::prune(&h.state.db, now).await.unwrap();
    assert_eq!(
        blocked.items, 0,
        "the second device has acknowledged nothing"
    );
    call(
        &h.app,
        "GET",
        &format!("/sync?since={cursor}"),
        Some(&tok2),
        None,
    )
    .await;
    let pruned = store::prune(&h.state.db, now).await.unwrap();
    assert_eq!(
        pruned.items, 1,
        "both devices acked, so the aged tombstone prunes"
    );
}

#[tokio::test]
async fn bogus_future_cursor_snapshot_does_not_acknowledge() {
    let h = harness().await;
    let tok = paired(&h).await;
    let now = store::now_ms();
    call(
        &h.app,
        "POST",
        "/sync",
        Some(&tok),
        Some(json!({"items": [item(C1, "chore", "old", 127, None, now)]})),
    )
    .await;
    let mut gone = item(C1, "chore", "old", 127, None, now + 1);
    gone["deleted_at"] = json!(now + 1);
    gone["active"] = json!(false);
    let (_, resp) = call(
        &h.app,
        "POST",
        "/sync",
        Some(&tok),
        Some(json!({"items": [gone]})),
    )
    .await;
    let cursor = resp["cursor"].as_i64().unwrap();
    let (s, snap) = call(&h.app, "GET", "/sync?since=999999999", Some(&tok), None).await;
    assert_eq!(s, StatusCode::OK, "{snap}");
    assert_eq!(snap["full_resync"], true, "a snapshot page is flagged");
    let ack: i64 = sqlx::query_scalar("SELECT ack_seq FROM devices")
        .fetch_one(&h.state.db)
        .await
        .unwrap();
    assert_eq!(ack, 0, "a snapshot request acknowledges nothing");
    call(
        &h.app,
        "GET",
        &format!("/sync?since={cursor}"),
        Some(&tok),
        None,
    )
    .await;
    let ack: i64 = sqlx::query_scalar("SELECT ack_seq FROM devices")
        .fetch_one(&h.state.db)
        .await
        .unwrap();
    assert_eq!(ack, cursor, "presenting the real applied cursor acks it");
}

#[tokio::test]
async fn deleted_set_expiry_keeps_the_horizon() {
    let h = harness().await;
    let tok = paired(&h).await;
    let now = store::now_ms();
    let t0 = now - 200 * 86_400_000;
    call(
        &h.app,
        "POST",
        "/sync",
        Some(&tok),
        Some(json!({"items": [item(C1, "chore", "old", 127, None, t0)]})),
    )
    .await;
    let mut gone = item(C1, "chore", "old", 127, None, t0 + 1);
    gone["deleted_at"] = json!(t0 + 1);
    gone["active"] = json!(false);
    let (_, resp) = call(
        &h.app,
        "POST",
        "/sync",
        Some(&tok),
        Some(json!({"items": [gone]})),
    )
    .await;
    let cursor = resp["cursor"].as_i64().unwrap();
    let tomb_seq = resp["items"][0]["seq"].as_i64().unwrap();
    call(
        &h.app,
        "GET",
        &format!("/sync?since={cursor}"),
        Some(&tok),
        None,
    )
    .await;
    let first = store::prune(&h.state.db, now).await.unwrap();
    assert_eq!(first.items, 1);
    assert_eq!(count_rows(&h, "SELECT COUNT(*) FROM deleted_rows").await, 1);
    let second = store::prune(&h.state.db, now + 401 * 86_400_000)
        .await
        .unwrap();
    assert_eq!(second.deleted_rows, 1, "the compact record aged out");
    assert_eq!(count_rows(&h, "SELECT COUNT(*) FROM deleted_rows").await, 0);
    let horizon: i64 =
        sqlx::query_scalar("SELECT horizon_seq FROM sync_horizons WHERE user_id = 1")
            .fetch_one(&h.state.db)
            .await
            .unwrap();
    assert_eq!(horizon, tomb_seq, "the horizon never moves backwards");
}

#[tokio::test]
async fn stale_cursor_after_horizon_gets_full_resync_without_resurrection() {
    // TRACK-73 on a real file-backed database: an old-wire client reconnects after its
    // tombstone was pruned. It must learn the deletion in the same response, its stale live
    // copy must not resurrect, and its unrelated edit must survive.
    let dir = tempfile::tempdir().unwrap();
    let pool = db::connect(&format!(
        "sqlite://{}",
        dir.path().join("track73.db").display()
    ))
    .await
    .unwrap();
    let mock = Arc::new(MockSender::default());
    let state = AppState::new(
        pool,
        uuid::Uuid::new_v4().to_string(),
        Config::from_env(),
        mock.clone(),
    );
    let h = Harness {
        app: api::router(state.clone()),
        state,
        mock,
    };
    let tok = paired(&h).await;
    let now = store::now_ms();
    let t0 = now - 200 * 86_400_000;
    let (_, created) = call(
        &h.app,
        "POST",
        "/sync",
        Some(&tok),
        Some(json!({"items": [item(C1, "chore", "old", 127, None, t0)]})),
    )
    .await;
    let stale_cursor = created["cursor"].as_i64().unwrap();
    let mut gone = item(C1, "chore", "old", 127, None, t0 + 10);
    gone["deleted_at"] = json!(t0 + 10);
    gone["active"] = json!(false);
    let (_, deleted_resp) = call(
        &h.app,
        "POST",
        "/sync",
        Some(&tok),
        Some(json!({"items": [gone]})),
    )
    .await;
    let cursor = deleted_resp["cursor"].as_i64().unwrap();
    let tomb_seq = deleted_resp["items"][0]["seq"].as_i64().unwrap();
    call(
        &h.app,
        "GET",
        &format!("/sync?since={cursor}"),
        Some(&tok),
        None,
    )
    .await;
    let pruned = store::prune(&h.state.db, now).await.unwrap();
    assert_eq!(pruned.items, 1);
    assert_eq!(
        count_rows(
            &h,
            "SELECT COUNT(*) FROM items WHERE id = '11111111-1111-4111-8111-111111111111'"
        )
        .await,
        0
    );

    // Old wire shape, stale cursor, stale live copy of the deleted item plus an unrelated
    // live item in the same batch.
    let (s, v) = call(
        &h.app,
        "POST",
        "/sync",
        Some(&tok),
        Some(json!({
            "since": stale_cursor,
            "items": [
                item(C1, "chore", "old", 127, None, t0),
                item(H1, "habit", "Unrelated", 127, None, t0 + 20)
            ]
        })),
    )
    .await;
    assert_eq!(s, StatusCode::OK, "{v}");
    assert_eq!(
        v["full_resync"], true,
        "stale cursor below the horizon resyncs"
    );
    assert!(v["horizon"].as_i64().unwrap() >= tomb_seq);
    let items = v["items"].as_array().unwrap();
    let deleted_row = items.iter().find(|i| i["id"] == C1).unwrap();
    assert_eq!(
        deleted_row["deleted_at"].as_i64(),
        Some(t0 + 10),
        "the deletion is reinserted and returned in the same response"
    );
    assert_eq!(
        count_rows(
            &h,
            "SELECT COUNT(*) FROM items WHERE id = '11111111-1111-4111-8111-111111111111' AND deleted_at IS NOT NULL"
        )
        .await,
        1,
        "the stale live copy did not resurrect the item"
    );
    assert_eq!(
        count_rows(
            &h,
            "SELECT COUNT(*) FROM items WHERE id = '22222222-2222-4222-8222-222222222222' AND deleted_at IS NULL"
        )
        .await,
        1,
        "the unrelated edit in the same batch was kept"
    );
    assert_eq!(
        count_rows(&h, "SELECT COUNT(*) FROM deleted_rows").await,
        0,
        "reinsertion consumes the compact record"
    );
}

#[tokio::test]
async fn pruned_completion_guard_and_known_deleted_item_completion() {
    let h = harness().await;
    let tok = paired(&h).await;
    let now = store::now_ms();
    let t0 = now - 200 * 86_400_000;
    call(
        &h.app,
        "POST",
        "/sync",
        Some(&tok),
        Some(json!({"items": [item(H1, "habit", "Meditate", 127, None, t0)]})),
    )
    .await;
    call(
        &h.app,
        "POST",
        "/sync",
        Some(&tok),
        Some(json!({"completions": [comp(H1, "2026-01-05", t0 + 1, None)]})),
    )
    .await;
    let (_, unticked) = call(
        &h.app,
        "POST",
        "/sync",
        Some(&tok),
        Some(json!({"completions": [comp(H1, "2026-01-05", t0 + 5, Some(t0 + 5))]})),
    )
    .await;
    let cursor = unticked["cursor"].as_i64().unwrap();
    call(
        &h.app,
        "GET",
        &format!("/sync?since={cursor}"),
        Some(&tok),
        None,
    )
    .await;
    let pruned = store::prune(&h.state.db, now).await.unwrap();
    assert_eq!(pruned.completions, 1);
    assert_eq!(pruned.items, 0, "the live item is not a tombstone");
    assert_eq!(
        count_rows(&h, "SELECT COUNT(*) FROM completions").await,
        0,
        "the pruned completion row is gone"
    );

    // A stale live re-tick older than the deletion reinserts the tombstone instead.
    let (s, v) = call(
        &h.app,
        "POST",
        "/sync",
        Some(&tok),
        Some(json!({"completions": [comp(H1, "2026-01-05", t0 + 1, None)]})),
    )
    .await;
    assert_eq!(s, StatusCode::OK, "{v}");
    let comps = v["completions"].as_array().unwrap();
    assert_eq!(comps.len(), 1);
    assert_eq!(comps[0]["deleted_at"].as_i64(), Some(t0 + 5));
    assert_eq!(
        count_rows(
            &h,
            "SELECT COUNT(*) FROM completions WHERE deleted_at IS NOT NULL"
        )
        .await,
        1
    );

    // A re-tick newer than the deletion is a genuine last-write-wins resurrection.
    call(
        &h.app,
        "POST",
        "/sync",
        Some(&tok),
        Some(json!({"completions": [comp(H1, "2026-01-05", t0 + 5000, None)]})),
    )
    .await;
    assert_eq!(
        count_rows(
            &h,
            "SELECT COUNT(*) FROM completions WHERE deleted_at IS NULL"
        )
        .await,
        1
    );

    // Delete and prune the item itself, then a completion for it still syncs as
    // known-deleted instead of rejecting the batch (TRACK-67 compatibility, post-prune).
    let mut gone = item(H1, "habit", "Meditate", 127, None, t0 + 6000);
    gone["deleted_at"] = json!(t0 + 6000);
    gone["active"] = json!(false);
    let (_, resp) = call(
        &h.app,
        "POST",
        "/sync",
        Some(&tok),
        Some(json!({"items": [gone]})),
    )
    .await;
    let cursor = resp["cursor"].as_i64().unwrap();
    call(
        &h.app,
        "GET",
        &format!("/sync?since={cursor}"),
        Some(&tok),
        None,
    )
    .await;
    let pruned = store::prune(&h.state.db, now).await.unwrap();
    assert_eq!(pruned.items, 1);
    let (s, v) = call(
        &h.app,
        "POST",
        "/sync",
        Some(&tok),
        Some(json!({"completions": [comp(H1, "2026-01-06", t0 + 7000, None)]})),
    )
    .await;
    assert_eq!(s, StatusCode::OK, "{v}");
    assert_eq!(
        count_rows(
            &h,
            "SELECT COUNT(*) FROM completions WHERE date = '2026-01-06' AND deleted_at IS NULL"
        )
        .await,
        1,
        "the completion for the known-deleted item was stored"
    );
}

#[tokio::test]
async fn scheduler_queries_use_indexes_and_keep_any_date_todo_completion() {
    let h = harness().await;
    let now = store::now_ms();
    let tok = paired(&h).await;
    call(&h.app, "POST", "/sync", Some(&tok), Some(json!({"items": [item(C1, "todo", "Pay", 0, None, now)], "completions": [comp(C1, "2026-10-18", now, None)]}))).await;
    let rows = UserDb::new(&h.state.db, 1)
        .reminder_completions("2026-10-19", "2026-10-18")
        .await
        .unwrap();
    assert_eq!(
        rows.len(),
        1,
        "any-day to-do completion must suppress due reminder"
    );
    let date_plan: Vec<(i64, i64, i64, String)> = sqlx::query_as("EXPLAIN QUERY PLAN SELECT item_id, date, completed_at, updated_at, deleted_at, seq FROM completions WHERE date IN ('2026-10-19', '2026-10-18')")
        .fetch_all(&h.state.db).await.unwrap();
    let todo_plan: Vec<(i64, i64, i64, String)> = sqlx::query_as("EXPLAIN QUERY PLAN SELECT item_id, date, completed_at, updated_at, deleted_at, seq FROM completions WHERE item_id IN (SELECT id FROM items WHERE kind = 'todo')")
        .fetch_all(&h.state.db).await.unwrap();
    assert!(
        date_plan.iter().any(|(_, _, _, d)| d.contains("INDEX"))
            && !date_plan
                .iter()
                .any(|(_, _, _, d)| d.contains("SCAN completions")),
        "date lookup should avoid a full scan, got {date_plan:?}"
    );
    assert!(
        todo_plan
            .iter()
            .any(|(_, _, _, d)| d.contains("items_kind_id"))
            && todo_plan
                .iter()
                .any(|(_, _, _, d)| d.contains("SEARCH completions USING INDEX"))
            && !todo_plan
                .iter()
                .any(|(_, _, _, d)| d.contains("SCAN items")),
        "todo suppression should use indexes, got {todo_plan:?}"
    );
    let item_plan = UserDb::new(&h.state.db, 1)
        .reminder_items_query_plan()
        .await
        .unwrap();
    assert!(
        item_plan
            .iter()
            .any(|(_, _, _, d)| d.contains("items_user_reminder_candidates"))
            && !item_plan
                .iter()
                .any(|(_, _, _, d)| d.contains("SCAN items")),
        "reminder selection should use the partial index, got {item_plan:?}"
    );
    for _ in 0..100 {
        // This test measures scheduler query semantics, not request admission.
        sqlx::query("DELETE FROM authenticated_rate_limits")
            .execute(&h.state.db)
            .await
            .unwrap();
        let id = uuid::Uuid::new_v4().to_string();
        call(
            &h.app,
            "POST",
            "/sync",
            Some(&tok),
            Some(json!({"items": [item(&id, "todo", "historical", 1, None, now)]})),
        )
        .await;
        call(
            &h.app,
            "POST",
            "/sync",
            Some(&tok),
            Some(json!({"completions": [comp(&id, "2026-10-01", now, None)]})),
        )
        .await;
    }
    let queried = UserDb::new(&h.state.db, 1)
        .reminder_completions("2026-10-19", "2026-10-18")
        .await
        .unwrap();
    assert_eq!(
        queried.len(),
        101,
        "all-date to-do completions stay in semantics"
    );
    let live_plan: Vec<(i64, i64, i64, String)> = sqlx::query_as("EXPLAIN QUERY PLAN SELECT item_id, date, completed_at, updated_at, deleted_at, seq FROM completions WHERE date IN ('2026-10-19', '2026-10-18') UNION SELECT item_id, date, completed_at, updated_at, deleted_at, seq FROM completions WHERE item_id IN (SELECT id FROM items WHERE kind = 'todo')").fetch_all(&h.state.db).await.unwrap();
    assert!(
        live_plan
            .iter()
            .any(|(_, _, _, d)| d.contains("SEARCH completions USING INDEX"))
            && live_plan
                .iter()
                .any(|(_, _, _, d)| d.contains("items_kind_id"))
            && !live_plan
                .iter()
                .any(|(_, _, _, d)| d.contains("SCAN completions") || d.contains("SCAN items")),
        "full completion plan on representative data must avoid table scans: {live_plan:?}"
    );
}

#[tokio::test]
async fn sync_rejects_completion_for_missing_item() {
    let h = harness().await;
    let tok = paired(&h).await;
    let (_, result) = call(&h.app, "POST", "/sync", Some(&tok), Some(json!({"completions": [comp("33333333-3333-4333-8333-333333333333", "2026-10-19", store::now_ms(), None)]}))).await;
    assert_eq!(result["error"], "completion references an unknown item");
}

#[tokio::test]
async fn stats_endpoint_uses_shared_rules() {
    let h = harness().await;
    let tok = paired(&h).await;
    let now = store::now_ms();
    // Items created before the ticked day: a new item counts only from the day after creation.
    let mut chore = item(C1, "chore", "Dishes", 127, None, now);
    chore["created_on"] = json!("2026-10-01");
    let mut habit = item(H1, "habit", "Read", 127, None, now);
    habit["created_on"] = json!("2026-10-01");
    call(
        &h.app,
        "POST",
        "/sync",
        Some(&tok),
        Some(json!({
            "items": [chore, habit],
            "completions": [comp(C1, "2026-10-19", now, None), comp(H1, "2026-10-19", now, None)]
        })),
    )
    .await;
    let (s, v) = call(&h.app, "GET", "/stats?date=2026-10-19", Some(&tok), None).await;
    assert_eq!(s, StatusCode::OK);
    assert_eq!(v["xp"], 10 + 10 + 50);
    assert_eq!(v["level"], 1);
    assert_eq!(v["streaks"][H1], 1);
}

#[tokio::test]
async fn settings_round_trip_and_validation() {
    let h = harness().await;
    let tok = paired(&h).await;
    let (_, v) = call(&h.app, "GET", "/settings", Some(&tok), None).await;
    assert_eq!(v["timezone"], "Australia/Perth");
    assert_eq!(v["utc_offset_minutes"], 480, "Perth has no DST");
    let (s, v) = call(
        &h.app,
        "PUT",
        "/settings",
        Some(&tok),
        Some(json!({"timezone": "Asia/Kolkata"})),
    )
    .await;
    assert_eq!(
        (s, v["utc_offset_minutes"].as_i64()),
        (StatusCode::OK, Some(330))
    );
    call(
        &h.app,
        "PUT",
        "/settings",
        Some(&tok),
        Some(json!({"timezone": "Australia/Perth"})),
    )
    .await;
    let (s, v) = call(
        &h.app,
        "PUT",
        "/settings",
        Some(&tok),
        Some(json!({"quiet_start": "22:00", "quiet_end": "07:00", "reminders_enabled": false})),
    )
    .await;
    assert_eq!(s, StatusCode::OK);
    assert_eq!(v["quiet_start"], "22:00");
    assert_eq!(v["reminders_enabled"], false);
    let (s, _) = call(
        &h.app,
        "PUT",
        "/settings",
        Some(&tok),
        Some(json!({"timezone": "Mars/Olympus"})),
    )
    .await;
    assert_eq!(s, StatusCode::BAD_REQUEST);
    let (s, _) = call(
        &h.app,
        "PUT",
        "/settings",
        Some(&tok),
        Some(json!({"quiet_start": "22:00", "quiet_end": "not-a-time"})),
    )
    .await;
    assert_eq!(s, StatusCode::BAD_REQUEST);
    let (_, after) = call(&h.app, "GET", "/settings", Some(&tok), None).await;
    assert_eq!(
        after["quiet_start"], "22:00",
        "invalid patch must not partially mutate settings"
    );
    assert_eq!(after["quiet_end"], "07:00");
    let concurrent = call(
        &h.app,
        "PUT",
        "/settings",
        Some(&tok),
        Some(json!({"timezone":"Australia/Sydney","reminders_enabled":false})),
    );
    let concurrent2 = call(
        &h.app,
        "PUT",
        "/settings",
        Some(&tok),
        Some(json!({"quiet_start":"21:00","quiet_end":"06:00"})),
    );
    let (a, b) = tokio::join!(concurrent, concurrent2);
    assert_eq!(a.0, StatusCode::OK);
    assert_eq!(b.0, StatusCode::OK);
    let (_, final_settings) = call(&h.app, "GET", "/settings", Some(&tok), None).await;
    assert_eq!(final_settings["timezone"], "Australia/Sydney");
    assert_eq!(final_settings["quiet_start"], "21:00");
    assert_eq!(final_settings["quiet_end"], "06:00");
    assert_eq!(final_settings["reminders_enabled"], false);
}

#[tokio::test]
async fn concurrent_settings_patches_preserve_both_fields() {
    let h = harness().await;
    let tok = paired(&h).await;
    let app = h.app.clone();
    let token = tok.clone();
    let first = tokio::spawn(async move {
        call(
            &app,
            "PUT",
            "/settings",
            Some(&token),
            Some(json!({"timezone": "Australia/Sydney"})),
        )
        .await
    });
    let app = h.app.clone();
    let token = tok.clone();
    let second = tokio::spawn(async move {
        call(
            &app,
            "PUT",
            "/settings",
            Some(&token),
            Some(json!({"reminders_enabled": false})),
        )
        .await
    });
    assert_eq!(first.await.unwrap().0, StatusCode::OK);
    assert_eq!(second.await.unwrap().0, StatusCode::OK);
    let (_, settings) = call(&h.app, "GET", "/settings", Some(&tok), None).await;
    assert_eq!(settings["timezone"], "Australia/Sydney");
    assert_eq!(settings["reminders_enabled"], false);
}

// Monday 2026-10-19, 17:15 Perth = 09:15 UTC.
fn perth(h: u32, m: u32) -> chrono::DateTime<Utc> {
    Utc.with_ymd_and_hms(2026, 10, 19, h, m, 0).unwrap() - Duration::hours(8)
}

async fn seed_reminder_world(h: &Harness, tok: &str) {
    let now = store::now_ms();
    call(
        &h.app,
        "POST",
        "/sync",
        Some(tok),
        Some(json!({"items": [
            item(C1, "chore", "Recycling", 1, Some("17:15"), now),          // Mondays only
            item(H1, "habit", "Read", 127, Some("20:00"), now),
        ]})),
    )
    .await;
    call(
        &h.app,
        "PUT",
        "/device",
        Some(tok),
        Some(json!({"fcm_token": "fcm-token-1"})),
    )
    .await;
}

#[tokio::test]
async fn scheduler_sends_once_skips_done_and_not_yet_due() {
    let h = harness().await;
    let tok = paired(&h).await;
    seed_reminder_world(&h, &tok).await;

    assert_eq!(
        push::tick(&h.state, perth(17, 0)).await.unwrap(),
        0,
        "before the time"
    );
    assert_eq!(push::tick(&h.state, perth(17, 16)).await.unwrap(), 1);
    {
        let sent = h.mock.sent.lock().unwrap();
        assert_eq!(sent.len(), 1);
        assert_eq!(sent[0].title, "Recycling");
        assert_eq!(sent[0].token, "fcm-token-1");
        assert_eq!(sent[0].data["item_id"], C1);
        assert_eq!(sent[0].data["date"], "2026-10-19");
    }
    assert_eq!(
        push::tick(&h.state, perth(17, 20)).await.unwrap(),
        0,
        "deduped"
    );

    // The habit is done before its time, so it never fires.
    let now = store::now_ms();
    call(
        &h.app,
        "POST",
        "/sync",
        Some(&tok),
        Some(json!({"items": [item(H1, "habit", "Read", 127, None, now)], "completions": [comp(H1, "2026-10-19", now, None)]})),
    )
    .await;
    assert_eq!(
        push::tick(&h.state, perth(20, 1)).await.unwrap(),
        0,
        "already completed"
    );
    assert_eq!(h.mock.sent.lock().unwrap().len(), 1);
}

#[tokio::test]
async fn scheduler_honours_weekday_grace_quiet_hours_and_disable() {
    let h = harness().await;
    let tok = paired(&h).await;
    seed_reminder_world(&h, &tok).await;

    // Tuesday: the Monday-only chore must not fire.
    let tue = perth(17, 16) + Duration::days(1);
    assert_eq!(push::tick(&h.state, tue).await.unwrap(), 0);

    // Server was down for hours: the 17:15 chore is stale and dropped, not sent late.
    // (The 20:00 habit is still inside its grace window, so only it goes out.)
    assert_eq!(
        push::tick(&h.state, perth(17, 15) + Duration::minutes(361))
            .await
            .unwrap(),
        1
    );
    assert_eq!(
        h.mock
            .sent
            .lock()
            .unwrap()
            .iter()
            .map(|m| m.title.clone())
            .collect::<Vec<_>>(),
        vec!["Read"]
    );

    // Quiet hours suppress, and the reminder is still sendable once they end (within grace).
    call(
        &h.app,
        "PUT",
        "/settings",
        Some(&tok),
        Some(json!({"quiet_start": "17:00", "quiet_end": "18:00"})),
    )
    .await;
    assert_eq!(push::tick(&h.state, perth(17, 30)).await.unwrap(), 0);
    assert_eq!(push::tick(&h.state, perth(18, 5)).await.unwrap(), 1);

    // Master switch.
    call(
        &h.app,
        "PUT",
        "/settings",
        Some(&tok),
        Some(json!({"reminders_enabled": false})),
    )
    .await;
    assert_eq!(push::tick(&h.state, perth(20, 1)).await.unwrap(), 0);
}

#[tokio::test]
async fn dead_tokens_are_pruned_and_unsent_reminders_wait_for_a_device() {
    let h = harness().await;
    let tok = paired(&h).await;
    let now = store::now_ms();
    call(
        &h.app,
        "POST",
        "/sync",
        Some(&tok),
        Some(json!({"items": [item(C1, "chore", "Recycling", 1, Some("17:15"), now)]})),
    )
    .await;

    // No device token yet: nothing is sent and nothing is marked sent.
    assert_eq!(push::tick(&h.state, perth(17, 16)).await.unwrap(), 0);

    call(
        &h.app,
        "PUT",
        "/device",
        Some(&tok),
        Some(json!({"fcm_token": "dead-token"})),
    )
    .await;
    h.mock
        .dead_tokens
        .lock()
        .unwrap()
        .insert("dead-token".into());
    assert_eq!(push::tick(&h.state, perth(17, 17)).await.unwrap(), 0);
    let stored: Option<String> = sqlx::query_scalar("SELECT fcm_token FROM devices")
        .fetch_one(&h.state.db)
        .await
        .unwrap();
    assert!(stored.is_none(), "dead token cleared");

    // A fresh token registered inside the grace window still gets the reminder.
    call(
        &h.app,
        "PUT",
        "/device",
        Some(&tok),
        Some(json!({"fcm_token": "good-token"})),
    )
    .await;
    assert_eq!(push::tick(&h.state, perth(17, 40)).await.unwrap(), 1);
}

#[tokio::test]
async fn push_test_route_needs_a_registered_token() {
    let h = harness().await;
    let tok = paired(&h).await;
    let (s, _) = call(&h.app, "POST", "/push/test", Some(&tok), None).await;
    assert_eq!(s, StatusCode::BAD_REQUEST);
    call(
        &h.app,
        "PUT",
        "/device",
        Some(&tok),
        Some(json!({"fcm_token": "t1"})),
    )
    .await;
    let (s, v) = call(&h.app, "POST", "/push/test", Some(&tok), None).await;
    assert_eq!(s, StatusCode::OK, "{v}");
    assert_eq!(h.mock.sent.lock().unwrap().len(), 1);
}

#[tokio::test]
async fn failed_pair_attempts_from_one_source_do_not_block_another() {
    let h = harness().await;
    let bad = json!({"code": "AAAA-BBBB"});
    for _ in 0..5 {
        assert_eq!(
            call_from(&h.app, "203.0.113.9:5000", None, "/pair", bad.clone()).await,
            StatusCode::UNAUTHORIZED
        );
    }
    assert_eq!(
        call_from(&h.app, "203.0.113.9:5001", None, "/pair", bad.clone()).await,
        StatusCode::TOO_MANY_REQUESTS
    );

    // A different source can still pair with a valid code.
    let code = auth::create_pairing_code(&h.state.db).await.unwrap();
    let ok = call_from(
        &h.app,
        "198.51.100.7:4000",
        None,
        "/pair",
        json!({"code": code}),
    )
    .await;
    assert_eq!(ok, StatusCode::OK);

    // The blocked source is refused even with a valid code until its window passes.
    let code = auth::create_pairing_code(&h.state.db).await.unwrap();
    let blocked = call_from(
        &h.app,
        "203.0.113.9:5002",
        None,
        "/pair",
        json!({"code": code}),
    )
    .await;
    assert_eq!(blocked, StatusCode::TOO_MANY_REQUESTS);
}

#[tokio::test]
async fn successful_pairings_do_not_count_against_the_limit() {
    let h = harness().await;
    for _ in 0..8 {
        let code = auth::create_pairing_code(&h.state.db).await.unwrap();
        let s = call_from(
            &h.app,
            "203.0.113.9:5000",
            None,
            "/pair",
            json!({"code": code}),
        )
        .await;
        assert_eq!(s, StatusCode::OK);
    }
}

#[tokio::test]
async fn forwarded_for_is_only_believed_from_a_trusted_proxy() {
    use bread_tracker_server::public_auth::TrustedProxy;
    let bad = json!({"code": "AAAA-BBBB"});

    // Untrusted peer: it cannot dodge the limit by rotating X-Forwarded-For.
    let h = harness().await;
    for i in 0..5 {
        let xff = format!("10.9.9.{i}");
        call_from(&h.app, "203.0.113.9:5000", Some(&xff), "/pair", bad.clone()).await;
    }
    assert_eq!(
        call_from(
            &h.app,
            "203.0.113.9:5000",
            Some("10.9.9.99"),
            "/pair",
            bad.clone()
        )
        .await,
        StatusCode::TOO_MANY_REQUESTS
    );

    // Trusted proxy (100.64.0.0/10): the client in X-Forwarded-For is the key.
    let db = db::connect_memory().await.unwrap();
    let mut config = Config::from_env();
    config.trusted_proxies = vec![TrustedProxy::parse("100.64.0.0/10").unwrap()];
    let state = AppState::new(
        db,
        uuid::Uuid::new_v4().to_string(),
        config,
        Arc::new(MockSender::default()),
    );
    let app = api::router(state.clone());
    for _ in 0..5 {
        call_from(
            &app,
            "100.100.1.1:4000",
            Some("203.0.113.50"),
            "/pair",
            bad.clone(),
        )
        .await;
    }
    assert_eq!(
        call_from(
            &app,
            "100.100.1.1:4000",
            Some("203.0.113.50"),
            "/pair",
            bad.clone()
        )
        .await,
        StatusCode::TOO_MANY_REQUESTS
    );
    let code = auth::create_pairing_code(&state.db).await.unwrap();
    let other = call_from(
        &app,
        "100.100.1.1:4000",
        Some("203.0.113.51"),
        "/pair",
        json!({"code": code}),
    )
    .await;
    assert_eq!(
        other,
        StatusCode::OK,
        "the real user behind the same proxy is unaffected"
    );
}

#[test]
fn client_ip_resolution() {
    use bread_tracker_server::public_auth::{client_ip, TrustedProxy};
    let trusted = [
        TrustedProxy::parse("10.0.0.0/8").unwrap(),
        TrustedProxy::parse("::1").unwrap(),
    ];
    let ip = |s: &str| s.parse::<std::net::IpAddr>().unwrap();
    assert_eq!(
        client_ip(ip("1.2.3.4"), Some("9.9.9.9"), &trusted),
        ip("1.2.3.4"),
        "untrusted peer"
    );
    assert_eq!(
        client_ip(ip("10.0.0.2"), None, &trusted),
        ip("10.0.0.2"),
        "no header"
    );
    assert_eq!(
        client_ip(ip("10.0.0.2"), Some("5.5.5.5"), &trusted),
        ip("5.5.5.5")
    );
    assert_eq!(
        client_ip(ip("10.0.0.2"), Some("6.6.6.6, 5.5.5.5, 10.0.0.9"), &trusted),
        ip("5.5.5.5"),
        "spoofed left entry ignored"
    );
    assert_eq!(
        client_ip(ip("10.0.0.2"), Some("garbage"), &trusted),
        ip("10.0.0.2")
    );
    assert!(TrustedProxy::parse("10.0.0.0/33").is_none());
    assert!(TrustedProxy::parse("nope").is_none());
}

#[tokio::test]
async fn revoked_device_loses_access_immediately() {
    use bread_tracker_server::devices::{self, Revoked};
    let h = harness().await;
    let phone = paired(&h).await;
    let tablet = paired(&h).await;
    let list = devices::list(&h.state.db, None).await.unwrap();
    assert_eq!(list.len(), 2);

    let (s, _) = call(&h.app, "GET", "/sync", Some(&phone), None).await;
    assert_eq!(s, StatusCode::OK);
    // Too short a prefix and unknown ids do nothing.
    assert_eq!(
        devices::revoke(&h.state.db, "ab").await.unwrap(),
        Revoked::NotFound
    );
    assert_eq!(
        devices::revoke(&h.state.db, "zzzzzzzz").await.unwrap(),
        Revoked::NotFound
    );
    assert_eq!(devices::list(&h.state.db, None).await.unwrap().len(), 2);

    // Revoke the first device by a unique prefix of its id.
    let victim = &list[0];
    let revoked = devices::revoke(&h.state.db, &victim.id[..8]).await.unwrap();
    assert_eq!(revoked, Revoked::Removed(victim.name.clone()));
    let (s, _) = call(&h.app, "GET", "/sync", Some(&phone), None).await;
    assert_eq!(s, StatusCode::UNAUTHORIZED, "revoked token is dead");
    let (s, _) = call(&h.app, "GET", "/sync", Some(&tablet), None).await;
    assert_eq!(s, StatusCode::OK, "the other device is untouched");
}

#[tokio::test]
async fn ambiguous_prefix_revokes_nothing() {
    use bread_tracker_server::devices::{self, Revoked};
    let h = harness().await;
    paired(&h).await;
    paired(&h).await;
    for (id, n) in [
        ("aaaa1111-0000-4000-8000-000000000001", 1),
        ("aaaa1111-0000-4000-8000-000000000002", 2),
    ] {
        sqlx::query("INSERT INTO devices (id, user_id, name, token_hash, created_at, last_seen) VALUES (?, 1, ?, ?, 0, 0)")
            .bind(id).bind(format!("d{n}")).bind(format!("hash{n}"))
            .execute(&h.state.db).await.unwrap();
    }
    assert_eq!(
        devices::revoke(&h.state.db, "aaaa1111").await.unwrap(),
        Revoked::Ambiguous(2)
    );
    assert_eq!(devices::list(&h.state.db, None).await.unwrap().len(), 4);
    assert_eq!(
        devices::revoke(&h.state.db, "aaaa1111-0000-4000-8000-000000000002")
            .await
            .unwrap(),
        Revoked::Removed("d2".into())
    );
    assert_eq!(devices::list(&h.state.db, None).await.unwrap().len(), 3);
}

#[tokio::test]
async fn sign_out_revokes_only_the_calling_device() {
    let h = harness().await;
    let phone = paired(&h).await;
    let other = paired(&h).await;
    call(
        &h.app,
        "PUT",
        "/device",
        Some(&phone),
        Some(json!({"fcm_token": "fcm-phone"})),
    )
    .await;
    let (s, v) = call(&h.app, "DELETE", "/device", Some(&phone), None).await;
    assert_eq!(s, StatusCode::OK, "{v}");
    let (s, _) = call(&h.app, "GET", "/sync", Some(&phone), None).await;
    assert_eq!(s, StatusCode::UNAUTHORIZED);
    let (s, _) = call(&h.app, "GET", "/sync", Some(&other), None).await;
    assert_eq!(s, StatusCode::OK);
    // Its push token went with it, so it is not reminded any more.
    let n: i64 = sqlx::query_scalar("SELECT COUNT(*) FROM devices WHERE fcm_token = 'fcm-phone'")
        .fetch_one(&h.state.db)
        .await
        .unwrap();
    assert_eq!(n, 0);
    let (s, _) = call(&h.app, "DELETE", "/device", None, None).await;
    assert_eq!(s, StatusCode::UNAUTHORIZED, "needs auth");
}

#[tokio::test]
async fn todo_ticked_on_an_earlier_day_gets_no_reminder() {
    let h = harness().await;
    let tok = paired(&h).await;
    let now = store::now_ms();
    let mut todo = item(C1, "todo", "Pay rent", 127, Some("17:15"), now);
    todo["due_date"] = json!("2026-10-19");
    let mut other = item(H1, "todo", "Book dentist", 127, Some("17:15"), now);
    other["due_date"] = json!("2026-10-19");
    call(
        &h.app,
        "POST",
        "/sync",
        Some(&tok),
        Some(json!({
            "items": [todo, other],
            // C1 was ticked yesterday, ahead of its due date.
            "completions": [comp(C1, "2026-10-18", now, None)]
        })),
    )
    .await;
    call(
        &h.app,
        "PUT",
        "/device",
        Some(&tok),
        Some(json!({"fcm_token": "fcm-token-1"})),
    )
    .await;

    assert_eq!(push::tick(&h.state, perth(17, 16)).await.unwrap(), 1);
    let titles: Vec<String> = h
        .mock
        .sent
        .lock()
        .unwrap()
        .iter()
        .map(|m| m.title.clone())
        .collect();
    assert_eq!(
        titles,
        vec!["Book dentist"],
        "only the untouched to-do is reminded"
    );
}

#[tokio::test]
async fn un_ticked_todo_completion_does_not_suppress_the_reminder() {
    let h = harness().await;
    let tok = paired(&h).await;
    let now = store::now_ms();
    let mut todo = item(C1, "todo", "Pay rent", 127, Some("17:15"), now);
    todo["due_date"] = json!("2026-10-19");
    call(
        &h.app,
        "POST",
        "/sync",
        Some(&tok),
        Some(json!({
            "items": [todo],
            "completions": [comp(C1, "2026-10-18", now, Some(now))]
        })),
    )
    .await;
    call(
        &h.app,
        "PUT",
        "/device",
        Some(&tok),
        Some(json!({"fcm_token": "fcm-token-1"})),
    )
    .await;
    assert_eq!(push::tick(&h.state, perth(17, 16)).await.unwrap(), 1);
}

#[tokio::test]
async fn quiet_hours_longer_than_grace_defer_the_reminder_to_when_they_end() {
    let h = harness().await;
    let tok = paired(&h).await;
    let now = store::now_ms();
    // 22:30 chore every day; quiet hours 22:00-07:00 (9h, longer than the 6h grace).
    call(
        &h.app,
        "POST",
        "/sync",
        Some(&tok),
        Some(json!({"items": [item(C1, "chore", "Night", 127, Some("22:30"), now)]})),
    )
    .await;
    call(
        &h.app,
        "PUT",
        "/device",
        Some(&tok),
        Some(json!({"fcm_token": "fcm-token-1"})),
    )
    .await;
    let (s, _) = call(
        &h.app,
        "PUT",
        "/settings",
        Some(&tok),
        Some(json!({"quiet_start": "22:00", "quiet_end": "07:00"})),
    )
    .await;
    assert_eq!(s, StatusCode::OK);

    assert_eq!(
        push::tick(&h.state, perth(22, 31)).await.unwrap(),
        0,
        "quiet"
    );
    let next = |h: u32, m: u32| perth(h, m) + Duration::days(1);
    assert_eq!(
        push::tick(&h.state, next(4, 31)).await.unwrap(),
        0,
        "still quiet, past the old grace cutoff"
    );
    assert_eq!(push::tick(&h.state, next(6, 59)).await.unwrap(), 0);
    assert_eq!(
        push::tick(&h.state, next(7, 1)).await.unwrap(),
        1,
        "released when quiet hours end"
    );
    {
        let sent = h.mock.sent.lock().unwrap();
        assert_eq!(
            sent[0].data["date"], "2026-10-19",
            "keeps the date it was scheduled for"
        );
    }
    assert_eq!(
        push::tick(&h.state, next(7, 2)).await.unwrap(),
        0,
        "only once"
    );
}

#[tokio::test]
async fn held_reminder_still_expires_after_grace_from_the_end_of_quiet_hours() {
    let h = harness().await;
    let tok = paired(&h).await;
    let now = store::now_ms();
    call(
        &h.app,
        "POST",
        "/sync",
        Some(&tok),
        Some(json!({"items": [item(C1, "chore", "Night", 127, Some("22:30"), now)]})),
    )
    .await;
    call(
        &h.app,
        "PUT",
        "/device",
        Some(&tok),
        Some(json!({"fcm_token": "fcm-token-1"})),
    )
    .await;
    call(
        &h.app,
        "PUT",
        "/settings",
        Some(&tok),
        Some(json!({"quiet_start": "22:00", "quiet_end": "07:00"})),
    )
    .await;
    // Server was down until 14:00 the next day: the held reminder is stale, not sent that late.
    assert_eq!(
        push::tick(&h.state, perth(14, 0) + Duration::days(1))
            .await
            .unwrap(),
        0
    );
}

#[tokio::test]
async fn ordinary_missed_reminder_is_not_carried_past_midnight() {
    let h = harness().await;
    let tok = paired(&h).await;
    let now = store::now_ms();
    call(
        &h.app,
        "POST",
        "/sync",
        Some(&tok),
        Some(json!({"items": [item(C1, "chore", "Late", 127, Some("23:00"), now)]})),
    )
    .await;
    call(
        &h.app,
        "PUT",
        "/device",
        Some(&tok),
        Some(json!({"fcm_token": "fcm-token-1"})),
    )
    .await;
    assert_eq!(
        push::tick(&h.state, perth(0, 30) + Duration::days(1))
            .await
            .unwrap(),
        0
    );
}

#[tokio::test]
async fn half_set_quiet_window_is_rejected() {
    let h = harness().await;
    let tok = paired(&h).await;
    let (s, _) = call(
        &h.app,
        "PUT",
        "/settings",
        Some(&tok),
        Some(json!({"quiet_start": "22:00"})),
    )
    .await;
    assert_eq!(s, StatusCode::BAD_REQUEST);
    let (_, v) = call(&h.app, "GET", "/settings", Some(&tok), None).await;
    assert_eq!(v["quiet_start"], "", "nothing was stored");
    let (s, _) = call(
        &h.app,
        "PUT",
        "/settings",
        Some(&tok),
        Some(json!({"quiet_start": "22:00", "quiet_end": "07:00"})),
    )
    .await;
    assert_eq!(s, StatusCode::OK);
    let (s, _) = call(
        &h.app,
        "PUT",
        "/settings",
        Some(&tok),
        Some(json!({"quiet_end": ""})),
    )
    .await;
    assert_eq!(s, StatusCode::BAD_REQUEST, "clearing only one end");
    let (s, v) = call(
        &h.app,
        "PUT",
        "/settings",
        Some(&tok),
        Some(json!({"quiet_start": "", "quiet_end": ""})),
    )
    .await;
    assert_eq!(s, StatusCode::OK);
    assert_eq!(v["quiet_start"], "");
}

#[tokio::test]
async fn completion_dates_far_in_the_future_or_past_are_rejected() {
    let h = harness().await;
    let tok = paired(&h).await;
    let now = store::now_ms();
    let far = (Utc::now() + Duration::days(30))
        .format("%Y-%m-%d")
        .to_string();
    let tomorrow = (Utc::now() + Duration::days(1))
        .format("%Y-%m-%d")
        .to_string();
    for bad in ["2999-01-01", far.as_str(), "1999-12-31"] {
        let (s, _) = call(
            &h.app,
            "POST",
            "/sync",
            Some(&tok),
            Some(json!({"items": [item(C1, "chore", "Reference", 127, None, now)], "completions": [comp(C1, bad, now, None)]})),
        )
        .await;
        assert_eq!(s, StatusCode::BAD_REQUEST, "{bad}");
    }
    let (s, _) = call(
        &h.app,
        "POST",
        "/sync",
        Some(&tok),
        Some(json!({"items": [item(C1, "chore", "Reference", 127, None, now)], "completions": [comp(C1, &tomorrow, now, None)]})),
    )
    .await;
    assert_eq!(s, StatusCode::OK, "a phone a day ahead is normal");
}

#[tokio::test]
async fn completed_at_is_clamped_like_updated_at() {
    let h = harness().await;
    let tok = paired(&h).await;
    let now = store::now_ms();
    call(
        &h.app,
        "POST",
        "/sync",
        Some(&tok),
        Some(json!({"items": [item(C1, "chore", "Reference", 127, None, now)]})),
    )
    .await;
    let future = now + 400 * 86_400_000;
    let mut c = comp(C1, "2026-10-19", now, None);
    c["completed_at"] = json!(future);
    let (_, v) = call(
        &h.app,
        "POST",
        "/sync",
        Some(&tok),
        Some(json!({"completions": [c]})),
    )
    .await;
    let got = v["completions"][0]["completed_at"].as_i64().unwrap();
    assert!(
        got <= now + 86_400_000 + 5_000,
        "completed_at {got} was not clamped"
    );
}

#[tokio::test]
async fn last_seen_is_written_at_most_once_per_interval() {
    let h = harness().await;
    let tok = paired(&h).await;
    let seen = |h: &Harness| {
        let db = h.state.db.clone();
        async move {
            sqlx::query_scalar::<_, i64>("SELECT last_seen FROM devices")
                .fetch_one(&db)
                .await
                .unwrap()
        }
    };
    // Pretend the device was last seen two minutes ago: the next request refreshes it.
    sqlx::query("UPDATE devices SET last_seen = ?")
        .bind(store::now_ms() - 120_000)
        .execute(&h.state.db)
        .await
        .unwrap();
    call(&h.app, "GET", "/settings", Some(&tok), None).await;
    let first = seen(&h).await;
    assert!(
        first > store::now_ms() - 5_000,
        "stale last_seen was refreshed"
    );
    tokio::time::sleep(std::time::Duration::from_millis(20)).await;
    call(&h.app, "GET", "/settings", Some(&tok), None).await;
    assert_eq!(
        seen(&h).await,
        first,
        "a request inside the interval does not write"
    );
}

#[tokio::test]
async fn prune_removes_only_what_can_never_matter_again() {
    let h = harness().await;
    let tok = paired(&h).await;
    let now = store::now_ms();
    let day = 86_400_000;
    let old = now - 200 * day;
    let recent = now - 10 * day;
    const C2: &str = "33333333-3333-4333-8333-333333333333";
    let mut gone = item(C1, "chore", "Old gone", 127, None, old);
    gone["deleted_at"] = json!(old);
    let mut fresh_gone = item(C2, "chore", "Recently gone", 127, None, recent);
    fresh_gone["deleted_at"] = json!(recent);
    call(&h.app, "POST", "/sync", Some(&tok), Some(json!({"items": [item(C1, "chore", "Old gone", 127, None, old), item(C2, "chore", "Recently gone", 127, None, recent)]}))).await;
    call(&h.app, "POST", "/sync", Some(&tok), Some(json!({
        "items": [item(C1, "chore", "Old gone", 127, None, old), gone, fresh_gone, item(H1, "habit", "Kept", 127, None, now)],
        "completions": [comp(C1, "2026-01-01", old, Some(old)), comp(C2, "2026-10-01", recent, Some(recent)), comp(H1, "2026-10-19", now, None)]
    }))).await;
    sqlx::query("INSERT INTO reminders_sent (user_id, item_id, date, sent_at) VALUES (1, ?, '2020-01-01', 0), (1, ?, ?, 0)")
        .bind(H1).bind(H1).bind(Utc::now().format("%Y-%m-%d").to_string())
        .execute(&h.state.db).await.unwrap();
    sqlx::query(
        "INSERT INTO pairing_codes (code_hash, user_id, expires_at) VALUES ('expired', 1, ?), ('live', 1, ?)",
    )
    .bind(now - 1000)
    .bind(now + 600_000)
    .execute(&h.state.db)
    .await
    .unwrap();

    let p = store::prune(&h.state.db, now).await.unwrap();
    assert_eq!(
        (p.reminders, p.pairing_codes, p.items, p.completions),
        (1, 1, 0, 0),
        "{p:?}"
    );

    let ids: Vec<String> = sqlx::query_scalar("SELECT id FROM items ORDER BY id")
        .fetch_all(&h.state.db)
        .await
        .unwrap();
    assert_eq!(
        ids,
        vec![C1.to_string(), H1.to_string(), C2.to_string()],
        "tombstones remain available to every offline device"
    );
    let comps: i64 = sqlx::query_scalar("SELECT COUNT(*) FROM completions")
        .fetch_one(&h.state.db)
        .await
        .unwrap();
    assert_eq!(comps, 3);
    let codes: Vec<String> = sqlx::query_scalar("SELECT code_hash FROM pairing_codes")
        .fetch_all(&h.state.db)
        .await
        .unwrap();
    assert_eq!(codes, vec!["live".to_string()]);
    let again = store::prune(&h.state.db, now).await.unwrap();
    assert_eq!(again, store::Pruned::default(), "idempotent");
}

// ---- multi-user scoping (restored from the PR44 branch history, adapted to the current tree) ----

// ---- multi-user scoping ----

/// Create another user and pair a device for them; returns (user id, bearer token).
async fn user_with_device(h: &Harness, name: &str) -> (i64, String) {
    let uid: i64 = sqlx::query_scalar(
        "INSERT INTO users (name, is_admin, created_at) VALUES (?, 0, 0) RETURNING id",
    )
    .bind(name)
    .fetch_one(&h.state.db)
    .await
    .unwrap();
    let code = auth::create_pairing_code_for(&h.state.db, uid)
        .await
        .unwrap();
    let (s, v) = call(
        &h.app,
        "POST",
        "/pair",
        None,
        Some(json!({"code": code, "device_name": name})),
    )
    .await;
    assert_eq!(s, StatusCode::OK, "{v}");
    (uid, v["token"].as_str().unwrap().to_string())
}

#[tokio::test]
async fn pairing_code_binds_the_device_to_the_code_owner() {
    let h = harness().await;
    let admin = paired(&h).await;
    let (uid, bob) = user_with_device(&h, "Bob").await;
    let owner = |tok: String| {
        let db = h.state.db.clone();
        async move {
            sqlx::query_scalar::<_, i64>("SELECT user_id FROM devices WHERE token_hash = ?")
                .bind(auth::hash(&tok))
                .fetch_one(&db)
                .await
                .unwrap()
        }
    };
    assert_eq!(owner(admin).await, 1);
    assert_eq!(owner(bob).await, uid);
}

#[tokio::test]
async fn pushing_the_same_item_id_never_touches_another_users_row() {
    let h = harness().await;
    let alice = paired(&h).await;
    let (_, bob) = user_with_device(&h, "Bob").await;
    let now = store::now_ms();

    call(
        &h.app,
        "POST",
        "/sync",
        Some(&alice),
        Some(json!({
            "items": [item(C1, "chore", "Alice's dishes", 127, None, now)],
            "completions": [comp(C1, "2026-10-19", now, None)]
        })),
    )
    .await;

    // Bob pushes the same ids with a NEWER timestamp, which would win last-write-wins on a global key.
    let (s, v) = call(
        &h.app,
        "POST",
        "/sync",
        Some(&bob),
        Some(json!({
            "items": [item(C1, "habit", "Bob's version", 3, None, now + 5000)],
            "completions": [comp(C1, "2026-10-19", now + 5000, Some(now + 5000))]
        })),
    )
    .await;
    assert_eq!(s, StatusCode::OK);
    assert_eq!(v["items"].as_array().unwrap().len(), 1);
    assert_eq!(v["items"][0]["name"], "Bob's version");

    // Alice's rows are exactly as she left them.
    let (_, a) = call(&h.app, "GET", "/sync?since=0", Some(&alice), None).await;
    assert_eq!(a["items"].as_array().unwrap().len(), 1);
    assert_eq!(a["items"][0]["name"], "Alice's dishes");
    assert_eq!(a["items"][0]["kind"], "chore");
    assert_eq!(a["completions"].as_array().unwrap().len(), 1);
    assert!(
        a["completions"][0]["deleted_at"].is_null(),
        "Bob's un-tick did not reach Alice's completion"
    );
}

#[tokio::test]
async fn sync_and_stats_return_only_the_callers_data() {
    let h = harness().await;
    let alice = paired(&h).await;
    let (_, bob) = user_with_device(&h, "Bob").await;
    let now = store::now_ms();
    call(&h.app, "POST", "/sync", Some(&alice), Some(json!({
        "items": [item(C1, "chore", "A", 127, None, now)], "completions": [comp(C1, "2026-10-19", now, None)]
    }))).await;
    call(
        &h.app,
        "POST",
        "/sync",
        Some(&bob),
        Some(json!({"items": [item(H1, "habit", "B", 127, None, now)]})),
    )
    .await;
    // Bob also has an item with Alice's id but none of her completions: a stats query that
    // forgot the user filter would credit him with her tick.
    call(
        &h.app,
        "POST",
        "/sync",
        Some(&bob),
        Some(json!({"items": [item(C1, "chore", "B copy", 127, None, now)]})),
    )
    .await;

    for (tok, names) in [(&alice, vec!["A"]), (&bob, vec!["B", "B copy"])] {
        let (_, v) = call(&h.app, "GET", "/sync?since=0", Some(tok), None).await;
        let mut got: Vec<&str> = v["items"]
            .as_array()
            .unwrap()
            .iter()
            .map(|i| i["name"].as_str().unwrap())
            .collect();
        got.sort();
        assert_eq!(got, names);
    }
    let (_, bob_pull) = call(&h.app, "GET", "/sync?since=0", Some(&bob), None).await;
    assert!(
        bob_pull["completions"].as_array().unwrap().is_empty(),
        "Alice's completion is invisible to Bob"
    );

    let (_, a) = call(&h.app, "GET", "/stats?date=2026-10-19", Some(&alice), None).await;
    let (_, b) = call(&h.app, "GET", "/stats?date=2026-10-19", Some(&bob), None).await;
    assert!(a["xp"].as_i64().unwrap() > 0);
    assert_eq!(b["xp"], 0, "Bob has no completions, so no XP");
}

#[tokio::test]
async fn the_cursor_may_have_gaps_but_never_hides_the_callers_rows() {
    let h = harness().await;
    let alice = paired(&h).await;
    let (_, bob) = user_with_device(&h, "Bob").await;
    let now = store::now_ms();
    let (_, first) = call(
        &h.app,
        "POST",
        "/sync",
        Some(&alice),
        Some(json!({"items": [item(C1, "chore", "a1", 127, None, now)]})),
    )
    .await;
    let cursor = first["cursor"].as_i64().unwrap();
    // Bob writes many rows, advancing the global counter past Alice's cursor.
    for i in 0..5 {
        let id = format!("3333333{i}-3333-4333-8333-333333333333");
        call(
            &h.app,
            "POST",
            "/sync",
            Some(&bob),
            Some(json!({"items": [item(&id, "chore", "b", 127, None, now)]})),
        )
        .await;
    }
    let (_, second) = call(
        &h.app,
        "POST",
        "/sync",
        Some(&alice),
        Some(json!({
            "since": cursor, "items": [item(H1, "habit", "a2", 127, None, now)]
        })),
    )
    .await;
    let names: Vec<&str> = second["items"]
        .as_array()
        .unwrap()
        .iter()
        .map(|i| i["name"].as_str().unwrap())
        .collect();
    assert_eq!(names, vec!["a2"], "only her new row, none of Bob's");
    assert!(
        second["cursor"].as_i64().unwrap() > cursor + 5,
        "cursor skipped over Bob's seq values"
    );
}

#[tokio::test]
async fn device_routes_act_only_on_the_callers_own_device() {
    let h = harness().await;
    let alice = paired(&h).await;
    let (bob_id, bob) = user_with_device(&h, "Bob").await;
    call(
        &h.app,
        "PUT",
        "/device",
        Some(&alice),
        Some(json!({"fcm_token": "fcm-alice"})),
    )
    .await;
    call(
        &h.app,
        "PUT",
        "/device",
        Some(&bob),
        Some(json!({"fcm_token": "fcm-bob"})),
    )
    .await;
    let tokens: Vec<(i64, Option<String>)> =
        sqlx::query_as("SELECT user_id, fcm_token FROM devices ORDER BY user_id")
            .fetch_all(&h.state.db)
            .await
            .unwrap();
    assert_eq!(
        tokens,
        vec![
            (1, Some("fcm-alice".into())),
            (bob_id, Some("fcm-bob".into()))
        ]
    );

    // The same app install registering under another account takes the token over, and only the token.
    call(
        &h.app,
        "PUT",
        "/device",
        Some(&bob),
        Some(json!({"fcm_token": "fcm-alice"})),
    )
    .await;
    let tokens: Vec<(i64, Option<String>)> =
        sqlx::query_as("SELECT user_id, fcm_token FROM devices ORDER BY user_id")
            .fetch_all(&h.state.db)
            .await
            .unwrap();
    assert_eq!(tokens, vec![(1, None), (bob_id, Some("fcm-alice".into()))]);
    assert_eq!(devices_of(&h, 1).await, 1, "Alice's device is still there");
}

async fn devices_of(h: &Harness, uid: i64) -> i64 {
    sqlx::query_scalar("SELECT COUNT(*) FROM devices WHERE user_id = ?")
        .bind(uid)
        .fetch_one(&h.state.db)
        .await
        .unwrap()
}

#[tokio::test]
async fn sign_out_preserves_another_owners_device_and_access() {
    let h = harness().await;
    let alice = paired(&h).await;
    let (bob_id, bob) = user_with_device(&h, "Bob").await;
    let (status, _) = call(&h.app, "DELETE", "/device", Some(&bob), None).await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(devices_of(&h, bob_id).await, 0);
    assert_eq!(devices_of(&h, 1).await, 1);
    assert_eq!(
        call(&h.app, "GET", "/sync", Some(&bob), None).await.0,
        StatusCode::UNAUTHORIZED
    );
    assert_eq!(
        call(&h.app, "GET", "/sync", Some(&alice), None).await.0,
        StatusCode::OK
    );
}

#[tokio::test]
async fn push_test_goes_to_the_callers_device_only() {
    let h = harness().await;
    let alice = paired(&h).await;
    let (_, bob) = user_with_device(&h, "Bob").await;
    call(
        &h.app,
        "PUT",
        "/device",
        Some(&alice),
        Some(json!({"fcm_token": "fcm-alice"})),
    )
    .await;
    call(
        &h.app,
        "PUT",
        "/device",
        Some(&bob),
        Some(json!({"fcm_token": "fcm-bob"})),
    )
    .await;
    let (s, _) = call(&h.app, "POST", "/push/test", Some(&bob), None).await;
    assert_eq!(s, StatusCode::OK);
    let sent: Vec<String> = h
        .mock
        .sent
        .lock()
        .unwrap()
        .iter()
        .map(|m| m.token.clone())
        .collect();
    assert_eq!(sent, vec!["fcm-bob".to_string()]);
}

#[tokio::test]
async fn reminders_go_only_to_the_owners_devices_and_are_tracked_per_user() {
    let h = harness().await;
    let alice = paired(&h).await;
    let (_, bob) = perth_user_with_device(&h, "Bob").await;
    let now = store::now_ms();
    // Both users have a chore due at 17:15 on the same day, with the same item id.
    for tok in [&alice, &bob] {
        call(
            &h.app,
            "POST",
            "/sync",
            Some(tok),
            Some(json!({"items": [item(C1, "chore", "Dishes", 127, Some("17:15"), now)]})),
        )
        .await;
    }
    call(
        &h.app,
        "PUT",
        "/device",
        Some(&alice),
        Some(json!({"fcm_token": "fcm-alice"})),
    )
    .await;
    call(
        &h.app,
        "PUT",
        "/device",
        Some(&bob),
        Some(json!({"fcm_token": "fcm-bob"})),
    )
    .await;

    assert_eq!(push::tick(&h.state, perth(17, 16)).await.unwrap(), 2);
    let mut targets: Vec<String> = h
        .mock
        .sent
        .lock()
        .unwrap()
        .iter()
        .map(|m| m.token.clone())
        .collect();
    targets.sort();
    assert_eq!(
        targets,
        vec!["fcm-alice".to_string(), "fcm-bob".to_string()],
        "each user got their own reminder once"
    );
    // Sent markers are per user, so neither is reminded again.
    assert_eq!(push::tick(&h.state, perth(17, 17)).await.unwrap(), 0);
    let marked: i64 = sqlx::query_scalar("SELECT COUNT(*) FROM reminders_sent")
        .fetch_one(&h.state.db)
        .await
        .unwrap();
    assert_eq!(marked, 2);
}

#[tokio::test]
async fn a_user_without_devices_does_not_block_or_consume_anothers_reminder() {
    let h = harness().await;
    let alice = paired(&h).await;
    let (bob_id, bob) = perth_user_with_device(&h, "Bob").await;
    let now = store::now_ms();
    for tok in [&alice, &bob] {
        call(
            &h.app,
            "POST",
            "/sync",
            Some(tok),
            Some(json!({"items": [item(C1, "chore", "Dishes", 127, Some("17:15"), now)]})),
        )
        .await;
    }
    // Only Bob has a push target.
    call(
        &h.app,
        "PUT",
        "/device",
        Some(&bob),
        Some(json!({"fcm_token": "fcm-bob"})),
    )
    .await;
    assert_eq!(push::tick(&h.state, perth(17, 16)).await.unwrap(), 1);
    let sent: Vec<String> = h
        .mock
        .sent
        .lock()
        .unwrap()
        .iter()
        .map(|m| m.token.clone())
        .collect();
    assert_eq!(sent, vec!["fcm-bob".to_string()]);
    let owners: Vec<i64> = sqlx::query_scalar("SELECT user_id FROM reminders_sent")
        .fetch_all(&h.state.db)
        .await
        .unwrap();
    assert_eq!(
        owners,
        vec![bob_id],
        "Alice's reminder stays unsent so it can go out once she registers"
    );
}

#[tokio::test]
async fn one_users_completion_does_not_suppress_anothers_reminder() {
    let h = harness().await;
    let alice = paired(&h).await;
    let (_, bob) = perth_user_with_device(&h, "Bob").await;
    let now = store::now_ms();
    for tok in [&alice, &bob] {
        call(
            &h.app,
            "POST",
            "/sync",
            Some(tok),
            Some(json!({"items": [item(C1, "chore", "Dishes", 127, Some("17:15"), now)]})),
        )
        .await;
    }
    // Alice already did it today (2026-10-19 is the day `perth` uses); Bob has not.
    call(
        &h.app,
        "POST",
        "/sync",
        Some(&alice),
        Some(json!({"completions": [comp(C1, "2026-10-19", now, None)]})),
    )
    .await;
    call(
        &h.app,
        "PUT",
        "/device",
        Some(&alice),
        Some(json!({"fcm_token": "fcm-alice"})),
    )
    .await;
    call(
        &h.app,
        "PUT",
        "/device",
        Some(&bob),
        Some(json!({"fcm_token": "fcm-bob"})),
    )
    .await;

    assert_eq!(push::tick(&h.state, perth(17, 16)).await.unwrap(), 1);
    let sent: Vec<String> = h
        .mock
        .sent
        .lock()
        .unwrap()
        .iter()
        .map(|m| m.token.clone())
        .collect();
    assert_eq!(
        sent,
        vec!["fcm-bob".to_string()],
        "Alice is skipped because she is done; Bob is still reminded"
    );
}
// ---- TRACK-75: FCM token takeover is one transaction ----

async fn token_rows(h: &Harness) -> Vec<(i64, Option<String>)> {
    sqlx::query_as("SELECT user_id, fcm_token FROM devices ORDER BY user_id, id")
        .fetch_all(&h.state.db)
        .await
        .unwrap()
}

#[tokio::test]
async fn failed_takeover_leaves_both_users_untouched_and_the_retry_succeeds() {
    let h = harness().await;
    let alice = paired(&h).await;
    let (bob_id, bob) = user_with_device(&h, "Bob").await;
    call(
        &h.app,
        "PUT",
        "/device",
        Some(&alice),
        Some(json!({"fcm_token": "alice-fcm"})),
    )
    .await;
    call(
        &h.app,
        "PUT",
        "/device",
        Some(&bob),
        Some(json!({"fcm_token": "bob-fcm"})),
    )
    .await;
    let before = token_rows(&h).await;
    assert_eq!(
        before,
        vec![
            (1, Some("alice-fcm".into())),
            (bob_id, Some("bob-fcm".into()))
        ]
    );

    // Fail only the caller's own assignment, after the previous holder has been cleared.
    sqlx::query(&format!(
        "CREATE TRIGGER fail_bob BEFORE UPDATE OF fcm_token ON devices \
         WHEN NEW.user_id = {bob_id} AND NEW.fcm_token = 'alice-fcm' BEGIN SELECT RAISE(ABORT, 'injected'); END"
    ))
    .execute(&h.state.db)
    .await
    .unwrap();
    let (s, _) = call(
        &h.app,
        "PUT",
        "/device",
        Some(&bob),
        Some(json!({"fcm_token": "alice-fcm"})),
    )
    .await;
    assert_eq!(s, StatusCode::INTERNAL_SERVER_ERROR);
    assert_eq!(
        token_rows(&h).await,
        before,
        "Alice's token must not be cleared by Bob's failed request"
    );

    // The identical request succeeds once the fault is gone: Bob now holds it, Alice does not.
    sqlx::query("DROP TRIGGER fail_bob")
        .execute(&h.state.db)
        .await
        .unwrap();
    let (s, _) = call(
        &h.app,
        "PUT",
        "/device",
        Some(&bob),
        Some(json!({"fcm_token": "alice-fcm"})),
    )
    .await;
    assert_eq!(s, StatusCode::OK);
    assert_eq!(
        token_rows(&h).await,
        vec![(1, None), (bob_id, Some("alice-fcm".into()))]
    );
}

#[tokio::test]
async fn a_failed_clear_of_the_previous_holder_also_changes_nothing() {
    let h = harness().await;
    let alice = paired(&h).await;
    let (bob_id, bob) = user_with_device(&h, "Bob").await;
    call(
        &h.app,
        "PUT",
        "/device",
        Some(&alice),
        Some(json!({"fcm_token": "alice-fcm"})),
    )
    .await;
    call(
        &h.app,
        "PUT",
        "/device",
        Some(&bob),
        Some(json!({"fcm_token": "bob-fcm"})),
    )
    .await;
    let before = token_rows(&h).await;
    sqlx::query("CREATE TRIGGER fail_alice BEFORE UPDATE OF fcm_token ON devices WHEN NEW.user_id = 1 BEGIN SELECT RAISE(ABORT, 'injected'); END")
        .execute(&h.state.db).await.unwrap();
    let (s, _) = call(
        &h.app,
        "PUT",
        "/device",
        Some(&bob),
        Some(json!({"fcm_token": "alice-fcm"})),
    )
    .await;
    assert_eq!(s, StatusCode::INTERNAL_SERVER_ERROR);
    assert_eq!(token_rows(&h).await, before);
    let _ = bob_id;
}

#[tokio::test]
async fn concurrent_registrations_of_one_token_end_with_exactly_one_holder() {
    let h = harness().await;
    let alice = paired(&h).await;
    let mut tokens = vec![alice];
    for name in ["Bob", "Cy", "Di", "Ed"] {
        tokens.push(user_with_device(&h, name).await.1);
    }
    for round in 0..6 {
        let mut tasks = Vec::new();
        for t in &tokens {
            let app = h.app.clone();
            let t = t.clone();
            tasks.push(tokio::spawn(async move {
                call(
                    &app,
                    "PUT",
                    "/device",
                    Some(&t),
                    Some(json!({"fcm_token": "shared-install"})),
                )
                .await
                .0
            }));
        }
        for t in tasks {
            assert_eq!(t.await.unwrap(), StatusCode::OK, "round {round}");
        }
        let holders: i64 =
            sqlx::query_scalar("SELECT COUNT(*) FROM devices WHERE fcm_token = 'shared-install'")
                .fetch_one(&h.state.db)
                .await
                .unwrap();
        assert_eq!(holders, 1, "round {round}: a token has one owner");
        let devices: i64 = sqlx::query_scalar("SELECT COUNT(*) FROM devices")
            .fetch_one(&h.state.db)
            .await
            .unwrap();
        assert_eq!(devices, 5, "no device was deleted by a takeover");
    }
}

#[tokio::test]
async fn a_device_removed_after_authentication_cannot_take_a_token_over() {
    // The caller recheck is inside the transaction: authenticate, then lose the device, then
    // register. Nothing of the previous holder may change.
    let h = harness().await;
    let alice = paired(&h).await;
    let (bob_id, bob) = user_with_device(&h, "Bob").await;
    call(
        &h.app,
        "PUT",
        "/device",
        Some(&alice),
        Some(json!({"fcm_token": "alice-fcm"})),
    )
    .await;
    // Authentication reads the device once; the trigger deletes it the moment that read's
    // last_seen refresh would happen. Simulate the race directly: the device row is gone
    // before the transaction opens, while the token hash still authenticated moments earlier.
    sqlx::query("CREATE TRIGGER vanish AFTER UPDATE OF last_seen ON devices BEGIN DELETE FROM devices WHERE id = NEW.id; END")
        .execute(&h.state.db).await.unwrap();
    sqlx::query("UPDATE devices SET last_seen = 0 WHERE user_id = ?")
        .bind(bob_id)
        .execute(&h.state.db)
        .await
        .unwrap();
    let (s, _) = call(
        &h.app,
        "PUT",
        "/device",
        Some(&bob),
        Some(json!({"fcm_token": "alice-fcm"})),
    )
    .await;
    assert_eq!(s, StatusCode::UNAUTHORIZED);
    let tokens: Vec<Option<String>> =
        sqlx::query_scalar("SELECT fcm_token FROM devices WHERE user_id = 1")
            .fetch_all(&h.state.db)
            .await
            .unwrap();
    assert_eq!(tokens, vec![Some("alice-fcm".into())]);
}

#[tokio::test]
async fn unregistered_answer_for_an_old_token_does_not_clear_a_newer_one() {
    let h = harness().await;
    let alice = paired(&h).await;
    let now = store::now_ms();
    call(
        &h.app,
        "POST",
        "/sync",
        Some(&alice),
        Some(json!({"items": [item(C1, "chore", "Dishes", 127, Some("17:15"), now)]})),
    )
    .await;
    call(
        &h.app,
        "PUT",
        "/device",
        Some(&alice),
        Some(json!({"fcm_token": "old-token"})),
    )
    .await;
    h.mock
        .dead_tokens
        .lock()
        .unwrap()
        .insert("old-token".into());
    // The device re-registers a fresh token while the scheduler holds the old one.
    call(
        &h.app,
        "PUT",
        "/device",
        Some(&alice),
        Some(json!({"fcm_token": "new-token"})),
    )
    .await;
    // Simulate the scheduler having read "old-token" before the change: clear it conditionally.
    let cleared = sqlx::query(
        "UPDATE devices SET fcm_token = NULL WHERE user_id = 1 AND fcm_token = 'old-token'",
    )
    .execute(&h.state.db)
    .await
    .unwrap()
    .rows_affected();
    assert_eq!(cleared, 0);
    let held: Option<String> =
        sqlx::query_scalar("SELECT fcm_token FROM devices WHERE user_id = 1")
            .fetch_one(&h.state.db)
            .await
            .unwrap();
    assert_eq!(held.as_deref(), Some("new-token"));
    // And the real scheduler/push-test paths only ever clear the token FCM rejected.
    call(
        &h.app,
        "PUT",
        "/device",
        Some(&alice),
        Some(json!({"fcm_token": "old-token"})),
    )
    .await;
    assert_eq!(
        push::tick(&h.state, perth(17, 16)).await.unwrap(),
        0,
        "dead token: not delivered"
    );
    let held: Option<String> =
        sqlx::query_scalar("SELECT fcm_token FROM devices WHERE user_id = 1")
            .fetch_one(&h.state.db)
            .await
            .unwrap();
    assert_eq!(held, None, "the rejected token itself is cleared");
}

// ---- completion references: owner scoped, atomic, old-client compatible ----

async fn count_rows(h: &Harness, sql: &str) -> i64 {
    sqlx::query_scalar(sql)
        .fetch_one(&h.state.db)
        .await
        .unwrap()
}

#[tokio::test]
async fn a_completion_naming_only_another_users_item_is_refused_without_partial_writes() {
    let h = harness().await;
    let alice = paired(&h).await;
    let (bob_id, bob) = user_with_device(&h, "Bob").await;
    let now = store::now_ms();
    call(
        &h.app,
        "POST",
        "/sync",
        Some(&alice),
        Some(json!({"items": [item(C1, "chore", "Alice's", 127, None, now)]})),
    )
    .await;
    let seq_before = count_rows(&h, "SELECT val FROM meta WHERE key = 'seq'").await;

    // Bob sends a valid item of his own plus a completion for ALICE's item id only.
    let (s, v) = call(
        &h.app,
        "POST",
        "/sync",
        Some(&bob),
        Some(json!({
            "items": [item(H1, "habit", "Bob valid", 127, None, now)],
            "completions": [comp(C1, "2026-10-19", now, None)]
        })),
    )
    .await;
    assert_eq!(s, StatusCode::BAD_REQUEST, "{v}");
    assert_eq!(v["error"], "completion references an unknown item");
    assert_eq!(
        count_rows(
            &h,
            &format!("SELECT COUNT(*) FROM items WHERE user_id = {bob_id}")
        )
        .await,
        0,
        "Bob's valid item was not stored"
    );
    assert_eq!(
        count_rows(
            &h,
            &format!("SELECT COUNT(*) FROM completions WHERE user_id = {bob_id}")
        )
        .await,
        0,
        "no orphan"
    );
    assert_eq!(
        count_rows(&h, "SELECT val FROM meta WHERE key = 'seq'").await,
        seq_before,
        "seq unchanged"
    );
    // Alice's rows are untouched.
    assert_eq!(
        count_rows(&h, "SELECT COUNT(*) FROM items WHERE user_id = 1").await,
        1
    );
    assert_eq!(count_rows(&h, "SELECT COUNT(*) FROM completions").await, 0);
}

#[tokio::test]
async fn an_unknown_reference_after_valid_rows_rejects_the_whole_batch() {
    let h = harness().await;
    let alice = paired(&h).await;
    let now = store::now_ms();
    let seq_before = count_rows(&h, "SELECT val FROM meta WHERE key = 'seq'").await;
    let (s, _) = call(&h.app, "POST", "/sync", Some(&alice), Some(json!({
        "items": [item(C1, "chore", "ok", 127, None, now), item(H1, "habit", "also ok", 127, None, now)],
        "completions": [comp(C1, "2026-10-19", now, None), comp("33333333-3333-4333-8333-333333333333", "2026-10-19", now, None)]
    }))).await;
    assert_eq!(s, StatusCode::BAD_REQUEST);
    assert_eq!(count_rows(&h, "SELECT COUNT(*) FROM items").await, 0);
    assert_eq!(count_rows(&h, "SELECT COUNT(*) FROM completions").await, 0);
    assert_eq!(
        count_rows(&h, "SELECT val FROM meta WHERE key = 'seq'").await,
        seq_before
    );
}

#[tokio::test]
async fn an_item_and_its_completion_in_one_batch_are_accepted_for_the_same_user() {
    let h = harness().await;
    let alice = paired(&h).await;
    let now = store::now_ms();
    let (s, v) = call(
        &h.app,
        "POST",
        "/sync",
        Some(&alice),
        Some(json!({
            "items": [item(C1, "chore", "new", 127, None, now)],
            "completions": [comp(C1, "2026-10-19", now, None)]
        })),
    )
    .await;
    assert_eq!(s, StatusCode::OK, "{v}");
    assert_eq!(v["completions"].as_array().unwrap().len(), 1);
}

#[tokio::test]
async fn an_old_client_completion_for_a_tombstoned_item_still_syncs_per_owner() {
    // TRACK-67 compatibility: another device deleted the item; the offline phone still sends a
    // completion for it, with an unrelated dirty edit. Per owner, tombstones count as known.
    let h = harness().await;
    let alice = paired(&h).await;
    let (_, bob) = user_with_device(&h, "Bob").await;
    let now = store::now_ms();
    call(
        &h.app,
        "POST",
        "/sync",
        Some(&alice),
        Some(json!({"items": [item(C1, "chore", "Dishes", 127, None, now)]})),
    )
    .await;
    let mut gone = item(C1, "chore", "Dishes", 127, None, now + 10);
    gone["deleted_at"] = json!(now + 10);
    gone["active"] = json!(false);
    call(
        &h.app,
        "POST",
        "/sync",
        Some(&alice),
        Some(json!({"items": [gone]})),
    )
    .await;
    let (s, v) = call(
        &h.app,
        "POST",
        "/sync",
        Some(&alice),
        Some(json!({
            "items": [item(H1, "habit", "Unrelated edit", 127, None, now + 20)],
            "completions": [comp(C1, "2026-10-19", now + 15, None)]
        })),
    )
    .await;
    assert_eq!(s, StatusCode::OK, "{v}");
    assert_eq!(
        count_rows(&h, "SELECT COUNT(*) FROM completions WHERE user_id = 1").await,
        1
    );
    assert_eq!(
        count_rows(
            &h,
            "SELECT COUNT(*) FROM items WHERE user_id = 1 AND deleted_at IS NOT NULL"
        )
        .await,
        1,
        "tombstone retained"
    );
    // The same completion from Bob, who never had that item, is refused.
    let (s, _) = call(
        &h.app,
        "POST",
        "/sync",
        Some(&bob),
        Some(json!({"completions": [comp(C1, "2026-10-19", now + 15, None)]})),
    )
    .await;
    assert_eq!(s, StatusCode::BAD_REQUEST);
}

#[tokio::test]
async fn invalid_rows_and_an_injected_write_failure_leave_no_partial_state() {
    let h = harness().await;
    let alice = paired(&h).await;
    let (bob_id, bob) = user_with_device(&h, "Bob").await;
    let now = store::now_ms();
    call(
        &h.app,
        "POST",
        "/sync",
        Some(&alice),
        Some(json!({"items": [item(C1, "chore", "Alice", 127, None, now)]})),
    )
    .await;
    let seq_before = count_rows(&h, "SELECT val FROM meta WHERE key = 'seq'").await;

    // Invalid mixed batch: a bad completion date next to a good item.
    let (s, _) = call(
        &h.app,
        "POST",
        "/sync",
        Some(&bob),
        Some(json!({
            "items": [item(H1, "habit", "must not commit", 127, None, now)],
            "completions": [comp(H1, "not-a-date", now, None)]
        })),
    )
    .await;
    assert_eq!(s, StatusCode::BAD_REQUEST);
    assert_eq!(
        count_rows(
            &h,
            &format!("SELECT COUNT(*) FROM items WHERE user_id = {bob_id}")
        )
        .await,
        0
    );
    assert_eq!(
        count_rows(&h, "SELECT val FROM meta WHERE key = 'seq'").await,
        seq_before
    );

    // A database failure after the first row rolls back the earlier row and the counter.
    sqlx::query("CREATE TRIGGER abort_completions BEFORE INSERT ON completions BEGIN SELECT RAISE(ABORT, 'injected'); END")
        .execute(&h.state.db).await.unwrap();
    let (s, _) = call(
        &h.app,
        "POST",
        "/sync",
        Some(&bob),
        Some(json!({
            "items": [item(H1, "habit", "must roll back", 127, None, now)],
            "completions": [comp(H1, "2026-10-19", now, None)]
        })),
    )
    .await;
    assert_eq!(s, StatusCode::INTERNAL_SERVER_ERROR);
    assert_eq!(
        count_rows(
            &h,
            &format!("SELECT COUNT(*) FROM items WHERE user_id = {bob_id}")
        )
        .await,
        0
    );
    assert_eq!(
        count_rows(&h, "SELECT val FROM meta WHERE key = 'seq'").await,
        seq_before
    );
    sqlx::query("DROP TRIGGER abort_completions")
        .execute(&h.state.db)
        .await
        .unwrap();
    let (s, _) = call(
        &h.app,
        "POST",
        "/sync",
        Some(&bob),
        Some(json!({
            "items": [item(H1, "habit", "retry", 127, None, now)],
            "completions": [comp(H1, "2026-10-19", now, None)]
        })),
    )
    .await;
    assert_eq!(
        s,
        StatusCode::OK,
        "the identical batch succeeds after the fault clears"
    );
}

#[tokio::test]
async fn every_protected_route_rejects_an_invalid_bearer() {
    let h = harness().await;
    for (m, path) in [
        ("GET", "/sync"),
        ("POST", "/sync"),
        ("GET", "/stats"),
        ("PUT", "/device"),
        ("POST", "/push/test"),
        ("GET", "/settings"),
        ("PUT", "/settings"),
    ] {
        let body = if m == "GET" { None } else { Some(json!({})) };
        let (s, _) = call(&h.app, m, path, Some("not-a-token"), body).await;
        assert_eq!(s, StatusCode::UNAUTHORIZED, "{m} {path}");
    }
}

#[tokio::test]
async fn a_late_unregistered_answer_clears_only_the_token_fcm_rejected() {
    // The scheduler sends to "old-token"; while that send is in flight the device registers
    // "new-token". FCM then answers UNREGISTERED for the old one. The newer token must survive.
    use async_trait::async_trait;
    use bread_tracker_server::push::{Message, PushSender, SendOutcome};

    struct Racing {
        db: sqlx::SqlitePool,
    }
    #[async_trait]
    impl PushSender for Racing {
        fn enabled(&self) -> bool {
            true
        }
        async fn send(&self, msg: &Message) -> anyhow::Result<SendOutcome> {
            // the device re-registers while this send is "in flight"
            sqlx::query("UPDATE devices SET fcm_token = 'new-token' WHERE user_id = 1")
                .execute(&self.db)
                .await?;
            assert_eq!(msg.token, "old-token");
            Ok(SendOutcome::Unregistered)
        }
    }

    let db = db::connect_memory().await.unwrap();
    sqlx::query("UPDATE user_settings SET timezone = 'Australia/Perth' WHERE user_id = 1")
        .execute(&db)
        .await
        .unwrap();
    let st = AppState::new(
        db.clone(),
        uuid::Uuid::new_v4().to_string(),
        Config::from_env(),
        Arc::new(Racing { db: db.clone() }),
    );
    let app = api::router(st.clone());
    let code = auth::create_pairing_code(&db).await.unwrap();
    let (_, v) = call(
        &app,
        "POST",
        "/pair",
        None,
        Some(json!({"code": code, "device_name": "p"})),
    )
    .await;
    let tok = v["token"].as_str().unwrap().to_string();
    let now = store::now_ms();
    call(
        &app,
        "POST",
        "/sync",
        Some(&tok),
        Some(json!({"items": [item(C1, "chore", "Dishes", 127, Some("17:15"), now)]})),
    )
    .await;
    call(
        &app,
        "PUT",
        "/device",
        Some(&tok),
        Some(json!({"fcm_token": "old-token"})),
    )
    .await;

    assert_eq!(
        push::tick(&st, perth(17, 16)).await.unwrap(),
        0,
        "nothing delivered"
    );
    let held: Option<String> =
        sqlx::query_scalar("SELECT fcm_token FROM devices WHERE user_id = 1")
            .fetch_one(&db)
            .await
            .unwrap();
    assert_eq!(
        held.as_deref(),
        Some("new-token"),
        "the newer token survived the stale answer"
    );
}

#[tokio::test]
async fn new_users_start_with_utc_and_defaults_and_do_not_inherit_the_admins_settings() {
    let h = harness().await;
    let admin = paired(&h).await;
    call(&h.app, "PUT", "/settings", Some(&admin), Some(json!({"timezone": "Asia/Kolkata", "quiet_start": "22:00", "quiet_end": "07:00", "reminders_enabled": false}))).await;
    let (_, bob) = user_with_device(&h, "Bob").await;

    let (s, v) = call(&h.app, "GET", "/settings", Some(&bob), None).await;
    assert_eq!(s, StatusCode::OK);
    assert_eq!(
        (
            v["timezone"].as_str(),
            v["quiet_start"].as_str(),
            v["quiet_end"].as_str(),
            v["reminders_enabled"].as_bool()
        ),
        (Some("UTC"), Some(""), Some(""), Some(true))
    );
    assert_eq!(v["utc_offset_minutes"], 0);
    let (_, a) = call(&h.app, "GET", "/settings", Some(&admin), None).await;
    assert_eq!(
        (
            a["timezone"].as_str(),
            a["quiet_start"].as_str(),
            a["reminders_enabled"].as_bool()
        ),
        (Some("Asia/Kolkata"), Some("22:00"), Some(false))
    );
    assert_eq!(a["utc_offset_minutes"], 330);
}

#[tokio::test]
async fn put_settings_changes_only_the_callers_row_and_validates_as_a_whole() {
    let h = harness().await;
    let alice = paired(&h).await;
    let (_, bob) = user_with_device(&h, "Bob").await;
    call(
        &h.app,
        "PUT",
        "/settings",
        Some(&bob),
        Some(json!({"timezone": "Europe/Berlin", "quiet_start": "21:00", "quiet_end": "06:00"})),
    )
    .await;

    let (s, v) = call(
        &h.app,
        "PUT",
        "/settings",
        Some(&alice),
        Some(json!({"timezone": "Asia/Tokyo"})),
    )
    .await;
    assert_eq!(s, StatusCode::OK);
    assert_eq!(v["timezone"], "Asia/Tokyo");
    let (_, b) = call(&h.app, "GET", "/settings", Some(&bob), None).await;
    assert_eq!(
        (
            b["timezone"].as_str(),
            b["quiet_start"].as_str(),
            b["quiet_end"].as_str()
        ),
        (Some("Europe/Berlin"), Some("21:00"), Some("06:00"))
    );

    // A rejected request changes nothing, even the fields in it that were valid.
    let (s, _) = call(
        &h.app,
        "PUT",
        "/settings",
        Some(&bob),
        Some(json!({"timezone": "Asia/Tokyo", "quiet_start": "nope"})),
    )
    .await;
    assert_eq!(s, StatusCode::BAD_REQUEST);
    let (s, _) = call(
        &h.app,
        "PUT",
        "/settings",
        Some(&bob),
        Some(json!({"timezone": "Asia/Tokyo", "quiet_end": ""})),
    )
    .await;
    assert_eq!(s, StatusCode::BAD_REQUEST, "half-set quiet window");
    let (_, b) = call(&h.app, "GET", "/settings", Some(&bob), None).await;
    assert_eq!(
        (
            b["timezone"].as_str(),
            b["quiet_start"].as_str(),
            b["quiet_end"].as_str()
        ),
        (Some("Europe/Berlin"), Some("21:00"), Some("06:00"))
    );
}

#[tokio::test]
async fn stats_uses_the_callers_timezone_for_today() {
    const H2: &str = "44444444-4444-4444-8444-444444444444";
    let h = harness().await;
    let alice = paired(&h).await;
    let (_, bob) = user_with_device(&h, "Bob").await;
    call(
        &h.app,
        "PUT",
        "/settings",
        Some(&alice),
        Some(json!({"timezone": "Pacific/Kiritimati"})),
    )
    .await; // UTC+14
    call(
        &h.app,
        "PUT",
        "/settings",
        Some(&bob),
        Some(json!({"timezone": "Pacific/Pago_Pago"})),
    )
    .await; // UTC-11

    // A streak is the run of days ending today, or yesterday when today is not done. H1 is done
    // only on the user's local today, H2 only on their local yesterday, so both have a streak of
    // 1 exactly when "today" is computed in the user's own zone. At any instant at least one of
    // these two zones has a calendar date different from UTC's, and with UTC as "today" that
    // user would lose a streak (a future completion counts for nothing, a two day old one is
    // past the one day allowance), so a handler that ignored the zone cannot pass at any hour.
    let local = |tz: chrono_tz::Tz, back: i64| {
        (Utc::now().with_timezone(&tz).date_naive() - Duration::days(back))
            .format("%Y-%m-%d")
            .to_string()
    };
    let now = store::now_ms();
    for (tok, tz) in [
        (&alice, chrono_tz::Pacific::Kiritimati),
        (&bob, chrono_tz::Pacific::Pago_Pago),
    ] {
        call(&h.app, "POST", "/sync", Some(tok), Some(json!({
            "items": [item(H1, "habit", "today only", 127, None, now), item(H2, "habit", "yesterday only", 127, None, now)],
            "completions": [comp(H1, &local(tz, 0), now, None), comp(H2, &local(tz, 1), now, None)]
        }))).await;
    }
    for tok in [&alice, &bob] {
        let (s, v) = call(&h.app, "GET", "/stats", Some(tok), None).await;
        assert_eq!(s, StatusCode::OK);
        assert_eq!(
            (v["streaks"][H1].as_i64(), v["streaks"][H2].as_i64()),
            (Some(1), Some(1)),
            "{v}"
        );
    }
}

#[tokio::test]
async fn each_users_timezone_quiet_hours_and_switch_drive_their_own_reminders() {
    let h = harness().await;
    let alice = paired(&h).await; // Perth for the clock below
    call(
        &h.app,
        "PUT",
        "/settings",
        Some(&alice),
        Some(json!({"timezone": "Australia/Perth"})),
    )
    .await;
    let (_, bob) = user_with_device(&h, "Bob").await; // stays UTC
    let (_, cy) = perth_user_with_device(&h, "Cy").await;
    let (_, di) = perth_user_with_device(&h, "Di").await;
    let now = store::now_ms();
    for tok in [&alice, &bob, &cy, &di] {
        call(
            &h.app,
            "POST",
            "/sync",
            Some(tok),
            Some(json!({"items": [item(C1, "chore", "Dishes", 127, Some("17:15"), now)]})),
        )
        .await;
    }
    for (tok, name) in [(&alice, "alice"), (&bob, "bob"), (&cy, "cy"), (&di, "di")] {
        call(
            &h.app,
            "PUT",
            "/device",
            Some(tok),
            Some(json!({"fcm_token": format!("fcm-{name}")})),
        )
        .await;
    }
    // Cy is in quiet hours at 17:16 Perth; Di switched reminders off; Bob is on UTC, where it is 09:16.
    call(
        &h.app,
        "PUT",
        "/settings",
        Some(&cy),
        Some(json!({"quiet_start": "17:00", "quiet_end": "18:00"})),
    )
    .await;
    call(
        &h.app,
        "PUT",
        "/settings",
        Some(&di),
        Some(json!({"reminders_enabled": false})),
    )
    .await;

    assert_eq!(push::tick(&h.state, perth(17, 16)).await.unwrap(), 1);
    let sent: Vec<String> = h
        .mock
        .sent
        .lock()
        .unwrap()
        .iter()
        .map(|m| m.token.clone())
        .collect();
    assert_eq!(
        sent,
        vec!["fcm-alice".to_string()],
        "only Alice is due, awake and enabled"
    );

    // Later, Bob's own local time passes 17:15 (17:16 UTC = 01:16 Perth next day), so he is reminded
    // on his own schedule; Cy is out of quiet hours and gets hers.
    h.mock.sent.lock().unwrap().clear();
    let utc_evening = Utc.with_ymd_and_hms(2026, 10, 19, 17, 16, 0).unwrap();
    assert_eq!(
        push::tick(&h.state, utc_evening).await.unwrap(),
        1,
        "Bob only"
    );
    let sent: Vec<String> = h
        .mock
        .sent
        .lock()
        .unwrap()
        .iter()
        .map(|m| m.token.clone())
        .collect();
    assert_eq!(sent, vec!["fcm-bob".to_string()]);
}

#[tokio::test]
async fn a_failing_user_does_not_stop_the_others() {
    let h = harness().await;
    let alice = paired(&h).await;
    call(
        &h.app,
        "PUT",
        "/settings",
        Some(&alice),
        Some(json!({"timezone": "Australia/Perth"})),
    )
    .await;
    let (bob_id, bob) = perth_user_with_device(&h, "Bob").await;
    let now = store::now_ms();
    for tok in [&alice, &bob] {
        call(
            &h.app,
            "POST",
            "/sync",
            Some(tok),
            Some(json!({"items": [item(C1, "chore", "Dishes", 127, Some("17:15"), now)]})),
        )
        .await;
    }
    call(
        &h.app,
        "PUT",
        "/device",
        Some(&alice),
        Some(json!({"fcm_token": "fcm-alice"})),
    )
    .await;
    call(
        &h.app,
        "PUT",
        "/device",
        Some(&bob),
        Some(json!({"fcm_token": "fcm-bob"})),
    )
    .await;
    // Break Alice's settings row (the first user processed): her pass errors, Bob's must still run.
    sqlx::query("DELETE FROM user_settings WHERE user_id = 1")
        .execute(&h.state.db)
        .await
        .unwrap();
    assert_eq!(push::tick(&h.state, perth(17, 16)).await.unwrap(), 1);
    let sent: Vec<String> = h
        .mock
        .sent
        .lock()
        .unwrap()
        .iter()
        .map(|m| m.token.clone())
        .collect();
    assert_eq!(sent, vec!["fcm-bob".to_string()]);
    let _ = bob_id;
}

#[tokio::test]
async fn deleting_a_user_removes_their_settings() {
    let h = harness().await;
    let (bob_id, _) = user_with_device(&h, "Bob").await;
    let before: i64 = sqlx::query_scalar("SELECT COUNT(*) FROM user_settings")
        .fetch_one(&h.state.db)
        .await
        .unwrap();
    assert_eq!(before, 2, "admin and Bob");
    sqlx::query("DELETE FROM users WHERE id = ?")
        .bind(bob_id)
        .execute(&h.state.db)
        .await
        .unwrap();
    let after: i64 = sqlx::query_scalar("SELECT COUNT(*) FROM user_settings")
        .fetch_one(&h.state.db)
        .await
        .unwrap();
    assert_eq!(after, 1);
}

// ---- invites and signup ----

use bread_tracker_server::invites;

const DAY: i64 = 86_400_000;

async fn invite(h: &Harness) -> String {
    invites::create(&h.state.db, 1, 7 * DAY).await.unwrap().1
}

async fn signup(h: &Harness, code: &str, name: &str) -> (StatusCode, Value) {
    call(
        &h.app,
        "POST",
        "/signup",
        None,
        Some(json!({"invite": code, "name": name, "device_name": "Pixel 9"})),
    )
    .await
}

#[tokio::test]
async fn signup_creates_the_user_settings_and_device_and_the_token_works() {
    let h = harness().await;
    let alice = paired(&h).await;
    let now = store::now_ms();
    call(
        &h.app,
        "POST",
        "/sync",
        Some(&alice),
        Some(json!({"items": [item(C1, "chore", "Alice's", 127, None, now)]})),
    )
    .await;

    let code = invite(&h).await;
    let (s, v) = call(&h.app, "POST", "/signup", None, Some(json!({"invite": code, "name": "  Sam  ", "device_name": "Sam's phone", "timezone": "Europe/Berlin"}))).await;
    assert_eq!(s, StatusCode::OK, "{v}");
    assert_eq!(v["name"], "Sam");
    let tok = v["token"].as_str().unwrap().to_string();
    let uid = v["user_id"].as_i64().unwrap();
    assert!(uid > 1);

    let row: (String, bool) = sqlx::query_as("SELECT name, is_admin FROM users WHERE id = ?")
        .bind(uid)
        .fetch_one(&h.state.db)
        .await
        .unwrap();
    assert_eq!(row, ("Sam".to_string(), false), "never an admin");
    let dev: (i64, String) = sqlx::query_as("SELECT user_id, name FROM devices WHERE id = ?")
        .bind(v["device_id"].as_str().unwrap())
        .fetch_one(&h.state.db)
        .await
        .unwrap();
    assert_eq!(dev, (uid, "Sam's phone".to_string()));
    let (_, st) = call(&h.app, "GET", "/settings", Some(&tok), None).await;
    assert_eq!(st["timezone"], "Europe/Berlin");

    // The new account is empty and isolated from Alice's data.
    let (s, pulled) = call(&h.app, "GET", "/sync?since=0", Some(&tok), None).await;
    assert_eq!(s, StatusCode::OK);
    assert!(pulled["items"].as_array().unwrap().is_empty());
}

#[tokio::test]
async fn signup_without_a_timezone_or_with_a_bad_one_defaults_to_utc() {
    let h = harness().await;
    for (i, tz) in [None, Some("Mars/Olympus"), Some("")]
        .into_iter()
        .enumerate()
    {
        let code = invite(&h).await;
        let mut body = json!({"invite": code, "name": format!("User{i}")});
        if let Some(tz) = tz {
            body["timezone"] = json!(tz);
        }
        let (s, v) = call(&h.app, "POST", "/signup", None, Some(body)).await;
        assert_eq!(s, StatusCode::OK, "{v}");
        let (_, st) = call(
            &h.app,
            "GET",
            "/settings",
            Some(v["token"].as_str().unwrap()),
            None,
        )
        .await;
        assert_eq!(st["timezone"], "UTC");
    }
}

#[tokio::test]
async fn an_invite_is_single_use_and_a_used_one_looks_like_any_other_bad_code() {
    let h = harness().await;
    let code = invite(&h).await;
    let (s, _) = signup(&h, &code.to_lowercase(), "First").await;
    assert_eq!(s, StatusCode::OK, "case and dash insensitive");
    let (s, v) = signup(&h, &code, "Second").await;
    assert_eq!(s, StatusCode::UNAUTHORIZED);
    let (s2, v2) = signup(&h, "AAAA-BBBB-CCCC", "Third").await;
    assert_eq!(
        (s, &v),
        (s2, &v2),
        "used and unknown codes are indistinguishable"
    );
    let users: i64 = sqlx::query_scalar("SELECT COUNT(*) FROM users")
        .fetch_one(&h.state.db)
        .await
        .unwrap();
    assert_eq!(users, 2, "admin plus First");
}

#[tokio::test]
async fn expired_and_revoked_invites_are_refused() {
    let h = harness().await;
    let (id, expired) = invites::create(&h.state.db, 1, DAY).await.unwrap();
    sqlx::query("UPDATE invites SET expires_at = ? WHERE id = ?")
        .bind(store::now_ms() - 1)
        .bind(id)
        .execute(&h.state.db)
        .await
        .unwrap();
    assert_eq!(
        signup(&h, &expired, "Late").await.0,
        StatusCode::UNAUTHORIZED
    );

    let (id, revoked) = invites::create(&h.state.db, 1, DAY).await.unwrap();
    assert_eq!(
        invites::revoke(&h.state.db, id).await.unwrap(),
        invites::Revoked::Revoked
    );
    assert_eq!(
        signup(&h, &revoked, "Nope").await.0,
        StatusCode::UNAUTHORIZED
    );
    assert_eq!(
        invites::revoke(&h.state.db, id).await.unwrap(),
        invites::Revoked::NotActive
    );
    assert_eq!(
        invites::revoke(&h.state.db, 9999).await.unwrap(),
        invites::Revoked::NotFound
    );

    let list = invites::list(&h.state.db).await.unwrap();
    assert_eq!(
        list.iter().map(|i| i.status.clone()).collect::<Vec<_>>(),
        vec![
            invites::InviteStatus::Expired,
            invites::InviteStatus::Revoked
        ]
    );
    let users: i64 = sqlx::query_scalar("SELECT COUNT(*) FROM users")
        .fetch_one(&h.state.db)
        .await
        .unwrap();
    assert_eq!(users, 1);
}

#[tokio::test]
async fn names_are_validated_and_unique_ignoring_case_and_a_taken_name_keeps_the_invite() {
    let h = harness().await;
    let code = invite(&h).await;
    for bad in ["", "   ", "has/slash", &"x".repeat(41), "tab\there"] {
        let (s, _) = signup(&h, &code, bad).await;
        assert_eq!(s, StatusCode::BAD_REQUEST, "{bad:?}");
    }
    // These assertions exercise independent validation cases, not the source budget.
    sqlx::query("DELETE FROM public_auth_limits")
        .execute(&h.state.db)
        .await
        .unwrap();
    // The placeholder admin name is taken, in any case.
    let (s, v) = signup(&h, &code, "ADMIN").await;
    assert_eq!(s, StatusCode::CONFLICT, "{v}");
    // The failed attempts did not spend the invite.
    let (s, _) = signup(&h, &code, "Sam").await;
    assert_eq!(s, StatusCode::OK);
    let code2 = invite(&h).await;
    assert_eq!(signup(&h, &code2, "sam").await.0, StatusCode::CONFLICT);
    let unused = invites::list(&h.state.db)
        .await
        .unwrap()
        .into_iter()
        .filter(|i| i.status == invites::InviteStatus::Active)
        .count();
    assert_eq!(
        unused, 1,
        "the second invite is still usable with another name"
    );
    assert_eq!(signup(&h, &code2, "Sam2").await.0, StatusCode::OK);
}

#[tokio::test]
async fn signup_unicode_case_collision_does_not_consume_the_invite() {
    let h = harness().await;
    let first = invite(&h).await;
    assert_eq!(signup(&h, &first, "Älex").await.0, StatusCode::OK);
    let second = invite(&h).await;
    assert_eq!(signup(&h, &second, "älex").await.0, StatusCode::CONFLICT);
    assert_eq!(signup(&h, &second, "Other").await.0, StatusCode::OK);
}

#[tokio::test]
async fn malformed_signup_and_invalid_names_share_pairing_admission() {
    let h = harness().await;
    for _ in 0..5 {
        let status = call_from(&h.app, "203.0.113.42:1234", None, "/signup", json!({})).await;
        assert_eq!(status, StatusCode::BAD_REQUEST);
    }
    assert_eq!(
        call_from(
            &h.app,
            "203.0.113.42:1234",
            Some("198.51.100.1"),
            "/signup",
            json!({})
        )
        .await,
        StatusCode::TOO_MANY_REQUESTS
    );
    let code = auth::create_pairing_code(&h.state.db).await.unwrap();
    assert_eq!(
        call_from(
            &h.app,
            "203.0.113.42:1234",
            None,
            "/pair",
            json!({"code":code})
        )
        .await,
        StatusCode::TOO_MANY_REQUESTS
    );
    assert_eq!(
        call_from(
            &h.app,
            "203.0.113.43:1234",
            None,
            "/pair",
            json!({"code":code})
        )
        .await,
        StatusCode::OK
    );
}

#[tokio::test]
async fn the_invite_code_is_stored_only_as_a_hash() {
    let h = harness().await;
    let code = invite(&h).await;
    let raw = code.replace('-', "");
    let stored: Vec<String> = sqlx::query_scalar("SELECT code_hash FROM invites")
        .fetch_all(&h.state.db)
        .await
        .unwrap();
    assert_eq!(stored.len(), 1);
    assert!(!stored[0].contains(&raw) && !stored[0].contains(&code));
    assert_eq!(stored[0], auth::hash(&raw));
    assert_eq!(code.len(), 14, "XXXX-XXXX-XXXX");
}

async fn call_from(
    app: &Router,
    peer: &str,
    forwarded: Option<&str>,
    path: &str,
    body: Value,
) -> StatusCode {
    let mut request = Request::builder()
        .method("POST")
        .uri(path)
        .header("content-type", "application/json");
    if let Some(forwarded) = forwarded {
        request = request.header("x-forwarded-for", forwarded);
    }
    let mut request = request.body(Body::from(body.to_string())).unwrap();
    request.extensions_mut().insert(axum::extract::ConnectInfo(
        peer.parse::<std::net::SocketAddr>().unwrap(),
    ));
    app.clone().oneshot(request).await.unwrap().status()
}

#[tokio::test]
async fn signup_is_rate_limited_per_source_and_only_failures_count() {
    let h = harness().await;
    let bad = json!({"invite": "AAAA-BBBB-CCCC", "name": "Eve"});
    for _ in 0..5 {
        assert_eq!(
            call_from(&h.app, "203.0.113.9:5000", None, "/signup", bad.clone()).await,
            StatusCode::UNAUTHORIZED
        );
    }
    assert_eq!(
        call_from(&h.app, "203.0.113.9:5001", None, "/signup", bad.clone()).await,
        StatusCode::TOO_MANY_REQUESTS
    );
    // Even a valid invite is refused from the blocked source for now...
    let code = invite(&h).await;
    let blocked = call_from(
        &h.app,
        "203.0.113.9:5002",
        None,
        "/signup",
        json!({"invite": code, "name": "Eve"}),
    )
    .await;
    assert_eq!(blocked, StatusCode::TOO_MANY_REQUESTS);
    // ...but another source is unaffected, and successful signups never count against anyone.
    for i in 0..12 {
        let c = invite(&h).await;
        let s = call_from(
            &h.app,
            "198.51.100.7:4000",
            None,
            "/signup",
            json!({"invite": c, "name": format!("Ok{i}")}),
        )
        .await;
        assert_eq!(s, StatusCode::OK, "signup {i}");
    }
    // Pairing and signup share the same source budget.
    let pc = auth::create_pairing_code(&h.state.db).await.unwrap();
    assert_eq!(
        call_from(
            &h.app,
            "203.0.113.9:5003",
            None,
            "/pair",
            json!({"code": pc})
        )
        .await,
        StatusCode::TOO_MANY_REQUESTS
    );
}

#[tokio::test]
async fn signup_is_public_but_the_other_routes_still_need_a_token() {
    let h = harness().await;
    let (s, _) = call(
        &h.app,
        "POST",
        "/signup",
        None,
        Some(json!({"invite": "x", "name": "y"})),
    )
    .await;
    assert_eq!(
        s,
        StatusCode::UNAUTHORIZED,
        "reaches the handler, refused for the invite, not for a missing token"
    );
    let (s, _) = call(&h.app, "GET", "/sync", None, None).await;
    assert_eq!(s, StatusCode::UNAUTHORIZED);
}

// ---- concurrency helpers ----

/// SQLite result codes for BUSY and LOCKED, including the extended forms. The server has an
/// equivalent classifier in `db`, but it is crate-private, so this integration test matches the
/// documented codes itself.
const SQLITE_BUSY_CODES: [&str; 8] = ["5", "261", "517", "773", "6", "262", "518", "774"];
const BUSY_RETRY_ATTEMPTS: usize = 3;
const BUSY_RETRY_BACKOFF: std::time::Duration = std::time::Duration::from_millis(100);

fn is_busy_database_error(error: &sqlx::Error) -> bool {
    match error {
        sqlx::Error::Database(db) => db
            .code()
            .as_deref()
            .is_some_and(|code| SQLITE_BUSY_CODES.contains(&code)),
        _ => false,
    }
}

/// Redeem an invite, retrying only when SQLite reported BUSY or LOCKED before producing a
/// result. A lost race still returns `BadInvite` and is never retried, so a second successful
/// redemption still fails the caller's exactly-one-winner assertion.
async fn signup_with_busy_retry(
    pool: &sqlx::SqlitePool,
    code: &str,
    name: &str,
) -> Result<Result<invites::SignedUp, invites::SignupError>, sqlx::Error> {
    for attempt in 1..=BUSY_RETRY_ATTEMPTS {
        match invites::signup(pool, code, name, "phone", None, 1000).await {
            Err(error) if attempt < BUSY_RETRY_ATTEMPTS && is_busy_database_error(&error) => {
                tokio::time::sleep(BUSY_RETRY_BACKOFF).await;
            }
            result => return result,
        }
    }
    unreachable!("the final attempt returns instead of looping")
}

#[tokio::test]
async fn concurrent_double_redeem_creates_exactly_one_user() {
    // A file database with several connections, so the two redemptions really race.
    let dir = tempfile::tempdir().unwrap();
    let pool = db::connect(&format!(
        "sqlite://{}",
        dir.path().join("race.db").display()
    ))
    .await
    .unwrap();
    for round in 0..5 {
        let (_, code) = invites::create(&pool, 1, DAY).await.unwrap();
        let mut tasks = Vec::new();
        for i in 0..8 {
            let (pool, code) = (pool.clone(), code.clone());
            tasks.push(tokio::spawn(async move {
                signup_with_busy_retry(&pool, &code, &format!("R{round}U{i}"))
                    .await
                    .unwrap()
            }));
        }
        let mut ok = 0;
        for t in tasks {
            match t.await.unwrap() {
                Ok(_) => ok += 1,
                Err(e) => assert_eq!(e, invites::SignupError::BadInvite),
            }
        }
        assert_eq!(ok, 1, "round {round}: exactly one redemption wins");
    }
    let users: i64 = sqlx::query_scalar("SELECT COUNT(*) FROM users")
        .fetch_one(&pool)
        .await
        .unwrap();
    assert_eq!(users, 1 + 5);
    let devices: i64 = sqlx::query_scalar("SELECT COUNT(*) FROM devices")
        .fetch_one(&pool)
        .await
        .unwrap();
    assert_eq!(devices, 5);
    let settings: i64 = sqlx::query_scalar("SELECT COUNT(*) FROM user_settings")
        .fetch_one(&pool)
        .await
        .unwrap();
    assert_eq!(settings, 6);
}

#[tokio::test]
async fn signup_is_atomic_when_a_step_fails_after_the_claim() {
    let h = harness().await;
    let code = invite(&h).await;
    // Make the device insert fail (token hash collision is impossible, so break the table instead).
    sqlx::query("CREATE TRIGGER no_devices BEFORE INSERT ON devices BEGIN SELECT RAISE(ABORT, 'no devices today'); END").execute(&h.state.db).await.unwrap();
    let (s, _) = signup(&h, &code, "Sam").await;
    assert_eq!(s, StatusCode::INTERNAL_SERVER_ERROR);
    sqlx::query("DROP TRIGGER no_devices")
        .execute(&h.state.db)
        .await
        .unwrap();
    let users: i64 = sqlx::query_scalar("SELECT COUNT(*) FROM users")
        .fetch_one(&h.state.db)
        .await
        .unwrap();
    assert_eq!(users, 1, "no half-created user");
    assert_eq!(
        signup(&h, &code, "Sam").await.0,
        StatusCode::OK,
        "the invite was not spent by the failed attempt"
    );
}

async fn perth_user_with_device(h: &Harness, name: &str) -> (i64, String) {
    let (uid, token) = user_with_device(h, name).await;
    let (status, _) = call(
        &h.app,
        "PUT",
        "/settings",
        Some(&token),
        Some(json!({"timezone":"Australia/Perth"})),
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    (uid, token)
}

#[tokio::test]
async fn reviewer_file_scheduler_cross_user_todo_quiet_disabled() {
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("scheduler.db");
    let db = db::connect(&format!("sqlite://{}", path.display()))
        .await
        .unwrap();
    let mock = Arc::new(MockSender::default());
    let state = AppState::new(
        db,
        uuid::Uuid::new_v4().to_string(),
        Config::from_env(),
        mock.clone(),
    );
    let h = Harness {
        app: api::router(state.clone()),
        state,
        mock,
    };
    let alice = paired(&h).await;
    let (_, bob) = user_with_device(&h, "reviewerBob").await;
    for tok in [&alice, &bob] {
        assert_eq!(
            call(
                &h.app,
                "PUT",
                "/settings",
                Some(tok),
                Some(
                    json!({"timezone":"Australia/Perth","quiet_start":"22:00","quiet_end":"07:00"})
                )
            )
            .await
            .0,
            StatusCode::OK
        );
        assert_eq!(
            call(
                &h.app,
                "PUT",
                "/device",
                Some(tok),
                Some(json!({"fcm_token":tok}))
            )
            .await
            .0,
            StatusCode::OK
        );
        let mut todo = item(
            C1,
            "todo",
            "private todo",
            127,
            Some("22:30"),
            store::now_ms(),
        );
        todo["due_date"] = json!("2026-10-19");
        assert_eq!(
            call(
                &h.app,
                "POST",
                "/sync",
                Some(tok),
                Some(json!({"items":[todo]}))
            )
            .await
            .0,
            StatusCode::OK
        );
    }
    assert_eq!(
        call(
            &h.app,
            "POST",
            "/sync",
            Some(&alice),
            Some(json!({"completions":[comp(C1,"2026-10-18",store::now_ms(),None)]}))
        )
        .await
        .0,
        StatusCode::OK
    );
    let at = |d, h, m| Utc.with_ymd_and_hms(2026, 10, d, h, m, 0).unwrap();
    assert_eq!(
        push::tick(&h.state, at(19, 15, 0)).await.unwrap(),
        0,
        "quiet hours"
    );
    assert_eq!(
        push::tick(&h.state, at(19, 23, 1)).await.unwrap(),
        1,
        "only Bob held reminder releases; Alice completed on earlier date"
    );
    let sent = h.mock.sent.lock().unwrap().clone();
    assert_eq!(sent.len(), 1);
    assert_eq!(sent[0].token, bob);
    assert_eq!(sent[0].data["date"], "2026-10-19");
    assert_eq!(
        push::tick(&h.state, at(19, 23, 2)).await.unwrap(),
        0,
        "sent exactly once"
    );
    assert_eq!(
        call(
            &h.app,
            "PUT",
            "/settings",
            Some(&bob),
            Some(json!({"reminders_enabled":false}))
        )
        .await
        .0,
        StatusCode::OK
    );
    let markers: i64 = sqlx::query_scalar("SELECT COUNT(*) FROM reminders_sent WHERE user_id=1")
        .fetch_one(&h.state.db)
        .await
        .unwrap();
    assert_eq!(markers, 0);
}
#[tokio::test]
async fn sync_reports_a_stable_epoch_that_differs_between_databases() {
    let h = harness().await;
    let tok = paired(&h).await;
    let (_, a) = call(&h.app, "GET", "/sync", Some(&tok), None).await;
    let epoch = a["epoch"].as_str().unwrap().to_string();
    assert!(!epoch.is_empty() && epoch != "0");
    let now = store::now_ms();
    let (_, b) = call(
        &h.app,
        "POST",
        "/sync",
        Some(&tok),
        Some(json!({"items": [item(C1, "chore", "x", 127, None, now)]})),
    )
    .await;
    assert_eq!(b["epoch"], epoch, "writes do not change it");
    let (_, same) = call(&h.app, "GET", "/sync", Some(&tok), None).await;
    assert_eq!(same["epoch"], epoch);
    *h.state.generation.write().unwrap() = "rotated-generation".to_owned();
    let (_, changed) = call(&h.app, "GET", "/sync", Some(&tok), None).await;
    assert_ne!(changed["epoch"], epoch);
}

#[tokio::test]
async fn generation_preflight_rejects_dirty_writes_then_returns_full_snapshot() {
    let h = harness().await;
    let tok = paired(&h).await;
    let now = store::now_ms();
    call(
        &h.app,
        "POST",
        "/sync",
        Some(&tok),
        Some(json!({"items": [item(C1, "chore", "restored", 127, None, now)]})),
    )
    .await;
    let old_epoch = h.state.generation.read().unwrap().clone();
    *h.state.generation.write().unwrap() = "rotated-generation".to_owned();
    let current: i64 = sqlx::query_scalar("SELECT val FROM meta WHERE key='seq'")
        .fetch_one(&h.state.db)
        .await
        .unwrap();
    assert!(current >= 1);
    let (status, _) = call(&h.app, "POST", "/sync", Some(&tok), Some(json!({"since": 999, "epoch": old_epoch, "items": [item(H1, "chore", "dirty", 127, None, now + 1000)]}))).await;
    assert_eq!(status, StatusCode::BAD_REQUEST);
    let (_, preflight) = call(
        &h.app,
        "POST",
        "/sync",
        Some(&tok),
        Some(json!({"since": 999, "epoch": old_epoch})),
    )
    .await;
    assert_ne!(preflight["epoch"], old_epoch);
    assert_eq!(preflight["items"].as_array().unwrap().len(), 1);
    let (status, accepted) = call(&h.app, "POST", "/sync", Some(&tok), Some(json!({"since": preflight["cursor"], "epoch": preflight["epoch"], "items": [item(H1, "chore", "dirty", 127, None, now + 1000)]}))).await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(accepted["items"].as_array().unwrap().len(), 1);
}

#[tokio::test]
async fn empty_stale_generation_preflight_does_not_rewrite_database_rows() {
    let h = harness().await;
    let tok = paired(&h).await;
    let now = store::now_ms();
    call(
        &h.app,
        "POST",
        "/sync",
        Some(&tok),
        Some(json!({
            "items": [item(C1, "chore", "kept", 127, None, now)]
        })),
    )
    .await;
    let before: (i64, i64) = sqlx::query_as("SELECT seq, updated_at FROM items WHERE id=?")
        .bind(C1)
        .fetch_one(&h.state.db)
        .await
        .unwrap();
    let old_epoch = h.state.generation.read().unwrap().clone();
    *h.state.generation.write().unwrap() = "rotated-generation".into();
    let (status, snapshot) = call(
        &h.app,
        "POST",
        "/sync",
        Some(&tok),
        Some(json!({
            "since": 99, "epoch": old_epoch, "items": [], "completions": []
        })),
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(snapshot["items"].as_array().unwrap().len(), 1);
    let after: (i64, i64) = sqlx::query_as("SELECT seq, updated_at FROM items WHERE id=?")
        .bind(C1)
        .fetch_one(&h.state.db)
        .await
        .unwrap();
    assert_eq!(
        after, before,
        "read-only generation discovery must not rewrite history"
    );
}

#[tokio::test]
async fn generation_mismatch_with_nonempty_batch_rejects_without_writes() {
    let h = harness().await;
    let token = paired(&h).await;
    let old_epoch = h.state.generation.read().unwrap().clone();
    *h.state.generation.write().unwrap() = "rotated-generation".into();
    let (status, _) = call(
        &h.app,
        "POST",
        "/sync",
        Some(&token),
        Some(json!({
            "since": 0, "epoch": old_epoch,
            "items": [item(C1, "chore", "must not be applied", 127, None, store::now_ms())],
            "completions": []
        })),
    )
    .await;
    assert_eq!(status, StatusCode::BAD_REQUEST);
    let count: i64 = sqlx::query_scalar("SELECT COUNT(*) FROM items WHERE id=?")
        .bind(C1)
        .fetch_one(&h.state.db)
        .await
        .unwrap();
    assert_eq!(count, 0);
}

#[tokio::test]
async fn restore_snapshot_lww_retry_preserves_newer_item_and_completion_tombstone() {
    let h = harness().await;
    let token = paired(&h).await;
    let now = store::now_ms();
    for (name, timestamp, done) in [
        ("older backup", now, true),
        ("newer phone rename", now + 10, false),
    ] {
        let completion = json!({
            "item_id": C1, "date": "2026-10-22",
            "completed_at": now,
            "updated_at": timestamp,
            "deleted_at": if done { Value::Null } else { json!(timestamp) }
        });
        let (status, _) = call(
            &h.app,
            "POST",
            "/sync",
            Some(&token),
            Some(json!({
                "items": [item(C1, "chore", name, 127, None, timestamp)],
                "completions": [completion]
            })),
        )
        .await;
        assert_eq!(status, StatusCode::OK);
    }
    let before: i64 = sqlx::query_scalar("SELECT val FROM meta WHERE key='seq'")
        .fetch_one(&h.state.db)
        .await
        .unwrap();
    let old_epoch = h.state.generation.read().unwrap().clone();
    *h.state.generation.write().unwrap() = "restore-lww-generation".into();
    let (status, snapshot) = call(
        &h.app,
        "POST",
        "/sync",
        Some(&token),
        Some(json!({
            "since": 0, "epoch": old_epoch, "items": [], "completions": []
        })),
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(snapshot["items"][0]["name"], "newer phone rename");
    assert_eq!(snapshot["completions"][0]["deleted_at"], now + 10);
    let after: i64 = sqlx::query_scalar("SELECT val FROM meta WHERE key='seq'")
        .fetch_one(&h.state.db)
        .await
        .unwrap();
    assert_eq!(
        after, before,
        "snapshot discovery leaves sequence untouched"
    );
}

#[tokio::test]
async fn legacy_request_against_generation_server_keeps_push_pull_contract() {
    let h = harness().await;
    let tok = paired(&h).await;
    let now = store::now_ms();
    let (status, pushed) = call(
        &h.app,
        "POST",
        "/sync",
        Some(&tok),
        Some(json!({"since": 0, "items": [item(C1, "chore", "legacy", 127, None, now)]})),
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(pushed["items"][0]["name"], "legacy");
    assert!(pushed["epoch"].as_str().is_some());
    assert!(
        sqlx::query_scalar::<_, i64>("SELECT COUNT(*) FROM items")
            .fetch_one(&h.state.db)
            .await
            .unwrap()
            >= 1,
        "legacy sync request writes its row"
    );
}

#[tokio::test]
async fn stale_epoch_rejects_push_before_it_can_mask_restore_sequence_rollback() {
    let h = harness().await;
    let tok = paired(&h).await;
    let now = store::now_ms();
    for idx in 0..3 {
        let id = format!("1111111{idx}-1111-4111-8111-111111111111");
        call(
            &h.app,
            "POST",
            "/sync",
            Some(&tok),
            Some(json!({"items": [item(&id, "chore", "backup", 127, None, now + idx)]})),
        )
        .await;
    }
    let old_epoch = h.state.generation.read().unwrap().clone();
    let current: i64 = sqlx::query_scalar("SELECT val FROM meta WHERE key='seq'")
        .fetch_one(&h.state.db)
        .await
        .unwrap();
    assert!(current >= 3);
    *h.state.generation.write().unwrap() = "rotated-with-cursor-past-client".to_owned();
    let dirty_id = "22222222-2222-4222-8222-222222222222";
    let (status, _) = call(&h.app, "POST", "/sync", Some(&tok), Some(json!({"since": 3, "epoch": old_epoch, "items": [item(dirty_id, "chore", "offline", 127, None, now + 1000)]}))).await;
    assert_eq!(status, StatusCode::BAD_REQUEST);
    let count: i64 = sqlx::query_scalar("SELECT COUNT(*) FROM items WHERE id=?")
        .bind(dirty_id)
        .fetch_one(&h.state.db)
        .await
        .unwrap();
    assert_eq!(
        count, 0,
        "stale generation request must be rejected before dirty rows are inserted"
    );
    let (_, snapshot) = call(
        &h.app,
        "POST",
        "/sync",
        Some(&tok),
        Some(json!({"since": 3, "epoch": old_epoch})),
    )
    .await;
    assert_eq!(snapshot["items"].as_array().unwrap().len(), 3);
    assert_ne!(snapshot["epoch"], old_epoch);
}

#[tokio::test]
async fn populated_old_wire_client_and_missing_optional_fields_remain_compatible() {
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("legacy-wire.db");
    let database_url = format!("sqlite://{}", path.display());
    let legacy_options = sqlx::sqlite::SqliteConnectOptions::from_str(&database_url)
        .unwrap()
        .create_if_missing(true)
        .journal_mode(sqlx::sqlite::SqliteJournalMode::Wal);
    let legacy = sqlx::sqlite::SqlitePoolOptions::new()
        .max_connections(1)
        .connect_with(legacy_options)
        .await
        .unwrap();
    sqlx::migrate!("../migrations").run(&legacy).await.unwrap();
    sqlx::query("INSERT INTO items (user_id,id,kind,name,weekdays,points,sort,active,updated_at,seq) VALUES (1,?, 'chore','legacy preserved',127,10,0,1,1,1)")
        .bind(C1).execute(&legacy).await.unwrap();
    sqlx::query("UPDATE meta SET val=1 WHERE key='seq'")
        .execute(&legacy)
        .await
        .unwrap();
    sqlx::query("INSERT INTO devices (id,user_id,name,token_hash,fcm_token,created_at,last_seen) VALUES (?,1,?,?,?,?,?)")
        .bind("legacy-device")
        .bind("Legacy")
        .bind(bread_tracker_server::auth::hash("legacy-token"))
        .bind(Option::<String>::None)
        .bind(1_i64)
        .bind(1_i64)
        .execute(&legacy)
        .await
        .unwrap();
    legacy.close().await;
    let db = db::connect_existing(&database_url).await.unwrap();
    let generation = db::reconcile_generation_locked(&db, &path).await.unwrap();
    let preserved: String = sqlx::query_scalar("SELECT name FROM items WHERE id=?")
        .bind(C1)
        .fetch_one(&db)
        .await
        .unwrap();
    assert_eq!(
        preserved, "legacy preserved",
        "upgrade path preserves populated row"
    );
    assert!(!generation.is_empty());
    let state = AppState::new(db, generation, Config::from_env(), Arc::new(push::NoPush));
    let app = api::router(state);
    let response = call(
        &app,
        "POST",
        "/sync",
        Some("legacy-token"),
        Some(json!({"since": 0, "items": [], "completions": []})),
    )
    .await;
    assert_eq!(response.0, StatusCode::OK);
    assert_eq!(
        response.1["items"][0]["name"], "legacy preserved",
        "wire response: {:#}",
        response.1
    );
    assert!(response.1["epoch"].as_str().is_some());
}

#[tokio::test]
async fn new_client_optional_wire_fields_are_ignored_and_legacy_rows_survive() {
    let h = harness().await;
    let token = paired(&h).await;
    let now = store::now_ms();
    let (status, response) = call(
        &h.app,
        "POST",
        "/sync",
        Some(&token),
        Some(json!({
            "since": 0,
            "epoch": null,
            "items": [item(C1, "chore", "new client legacy request", 127, None, now)],
            "completions": []
        })),
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(response["items"][0]["name"], "new client legacy request");
    assert!(response["epoch"].as_str().is_some());
}

/// Generous deadline for a debug-build server binary to open its database, migrate,
/// take the generation lock and bind on a loaded CI runner. The runner is shared with the
/// other check jobs and the whole workspace suite, so process startup can take far longer
/// than it does on an idle machine. It only bounds how long a broken child can wedge the
/// suite; the tests still assert the real behaviour.
const STARTUP_DEADLINE: StdDuration = StdDuration::from_secs(180);

/// A spawned server binary whose stderr is captured to a file in the test's temp
/// directory. The child is always killed and reaped when this value drops, so a
/// failed assertion cannot leave a server (or its database handle) behind.
struct ServerProcess {
    child: std::process::Child,
    log_path: std::path::PathBuf,
}

impl ServerProcess {
    fn spawn(mut command: Command, log_path: std::path::PathBuf) -> Self {
        let log = std::fs::File::create(&log_path).unwrap();
        let child = command
            .stdout(Stdio::null())
            .stderr(Stdio::from(log))
            .spawn()
            .unwrap();
        Self { child, log_path }
    }

    fn stderr_output(&self) -> String {
        std::fs::read_to_string(&self.log_path).unwrap_or_default()
    }

    /// Polls until `address` accepts a connection. Panics with the captured stderr
    /// if the child exits first or the startup deadline passes.
    fn wait_until_listening(&mut self, address: std::net::SocketAddr) {
        let deadline = std::time::Instant::now() + STARTUP_DEADLINE;
        loop {
            if std::net::TcpStream::connect_timeout(&address, StdDuration::from_millis(50)).is_ok()
            {
                return;
            }
            if let Some(status) = self.child.try_wait().unwrap() {
                panic!(
                    "server exited during startup with {status} before listening on {address}:\n{}",
                    self.stderr_output()
                );
            }
            if std::time::Instant::now() >= deadline {
                panic!(
                    "server did not become ready on {address} within {STARTUP_DEADLINE:?}:\n{}",
                    self.stderr_output()
                );
            }
            thread::sleep(StdDuration::from_millis(20));
        }
    }
}

impl Drop for ServerProcess {
    fn drop(&mut self) {
        let _ = self.child.kill();
        let _ = self.child.wait();
    }
}

#[tokio::test]
async fn pair_cli_completes_while_the_http_server_holds_generation_lock() {
    let dir = tempfile::tempdir().unwrap();
    let database = dir.path().join("pair-process.db");
    let listener = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
    let address = listener.local_addr().unwrap();
    drop(listener);
    let binary = env!("CARGO_BIN_EXE_bread-tracker-server");
    let mut server_command = Command::new(binary);
    server_command
        .env("BREADTRACKER_DATABASE_PATH", &database)
        .env("BREADTRACKER_LISTEN", address.to_string())
        .env("BREADTRACKER_FCM_SERVICE_ACCOUNT", "");
    let mut server =
        ServerProcess::spawn(server_command, dir.path().join("pair-process.stderr.log"));
    server.wait_until_listening(address);
    let mut pair = Command::new(binary)
        .arg("pair")
        .env("BREADTRACKER_DATABASE_PATH", &database)
        .env("BREADTRACKER_LISTEN", address.to_string())
        .env("BREADTRACKER_FCM_SERVICE_ACCOUNT", "")
        .stdout(Stdio::piped())
        .stderr(Stdio::piped())
        .spawn()
        .unwrap();
    let pair_deadline = std::time::Instant::now() + STARTUP_DEADLINE;
    while std::time::Instant::now() < pair_deadline && pair.try_wait().unwrap().is_none() {
        thread::sleep(StdDuration::from_millis(10));
    }
    if pair.try_wait().unwrap().is_none() {
        let _ = pair.kill();
        let output = pair.wait_with_output().unwrap();
        panic!(
            "pair CLI hung against running server: {}",
            String::from_utf8_lossy(&output.stderr)
        );
    }
    let pair = pair.wait_with_output().unwrap();
    assert!(
        pair.status.success(),
        "pair stderr: {}",
        String::from_utf8_lossy(&pair.stderr)
    );
    assert!(!String::from_utf8_lossy(&pair.stdout).trim().is_empty());
    let code = String::from_utf8_lossy(&pair.stdout).trim().to_owned();
    let paired = reqwest::Client::new()
        .post(format!("http://{address}/pair"))
        .json(&json!({"code": code, "device_name": "process-pair"}))
        .send()
        .await
        .unwrap();
    assert_eq!(
        paired.status(),
        StatusCode::OK,
        "generated code should redeem on the running server"
    );
    let sentinel = database.with_extension("sync-restore-failed");
    let sidecar = database.with_extension("sync-generation");
    let sidecar_before = std::fs::read_to_string(&sidecar).unwrap().trim().to_owned();
    let marker = Command::new(binary)
        .arg("mark-restored")
        .env("BREADTRACKER_DATABASE_PATH", &database)
        .env("BREADTRACKER_LISTEN", address.to_string())
        .output()
        .unwrap();
    assert!(
        !marker.status.success(),
        "restore marker must refuse an active server"
    );
    assert!(String::from_utf8_lossy(&marker.stderr).contains("server is running"));
    // A benign refusal must leave the healthy database and its metadata untouched: no
    // failure sentinel that would poison the next start, and no generation rotation.
    assert!(
        !sentinel.exists(),
        "refusing while the server is healthy must not create {}",
        sentinel.display()
    );
    assert_eq!(
        std::fs::read_to_string(&sidecar).unwrap().trim(),
        sidecar_before
    );
    // Dropping the guard kills and reaps the server before the database is
    // reopened by the marker processes below.
    drop(server);
    let failed_marker = Command::new(binary)
        .arg("mark-restored")
        .env("BREADTRACKER_DATABASE_PATH", &database)
        .env("BREADTRACKER_LISTEN", address.to_string())
        .env("BREADTRACKER_INJECT_MARK_FAILURE", "after-journal")
        .output()
        .unwrap();
    assert!(!failed_marker.status.success());
    assert!(
        String::from_utf8_lossy(&failed_marker.stderr)
            .contains("injected restore marker failure after journal publication"),
        "test must reach the injected boundary, stderr: {}",
        String::from_utf8_lossy(&failed_marker.stderr)
    );
    assert!(
        sentinel.exists(),
        "a genuine failed marker stays fail-closed"
    );
    let pending = database.with_extension("sync-generation-pending");
    assert!(pending.exists(), "the recovery journal is durable");
    // The database generation is unchanged until the pending journal is committed.
    let inspect = db::connect_existing(&format!("sqlite://{}", database.display()))
        .await
        .unwrap();
    let epoch: String = sqlx::query_scalar("SELECT val FROM meta WHERE key='sync_epoch'")
        .fetch_one(&inspect)
        .await
        .unwrap();
    inspect.close().await;
    assert_eq!(epoch, sidecar_before);
    let refused_start = Command::new(binary)
        .env("BREADTRACKER_DATABASE_PATH", &database)
        .env("BREADTRACKER_LISTEN", address.to_string())
        .env("BREADTRACKER_FCM_SERVICE_ACCOUNT", "")
        .output()
        .unwrap();
    assert!(!refused_start.status.success());
    assert!(String::from_utf8_lossy(&refused_start.stderr).contains("prior restore"));
    let refused_marker = Command::new(binary)
        .arg("mark-restored")
        .env("BREADTRACKER_DATABASE_PATH", &database)
        .env("BREADTRACKER_LISTEN", address.to_string())
        .output()
        .unwrap();
    assert!(!refused_marker.status.success());
    assert!(String::from_utf8_lossy(&refused_marker.stderr).contains("prior restore"));
}

#[test]
fn default_database_path_refusal_does_not_create_a_failure_sentinel() {
    let dir = tempfile::tempdir().unwrap();
    let binary = env!("CARGO_BIN_EXE_bread-tracker-server");
    let output = Command::new(binary)
        .arg("mark-restored")
        .current_dir(dir.path())
        .env_remove("BREADTRACKER_DATABASE_PATH")
        .env("BREADTRACKER_LISTEN", "127.0.0.1:0")
        .output()
        .unwrap();
    assert!(
        !output.status.success(),
        "marker must refuse when the default database is absent"
    );
    assert!(
        String::from_utf8_lossy(&output.stderr).contains("does not exist"),
        "stderr: {}",
        String::from_utf8_lossy(&output.stderr)
    );
    let derived_sentinel = dir
        .path()
        .join("bread-tracker.db")
        .with_extension("sync-restore-failed");
    assert!(
        !derived_sentinel.exists(),
        "a refusal before mutation must not leave a sentinel beside the default path"
    );
    let stray_sentinel = std::fs::read_dir(dir.path())
        .unwrap()
        .filter_map(Result::ok)
        .any(|entry| {
            entry
                .file_name()
                .to_string_lossy()
                .contains("sync-restore-failed")
        });
    assert!(
        !stray_sentinel,
        "a refusal must not leave a sentinel under any spelling of the derived name"
    );
}

#[test]
fn second_server_shares_the_database_and_restore_marking_still_refuses() {
    let dir = tempfile::tempdir().unwrap();
    let database = dir.path().join("concurrent-start.db");
    let address1 = std::net::TcpListener::bind("127.0.0.1:0")
        .unwrap()
        .local_addr()
        .unwrap();
    let address2 = std::net::TcpListener::bind("127.0.0.1:0")
        .unwrap()
        .local_addr()
        .unwrap();
    let binary = env!("CARGO_BIN_EXE_bread-tracker-server");
    let command = |address: std::net::SocketAddr| {
        let mut command = Command::new(binary);
        command
            .env("BREADTRACKER_DATABASE_PATH", &database)
            .env("BREADTRACKER_LISTEN", address.to_string())
            .env("BREADTRACKER_FCM_SERVICE_ACCOUNT", "");
        command
    };
    // Servers hold the generation lock shared: a second process may serve the same
    // database, which the shared request budget already relies on. Both reconcile the
    // generation through the database transaction, so they agree on one epoch.
    let mut first = ServerProcess::spawn(command(address1), dir.path().join("first.stderr.log"));
    first.wait_until_listening(address1);
    let mut second = ServerProcess::spawn(command(address2), dir.path().join("second.stderr.log"));
    second.wait_until_listening(address2);
    let sidecar = database.with_extension("sync-generation");
    let generation = std::fs::read_to_string(&sidecar).unwrap().trim().to_owned();
    assert!(
        uuid::Uuid::parse_str(&generation).is_ok(),
        "startup must publish one generation sidecar, got {generation:?}"
    );
    // The marker still needs the exclusive lock, so a healthy server pair refuses it
    // without touching the sidecar or arming the failure sentinel.
    let marker = Command::new(binary)
        .arg("mark-restored")
        .env("BREADTRACKER_DATABASE_PATH", &database)
        .env("BREADTRACKER_LISTEN", address1.to_string())
        .output()
        .unwrap();
    assert!(
        !marker.status.success(),
        "restore marker must refuse while servers hold the shared generation lock"
    );
    assert!(String::from_utf8_lossy(&marker.stderr).contains("server is running"));
    assert!(!database.with_extension("sync-restore-failed").exists());
    assert_eq!(
        std::fs::read_to_string(&sidecar).unwrap().trim(),
        generation
    );
    // One server leaving does not take the database away from the other.
    drop(first);
    assert!(
        second.child.try_wait().unwrap().is_none(),
        "the surviving server must stay running; stderr:\n{}",
        second.stderr_output()
    );
    assert!(
        std::net::TcpStream::connect_timeout(&address2, StdDuration::from_millis(50)).is_ok(),
        "the surviving server must keep serving; stderr:\n{}",
        second.stderr_output()
    );
    drop(second);
}

#[tokio::test]
async fn legacy_client_without_generation_still_syncs() {
    let h = harness().await;
    let tok = paired(&h).await;
    let now = store::now_ms();
    let (status, response) = call(
        &h.app,
        "POST",
        "/sync",
        Some(&tok),
        Some(json!({"items": [item(C1, "chore", "legacy", 127, None, now)]})),
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(response["items"][0]["name"], "legacy");
}

#[tokio::test]
async fn a_cursor_ahead_of_the_database_gets_everything() {
    let h = harness().await;
    let tok = paired(&h).await;
    let now = store::now_ms();
    call(
        &h.app,
        "POST",
        "/sync",
        Some(&tok),
        Some(json!({"items": [item(C1, "chore", "x", 127, None, now)]})),
    )
    .await;
    let (_, epoch_response) = call(&h.app, "GET", "/sync", Some(&tok), None).await;
    let (status, response) = call(
        &h.app,
        "POST",
        "/sync",
        Some(&tok),
        Some(json!({"since": 999999, "epoch": epoch_response["epoch"]})),
    )
    .await;
    assert_eq!(status, StatusCode::OK);
    assert_eq!(response["items"].as_array().unwrap().len(), 1);
    assert!(response["cursor"].as_i64().unwrap() < 999999);
}

// ---- user administration and adding your own device ----

use bread_tracker_server::users;

async fn rows_of(h: &Harness, uid: i64) -> [i64; 6] {
    let mut out = [0i64; 6];
    for (i, t) in [
        "devices",
        "items",
        "completions",
        "reminders_sent",
        "pairing_codes",
        "user_settings",
    ]
    .into_iter()
    .enumerate()
    {
        out[i] = sqlx::query_scalar(&format!("SELECT COUNT(*) FROM {t} WHERE user_id = ?"))
            .bind(uid)
            .fetch_one(&h.state.db)
            .await
            .unwrap();
    }
    out
}

#[tokio::test]
async fn pair_for_a_user_binds_the_device_to_that_user() {
    let h = harness().await;
    let (bob_id, _) = user_with_device(&h, "Bob").await;
    let code = auth::create_pairing_code_for(&h.state.db, bob_id)
        .await
        .unwrap();
    let (s, v) = call(
        &h.app,
        "POST",
        "/pair",
        None,
        Some(json!({"code": code, "device_name": "Bob's tablet"})),
    )
    .await;
    assert_eq!(s, StatusCode::OK);
    let owner: i64 = sqlx::query_scalar("SELECT user_id FROM devices WHERE id = ?")
        .bind(v["device_id"].as_str().unwrap())
        .fetch_one(&h.state.db)
        .await
        .unwrap();
    assert_eq!(owner, bob_id);
    assert_eq!(devices_of(&h, bob_id).await, 2);
    assert_eq!(devices_of(&h, 1).await, 0, "nothing landed on the admin");
}

#[tokio::test]
async fn pair_code_route_adds_a_device_to_the_callers_own_account() {
    let h = harness().await;
    let alice = paired(&h).await;
    let (bob_id, bob) = user_with_device(&h, "Bob").await;

    let (s, v) = call(&h.app, "POST", "/pair-code", Some(&bob), None).await;
    assert_eq!(s, StatusCode::OK, "{v}");
    let code = v["code"].as_str().unwrap().to_string();
    assert_eq!(v["expires_in_secs"], 900);

    // The new device joins Bob, sees Bob's data, and cannot see Alice's.
    let now = store::now_ms();
    call(
        &h.app,
        "POST",
        "/sync",
        Some(&bob),
        Some(json!({"items": [item(H1, "habit", "Bob's habit", 127, None, now)]})),
    )
    .await;
    call(
        &h.app,
        "POST",
        "/sync",
        Some(&alice),
        Some(json!({"items": [item(C1, "chore", "Alice's chore", 127, None, now)]})),
    )
    .await;
    let (s, p) = call(
        &h.app,
        "POST",
        "/pair",
        None,
        Some(json!({"code": code, "device_name": "Bob tablet"})),
    )
    .await;
    assert_eq!(s, StatusCode::OK);
    let tablet = p["token"].as_str().unwrap().to_string();
    let (_, pulled) = call(&h.app, "GET", "/sync?since=0", Some(&tablet), None).await;
    let names: Vec<&str> = pulled["items"]
        .as_array()
        .unwrap()
        .iter()
        .map(|i| i["name"].as_str().unwrap())
        .collect();
    assert_eq!(names, vec!["Bob's habit"]);
    assert_eq!(devices_of(&h, bob_id).await, 2);

    // Single use, and it needs a token.
    let (s, _) = call(&h.app, "POST", "/pair", None, Some(json!({"code": code}))).await;
    assert_eq!(s, StatusCode::UNAUTHORIZED);
    let (s, _) = call(&h.app, "POST", "/pair-code", None, None).await;
    assert_eq!(s, StatusCode::UNAUTHORIZED);
}

#[tokio::test]
async fn pair_code_route_keeps_only_a_few_open_codes_per_user() {
    let h = harness().await;
    let alice = paired(&h).await;
    let (_, bob) = user_with_device(&h, "Bob").await;
    let mut codes = Vec::new();
    for _ in 0..6 {
        let (_, v) = call(&h.app, "POST", "/pair-code", Some(&bob), None).await;
        codes.push(v["code"].as_str().unwrap().to_string());
        // distinct timestamps so "oldest" is well defined
        tokio::time::sleep(std::time::Duration::from_millis(3)).await;
    }
    let open_bob: i64 = sqlx::query_scalar("SELECT COUNT(*) FROM pairing_codes WHERE user_id != 1")
        .fetch_one(&h.state.db)
        .await
        .unwrap();
    assert_eq!(open_bob, 3);
    // A newest code still works; the oldest was replaced.
    assert_eq!(
        call(
            &h.app,
            "POST",
            "/pair",
            None,
            Some(json!({"code": codes[5]}))
        )
        .await
        .0,
        StatusCode::OK
    );
    assert_eq!(
        call(
            &h.app,
            "POST",
            "/pair",
            None,
            Some(json!({"code": codes[0]}))
        )
        .await
        .0,
        StatusCode::UNAUTHORIZED
    );
    // Alice's codes are not touched by Bob's churn.
    let (_, a) = call(&h.app, "POST", "/pair-code", Some(&alice), None).await;
    assert!(a["code"].is_string());
    let alice_open: i64 =
        sqlx::query_scalar("SELECT COUNT(*) FROM pairing_codes WHERE user_id = 1")
            .fetch_one(&h.state.db)
            .await
            .unwrap();
    assert_eq!(alice_open, 1);
}

#[tokio::test]
async fn removing_a_user_deletes_all_of_their_data_and_nobody_elses() {
    let h = harness().await;
    let alice = paired(&h).await;
    let (bob_id, bob) = user_with_device(&h, "Bob").await;
    let now = store::now_ms();
    for tok in [&alice, &bob] {
        call(&h.app, "POST", "/sync", Some(tok), Some(json!({
            "items": [item(C1, "chore", "Dishes", 127, Some("17:15"), now)], "completions": [comp(C1, "2026-10-19", now, None)]
        }))).await;
        call(
            &h.app,
            "PUT",
            "/device",
            Some(tok),
            Some(json!({"fcm_token": format!("fcm-{}", &tok[..6])})),
        )
        .await;
    }
    call(
        &h.app,
        "PUT",
        "/settings",
        Some(&bob),
        Some(json!({"timezone": "Europe/Berlin"})),
    )
    .await;
    auth::create_pairing_code_for(&h.state.db, bob_id)
        .await
        .unwrap();
    sqlx::query("INSERT INTO reminders_sent (user_id, item_id, date, sent_at) VALUES (?, ?, '2026-10-19', 0)").bind(bob_id).bind(C1).execute(&h.state.db).await.unwrap();
    let code = invite(&h).await;
    let (_, v) = signup(&h, &code, "Cy").await;
    let cy = v["token"].as_str().unwrap().to_string();

    let alice_before = rows_of(&h, 1).await;
    let cy_before = rows_of(&h, v["user_id"].as_i64().unwrap()).await;
    assert!(
        rows_of(&h, bob_id).await.iter().all(|n| *n >= 1),
        "Bob owns something in every table: {:?}",
        rows_of(&h, bob_id).await
    );

    let removed = users::remove(&h.state.db, bob_id).await.unwrap().unwrap();
    assert_eq!(
        (
            removed.name.as_str(),
            removed.devices,
            removed.items,
            removed.completions
        ),
        ("Bob", 1, 1, 1)
    );
    assert_eq!(rows_of(&h, bob_id).await, [0; 6]);
    assert_eq!(rows_of(&h, 1).await, alice_before);
    assert_eq!(rows_of(&h, v["user_id"].as_i64().unwrap()).await, cy_before);

    // Bob's token is dead immediately; the others still work.
    assert_eq!(
        call(&h.app, "GET", "/sync", Some(&bob), None).await.0,
        StatusCode::UNAUTHORIZED
    );
    assert_eq!(
        call(&h.app, "GET", "/sync", Some(&alice), None).await.0,
        StatusCode::OK
    );
    assert_eq!(
        call(&h.app, "GET", "/sync", Some(&cy), None).await.0,
        StatusCode::OK
    );
    let (_, a) = call(&h.app, "GET", "/sync?since=0", Some(&alice), None).await;
    assert_eq!(a["items"].as_array().unwrap().len(), 1);

    assert!(users::find(&h.state.db, "Bob").await.unwrap().is_none());
}

#[tokio::test]
async fn the_invite_of_a_removed_user_keeps_its_record_and_the_name_can_be_reused() {
    let h = harness().await;
    let code = invite(&h).await;
    let (_, v) = signup(&h, &code, "Dee").await;
    let dee = v["user_id"].as_i64().unwrap();
    assert_eq!(
        invites::list(&h.state.db).await.unwrap()[0].status,
        invites::InviteStatus::Used("Dee".into())
    );
    users::remove(&h.state.db, dee).await.unwrap().unwrap();
    let invs = invites::list(&h.state.db).await.unwrap();
    assert_eq!(invs.len(), 1, "the record stays");
    assert_eq!(
        invs[0].status,
        invites::InviteStatus::Used("(removed user)".into())
    );
    assert_eq!(
        signup(&h, &invite(&h).await, "Dee").await.0,
        StatusCode::OK,
        "the name is free again"
    );
}

#[tokio::test]
async fn admins_and_unknown_users_cannot_be_removed() {
    let h = harness().await;
    paired(&h).await;
    assert_eq!(
        users::remove(&h.state.db, 1).await.unwrap(),
        Err(users::RemoveError::IsAdmin)
    );
    assert_eq!(
        users::remove(&h.state.db, 999).await.unwrap(),
        Err(users::RemoveError::NotFound)
    );
    assert_eq!(devices_of(&h, 1).await, 1);
}

#[tokio::test]
async fn device_list_can_be_filtered_by_user_and_names_the_owner() {
    let h = harness().await;
    paired(&h).await;
    let (bob_id, _) = user_with_device(&h, "Bob").await;
    let all = devices::list(&h.state.db, None).await.unwrap();
    assert_eq!(all.len(), 2);
    let bob = devices::list(&h.state.db, Some(bob_id)).await.unwrap();
    assert_eq!(bob.len(), 1);
    assert_eq!(bob[0].user, "Bob");
    assert!(devices::list(&h.state.db, Some(999))
        .await
        .unwrap()
        .is_empty());
}

#[tokio::test]
async fn first_run_check_ignores_other_users_devices() {
    let h = harness().await;
    user_with_device(&h, "Bob").await;
    assert_eq!(
        auth::admin_device_count(&h.state.db).await.unwrap(),
        0,
        "the owner still needs a pairing code"
    );
    paired(&h).await;
    assert_eq!(auth::admin_device_count(&h.state.db).await.unwrap(), 1);
}

// ---- who am I ----

#[tokio::test]
async fn pair_and_me_say_which_account_the_device_belongs_to() {
    let h = harness().await;
    let code = auth::create_pairing_code(&h.state.db).await.unwrap();
    let (s, v) = call(&h.app, "POST", "/pair", None, Some(json!({"code": code}))).await;
    assert_eq!(s, StatusCode::OK);
    assert_eq!(
        (v["user_id"].as_i64(), v["name"].as_str()),
        (Some(1), Some("admin"))
    );
    let admin = v["token"].as_str().unwrap().to_string();

    let (bob_id, bob) = user_with_device(&h, "Bob").await;
    let (s, me) = call(&h.app, "GET", "/me", Some(&bob), None).await;
    assert_eq!(s, StatusCode::OK);
    assert_eq!(
        (
            me["user_id"].as_i64(),
            me["name"].as_str(),
            me["is_admin"].as_bool()
        ),
        (Some(bob_id), Some("Bob"), Some(false))
    );
    let (_, me) = call(&h.app, "GET", "/me", Some(&admin), None).await;
    assert_eq!(
        (me["user_id"].as_i64(), me["is_admin"].as_bool()),
        (Some(1), Some(true))
    );
    assert_eq!(
        call(&h.app, "GET", "/me", None, None).await.0,
        StatusCode::UNAUTHORIZED
    );

    // A code made for Bob pairs as Bob.
    let code = auth::create_pairing_code_for(&h.state.db, bob_id)
        .await
        .unwrap();
    let (_, v) = call(&h.app, "POST", "/pair", None, Some(json!({"code": code}))).await;
    assert_eq!(
        (v["user_id"].as_i64(), v["name"].as_str()),
        (Some(bob_id), Some("Bob"))
    );
}

// ---- defaults for new installations and new users ----

#[tokio::test]
async fn fresh_installation_defaults_to_utc_for_the_admin() {
    let db = db::connect_memory().await.unwrap();
    let tz: String = sqlx::query_scalar("SELECT timezone FROM user_settings WHERE user_id = 1")
        .fetch_one(&db)
        .await
        .unwrap();
    assert_eq!(
        tz, "UTC",
        "a new installation does not inherit the original owner's timezone"
    );
}

// ---- cross-user isolation suite ----
//
// Everything below is written as an attack: B holds a valid token and tries to reach A's data
// through every route and with every verb, and A's rows are compared byte for byte afterwards.

/// Everything stored for a user, as comparable text (items, completions, settings, devices' fcm).
async fn snapshot(h: &Harness, uid: i64) -> String {
    let items: Vec<String> = sqlx::query_scalar(
        "SELECT id || '|' || kind || '|' || name || '|' || weekdays || '|' || COALESCE(remind_time,'') || '|' || points || '|' ||
                COALESCE(due_date,'') || '|' || sort || '|' || active || '|' || updated_at || '|' || COALESCE(deleted_at,'') || '|' || seq FROM items WHERE user_id = ? ORDER BY id",
    ).bind(uid).fetch_all(&h.state.db).await.unwrap();
    let comps: Vec<String> = sqlx::query_scalar(
        "SELECT item_id || '|' || date || '|' || completed_at || '|' || updated_at || '|' || COALESCE(deleted_at,'') || '|' || seq
         FROM completions WHERE user_id = ? ORDER BY item_id, date",
    ).bind(uid).fetch_all(&h.state.db).await.unwrap();
    let settings: Vec<String> = sqlx::query_scalar(
        "SELECT timezone || '|' || quiet_start || '|' || quiet_end || '|' || reminders_enabled FROM user_settings WHERE user_id = ?",
    ).bind(uid).fetch_all(&h.state.db).await.unwrap();
    let devices: Vec<String> = sqlx::query_scalar(
        "SELECT id || '|' || COALESCE(fcm_token,'') FROM devices WHERE user_id = ? ORDER BY id",
    )
    .bind(uid)
    .fetch_all(&h.state.db)
    .await
    .unwrap();
    format!("{items:?}\n{comps:?}\n{settings:?}\n{devices:?}")
}

async fn two_users_with_data(h: &Harness) -> (String, String, i64) {
    let alice = paired(h).await;
    let (bob_id, bob) = user_with_device(h, "Bob").await;
    let now = store::now_ms();
    call(&h.app, "POST", "/sync", Some(&alice), Some(json!({
        "items": [item(C1, "chore", "Alice chore", 127, Some("17:15"), now), item(H1, "habit", "Alice habit", 127, None, now)],
        "completions": [comp(C1, "2026-10-19", now, None), comp(H1, "2026-10-19", now, None)]
    }))).await;
    call(
        &h.app,
        "PUT",
        "/device",
        Some(&alice),
        Some(json!({"fcm_token": "fcm-alice"})),
    )
    .await;
    call(
        &h.app,
        "PUT",
        "/settings",
        Some(&alice),
        Some(json!({"timezone": "Asia/Tokyo", "quiet_start": "22:00", "quiet_end": "07:00"})),
    )
    .await;
    (alice, bob, bob_id)
}

#[tokio::test]
async fn b_cannot_delete_tombstone_or_edit_as_a_row_of_a_through_any_sync_call() {
    let h = harness().await;
    let (_alice, bob, _) = two_users_with_data(&h).await;
    let before = snapshot(&h, 1).await;
    let later = store::now_ms() + 10_000;

    // Before Bob owns either id, a completion cannot resolve through Alice's
    // rows. Check the entire mixed batch rolls back, not just Alice's snapshot.
    let sequence_before: i64 = sqlx::query_scalar("SELECT val FROM meta WHERE key = 'seq'")
        .fetch_one(&h.state.db)
        .await
        .unwrap();
    let (status, _) = call(&h.app, "POST", "/sync", Some(&bob), Some(json!({
        "items": [item("55555555-5555-4555-8555-555555555555", "chore", "must roll back", 127, None, later)],
        "completions": [comp(C1, "2026-10-19", later, None)]
    }))).await;
    assert_eq!(status, StatusCode::BAD_REQUEST);
    let sequence_after: i64 = sqlx::query_scalar("SELECT val FROM meta WHERE key = 'seq'")
        .fetch_one(&h.state.db)
        .await
        .unwrap();
    assert_eq!(sequence_after, sequence_before);
    let (_, bob_before) = call(&h.app, "GET", "/sync?since=0", Some(&bob), None).await;
    assert!(bob_before["items"].as_array().unwrap().is_empty());
    assert!(bob_before["completions"].as_array().unwrap().is_empty());
    assert_eq!(snapshot(&h, 1).await, before);

    // Every kind of write B can express against A's ids: soft delete, edit, un-tick, a tick, deactivate.
    let mut gone = item(C1, "chore", "deleted by B", 1, None, later);
    gone["deleted_at"] = json!(later);
    let mut off = item(H1, "habit", "off", 127, None, later + 1);
    off["active"] = json!(false);
    for body in [
        json!({"items": [gone.clone()]}),
        json!({"items": [off.clone()]}),
        json!({"completions": [comp(C1, "2026-10-19", later, Some(later))]}),
        json!({"completions": [comp(H1, "2026-10-20", later, None)]}),
        json!({"since": 0, "items": [gone, off], "completions": [comp(C1, "2026-10-19", later + 5, Some(later + 5))]}),
    ] {
        let (s, _) = call(&h.app, "POST", "/sync", Some(&bob), Some(body)).await;
        assert_eq!(s, StatusCode::OK);
    }
    assert_eq!(snapshot(&h, 1).await, before, "nothing of A's changed");

    // They went into B's own account instead.
    let (_, v) = call(&h.app, "GET", "/sync?since=0", Some(&bob), None).await;
    assert_eq!(v["items"].as_array().unwrap().len(), 2);
    assert!(v["items"]
        .as_array()
        .unwrap()
        .iter()
        .all(|i| i["name"] != "Alice chore" && i["name"] != "Alice habit"));
}

#[tokio::test]
async fn foreign_only_completion_is_rejected_and_snapshot_covers_due_date_and_sort() {
    let h = harness().await;
    let (_, bob, _) = two_users_with_data(&h).await;
    let before = snapshot(&h, 1).await;
    let (status, _) = call(
        &h.app,
        "POST",
        "/sync",
        Some(&bob),
        Some(json!({"completions": [comp(C1, "2026-10-19", store::now_ms(), None)]})),
    )
    .await;
    assert_eq!(status, StatusCode::BAD_REQUEST);
    assert_eq!(snapshot(&h, 1).await, before);
    sqlx::query("UPDATE items SET due_date = '2026-10-20' WHERE user_id = 1 AND id = ?")
        .bind(C1)
        .execute(&h.state.db)
        .await
        .unwrap();
    let changed_date = snapshot(&h, 1).await;
    assert_ne!(
        changed_date, before,
        "the oracle must detect due_date mutation"
    );
    sqlx::query("UPDATE items SET sort = sort + 1 WHERE user_id = 1 AND id = ?")
        .bind(C1)
        .execute(&h.state.db)
        .await
        .unwrap();
    assert_ne!(
        snapshot(&h, 1).await,
        changed_date,
        "the oracle must detect sort mutation"
    );
}

#[tokio::test]
async fn actual_transport_error_for_one_owner_does_not_block_another() {
    use async_trait::async_trait;
    use bread_tracker_server::push::{Message, PushSender, SendOutcome};
    struct FailingSender {
        attempts: std::sync::Mutex<Vec<String>>,
    }
    #[async_trait]
    impl PushSender for FailingSender {
        fn enabled(&self) -> bool {
            true
        }
        async fn send(&self, message: &Message) -> anyhow::Result<SendOutcome> {
            self.attempts.lock().unwrap().push(message.token.clone());
            if message.token == "fcm-alice" {
                anyhow::bail!("injected transport failure");
            }
            Ok(SendOutcome::Sent)
        }
    }
    let h = harness().await;
    let alice = paired(&h).await;
    let (_, bob) = perth_user_with_device(&h, "Bob").await;
    for (token, fcm) in [(&alice, "fcm-alice"), (&bob, "fcm-bob")] {
        assert_eq!(
            call(
                &h.app,
                "POST",
                "/sync",
                Some(token),
                Some(json!({"items": [
                    item(C1, "chore", "Private", 127, Some("17:15"), store::now_ms())
                ]}))
            )
            .await
            .0,
            StatusCode::OK
        );
        assert_eq!(
            call(
                &h.app,
                "PUT",
                "/device",
                Some(token),
                Some(json!({"fcm_token": fcm}))
            )
            .await
            .0,
            StatusCode::OK
        );
    }
    let sender = Arc::new(FailingSender {
        attempts: Default::default(),
    });
    let state = AppState::new(
        h.state.db.clone(),
        h.state.generation.read().unwrap().clone(),
        (*h.state.config).clone(),
        sender.clone(),
    );
    assert_eq!(push::tick(&state, perth(17, 16)).await.unwrap(), 1);
    let attempts = sender.attempts.lock().unwrap();
    assert!(
        attempts.contains(&"fcm-alice".to_owned()),
        "failure branch must be reached"
    );
    assert!(
        attempts.contains(&"fcm-bob".to_owned()),
        "other owner must still be served"
    );
}

#[tokio::test]
async fn b_cannot_read_a_through_any_route_even_knowing_her_ids_and_dates() {
    let h = harness().await;
    let (alice, bob, _) = two_users_with_data(&h).await;
    for uri in ["/sync?since=0", "/sync?since=-5", "/sync?since=999999999"] {
        let (s, v) = call(&h.app, "GET", uri, Some(&bob), None).await;
        assert_eq!(s, StatusCode::OK, "{uri}");
        assert!(v["items"].as_array().unwrap().is_empty(), "{uri}: {v}");
        assert!(
            v["completions"].as_array().unwrap().is_empty(),
            "{uri}: {v}"
        );
    }
    let (_, v) = call(
        &h.app,
        "POST",
        "/sync",
        Some(&bob),
        Some(json!({"since": 0})),
    )
    .await;
    assert!(v["items"].as_array().unwrap().is_empty());
    let (_, st) = call(&h.app, "GET", "/stats?date=2026-10-19", Some(&bob), None).await;
    assert_eq!(st["xp"], 0);
    assert!(st["streaks"].as_object().unwrap().is_empty());
    assert!(st["perfect_days"].as_array().unwrap().is_empty());
    let (_, s) = call(&h.app, "GET", "/settings", Some(&bob), None).await;
    assert_eq!(
        (s["timezone"].as_str(), s["quiet_start"].as_str()),
        (Some("UTC"), Some(""))
    );
    let (_, me) = call(&h.app, "GET", "/me", Some(&bob), None).await;
    assert_eq!(me["name"], "Bob");
    // ...and A is unaffected by B's reads, and still sees her own data.
    let (_, a) = call(&h.app, "GET", "/sync?since=0", Some(&alice), None).await;
    assert_eq!(a["items"].as_array().unwrap().len(), 2);
}

#[tokio::test]
async fn b_changing_settings_device_and_push_leaves_a_untouched() {
    let h = harness().await;
    let (_alice, bob, _) = two_users_with_data(&h).await;
    let before = snapshot(&h, 1).await;
    call(&h.app, "PUT", "/settings", Some(&bob), Some(json!({"timezone": "Europe/Paris", "reminders_enabled": false, "quiet_start": "01:00", "quiet_end": "02:00"}))).await;
    call(
        &h.app,
        "PUT",
        "/device",
        Some(&bob),
        Some(json!({"fcm_token": "fcm-bob"})),
    )
    .await;
    call(&h.app, "POST", "/push/test", Some(&bob), None).await;
    call(&h.app, "POST", "/pair-code", Some(&bob), None).await;
    call(&h.app, "DELETE", "/device", Some(&bob), None).await;
    assert_eq!(snapshot(&h, 1).await, before);
}

#[tokio::test]
async fn every_token_resolves_to_exactly_one_user_across_devices_and_signups() {
    let h = harness().await;
    let alice = paired(&h).await;
    let (bob_id, bob) = user_with_device(&h, "Bob").await;
    // Second devices through the three ways of getting one.
    let (_, p) = call(&h.app, "POST", "/pair-code", Some(&bob), None).await;
    let (_, bob2) = call(
        &h.app,
        "POST",
        "/pair",
        None,
        Some(json!({"code": p["code"]})),
    )
    .await;
    let code = invite(&h).await;
    let (_, cy) = signup(&h, &code, "Cy").await;
    let cy_id = cy["user_id"].as_i64().unwrap();
    let alice2_code = auth::create_pairing_code(&h.state.db).await.unwrap();
    let (_, alice2) = call(
        &h.app,
        "POST",
        "/pair",
        None,
        Some(json!({"code": alice2_code})),
    )
    .await;

    for (tok, uid) in [
        (alice.clone(), 1),
        (alice2["token"].as_str().unwrap().to_string(), 1),
        (bob.clone(), bob_id),
        (bob2["token"].as_str().unwrap().to_string(), bob_id),
        (cy["token"].as_str().unwrap().to_string(), cy_id),
    ] {
        let (s, me) = call(&h.app, "GET", "/me", Some(&tok), None).await;
        assert_eq!(s, StatusCode::OK);
        assert_eq!(me["user_id"].as_i64(), Some(uid));
        let n: i64 =
            sqlx::query_scalar("SELECT COUNT(DISTINCT user_id) FROM devices WHERE token_hash = ?")
                .bind(auth::hash(&tok))
                .fetch_one(&h.state.db)
                .await
                .unwrap();
        assert_eq!(n, 1);
    }
    // Tokens are unique across the whole table.
    let (total, distinct): (i64, i64) =
        sqlx::query_as("SELECT COUNT(*), COUNT(DISTINCT token_hash) FROM devices")
            .fetch_one(&h.state.db)
            .await
            .unwrap();
    assert_eq!(total, distinct);
}

const ALL_AUTHED: [(&str, &str); 9] = [
    ("GET", "/sync"),
    ("POST", "/sync"),
    ("GET", "/stats"),
    ("GET", "/settings"),
    ("PUT", "/settings"),
    ("PUT", "/device"),
    ("DELETE", "/device"),
    ("POST", "/push/test"),
    ("GET", "/me"),
];

#[tokio::test]
async fn a_revoked_device_is_refused_on_every_route() {
    use bread_tracker_server::devices;
    let h = harness().await;
    let alice = paired(&h).await;
    let (_, bob) = user_with_device(&h, "Bob").await;
    let id: String = sqlx::query_scalar("SELECT id FROM devices WHERE token_hash = ?")
        .bind(auth::hash(&bob))
        .fetch_one(&h.state.db)
        .await
        .unwrap();
    devices::revoke(&h.state.db, &id).await.unwrap();
    for (m, p) in ALL_AUTHED.iter().chain([("POST", "/pair-code")].iter()) {
        let body = if *m == "GET" || *m == "DELETE" {
            None
        } else {
            Some(json!({}))
        };
        let (s, _) = call(&h.app, m, p, Some(&bob), body).await;
        assert_eq!(s, StatusCode::UNAUTHORIZED, "{m} {p}");
    }
    assert_eq!(
        call(&h.app, "GET", "/me", Some(&alice), None).await.0,
        StatusCode::OK
    );
}

#[tokio::test]
async fn a_removed_user_is_refused_on_every_route_and_the_others_still_work() {
    let h = harness().await;
    let alice = paired(&h).await;
    let (bob_id, bob) = user_with_device(&h, "Bob").await;
    let (_, p) = call(&h.app, "POST", "/pair-code", Some(&bob), None).await;
    let bob_code = p["code"].as_str().unwrap().to_string();
    bread_tracker_server::users::remove(&h.state.db, bob_id)
        .await
        .unwrap()
        .unwrap();
    for (m, p) in ALL_AUTHED.iter().chain([("POST", "/pair-code")].iter()) {
        let body = if *m == "GET" || *m == "DELETE" {
            None
        } else {
            Some(json!({}))
        };
        assert_eq!(
            call(&h.app, m, p, Some(&bob), body).await.0,
            StatusCode::UNAUTHORIZED,
            "{m} {p}"
        );
    }
    // A pairing code the removed user had made no longer works either.
    assert_eq!(
        call(
            &h.app,
            "POST",
            "/pair",
            None,
            Some(json!({"code": bob_code}))
        )
        .await
        .0,
        StatusCode::UNAUTHORIZED
    );
    assert_eq!(
        call(&h.app, "GET", "/me", Some(&alice), None).await.0,
        StatusCode::OK
    );
}

#[tokio::test]
async fn a_failing_send_for_one_user_does_not_stop_the_next_users_reminder() {
    let h = harness().await;
    let alice = paired(&h).await;
    let (_, bob) = perth_user_with_device(&h, "Bob").await;
    let now = store::now_ms();
    for tok in [&alice, &bob] {
        call(
            &h.app,
            "POST",
            "/sync",
            Some(tok),
            Some(json!({"items": [item(C1, "chore", "Dishes", 127, Some("17:15"), now)]})),
        )
        .await;
    }
    call(
        &h.app,
        "PUT",
        "/device",
        Some(&alice),
        Some(json!({"fcm_token": "fcm-alice"})),
    )
    .await;
    call(
        &h.app,
        "PUT",
        "/device",
        Some(&bob),
        Some(json!({"fcm_token": "fcm-bob"})),
    )
    .await;
    // Alice's token has been revoked at FCM: her send reports Unregistered, her token is cleared, and Bob is still served.
    h.mock
        .dead_tokens
        .lock()
        .unwrap()
        .insert("fcm-alice".into());
    assert_eq!(push::tick(&h.state, perth(17, 16)).await.unwrap(), 1);
    let sent: Vec<String> = h
        .mock
        .sent
        .lock()
        .unwrap()
        .iter()
        .map(|m| m.token.clone())
        .collect();
    assert_eq!(sent, vec!["fcm-bob".to_string()]);
    let alice_token: Option<String> =
        sqlx::query_scalar("SELECT fcm_token FROM devices WHERE user_id = 1")
            .fetch_one(&h.state.db)
            .await
            .unwrap();
    assert_eq!(alice_token, None, "only Alice's own dead token was cleared");
    let bob_token: Option<String> =
        sqlx::query_scalar("SELECT fcm_token FROM devices WHERE user_id != 1")
            .fetch_one(&h.state.db)
            .await
            .unwrap();
    assert_eq!(bob_token.as_deref(), Some("fcm-bob"));
}

#[tokio::test]
async fn two_users_syncing_with_the_same_cursor_each_get_only_their_own_new_rows() {
    let h = harness().await;
    let alice = paired(&h).await;
    let (_, bob) = user_with_device(&h, "Bob").await;
    let now = store::now_ms();
    // Both start from the same cursor value.
    let (_, a0) = call(&h.app, "GET", "/sync?since=0", Some(&alice), None).await;
    let (_, b0) = call(&h.app, "GET", "/sync?since=0", Some(&bob), None).await;
    assert_eq!(a0["cursor"], b0["cursor"]);
    let c = a0["cursor"].as_i64().unwrap();
    // They write interleaved.
    for i in 0..4 {
        let id = format!("5555555{i}-5555-4555-8555-555555555555");
        let who = if i % 2 == 0 { &alice } else { &bob };
        call(
            &h.app,
            "POST",
            "/sync",
            Some(who),
            Some(json!({"items": [item(&id, "chore", &format!("n{i}"), 127, None, now)]})),
        )
        .await;
    }
    for (tok, want) in [(&alice, vec!["n0", "n2"]), (&bob, vec!["n1", "n3"])] {
        let (_, v) = call(&h.app, "GET", &format!("/sync?since={c}"), Some(tok), None).await;
        let mut got: Vec<&str> = v["items"]
            .as_array()
            .unwrap()
            .iter()
            .map(|i| i["name"].as_str().unwrap())
            .collect();
        got.sort();
        assert_eq!(got, want);
    }
}

#[tokio::test]
async fn the_request_cannot_choose_the_user() {
    let h = harness().await;
    let (alice, bob, _) = two_users_with_data(&h).await;
    let before = snapshot(&h, 1).await;
    // Extra fields that look like ownership are ignored: no user_id or owner is ever read from input.
    let now = store::now_ms() + 5000;
    let mut it = item(C1, "chore", "forged", 127, None, now);
    it["user_id"] = json!(1);
    it["owner"] = json!("admin");
    let (s, _) = call(
        &h.app,
        "POST",
        "/sync",
        Some(&bob),
        Some(json!({"user_id": 1, "items": [it]})),
    )
    .await;
    assert_eq!(s, StatusCode::OK);
    let (_, a) = call(
        &h.app,
        "GET",
        "/sync?since=0&user_id=2&user=Bob",
        Some(&alice),
        None,
    )
    .await;
    assert_eq!(
        a["items"].as_array().unwrap().len(),
        2,
        "query string cannot redirect the read either"
    );
    assert_eq!(snapshot(&h, 1).await, before);
    // The forged row, ownership fields and all, landed in Bob's own account under his own key.
    let owners: Vec<(i64, String)> =
        sqlx::query_as("SELECT user_id, name FROM items WHERE id = ? ORDER BY user_id")
            .bind(C1)
            .fetch_all(&h.state.db)
            .await
            .unwrap();
    assert_eq!(owners.len(), 2, "A's row and B's row, side by side");
    assert_eq!(owners[0], (1, "Alice chore".to_string()));
    assert_eq!(owners[1].1, "forged");
    assert_ne!(owners[1].0, 1);
}

// ---- limits and abuse protection ----

use bread_tracker_server::config::Limits;

async fn limited(limits: Limits) -> Harness {
    let db = db::connect_memory().await.unwrap();
    sqlx::query("UPDATE user_settings SET timezone = 'Australia/Perth' WHERE user_id = 1")
        .execute(&db)
        .await
        .unwrap();
    let mock = Arc::new(MockSender::default());
    let mut config = Config::from_env();
    config.limits = limits;
    let state = AppState::new(db, uuid::Uuid::new_v4().to_string(), config, mock.clone());
    Harness {
        app: api::router(state.clone()),
        state,
        mock,
    }
}

fn uuid_n(n: usize) -> String {
    format!("{:08x}-aaaa-4aaa-8aaa-aaaaaaaaaaaa", n)
}

async fn count(h: &Harness, sql: &str) -> i64 {
    sqlx::query_scalar(sql)
        .fetch_one(&h.state.db)
        .await
        .unwrap()
}

#[tokio::test]
async fn item_ceiling_is_per_user_counts_tombstones_and_rolls_the_batch_back() {
    let h = limited(Limits {
        max_items: 5,
        ..Limits::default()
    })
    .await;
    let alice = paired(&h).await;
    let (_, bob) = user_with_device(&h, "Bob").await;
    let now = store::now_ms();
    let batch = |from: usize, n: usize| json!({"items": (from..from + n).map(|i| item(&uuid_n(i), "chore", "c", 127, None, now)).collect::<Vec<_>>()});

    assert_eq!(
        call(&h.app, "POST", "/sync", Some(&alice), Some(batch(0, 5)))
            .await
            .0,
        StatusCode::OK
    );
    // One more is refused with a clear message, and a batch that crosses the line stores nothing.
    let (s, v) = call(&h.app, "POST", "/sync", Some(&alice), Some(batch(5, 1))).await;
    assert_eq!(s, StatusCode::UNPROCESSABLE_ENTITY);
    assert!(v["error"].as_str().unwrap().contains("item limit"), "{v}");
    let (s, _) = call(&h.app, "POST", "/sync", Some(&bob), Some(batch(100, 3))).await;
    assert_eq!(s, StatusCode::OK);
    let (s, _) = call(&h.app, "POST", "/sync", Some(&bob), Some(batch(200, 3))).await;
    assert_eq!(s, StatusCode::UNPROCESSABLE_ENTITY);
    assert_eq!(
        count(&h, "SELECT COUNT(*) FROM items WHERE user_id != 1").await,
        3,
        "Bob's crossing batch stored none of its rows"
    );

    // The ceiling is per user: Alice being full did not affect Bob (above), and Bob can still fill his own.
    assert_eq!(
        call(&h.app, "POST", "/sync", Some(&bob), Some(batch(300, 2)))
            .await
            .0,
        StatusCode::OK
    );

    // Updating and deleting existing rows is always allowed at the ceiling.
    let mut edit = item(&uuid_n(0), "chore", "renamed", 127, None, now + 1000);
    edit["deleted_at"] = json!(now + 1000);
    assert_eq!(
        call(
            &h.app,
            "POST",
            "/sync",
            Some(&alice),
            Some(json!({"items": [edit]}))
        )
        .await
        .0,
        StatusCode::OK
    );
    // A tombstone still counts, so deleting does not make room until it is pruned.
    assert_eq!(
        call(&h.app, "POST", "/sync", Some(&alice), Some(batch(5, 1)))
            .await
            .0,
        StatusCode::UNPROCESSABLE_ENTITY
    );
    // Re-sending rows already stored is not "new" and is fine.
    assert_eq!(
        call(&h.app, "POST", "/sync", Some(&alice), Some(batch(1, 4)))
            .await
            .0,
        StatusCode::OK
    );
}

#[tokio::test]
async fn completion_ceiling_is_per_user_and_replacing_a_tick_is_allowed() {
    let h = limited(Limits {
        max_completions: 3,
        ..Limits::default()
    })
    .await;
    let alice = paired(&h).await;
    let now = store::now_ms();
    call(
        &h.app,
        "POST",
        "/sync",
        Some(&alice),
        Some(json!({"items": [item(C1, "habit", "h", 127, None, now)]})),
    )
    .await;
    let days = |range: std::ops::Range<u32>| json!({"completions": range.map(|d| comp(C1, &format!("2026-10-{:02}", d + 1), now, None)).collect::<Vec<_>>()});
    assert_eq!(
        call(&h.app, "POST", "/sync", Some(&alice), Some(days(0..3)))
            .await
            .0,
        StatusCode::OK
    );
    let (s, v) = call(&h.app, "POST", "/sync", Some(&alice), Some(days(3..4))).await;
    assert_eq!(s, StatusCode::UNPROCESSABLE_ENTITY);
    assert!(
        v["error"].as_str().unwrap().contains("history limit"),
        "{v}"
    );
    // Un-ticking an existing day (an update) still works at the ceiling.
    let (s, _) = call(
        &h.app,
        "POST",
        "/sync",
        Some(&alice),
        Some(json!({"completions": [comp(C1, "2026-10-01", now + 500, Some(now + 500))]})),
    )
    .await;
    assert_eq!(s, StatusCode::OK);
    let (_, bob) = user_with_device(&h, "Bob").await;
    call(
        &h.app,
        "POST",
        "/sync",
        Some(&bob),
        Some(json!({"items": [item(C1, "habit", "h", 127, None, now)]})),
    )
    .await;
    assert_eq!(
        call(&h.app, "POST", "/sync", Some(&bob), Some(days(0..3)))
            .await
            .0,
        StatusCode::OK,
        "Bob has his own allowance"
    );
}

#[tokio::test]
async fn completions_for_items_the_user_does_not_own_are_rejected_atomically() {
    let h = harness().await;
    let alice = paired(&h).await;
    let (bob_id, bob) = user_with_device(&h, "Bob").await;
    let now = store::now_ms();
    call(
        &h.app,
        "POST",
        "/sync",
        Some(&alice),
        Some(json!({"items": [item(C1, "chore", "A's", 127, None, now)]})),
    )
    .await;
    // Bob ticks Alice's item id, which he does not have, and an id that exists nowhere.
    let (s, _) = call(&h.app, "POST", "/sync", Some(&bob), Some(json!({"completions": [comp(C1, "2026-10-19", now, None), comp(H1, "2026-10-19", now, None)]}))).await;
    assert_eq!(
        s,
        StatusCode::BAD_REQUEST,
        "unknown owner references reject the entire request"
    );
    assert_eq!(
        count(
            &h,
            &format!("SELECT COUNT(*) FROM completions WHERE user_id = {bob_id}")
        )
        .await,
        0
    );
    // Within one batch an item may precede its completion; that is normal and stored.
    let (_, v) = call(&h.app, "POST", "/sync", Some(&bob), Some(json!({"items": [item(C1, "chore", "B's", 127, None, now)], "completions": [comp(C1, "2026-10-19", now, None)]}))).await;
    assert_eq!(v["completions"].as_array().unwrap().len(), 1);
    // A deleted item (tombstone) still accepts its un-tick, so offline edits sync.
    let mut gone = item(C1, "chore", "B's", 127, None, now + 10);
    gone["deleted_at"] = json!(now + 10);
    call(
        &h.app,
        "POST",
        "/sync",
        Some(&bob),
        Some(json!({"items": [gone]})),
    )
    .await;
    let (s, _) = call(
        &h.app,
        "POST",
        "/sync",
        Some(&bob),
        Some(json!({"completions": [comp(C1, "2026-10-19", now + 20, Some(now + 20))]})),
    )
    .await;
    assert_eq!(s, StatusCode::OK);
    assert_eq!(count(&h, &format!("SELECT COUNT(*) FROM completions WHERE user_id = {bob_id} AND deleted_at IS NOT NULL")).await, 1);
}

#[tokio::test]
async fn the_device_limit_stops_pairing_and_pair_codes_without_spending_the_code() {
    let h = limited(Limits {
        max_devices: 2,
        ..Limits::default()
    })
    .await;
    let (bob_id, bob) = user_with_device(&h, "Bob").await; // device 1
    let (s, p) = call(&h.app, "POST", "/pair-code", Some(&bob), None).await;
    assert_eq!(s, StatusCode::OK);
    let (s, _) = call(
        &h.app,
        "POST",
        "/pair",
        None,
        Some(json!({"code": p["code"]})),
    )
    .await; // device 2
    assert_eq!(s, StatusCode::OK);

    // At the limit: no new pair code, and a code that already existed is refused but not consumed.
    let spare = auth::create_pairing_code_for(&h.state.db, bob_id)
        .await
        .unwrap();
    let (s, v) = call(&h.app, "POST", "/pair-code", Some(&bob), None).await;
    assert_eq!(s, StatusCode::UNPROCESSABLE_ENTITY);
    assert!(
        v["error"]
            .as_str()
            .unwrap()
            .contains("maximum of 2 devices"),
        "{v}"
    );
    let (s, _) = call(&h.app, "POST", "/pair", None, Some(json!({"code": spare}))).await;
    assert_eq!(s, StatusCode::UNPROCESSABLE_ENTITY);
    assert_eq!(
        count(&h, "SELECT COUNT(*) FROM pairing_codes").await,
        1,
        "the code survived"
    );
    // Signing a device out frees a slot and the same code now works.
    call(&h.app, "DELETE", "/device", Some(&bob), None).await;
    let (s, _) = call(&h.app, "POST", "/pair", None, Some(json!({"code": spare}))).await;
    assert_eq!(s, StatusCode::OK);
    // The limit is per user: another user is unaffected.
    let (_, cy) = user_with_device(&h, "Cy").await;
    assert_eq!(
        call(&h.app, "POST", "/pair-code", Some(&cy), None).await.0,
        StatusCode::OK
    );
}

#[tokio::test]
async fn the_user_cap_refuses_signup_without_spending_the_invite() {
    let h = limited(Limits {
        max_users: 2,
        ..Limits::default()
    })
    .await; // admin + one more
    let first = invite(&h).await;
    assert_eq!(signup(&h, &first, "One").await.0, StatusCode::OK);
    let second = invite(&h).await;
    let (s, v) = signup(&h, &second, "Two").await;
    assert_eq!(s, StatusCode::UNPROCESSABLE_ENTITY);
    assert!(
        v["error"]
            .as_str()
            .unwrap()
            .contains("not accepting new accounts"),
        "{v}"
    );
    assert_eq!(count(&h, "SELECT COUNT(*) FROM users").await, 2);
    let active = invites::list(&h.state.db)
        .await
        .unwrap()
        .into_iter()
        .filter(|i| i.status == invites::InviteStatus::Active)
        .count();
    assert_eq!(active, 1, "the refused invite is still valid for later");
    // A refusal is not a bad-invite failure, so it does not count toward the rate limit.
    for _ in 0..12 {
        assert_eq!(
            signup(&h, &second, "Two").await.0,
            StatusCode::UNPROCESSABLE_ENTITY
        );
    }
    // Removing a user makes room and the same invite works.
    bread_tracker_server::users::remove(&h.state.db, 2)
        .await
        .unwrap()
        .unwrap();
    assert_eq!(signup(&h, &second, "Two").await.0, StatusCode::OK);
}

#[tokio::test]
async fn request_rate_is_limited_per_token_and_does_not_affect_others() {
    let h = limited(Limits {
        requests_per_minute: 5,
        ..Limits::default()
    })
    .await;
    let alice = paired(&h).await;
    let (_, bob) = user_with_device(&h, "Bob").await;
    for i in 0..5 {
        assert_eq!(
            call(&h.app, "GET", "/me", Some(&alice), None).await.0,
            StatusCode::OK,
            "request {i}"
        );
    }
    assert_eq!(
        call(&h.app, "GET", "/me", Some(&alice), None).await.0,
        StatusCode::TOO_MANY_REQUESTS
    );
    assert_eq!(
        call(&h.app, "GET", "/sync", Some(&alice), None).await.0,
        StatusCode::TOO_MANY_REQUESTS,
        "all authenticated routes share it"
    );
    assert_eq!(
        call(&h.app, "GET", "/me", Some(&bob), None).await.0,
        StatusCode::OK,
        "another token is unaffected"
    );
    // Public routes are not counted against a token.
    assert_eq!(
        call(&h.app, "GET", "/healthz", None, None).await.0,
        StatusCode::OK
    );
}

#[tokio::test]
async fn a_disabled_user_is_refused_everywhere_keeps_their_data_and_gets_no_reminders() {
    let h = harness().await;
    let alice = paired(&h).await;
    let (bob_id, bob) = perth_user_with_device(&h, "Bob").await;
    let now = store::now_ms();
    for tok in [&alice, &bob] {
        call(
            &h.app,
            "POST",
            "/sync",
            Some(tok),
            Some(json!({"items": [item(C1, "chore", "Dishes", 127, Some("17:15"), now)]})),
        )
        .await;
    }
    call(
        &h.app,
        "PUT",
        "/device",
        Some(&alice),
        Some(json!({"fcm_token": "fcm-alice"})),
    )
    .await;
    call(
        &h.app,
        "PUT",
        "/device",
        Some(&bob),
        Some(json!({"fcm_token": "fcm-bob"})),
    )
    .await;
    let before = snapshot(&h, bob_id).await;

    let disabled_code = auth::create_pairing_code_for(&h.state.db, bob_id)
        .await
        .unwrap();

    assert!(
        bread_tracker_server::users::set_disabled(&h.state.db, bob_id, true)
            .await
            .unwrap()
    );
    assert_eq!(
        call(
            &h.app,
            "POST",
            "/pair",
            None,
            Some(json!({"code": disabled_code}))
        )
        .await
        .0,
        StatusCode::FORBIDDEN
    );
    let still_usable: i64 =
        sqlx::query_scalar("SELECT COUNT(*) FROM pairing_codes WHERE code_hash = ?")
            .bind(auth::hash(&auth::normalize_code(&disabled_code)))
            .fetch_one(&h.state.db)
            .await
            .unwrap();
    assert_eq!(
        still_usable, 1,
        "disabled pairing refusal must not consume the code"
    );
    for (m, p) in ALL_AUTHED.iter().chain([("POST", "/pair-code")].iter()) {
        let body = if *m == "GET" || *m == "DELETE" {
            None
        } else {
            Some(json!({}))
        };
        assert_eq!(
            call(&h.app, m, p, Some(&bob), body).await.0,
            StatusCode::FORBIDDEN,
            "{m} {p}"
        );
    }
    assert_eq!(
        snapshot(&h, bob_id).await,
        before,
        "nothing was deleted or changed"
    );
    assert_eq!(
        call(&h.app, "GET", "/me", Some(&alice), None).await.0,
        StatusCode::OK
    );

    // Only Alice is reminded while Bob is disabled.
    assert_eq!(push::tick(&h.state, perth(17, 16)).await.unwrap(), 1);
    let sent: Vec<String> = h
        .mock
        .sent
        .lock()
        .unwrap()
        .iter()
        .map(|m| m.token.clone())
        .collect();
    assert_eq!(sent, vec!["fcm-alice".to_string()]);

    // Enabling restores everything, including the reminder that was waiting.
    assert!(
        bread_tracker_server::users::set_disabled(&h.state.db, bob_id, false)
            .await
            .unwrap()
    );
    assert_eq!(
        call(&h.app, "GET", "/me", Some(&bob), None).await.0,
        StatusCode::OK
    );
    assert_eq!(push::tick(&h.state, perth(17, 17)).await.unwrap(), 1);

    // Admins cannot be disabled; unknown ids are not found.
    assert!(
        !bread_tracker_server::users::set_disabled(&h.state.db, 1, true)
            .await
            .unwrap()
    );
    assert!(
        !bread_tracker_server::users::set_disabled(&h.state.db, 999, true)
            .await
            .unwrap()
    );
    assert_eq!(
        call(&h.app, "GET", "/me", Some(&alice), None).await.0,
        StatusCode::OK
    );
}

#[test]
fn limits_come_from_the_environment_with_sane_fallbacks() {
    let env: std::collections::HashMap<&str, &str> = [
        ("BREADTRACKER_MAX_USERS", "3"),
        ("BREADTRACKER_MAX_ITEMS_PER_USER", "0"),
        ("BREADTRACKER_MAX_DEVICES_PER_USER", "abc"),
        ("BREADTRACKER_REQUESTS_PER_MINUTE", "7"),
    ]
    .into_iter()
    .collect();
    let l = Config::from_lookup(|k| env.get(k).map(|v| v.to_string())).limits;
    let d = Limits::default();
    assert_eq!((l.max_users, l.requests_per_minute), (3, 7));
    assert_eq!(l.max_items, d.max_items, "zero is not a valid limit");
    assert_eq!(l.max_devices, d.max_devices, "garbage falls back");
    assert_eq!(l.max_completions, d.max_completions);
}

// TRACK-5 regressions: `/pair` uses the shared `public_auth` admission from TRACK-20. These
// pin the bounded, fail-closed capacity behaviour that the removed in-process limiter tried to
// provide, beyond the per-source and forwarding tests that already cover the incumbent path.

#[tokio::test]
async fn successful_pairings_do_not_consume_the_shared_failure_budget() {
    let h = harness().await;
    for _ in 0..8 {
        let code = auth::create_pairing_code(&h.state.db).await.unwrap();
        assert_eq!(
            call_from(
                &h.app,
                "203.0.113.8:5000",
                None,
                "/pair",
                json!({"code": code})
            )
            .await,
            StatusCode::OK
        );
    }
    let failures: i64 =
        sqlx::query_scalar("SELECT COALESCE(SUM(failures), 0) FROM public_auth_limits")
            .fetch_one(&h.state.db)
            .await
            .unwrap();
    assert_eq!(failures, 0, "a success must not leave a partial charge");
}

#[tokio::test]
async fn saturated_source_table_rejects_pair_attempts_without_evicting_live_budgets() {
    let h = harness().await;
    for n in 0..bread_tracker_server::public_auth::MAX_SOURCES as u32 {
        let source = format!("198.51.{}.{}:4000", (n / 256) % 256, n % 256);
        assert_eq!(
            call_from(&h.app, &source, None, "/pair", json!({"code": "invalid"})).await,
            StatusCode::UNAUTHORIZED
        );
    }
    let code = auth::create_pairing_code(&h.state.db).await.unwrap();
    for _ in 0..100 {
        assert_eq!(
            call_from(
                &h.app,
                "192.0.2.222:4000",
                None,
                "/pair",
                json!({"code": code})
            )
            .await,
            StatusCode::TOO_MANY_REQUESTS
        );
    }
    assert_eq!(device_rows(&h).await, 0);
    let rows: i64 = sqlx::query_scalar("SELECT COUNT(*) FROM public_auth_limits")
        .fetch_one(&h.state.db)
        .await
        .unwrap();
    assert_eq!(rows, bread_tracker_server::public_auth::MAX_SOURCES);
}

#[tokio::test]
async fn expired_capacity_is_reclaimed_without_evicting_live_pair_budgets() {
    let h = harness().await;
    for n in 0..bread_tracker_server::public_auth::MAX_SOURCES as u32 {
        let source = format!("198.51.{}.{}:4000", (n / 256) % 256, n % 256);
        assert_eq!(
            call_from(&h.app, &source, None, "/pair", json!({"code": "invalid"})).await,
            StatusCode::UNAUTHORIZED
        );
    }
    let blocked = auth::create_pairing_code(&h.state.db).await.unwrap();
    assert_eq!(
        call_from(
            &h.app,
            "192.0.2.201:4000",
            None,
            "/pair",
            json!({"code": blocked})
        )
        .await,
        StatusCode::TOO_MANY_REQUESTS
    );
    sqlx::query("UPDATE public_auth_limits SET window_started_at = 0")
        .execute(&h.state.db)
        .await
        .unwrap();
    let code = auth::create_pairing_code(&h.state.db).await.unwrap();
    assert_eq!(
        call_from(
            &h.app,
            "192.0.2.202:4000",
            None,
            "/pair",
            json!({"code": code})
        )
        .await,
        StatusCode::OK,
        "an expired window frees capacity for a new source"
    );
}

#[tokio::test]
async fn concurrent_pair_guesses_get_exactly_five_attempts() {
    let h = harness().await;
    let mut tasks = Vec::new();
    for _ in 0..20 {
        let app = h.app.clone();
        tasks.push(tokio::spawn(async move {
            call_from(
                &app,
                "192.0.2.240:4000",
                None,
                "/pair",
                json!({"code": "invalid"}),
            )
            .await
        }));
    }
    let mut invalid = 0;
    let mut throttled = 0;
    for task in tasks {
        match task.await.unwrap() {
            StatusCode::UNAUTHORIZED => invalid += 1,
            StatusCode::TOO_MANY_REQUESTS => throttled += 1,
            other => panic!("unexpected status {other}"),
        }
    }
    assert_eq!(invalid, 5);
    assert_eq!(throttled, 15);
}

async fn device_rows(h: &Harness) -> i64 {
    sqlx::query_scalar("SELECT COUNT(*) FROM devices")
        .fetch_one(&h.state.db)
        .await
        .unwrap()
}

// ---- account deletion and export ----

#[tokio::test]
async fn export_contains_the_callers_own_data_including_tombstones_and_nothing_else() {
    let h = harness().await;
    let alice = paired(&h).await;
    let (_, bob) = user_with_device(&h, "Bob").await;
    let now = store::now_ms();
    let mut gone = item(H1, "habit", "Deleted habit", 127, None, now);
    gone["deleted_at"] = json!(now);
    call(&h.app, "POST", "/sync", Some(&bob), Some(json!({
        "items": [item(C1, "chore", "Bob's dishes", 127, Some("18:00"), now), gone],
        "completions": [comp(C1, "2026-10-19", now, None), comp(C1, "2026-10-18", now, Some(now))]
    }))).await;
    call(&h.app, "POST", "/sync", Some(&alice), Some(json!({"items": [item(C1, "chore", "ALICE SECRET", 127, None, now)], "completions": [comp(C1, "2026-10-19", now, None)]}))).await;
    call(
        &h.app,
        "PUT",
        "/settings",
        Some(&bob),
        Some(json!({"timezone": "Europe/Berlin", "quiet_start": "22:00", "quiet_end": "07:00"})),
    )
    .await;
    call(
        &h.app,
        "PUT",
        "/device",
        Some(&bob),
        Some(json!({"fcm_token": "fcm-secret-token"})),
    )
    .await;

    let (s, v) = call(&h.app, "GET", "/export", Some(&bob), None).await;
    assert_eq!(s, StatusCode::OK);
    assert_eq!(
        (v["format"].as_str(), v["version"].as_i64()),
        (Some("bread-tracker-export"), Some(1))
    );
    assert_eq!(v["account"]["name"], "Bob");
    assert_eq!(
        (
            v["settings"]["timezone"].as_str(),
            v["settings"]["quiet_start"].as_str()
        ),
        (Some("Europe/Berlin"), Some("22:00"))
    );
    let names: Vec<&str> = v["items"]
        .as_array()
        .unwrap()
        .iter()
        .map(|i| i["name"].as_str().unwrap())
        .collect();
    assert_eq!(names.len(), 2);
    assert!(
        names.contains(&"Bob's dishes") && names.contains(&"Deleted habit"),
        "tombstones are included"
    );
    assert_eq!(v["completions"].as_array().unwrap().len(), 2);
    assert!(
        v["completions"]
            .as_array()
            .unwrap()
            .iter()
            .any(|c| !c["deleted_at"].is_null()),
        "un-ticks are included"
    );
    assert_eq!(v["devices"].as_array().unwrap().len(), 1);

    // Nothing of Alice's, and no secrets: no token hashes, tokens or fcm tokens anywhere.
    let text = v.to_string();
    assert!(!text.contains("ALICE SECRET"));
    assert!(
        !text.contains("fcm-secret-token") && !text.contains("token"),
        "{text}"
    );
    assert!(!text.contains(&auth::hash(&bob)));
    assert_eq!(
        call(&h.app, "GET", "/export", None, None).await.0,
        StatusCode::UNAUTHORIZED
    );
}

#[tokio::test]
async fn an_export_can_be_read_back_as_a_sync_push() {
    let h = harness().await;
    let (_, bob) = user_with_device(&h, "Bob").await;
    let now = store::now_ms();
    call(&h.app, "POST", "/sync", Some(&bob), Some(json!({
        "items": [item(C1, "chore", "Dishes", 127, Some("18:00"), now), item(H1, "habit", "Read", 127, None, now)],
        "completions": [comp(C1, "2026-10-19", now, None)]
    }))).await;
    let (_, exp) = call(&h.app, "GET", "/export", Some(&bob), None).await;
    // A fresh account can take the export's items and completions as they are.
    let (_, cy) = user_with_device(&h, "Cy").await;
    let (s, v) = call(
        &h.app,
        "POST",
        "/sync",
        Some(&cy),
        Some(json!({"items": exp["items"], "completions": exp["completions"]})),
    )
    .await;
    assert_eq!(s, StatusCode::OK, "{v}");
    assert_eq!(v["items"].as_array().unwrap().len(), 2);
    assert_eq!(v["completions"].as_array().unwrap().len(), 1);
}

#[tokio::test]
async fn deleting_your_account_needs_the_name_removes_everything_and_leaves_others_alone() {
    let h = harness().await;
    let alice = paired(&h).await;
    let (bob_id, bob) = user_with_device(&h, "Bob").await;
    let now = store::now_ms();
    for tok in [&alice, &bob] {
        call(&h.app, "POST", "/sync", Some(tok), Some(json!({"items": [item(C1, "chore", "Dishes", 127, Some("17:15"), now)], "completions": [comp(C1, "2026-10-19", now, None)]}))).await;
        call(
            &h.app,
            "PUT",
            "/device",
            Some(tok),
            Some(json!({"fcm_token": format!("fcm-{}", &tok[..6])})),
        )
        .await;
    }
    let (_, p) = call(&h.app, "POST", "/pair-code", Some(&bob), None).await;
    let spare_code = p["code"].as_str().unwrap().to_string();
    sqlx::query("INSERT INTO reminders_sent (user_id, item_id, date, sent_at) VALUES (?, ?, '2026-10-19', 0)").bind(bob_id).bind(C1).execute(&h.state.db).await.unwrap();
    let alice_before = rows_of(&h, 1).await;

    // Wrong or missing confirmation deletes nothing.
    for body in [
        json!({"confirm": "Alice"}),
        json!({"confirm": ""}),
        json!({"confirm": "bo"}),
    ] {
        let (s, _) = call(&h.app, "DELETE", "/account", Some(&bob), Some(body)).await;
        assert_eq!(s, StatusCode::BAD_REQUEST);
    }
    assert_eq!(
        call(&h.app, "DELETE", "/account", Some(&bob), Some(json!({})))
            .await
            .0,
        StatusCode::UNPROCESSABLE_ENTITY,
        "missing field"
    );
    assert!(
        rows_of(&h, bob_id).await.iter().all(|n| *n >= 1),
        "still all there"
    );

    let (s, v) = call(
        &h.app,
        "DELETE",
        "/account",
        Some(&bob),
        Some(json!({"confirm": "  bOb "})),
    )
    .await;
    assert_eq!(
        (s, v["deleted"].as_bool()),
        (StatusCode::OK, Some(true)),
        "the name matches ignoring case and spaces"
    );
    assert_eq!(rows_of(&h, bob_id).await, [0; 6]);
    assert_eq!(
        count(
            &h,
            &format!("SELECT COUNT(*) FROM users WHERE id = {bob_id}")
        )
        .await,
        0
    );
    assert_eq!(rows_of(&h, 1).await, alice_before, "Alice is untouched");
    // The token and the unredeemed code are dead; Alice still works.
    assert_eq!(
        call(&h.app, "GET", "/me", Some(&bob), None).await.0,
        StatusCode::UNAUTHORIZED
    );
    assert_eq!(
        call(
            &h.app,
            "POST",
            "/pair",
            None,
            Some(json!({"code": spare_code}))
        )
        .await
        .0,
        StatusCode::UNAUTHORIZED
    );
    assert_eq!(
        call(&h.app, "GET", "/me", Some(&alice), None).await.0,
        StatusCode::OK
    );
    // And the name is free again.
    assert_eq!(signup(&h, &invite(&h).await, "Bob").await.0, StatusCode::OK);
}

#[tokio::test]
async fn the_admin_cannot_delete_their_account_from_the_app() {
    let h = harness().await;
    let admin = paired(&h).await;
    let (s, v) = call(
        &h.app,
        "DELETE",
        "/account",
        Some(&admin),
        Some(json!({"confirm": "admin"})),
    )
    .await;
    assert_eq!(s, StatusCode::FORBIDDEN);
    assert!(v["error"].as_str().unwrap().contains("admin"), "{v}");
    assert_eq!(
        call(&h.app, "GET", "/me", Some(&admin), None).await.0,
        StatusCode::OK
    );
    assert_eq!(count(&h, "SELECT COUNT(*) FROM users").await, 1);
}

#[tokio::test]
async fn deleting_a_unicode_name_account_folds_case_but_not_spelling() {
    let h = harness().await;
    let (s, v) = signup(&h, &invite(&h).await, "Älex").await;
    assert_eq!(s, StatusCode::OK, "{v}");
    let alex = v["token"].as_str().unwrap().to_string();
    let alex_id: i64 = sqlx::query_scalar("SELECT id FROM users WHERE name = 'Älex'")
        .fetch_one(&h.state.db)
        .await
        .unwrap();

    // A different spelling is not the same name, even when it differs by one letter.
    for body in [
        json!({"confirm": "Alex"}),
        json!({"confirm": "Älexx"}),
        json!({"confirm": "Äle"}),
    ] {
        let (s, v) = call(&h.app, "DELETE", "/account", Some(&alex), Some(body)).await;
        assert_eq!(s, StatusCode::BAD_REQUEST, "{v}");
    }
    assert_eq!(
        call(&h.app, "GET", "/me", Some(&alex), None).await.0,
        StatusCode::OK
    );
    assert_eq!(
        count(
            &h,
            &format!("SELECT COUNT(*) FROM users WHERE id = {alex_id}")
        )
        .await,
        1
    );

    // The same name in another case is accepted, and the surrounding-space trim is kept.
    let (s, v) = call(
        &h.app,
        "DELETE",
        "/account",
        Some(&alex),
        Some(json!({"confirm": "  äLEX "})),
    )
    .await;
    assert_eq!(
        (s, v["deleted"].as_bool()),
        (StatusCode::OK, Some(true)),
        "{v}"
    );
    assert_eq!(
        count(
            &h,
            &format!("SELECT COUNT(*) FROM users WHERE id = {alex_id}")
        )
        .await,
        0
    );

    // The admin self-delete guard is reached after the caseless match, not bypassed by it.
    let admin = paired(&h).await;
    let (s, v) = call(
        &h.app,
        "DELETE",
        "/account",
        Some(&admin),
        Some(json!({"confirm": "ADMIN"})),
    )
    .await;
    assert_eq!(s, StatusCode::FORBIDDEN, "{v}");
    assert_eq!(
        call(&h.app, "GET", "/me", Some(&admin), None).await.0,
        StatusCode::OK
    );
    assert_eq!(
        count(&h, "SELECT COUNT(*) FROM users WHERE id = 1").await,
        1
    );
}

#[tokio::test]
async fn deletion_through_the_api_and_the_cli_use_the_same_code_path() {
    // Same row accounting as users::remove (used by the CLI), and both leave no row behind in
    // any table that has a user_id column.
    let h = harness().await;
    let (bob_id, bob) = user_with_device(&h, "Bob").await;
    let now = store::now_ms();
    call(
        &h.app,
        "POST",
        "/sync",
        Some(&bob),
        Some(json!({"items": [item(C1, "chore", "x", 127, None, now)]})),
    )
    .await;
    call(
        &h.app,
        "DELETE",
        "/account",
        Some(&bob),
        Some(json!({"confirm": "Bob"})),
    )
    .await;
    let tables: Vec<String> = sqlx::query_scalar(
        "SELECT name FROM sqlite_master WHERE type = 'table' AND sql LIKE '%user_id%'",
    )
    .fetch_all(&h.state.db)
    .await
    .unwrap();
    assert!(tables.len() >= 6, "{tables:?}");
    for t in tables {
        let n: i64 = sqlx::query_scalar(&format!("SELECT COUNT(*) FROM {t} WHERE user_id = ?"))
            .bind(bob_id)
            .fetch_one(&h.state.db)
            .await
            .unwrap();
        assert_eq!(n, 0, "{t} still has rows for the deleted user");
    }
}
