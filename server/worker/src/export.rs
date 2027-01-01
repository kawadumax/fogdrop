//! Owner-scoped, read-only export pages. OAuth session material is never exported.
use serde::Deserialize;
use serde_json::{Value, json};
use worker::{Env, Method, Request, Response};

use crate::{ApiError, ApiResult, NOT_FOUND, json_response, mastodon_oauth, unsupported};

pub const PREFIX: &str = "/api/v1/export/";
const LIMIT: usize = 16;
const INVALID: ApiError = ApiError(400, "export_invalid", "Invalid export request");
const INTERNAL: ApiError = ApiError(500, "export_invalid_data", "Backup data could not be read");

const FOGS: &str = "SELECT id AS key, json_object('id',id,'body',body,
    'created_at_ms',created_at_ms,'updated_at_ms',updated_at_ms,'revision',revision,
    'images',json(coalesce(images_json,'[]')),'source_id',source_id,'source_ref',source_ref) AS data FROM fogs
    WHERE owner_id=?1 AND deleted_at_ms IS NULL";
const DROPS: &str = "SELECT id AS key, json_object('id',id,'title',title,'body',body,
    'tags',json(tags_json),'aliases',json(aliases_json),'is_bookmarked',is_bookmarked,'created_at_ms',created_at_ms,
    'updated_at_ms',updated_at_ms,'revision',revision) AS data FROM drops
    WHERE owner_id=?1 AND deleted_at_ms IS NULL";
const DAILY: &str = "SELECT n.local_date AS key,
    json_object('local_date',n.local_date,'drop_id',n.drop_id) AS data
    FROM daily_notes n JOIN drops d ON n.owner_id=d.owner_id AND n.drop_id=d.id
    WHERE n.owner_id=?1 AND d.deleted_at_ms IS NULL";
const ACTIVITY: &str = "SELECT a.event_id AS key, json_object('event_id',a.event_id,
    'drop_id',a.drop_id,'kind',a.kind,'occurred_at_ms',a.occurred_at_ms) AS data
    FROM drop_activity a JOIN drops d ON a.owner_id=d.owner_id AND a.drop_id=d.id
    WHERE a.owner_id=?1 AND d.deleted_at_ms IS NULL";
const SOURCES: &str = "SELECT json_array(source_id,external_id) AS key,
    json_object('source_id',source_id,'external_id',external_id,'day',day,
    'payload_version',payload_version,'payload',json(payload),'updated_at_ms',updated_at_ms) AS data
    FROM source_entries WHERE owner_id=?1";
const MASTODON_SETTINGS: &str = "SELECT json_array(origin,account_id) AS key,
    json_object('origin',origin,'account_id',account_id,'username',username,
    'activated_ms',activated_ms,'enabled',enabled) AS data
    FROM mastodon_archive_settings WHERE owner_id=?1";
const MASTODON: &str = "SELECT json_array(origin,account_id,post_id) AS key,
    json_object('origin',origin,'account_id',account_id,'post_id',post_id,
    'post',json(payload)) AS data FROM mastodon_archive WHERE owner_id=?1";

#[derive(Deserialize)]
struct BackupRow {
    key: String,
    data: String,
}

pub async fn route(env: &Env, owner: &str, section: &str, req: &Request) -> ApiResult<Response> {
    if req.method() != Method::Get {
        return unsupported("GET");
    }
    if req.headers().get("X-Fogdrop-Export")?.as_deref() != Some("1")
        || req
            .headers()
            .get("Sec-Fetch-Site")?
            .is_some_and(|site| site != "same-origin")
    {
        return Err(ApiError(403, "export_forbidden", "Export requires Fogdrop"));
    }
    let db = env.d1("DB")?;
    if section == "mastodon-image" {
        return mastodon_oauth::export_image(env, &db, owner, req).await;
    }
    let select = match section {
        "fogs" => FOGS,
        "drops" => DROPS,
        "daily_notes" => DAILY,
        "drop_activity" => ACTIVITY,
        "source_entries" => SOURCES,
        "mastodon_archive" => MASTODON,
        "mastodon_archive_settings" => MASTODON_SETTINGS,
        _ => return Err(NOT_FOUND),
    };
    let url = req.url()?;
    let mut after = None;
    for (key, value) in url.query_pairs() {
        if key != "after" || after.is_some() || value.is_empty() || value.len() > 2048 {
            return Err(INVALID);
        }
        after = Some(value.into_owned());
    }
    // Only the static table mapping above becomes SQL. Caller values are bound.
    let sql = format!("SELECT key,data FROM ({select}) WHERE key>?2 ORDER BY key LIMIT ?3");
    let rows: Vec<BackupRow> = db
        .prepare(sql)
        .bind(&[
            owner.into(),
            after.as_deref().unwrap_or("").into(),
            ((LIMIT + 1) as f64).into(),
        ])?
        .all()
        .await?
        .results()?;
    let next = (rows.len() > LIMIT).then(|| rows[LIMIT - 1].key.as_str());
    let mut items = Vec::with_capacity(rows.len().min(LIMIT));
    for row in rows.iter().take(LIMIT) {
        let mut data: Value = serde_json::from_str(&row.data).map_err(|_| INTERNAL)?;
        if section == "mastodon_archive" && !data["post"].is_null() {
            let projected = mastodon_oauth::export_post(data["post"].take())?;
            data["post"] = projected;
        }
        items.push(data);
    }
    Ok(json_response(200, &json!({"items": items, "next": next}))?)
}
