//! TRACK-112: a day scored perfect is persisted once the day has ended, so weekday edits,
//! deactivation and deletes cannot revoke the bonus (and cannot create one retroactively).
//!
//! Freezing is keyed to the user's real local today, so these tests use dates relative to it
//! (the in-memory user's timezone is UTC) rather than the fixed historical dates the
//! ledger-parity suite uses.

use bread_tracker_server::model::{Completion, Item};
use bread_tracker_server::{db, store::UserDb};
use chrono::{Datelike, Duration, NaiveDate};

fn day(offset: i64) -> NaiveDate {
    chrono::Utc::now().date_naive() + Duration::days(offset)
}

fn ds(offset: i64) -> String {
    day(offset).format("%Y-%m-%d").to_string()
}

fn item(id: &str, weekdays: i64, updated_at: i64) -> Item {
    Item {
        id: id.to_string(),
        kind: "chore".to_string(),
        name: id.to_string(),
        weekdays,
        remind_time: None,
        points: 10,
        due_date: None,
        sort: 0,
        active: true,
        updated_at,
        deleted_at: None,
        created_on: Some(ds(-5)),
        created_by: None,
        permission_override: None,
        effective_permission: None,
        seq: 0,
    }
}

fn comp(item_id: &str, offset: i64, updated_at: i64) -> Completion {
    Completion {
        item_id: item_id.to_string(),
        date: ds(offset),
        completed_at: updated_at,
        updated_at,
        deleted_at: None,
        seq: 0,
    }
}

fn bit(offset: i64) -> i64 {
    1 << day(offset).weekday().num_days_from_monday()
}

#[tokio::test]
async fn weekday_edit_deactivation_and_delete_cannot_revoke_a_scored_perfect_day() {
    let db = db::connect_memory().await.unwrap();
    let user = UserDb::new(&db, 1);
    let today = day(0);

    // Two ended perfect days land in one push; both are scored by that write.
    user.apply_push(
        &[item("a", 127, 10)],
        &[comp("a", -2, 10), comp("a", -1, 10)],
    )
    .await
    .unwrap();
    let stats = user.stats(today).await.unwrap();
    assert_eq!(stats.perfect_days, vec![ds(-2), ds(-1)]);
    assert_eq!(stats.xp, 20 + 100);

    // A weekday edit that unschedules both days changes nothing scored.
    let mut edited = item("a", 127 & !bit(-2) & !bit(-1), 200);
    user.apply_push(std::slice::from_mut(&mut edited), &[])
        .await
        .unwrap();
    let stats = user.stats(today).await.unwrap();
    assert_eq!(
        stats.perfect_days,
        vec![ds(-2), ds(-1)],
        "weekday edit revoked a bonus"
    );
    assert_eq!(stats.xp, 120);

    // Neither does deactivating the item.
    edited.active = false;
    edited.updated_at = 300;
    user.apply_push(std::slice::from_ref(&edited), &[])
        .await
        .unwrap();
    let stats = user.stats(today).await.unwrap();
    assert_eq!(
        stats.perfect_days,
        vec![ds(-2), ds(-1)],
        "deactivation revoked a bonus"
    );
    assert_eq!(stats.xp, 120);

    // Deleting drops the item's own completion XP (unchanged rule) but not the scored bonus.
    edited.deleted_at = Some(400);
    edited.updated_at = 400;
    user.apply_push(std::slice::from_ref(&edited), &[])
        .await
        .unwrap();
    let stats = user.stats(today).await.unwrap();
    assert_eq!(
        stats.perfect_days,
        vec![ds(-2), ds(-1)],
        "delete revoked a bonus"
    );
    assert_eq!(
        stats.xp, 100,
        "two scored bonuses, item XP dropped with the item"
    );
}

#[tokio::test]
async fn a_weekday_edit_cannot_create_a_perfect_day_retroactively() {
    let db = db::connect_memory().await.unwrap();
    let user = UserDb::new(&db, 1);
    let today = day(0);

    // a is undone yesterday, so yesterday is not perfect when it is scored; two days ago
    // both items are done and it is.
    user.apply_push(
        &[item("a", 127, 10), item("b", 127, 10)],
        &[comp("a", -2, 10), comp("b", -2, 10), comp("b", -1, 10)],
    )
    .await
    .unwrap();
    assert_eq!(user.stats(today).await.unwrap().perfect_days, vec![ds(-2)]);

    // Removing a from yesterday's schedule would make yesterday perfect under the live
    // rules, but yesterday is already scored not-perfect.
    let mut edited = item("a", 127 & !bit(-1), 200);
    edited.updated_at = 200;
    user.apply_push(std::slice::from_mut(&mut edited), &[])
        .await
        .unwrap();
    let stats = user.stats(today).await.unwrap();
    assert_eq!(
        stats.perfect_days,
        vec![ds(-2)],
        "a weekday edit created a perfect day retroactively"
    );
}

