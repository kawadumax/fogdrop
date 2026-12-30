//! The names each Fog refers to with `#tag` or `[[link]]` (#181), so a
//! Drop's Stream can find every Fog that refers to it, not only the ones
//! the app has loaded.
//!
//! The app sends the names it read from a Fog's body; the Worker keeps them
//! as name keys for the revision they came with. Fogs whose names are
//! missing or belong to an older revision are listed for the app to read
//! again.

use super::{
    ApiError, ApiResult, COLLECTION, Cursor, Fog, Page, json_response, no_content, parse_revision,
    read_json,
};
use crate::drop_names::name_key;
use serde::Deserialize;
use worker::*;

pub(crate) const REFERENCING: &str = "/api/v1/fogs/refs";
pub(crate) const PENDING: &str = "/api/v1/fogs/refs/pending";
const MAX_NAMES: usize = 256;
const MAX_KEY_BYTES: usize = 512;
const FOG_COLUMNS: &str =
    "f.id, f.body, f.created_at_ms, f.updated_at_ms, f.revision, f.images_json";
// The Fog is live at exactly this revision.
const CURRENT: &str = "EXISTS (SELECT 1 FROM fogs WHERE owner_id = ?1 AND id = ?2
    AND revision = ?3 AND deleted_at_ms IS NULL)";

/// The distinct name keys of [names], in order. Names that are blank or too
/// long are left out rather than refusing the Fog they came with.
pub(crate) fn keys(names: &[String]) -> Vec<String> {
    let mut keys: Vec<String> = Vec::new();
    for name in names {
        let key = name_key(name);
        if key.is_empty() || key.len() > MAX_KEY_BYTES || key.contains('\0') || keys.contains(&key)
        {
            continue;
        }
        keys.push(key);
        if keys.len() == MAX_NAMES {
            break;
        }
    }
    keys
}

/// Replaces the names of a Fog, for [revision] only. Returns false, and
/// changes nothing, when the Fog is deleted or at another revision.
pub(crate) async fn replace(
    db: &D1Database,
    owner: &str,
    fog_id: &str,
    revision: u64,
    names: &[String],
) -> ApiResult<bool> {
    let keys = serde_json::to_string(&keys(names))
        .map_err(|_| ApiError(500, "internal_error", "The request could not be completed"))?;
    let bind = |stmt: D1PreparedStatement, extra: Option<&str>| {
        let mut values = vec![owner.into(), fog_id.into(), (revision as f64).into()];
        if let Some(extra) = extra {
            values.push(extra.into());
        }
        stmt.bind(&values)
    };
    let clear = bind(
        db.prepare(format!(
            "DELETE FROM fog_refs WHERE owner_id = ?1 AND fog_id = ?2 AND {CURRENT}"
        )),
        None,
    )?;
    let insert = bind(
        db.prepare(format!(
            "INSERT INTO fog_refs (owner_id, fog_id, name_key)
             SELECT ?1, ?2, value FROM json_each(?4) WHERE {CURRENT}
             ON CONFLICT DO NOTHING"
        )),
        Some(&keys),
    )?;
    let state = bind(
        db.prepare(format!(
            "INSERT INTO fog_ref_state (owner_id, fog_id, revision)
             SELECT ?1, ?2, ?3 WHERE {CURRENT}
             ON CONFLICT(owner_id, fog_id) DO UPDATE SET revision = excluded.revision
             RETURNING revision"
        )),
        None,
    )?;
    let results = db.batch(vec![clear, insert, state]).await?;
    Ok(!results[2].results::<serde_json::Value>()?.is_empty())
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct PutRefs {
    refs: Vec<String>,
}

/// `PUT /api/v1/fogs/{id}/refs` with `If-Match`: the names read again from
/// that revision of the Fog.
pub(crate) async fn put(
    db: &D1Database,
    owner: &str,
    fog_id: &str,
    request: &mut Request,
) -> ApiResult<Response> {
    let revision = parse_revision(request.headers().get("If-Match")?.as_deref())?;
    let data: PutRefs = read_json(request).await?;
    if replace(db, owner, fog_id, revision, &data.refs).await? {
        return no_content();
    }
    Err(ApiError(
        412,
        "revision_conflict",
        "The Fog changed; read it again before sending its names",
    ))
}

fn query(request: &Request, allowed: &[&str]) -> ApiResult<Vec<(String, String)>> {
    let mut seen = Vec::new();
    for (key, value) in request.url()?.query_pairs() {
        if !allowed.contains(&key.as_ref()) || seen.iter().any(|(k, _)| k == &key) {
            return Err(ApiError(
                400,
                "invalid_query",
                "Unknown or duplicate query parameter",
            ));
        }
        seen.push((key.into_owned(), value.into_owned()));
    }
    Ok(seen)
}

fn limit(value: Option<&str>) -> ApiResult<usize> {
    value.map_or(Ok(30), |value| {
        value
            .parse::<usize>()
            .ok()
            .filter(|x| (1..=100).contains(x))
            .ok_or(ApiError(
                400,
                "invalid_limit",
                "Limit must be between 1 and 100",
            ))
    })
}

fn get<'a>(pairs: &'a [(String, String)], key: &str) -> Option<&'a str> {
    pairs
        .iter()
        .find(|(k, _)| k == key)
        .map(|(_, v)| v.as_str())
}

