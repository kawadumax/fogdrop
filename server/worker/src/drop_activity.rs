use super::{
    ApiResult, Cursor, json_response, no_content, page_parameters, read_json, time, unsupported,
};
use serde::{Deserialize, Serialize};
use worker::*;

const SETTINGS: &str = "/api/v1/drop-activity/settings";
const ENTRIES: &str = "/api/v1/drop-activity/entries";

#[derive(Deserialize, Serialize)]
#[serde(deny_unknown_fields)]
struct Settings {
    enabled: bool,
}

#[derive(Deserialize, Serialize)]
struct Entry {
    event_id: String,
    drop_id: String,
    kind: String,
    occurred_at_ms: u64,
    title: Option<String>,
    daily_date: Option<String>,
}

async fn enabled(db: &D1Database, owner: &str) -> ApiResult<bool> {
    let value = db.prepare(
        "SELECT enabled FROM source_settings WHERE owner_id = ?1 AND source_id = 'drop_activity'"
    ).bind(&[owner.into()])?.first::<u8>(Some("enabled")).await?;
    Ok(value == Some(1))
}

async fn list(db: &D1Database, owner: &str, req: &Request) -> ApiResult<Response> {
    let (limit, cursor) = page_parameters(req)?;
    let mut sql = String::from(
        "SELECT a.event_id, a.drop_id, a.kind, a.occurred_at_ms, d.title, n.local_date AS daily_date
         FROM drop_activity a JOIN drops d ON d.owner_id = a.owner_id AND d.id = a.drop_id
         LEFT JOIN daily_notes n ON n.owner_id = a.owner_id AND n.drop_id = a.drop_id
         WHERE a.owner_id = ?1 AND d.deleted_at_ms IS NULL
           AND EXISTS (SELECT 1 FROM source_settings s WHERE s.owner_id = a.owner_id
             AND s.source_id = 'drop_activity' AND s.enabled = 1)"
    );
    let mut values = vec![worker::wasm_bindgen::JsValue::from(owner)];
    if let Some(Cursor(_, stamp, id)) = cursor {
        sql.push_str(" AND (a.occurred_at_ms, a.event_id) < (?, ?)");
        values.push((stamp as f64).into());
        values.push(id.into());
    }
    sql.push_str(" ORDER BY a.occurred_at_ms DESC, a.event_id DESC LIMIT ?");
    values.push(((limit + 1) as f64).into());
    let stmt = db.prepare(sql).bind(&values)?;
    let mut items = stmt.all().await?.results::<Entry>()?;
    let more = items.len() > limit;
    items.truncate(limit);
    let next = more.then(|| {
        let last = items.last().expect("nonempty page");
        Cursor::encode_key(last.occurred_at_ms, &last.event_id)
    });
    Ok(json_response(
        200,
        &serde_json::json!({"items": items, "next_cursor": next}),
    )?)
}

pub fn handles(path: &str) -> bool {
    path == SETTINGS || path == ENTRIES
}

pub async fn route(
    db: &D1Database,
    owner: &str,
    path: &str,
    req: &mut Request,
) -> ApiResult<Response> {
    match (path, req.method()) {
        (SETTINGS, Method::Get) => Ok(json_response(
            200,
            &Settings {
                enabled: enabled(db, owner).await?,
            },
        )?),
        (SETTINGS, Method::Put) => {
            let settings: Settings = read_json(req).await?;
            db.prepare(
                "INSERT INTO source_settings(owner_id, source_id, enabled, configuration, revision, updated_at_ms)
                 VALUES (?1, 'drop_activity', ?2, '{}', 1, ?3)
                 ON CONFLICT(owner_id, source_id) DO UPDATE SET enabled = excluded.enabled,
                    revision = revision + 1, updated_at_ms = excluded.updated_at_ms
                 WHERE enabled <> excluded.enabled"
            ).bind(&[owner.into(), (if settings.enabled { 1.0 } else { 0.0 }).into(), time().into()])?.run().await?;
            no_content()
        }
        (ENTRIES, Method::Get) => list(db, owner, req).await,
        (SETTINGS, _) => unsupported("GET, PUT"),
        _ => unsupported("GET"),
    }
}