#[tokio::test]
async fn today_stays_live_while_ended_days_are_settled() {
    let db = db::connect_memory().await.unwrap();
    let user = UserDb::new(&db, 1);
    let today = day(0);

    user.apply_push(
        &[item("a", 127, 10)],
        &[comp("a", -1, 10), comp("a", 0, 10)],
    )
    .await
    .unwrap();
    let stats = user.stats(today).await.unwrap();
    assert_eq!(stats.perfect_days, vec![ds(-1), ds(0)]);

    // Unscheduling today removes today's live bonus but not yesterday's scored one.
    let mut edited = item("a", 127 & !bit(0), 200);
    user.apply_push(std::slice::from_mut(&mut edited), &[])
        .await
        .unwrap();
    let stats = user.stats(today).await.unwrap();
    assert_eq!(
        stats.perfect_days,
        vec![ds(-1)],
        "today must stay live-scored"
    );
    assert_eq!(stats.xp, 20 + 50);

    edited.weekdays = 127;
    edited.updated_at = 300;
    user.apply_push(std::slice::from_ref(&edited), &[])
        .await
        .unwrap();
    let stats = user.stats(today).await.unwrap();
    assert_eq!(stats.perfect_days, vec![ds(-1), ds(0)]);
}

#[tokio::test]
async fn seeding_from_current_definitions_preserves_existing_perfect_days() {
    let db = db::connect_memory().await.unwrap();
    let user = UserDb::new(&db, 1);
    let today = day(0);

    user.apply_push(
        &[item("a", 127, 10)],
        &[comp("a", -2, 10), comp("a", -1, 10)],
    )
    .await
    .unwrap();
    assert_eq!(user.stats(today).await.unwrap().xp, 120);

    // Simulate the pre-0018 state (scored record cleared, account unseeded) and re-seed:
    // the seed must reproduce exactly the perfect days the old rules computed.
    sqlx::query("DELETE FROM stats_perfect_day WHERE user_id = 1")
        .execute(&db)
        .await
        .unwrap();
    sqlx::query(
        "UPDATE stats_state SET perfect_seeded = 0, perfect_through = NULL WHERE user_id = 1",
    )
    .execute(&db)
    .await
    .unwrap();
    user.seed_scored_perfect_days().await.unwrap();
    let (through, perfect) = user.scored_record().await.unwrap();
    assert_eq!(through.as_deref(), Some(ds(-1).as_str()));
    assert_eq!(perfect, vec![ds(-2), ds(-1)]);
    assert_eq!(
        user.stats(today).await.unwrap().xp,
        120,
        "seeding changed a score"
    );

    // And the seeded record then holds against a delete.
    let mut deleted = item("a", 127, 200);
    deleted.deleted_at = Some(200);
    user.apply_push(std::slice::from_ref(&deleted), &[])
        .await
        .unwrap();
    let stats = user.stats(today).await.unwrap();
    assert_eq!(stats.perfect_days, vec![ds(-2), ds(-1)]);
    assert_eq!(stats.xp, 100);
}

#[tokio::test]
async fn pull_carries_the_scored_record() {
    let db = db::connect_memory().await.unwrap();
    let user = UserDb::new(&db, 1);

    user.apply_push(
        &[item("a", 127, 10)],
        &[comp("a", -2, 10), comp("a", -1, 10)],
    )
    .await
    .unwrap();
    let pulled = user.pull(0).await.unwrap();
    assert_eq!(pulled.scored_through.as_deref(), Some(ds(-1).as_str()));
    assert_eq!(pulled.scored_perfect_days, vec![ds(-2), ds(-1)]);

    // A second write on a later day-boundary advances the watermark to yesterday.
    let mut edited = item("a", 127, 200);
    user.apply_push(std::slice::from_mut(&mut edited), &[])
        .await
        .unwrap();
    let pulled = user.pull(0).await.unwrap();
    assert_eq!(pulled.scored_through.as_deref(), Some(ds(-1).as_str()));
}