/// `GET /api/v1/fogs/refs?name=…`: live Fogs whose current revision refers
/// to the name, newest first, in timeline pages.
pub(crate) async fn referencing(
    db: &D1Database,
    owner: &str,
    request: &Request,
) -> ApiResult<Response> {
    let pairs = query(request, &["name", "limit", "cursor"])?;
    let key = name_key(get(&pairs, "name").unwrap_or_default());
    if key.is_empty() {
        return Err(ApiError(400, "invalid_name", "Give a name to look up"));
    }
    let limit = limit(get(&pairs, "limit"))?;
    let cursor = get(&pairs, "cursor").map(Cursor::decode).transpose()?;
    let mut sql = format!(
        "SELECT {FOG_COLUMNS} FROM fogs f
         JOIN fog_refs r ON r.owner_id = f.owner_id AND r.fog_id = f.id
         JOIN fog_ref_state s ON s.owner_id = f.owner_id AND s.fog_id = f.id
           AND s.revision = f.revision
         WHERE f.owner_id = ?1 AND r.name_key = ?2 AND f.deleted_at_ms IS NULL"
    );
    let mut values = vec![owner.into(), key.into()];
    if let Some(Cursor(_, stamp, id)) = cursor {
        sql.push_str(" AND (f.created_at_ms, f.id) < (?3, ?4)");
        values.push((stamp as f64).into());
        values.push(id.into());
    }
    sql.push_str(&format!(
        " ORDER BY f.created_at_ms DESC, f.id DESC LIMIT ?{}",
        values.len() + 1
    ));
    values.push(((limit + 1) as f64).into());
    let mut items = db
        .prepare(sql)
        .bind(&values)?
        .all()
        .await?
        .results::<Fog>()?;
    let more = items.len() > limit;
    items.truncate(limit);
    let next_cursor = more.then(|| Cursor::encode(items.last().expect("page is nonempty")));
    Ok(json_response(
        200,
        &Page {
            items,
            next_cursor,
            read_only_ids: Vec::new(),
        },
    )?)
}

/// `GET /api/v1/fogs/refs/pending`: live Fogs whose names are missing or
/// belong to an older revision, newest first, for the app to read again.
pub(crate) async fn pending(
    db: &D1Database,
    owner: &str,
    request: &Request,
) -> ApiResult<Response> {
    let pairs = query(request, &["limit"])?;
    let limit = limit(get(&pairs, "limit"))?;
    let items = db
        .prepare(format!(
            "SELECT {FOG_COLUMNS} FROM fogs f
             WHERE f.owner_id = ?1 AND f.deleted_at_ms IS NULL AND NOT EXISTS (
                 SELECT 1 FROM fog_ref_state s
                 WHERE s.owner_id = f.owner_id AND s.fog_id = f.id AND s.revision = f.revision
             )
             ORDER BY f.created_at_ms DESC, f.id DESC LIMIT ?2"
        ))
        .bind(&[owner.into(), (limit as f64).into()])?
        .all()
        .await?
        .results::<Fog>()?;
    Ok(json_response(
        200,
        &Page {
            items,
            next_cursor: None,
            read_only_ids: Vec::new(),
        },
    )?)
}

/// The Fog id of `/api/v1/fogs/{id}/refs`.
pub(crate) fn item_path(path: &str) -> Option<&str> {
    path.strip_prefix(COLLECTION)?
        .strip_prefix('/')?
        .strip_suffix("/refs")
        .filter(|id| !id.contains('/'))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn keys_are_distinct_normalized_and_bounded() {
        let names = vec![
            "Beans".to_owned(),
            "#beans".to_owned(),
            "  ".to_owned(),
            "Tea".to_owned(),
            "x".repeat(513),
        ];
        assert_eq!(keys(&names), vec!["beans", "tea"]);
        let many: Vec<String> = (0..300).map(|i| format!("n{i}")).collect();
        assert_eq!(keys(&many).len(), MAX_NAMES);
    }

    #[test]
    fn item_paths_name_one_fog() {
        let id = "44444444-4444-4444-8444-444444442f58";
        assert_eq!(item_path(&format!("/api/v1/fogs/{id}/refs")), Some(id));
        assert_eq!(item_path("/api/v1/fogs/refs"), None);
        assert_eq!(item_path("/api/v1/fogs/a/b/refs"), None);
    }
}
