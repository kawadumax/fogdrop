//! Importing a backup ZIP into a running server (#19).
//!
//! The app reads the ZIP, asks [check] how each item stands on the server,
//! decides with the owner what to write, and sends the writes to [apply] in
//! small batches. Every write names the state it expects (absent, a live
//! revision, or a deleted revision), so an item that changed in between is
//! reported back as stale rather than overwritten. Writing the same batch
//! twice leaves the same result, which lets an import that stopped halfway
//! run again. Nothing here removes data.
use serde::Deserialize;
use serde_json::{Value, json};
use worker::wasm_bindgen::JsValue;
use worker::{D1Database, D1PreparedStatement, Env, Method, Request, Response};

use crate::{
    ApiError, ApiResult, MAX_REVISION, NOT_FOUND, drop_names::name_key, drops, fingerprint, images,
    json_response, mastodon_oauth, no_content, read_bounded_json, time, unsupported, valid_id,
    validate_body,
};

pub const PREFIX: &str = "/api/v1/import/";
const MAX_IDS: usize = 100;
const MAX_OPS: usize = 32;
const MAX_DATE: u64 = 253_402_300_799_999;
const JSON_LIMIT: usize = 1024 * 1024;
const INVALID: ApiError = ApiError(422, "import_invalid", "The import request is invalid");

pub async fn route(env: &Env, owner: &str, path: &str, req: &mut Request) -> ApiResult<Response> {
    if req.headers().get("X-Fogdrop-Import")?.as_deref() != Some("1")
        || req
            .headers()
            .get("Sec-Fetch-Site")?
            .is_some_and(|site| site != "same-origin")
    {
        return Err(ApiError(403, "import_forbidden", "Import requires Fogdrop"));
    }
    match path {
        "check" if req.method() == Method::Post => check(&env.d1("DB")?, owner, req).await,
        "apply" if req.method() == Method::Post => apply(&env.d1("DB")?, env, owner, req).await,
        "check" | "apply" => unsupported("POST"),
        _ => {
            if req.method() != Method::Put {
                return if path.starts_with("images/") {
                    unsupported("PUT")
                } else {
                    Err(NOT_FOUND)
                };
            }
            if let Some(rest) = path.strip_prefix("images/fog/") {
                put_fog_image(env, owner, rest, req).await
            } else if let Some(rest) = path.strip_prefix("images/mastodon/") {
                put_mastodon_image(env, owner, rest, req).await
            } else {
                Err(NOT_FOUND)
            }
        }
    }
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct CheckRequest {
    #[serde(default)]
    fogs: Vec<String>,
    #[serde(default)]
    drops: Vec<String>,
    #[serde(default)]
    names: Vec<String>,
    #[serde(default)]
    mastodon: Vec<MastodonKey>,
}

#[derive(Deserialize, serde::Serialize)]
#[serde(deny_unknown_fields)]
struct MastodonKey {
    origin: String,
    account_id: String,
    post_id: String,
}

const MASTODON_STATE: &str = "SELECT json_object('origin',origin,'account_id',account_id,
    'post_id',post_id) AS data FROM mastodon_archive WHERE owner_id=?1
    AND json_array(origin,account_id,post_id) IN (
        SELECT json_array(json_extract(value,'$.origin'),json_extract(value,'$.account_id'),
            json_extract(value,'$.post_id')) FROM json_each(?2))";

const FOG_STATE: &str = "SELECT json_object('id',id,'revision',revision,
    'deleted_at_ms',deleted_at_ms,'body',body,'created_at_ms',created_at_ms,
    'updated_at_ms',updated_at_ms,'images',json(coalesce(images_json,'[]'))) AS data
    FROM fogs WHERE owner_id=?1 AND id IN (SELECT value FROM json_each(?2))";
const DROP_STATE: &str = "SELECT json_object('id',id,'revision',revision,
    'deleted_at_ms',deleted_at_ms,'title',title,'body',body,'tags',json(tags_json),
    'aliases',json(aliases_json),'is_bookmarked',is_bookmarked,
    'created_at_ms',created_at_ms,'updated_at_ms',updated_at_ms) AS data
    FROM drops WHERE owner_id=?1 AND id IN (SELECT value FROM json_each(?2))";

/// `POST /api/v1/import/check`: how the server holds the given Fogs and
/// Drops (a deleted one shows its deletion time, with an empty body), and
/// which live Drop owns each of the given names.
async fn check(db: &D1Database, owner: &str, req: &mut Request) -> ApiResult<Response> {
    let data: CheckRequest = read_bounded_json(req, JSON_LIMIT).await?;
    if data.fogs.len() > MAX_IDS
        || data.drops.len() > MAX_IDS
        || data.names.len() > MAX_IDS
        || data.mastodon.len() > MAX_IDS
    {
        return Err(INVALID);
    }
    if !data.fogs.iter().chain(&data.drops).all(|id| valid_id(id)) {
        return Err(crate::BAD_ID);
    }
    let fogs = states(db, FOG_STATE, owner, &data.fogs).await?;
    let drops = states(db, DROP_STATE, owner, &data.drops).await?;
    let mastodon = states(db, MASTODON_STATE, owner, &data.mastodon).await?;
    let mut names = Vec::new();
    if !data.names.is_empty() {
        let live = drops::live_names(db, owner).await?;
        for name in &data.names {
            let key = name_key(name);
            let owner_id = live
                .iter()
                .find(|(_, keys)| keys.contains(&key))
                .map(|(id, _)| id.as_str());
            names.push(json!({"key": key, "drop_id": owner_id}));
        }
    }
    Ok(json_response(
        200,
        &json!({"fogs": fogs, "drops": drops, "names": names, "mastodon": mastodon}),
    )?)
}

#[derive(Deserialize)]
struct StateRow {
    data: String,
}

async fn states(
    db: &D1Database,
    sql: &str,
    owner: &str,
    ids: &[impl serde::Serialize],
) -> ApiResult<Vec<Value>> {
    if ids.is_empty() {
        return Ok(Vec::new());
    }
    let ids = serde_json::to_string(ids).map_err(|_| INVALID)?;
    let rows: Vec<StateRow> = db
        .prepare(sql)
        .bind(&[owner.into(), ids.into()])?
        .all()
        .await?
        .results()?;
    rows.iter()
        .map(|row| serde_json::from_str(&row.data).map_err(|_| INVALID))
        .collect()
}

/// The state a write expects the item to be in on the server.
#[derive(Deserialize)]
#[serde(tag = "state", rename_all = "snake_case", deny_unknown_fields)]
enum Expect {
    Absent,
    Live { revision: u64 },
    Deleted { revision: u64 },
}

#[derive(Deserialize)]
#[serde(tag = "op", rename_all = "snake_case", deny_unknown_fields)]
enum Op {
    PutFog {
        id: String,
        body: String,
        created_at_ms: u64,
        #[serde(default)]
        images: Vec<images::Image>,
        /// The outside tool that posted the Fog, and its key for the post.
        #[serde(default)]
        source_id: Option<String>,
        #[serde(default)]
        source_ref: Option<String>,
        expect: Expect,
    },
    PutDrop {
        id: String,
        title: String,
        body: String,
        tags: Vec<String>,
        #[serde(default)]
        aliases: Vec<String>,
        is_bookmarked: bool,
        created_at_ms: u64,
        expect: Expect,
    },
    DailyNote {
        local_date: String,
        drop_id: String,
    },
    DropActivity {
        event_id: String,
        drop_id: String,
        kind: String,
        occurred_at_ms: u64,
    },
    /// An archived Mastodon post; `post` is null for one that was deleted.
    MastodonPost {
        origin: String,
        account_id: String,
        post_id: String,
        post: Option<Value>,
    },
    /// The archive setting of a Mastodon account, imported paused.
    MastodonSettings {
        origin: String,
        account_id: String,
        username: String,
        activated_ms: u64,
    },
    SourceEntry {
        source_id: String,
        external_id: String,
        day: String,
        payload_version: u64,
        payload: Value,
        updated_at_ms: u64,
    },
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct ApplyRequest {
    ops: Vec<Op>,
}

/// What became of one write: written, already as asked, or not written
/// because the server no longer matches what the app expected.
enum Outcome {
    Pending(usize),
    Refused(&'static str),
}

/// `POST /api/v1/import/apply`: writes one batch in a single D1 transaction.
/// Each write reports `written` or why it was not (`stale`, `name_taken`,
/// `image_missing`); the app checks the stale ones again and decides anew.
async fn apply(db: &D1Database, env: &Env, owner: &str, req: &mut Request) -> ApiResult<Response> {
    let data: ApplyRequest = read_bounded_json(req, JSON_LIMIT).await?;
    if data.ops.is_empty() || data.ops.len() > MAX_OPS {
        return Err(INVALID);
    }
    let now = time();
    let mut live = None;
    let mut claimed: Vec<(String, String)> = Vec::new();
    let mut statements: Vec<D1PreparedStatement> = Vec::new();
    let mut outcomes = Vec::with_capacity(data.ops.len());
    for op in &data.ops {
        let statement = match op {
            Op::PutFog {
                id,
                body,
                created_at_ms,
                images,
                source_id,
                source_ref,
                expect,
            } => {
                if !valid_id(id)
                    || *created_at_ms > MAX_DATE
                    || images.len() > images::MAX_IMAGES
                    || !valid_source(source_id.as_deref(), source_ref.as_deref())
                {
                    return Err(INVALID);
                }
                validate_body(body, !images.is_empty())?;
                if !images_stored(env, owner, id, images).await? {
                    outcomes.push(Outcome::Refused("image_missing"));
                    continue;
                }
                let source = (source_id.as_deref(), source_ref.as_deref());
                put_fog(
                    db,
                    owner,
                    id,
                    body,
                    *created_at_ms,
                    images,
                    source,
                    expect,
                    now,
                )?
            }
            Op::PutDrop {
                id,
                title,
                body,
                tags,
                aliases,
                is_bookmarked,
                created_at_ms,
                expect,
            } => {
                if !valid_id(id) || *created_at_ms > MAX_DATE {
                    return Err(INVALID);
                }
                let row = drops::import_row(title, body, tags, aliases, *is_bookmarked)?;
                if live.is_none() {
                    live = Some(drops::live_names(db, owner).await?);
                }
                let taken = row.keys.iter().any(|key| {
                    let others = live.iter().flatten().filter(|(other, _)| other != id);
                    others.clone().any(|(_, keys)| keys.contains(key))
                        || claimed.iter().any(|(other, k)| other != id && k == key)
                });
                if taken {
                    outcomes.push(Outcome::Refused("name_taken"));
                    continue;
                }
                claimed.extend(row.keys.iter().map(|key| (id.clone(), key.clone())));
                put_drop(db, owner, id, &row, *created_at_ms, expect, now)?
            }
            Op::DailyNote {
                local_date,
                drop_id,
            } => {
                if !drops::valid_local_date(local_date) || !valid_id(drop_id) {
                    return Err(INVALID);
                }
                // A date that already has another live Daily Note keeps it,
                // and so does a Drop that is already another date's note.
                db.prepare(
                    "INSERT INTO daily_notes (owner_id, local_date, drop_id)
                     SELECT ?1, ?2, ?3 WHERE EXISTS (
                         SELECT 1 FROM drops WHERE owner_id = ?1 AND id = ?3 AND deleted_at_ms IS NULL
                     ) AND NOT EXISTS (
                         SELECT 1 FROM daily_notes n JOIN drops d
                           ON d.owner_id = n.owner_id AND d.id = n.drop_id
                         WHERE n.owner_id = ?1 AND n.local_date = ?2 AND n.drop_id <> ?3
                           AND d.deleted_at_ms IS NULL
                     ) AND NOT EXISTS (
                         SELECT 1 FROM daily_notes
                         WHERE owner_id = ?1 AND drop_id = ?3 AND local_date <> ?2
                     )
                     ON CONFLICT(owner_id, local_date) DO UPDATE SET drop_id = excluded.drop_id
                     RETURNING local_date",
                )
                .bind(&[owner.into(), local_date.into(), drop_id.into()])?
            }
            Op::DropActivity {
                event_id,
                drop_id,
                kind,
                occurred_at_ms,
            } => {
                if !valid_id(event_id)
                    || !valid_id(drop_id)
                    || !matches!(kind.as_str(), "created" | "updated")
                    || *occurred_at_ms > MAX_DATE
                {
                    return Err(INVALID);
                }
                db.prepare(
                    "INSERT INTO drop_activity (owner_id, event_id, drop_id, kind, occurred_at_ms)
                     SELECT ?1, ?2, ?3, ?4, ?5 WHERE EXISTS (
                         SELECT 1 FROM drops WHERE owner_id = ?1 AND id = ?3 AND deleted_at_ms IS NULL
                     )
                     ON CONFLICT DO NOTHING RETURNING event_id",
                )
                .bind(&[
                    owner.into(),
                    event_id.into(),
                    drop_id.into(),
                    kind.into(),
                    (*occurred_at_ms as f64).into(),
                ])?
            }
            Op::MastodonPost {
                origin,
                account_id,
                post_id,
                post,
            } => {
                let origin = mastodon_oauth::import_origin(origin).ok_or(INVALID)?;
                if !mastodon_oauth::import_numeric(account_id)
                    || !mastodon_oauth::import_numeric(post_id)
                {
                    return Err(INVALID);
                }
                let payload = match post {
                    None => None,
                    Some(post) => {
                        let (payload, keys) =
                            mastodon_oauth::import_post(owner, &origin, account_id, post_id, post)
                                .ok_or(INVALID)?;
                        if !objects_stored(env, &keys).await? {
                            outcomes.push(Outcome::Refused("image_missing"));
                            continue;
                        }
                        Some(payload)
                    }
                };
                // A post the server already archived keeps what it has.
                db.prepare(
                    "INSERT INTO mastodon_archive (owner_id, origin, account_id, post_id, payload)
                     VALUES (?1, ?2, ?3, ?4, ?5)
                     ON CONFLICT DO NOTHING RETURNING post_id",
                )
                .bind(&[
                    owner.into(),
                    origin.as_str().into(),
                    account_id.into(),
                    post_id.into(),
                    payload.map_or(JsValue::NULL, JsValue::from),
                ])?
            }
            Op::MastodonSettings {
                origin,
                account_id,
                username,
                activated_ms,
            } => {
                let origin = mastodon_oauth::import_origin(origin).ok_or(INVALID)?;
                if !mastodon_oauth::import_numeric(account_id)
                    || username.is_empty()
                    || username.len() > 512
                    || *activated_ms > MAX_DATE
                {
                    return Err(INVALID);
                }
                // Archiving stays paused until the owner signs in to Mastodon again.
                db.prepare(
                    "INSERT INTO mastodon_archive_settings
                     (owner_id, origin, account_id, username, activated_ms, enabled)
                     VALUES (?1, ?2, ?3, ?4, ?5, 0)
                     ON CONFLICT DO NOTHING RETURNING account_id",
                )
                .bind(&[
                    owner.into(),
                    origin.as_str().into(),
                    account_id.into(),
                    username.into(),
                    (*activated_ms as f64).into(),
                ])?
            }
            Op::SourceEntry {
                source_id,
                external_id,
                day,
                payload_version,
                payload,
                updated_at_ms,
            } => {
                let payload = serde_json::to_string(payload).map_err(|_| INVALID)?;
                if source_id.is_empty()
                    || source_id.len() > 128
                    || external_id.is_empty()
                    || external_id.len() > 512
                    || !drops::valid_local_date(day)
                    || *payload_version == 0
                    || *payload_version > MAX_REVISION
                    || payload.len() > 1_000_000
                    || *updated_at_ms > MAX_DATE
                {
                    return Err(INVALID);
                }
                // A newer entry on the server stays.
                db.prepare(
                    "INSERT INTO source_entries
                     (owner_id, source_id, external_id, day, payload_version, payload, updated_at_ms)
                     VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7)
                     ON CONFLICT(owner_id, source_id, external_id) DO UPDATE SET
                       day = excluded.day, payload_version = excluded.payload_version,
                       payload = excluded.payload, updated_at_ms = excluded.updated_at_ms
                     WHERE excluded.updated_at_ms > source_entries.updated_at_ms
                     RETURNING external_id",
                )
                .bind(&[
                    owner.into(),
                    source_id.into(),
                    external_id.into(),
                    day.into(),
                    (*payload_version as f64).into(),
                    payload.into(),
                    (*updated_at_ms as f64).into(),
                ])?
            }
        };
        outcomes.push(Outcome::Pending(statements.len()));
        statements.push(statement);
    }
    let results = if statements.is_empty() {
        Vec::new()
    } else {
        db.batch(statements).await?
    };
    let mut written = Vec::with_capacity(results.len());
    for result in results {
        written.push(!result.results::<Value>()?.is_empty());
    }
    let report: Vec<Value> = outcomes
        .iter()
        .zip(&data.ops)
        .map(|(outcome, op)| match outcome {
            Outcome::Refused(reason) => json!({"result": reason}),
            Outcome::Pending(index) => {
                let done = written[*index];
                let result = match (done, op) {
                    (true, _) => "written",
                    // These keep what the server has; nothing to retry.
                    (false, Op::DailyNote { .. })
                    | (false, Op::DropActivity { .. })
                    | (false, Op::SourceEntry { .. })
                    | (false, Op::MastodonPost { .. })
                    | (false, Op::MastodonSettings { .. }) => "kept",
                    (false, _) => "stale",
                };
                json!({"result": result})
            }
        })
        .collect();
    Ok(json_response(200, &json!({"results": report}))?)
}

/// Whether every image of a Fog is already in R2: a Fog only links images
/// that the import uploaded first.
async fn images_stored(
    env: &Env,
    owner: &str,
    fog: &str,
    list: &[images::Image],
) -> ApiResult<bool> {
    if list.is_empty() {
        return Ok(true);
    }
    let bucket = images::bucket(env)?;
    for image in list {
        if !valid_image_id(&image.id) || !matches!(image.mime.as_str(), "image/jpeg" | "image/png")
        {
            return Err(INVALID);
        }
        if bucket
            .head(images::key(owner, fog, &image.id))
            .await?
            .is_none()
        {
            return Ok(false);
        }
    }
    Ok(true)
}

/// A Fog's source as the export gives it: none, or a posting source's slug
/// with an optional key for the post.
fn valid_source(source_id: Option<&str>, source_ref: Option<&str>) -> bool {
    use crate::ingest::{MAX_EXTERNAL_ID, plain_text, valid_slug};
    match (source_id, source_ref) {
        (None, None) => true,
        (Some(source), reference) => {
            valid_slug(source) && reference.is_none_or(|value| plain_text(value, MAX_EXTERNAL_ID))
        }
        (None, Some(_)) => false,
    }
}

/// Whether every R2 object in [keys] is there.
async fn objects_stored(env: &Env, keys: &[String]) -> ApiResult<bool> {
    if keys.is_empty() {
        return Ok(true);
    }
    let bucket = images::bucket(env)?;
    for key in keys {
        if bucket.head(key).await?.is_none() {
            return Ok(false);
        }
    }
    Ok(true)
}

fn valid_image_id(id: &str) -> bool {
    id.len() == 64
        && id
            .bytes()
            .all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b))
}

/// The source key (?9 with source ?8) unless another Fog already has it.
const FREE_REF: &str = "CASE WHEN ?9 IS NOT NULL AND EXISTS (
    SELECT 1 FROM fogs f WHERE f.owner_id = ?1 AND f.source_id = ?8
      AND f.source_ref = ?9 AND f.id <> ?2
) THEN NULL ELSE ?9 END";

#[allow(clippy::too_many_arguments)]
fn put_fog(
    db: &D1Database,
    owner: &str,
    id: &str,
    body: &str,
    created_at_ms: u64,
    list: &[images::Image],
    (source_id, source_ref): (Option<&str>, Option<&str>),
    expect: &Expect,
    now: f64,
) -> ApiResult<D1PreparedStatement> {
    let body = crate::empty_if_blank(body);
    let images_json = if list.is_empty() {
        None
    } else {
        Some(serde_json::to_string(list).map_err(|_| INVALID)?)
    };
    let digest = match &images_json {
        Some(images_json) => fingerprint(&format!("{body}\0{images_json}")),
        None => fingerprint(body),
    };
    let images_value = images_json.map_or(JsValue::NULL, JsValue::from);
    let source_value = source_id.map_or(JsValue::NULL, JsValue::from);
    let ref_value = source_ref.map_or(JsValue::NULL, JsValue::from);
    let created = created_at_ms as f64;
    let (deleted, revision) = match expect {
        Expect::Absent => (false, 0),
        Expect::Live { revision } => (false, *revision),
        Expect::Deleted { revision } => (true, *revision),
    };
    let sql = match expect {
        // A new Fog keeps its place in the timeline; its update is now. A
        // source key another Fog already has stays with that Fog.
        Expect::Absent => format!(
            "INSERT INTO fogs
             (owner_id, id, body, create_hash, created_at_ms, updated_at_ms, revision,
              images_json, source_id, source_ref)
             SELECT ?1, ?2, ?4, ?11, ?6, MAX(?6, ?10), 1, ?5, ?8, {FREE_REF}
             WHERE ?3 = 0 AND NOT ?7
             ON CONFLICT(owner_id, id) DO NOTHING RETURNING id"
        ),
        // A Fog brought back takes its source from the ZIP; a live one keeps its own.
        _ => format!(
            "UPDATE fogs SET body = ?4, images_json = ?5, deleted_at_ms = NULL,
               created_at_ms = CASE WHEN ?7 THEN ?6 ELSE created_at_ms END,
               source_id = CASE WHEN ?7 THEN ?8 ELSE source_id END,
               source_ref = CASE WHEN ?7 THEN {FREE_REF} ELSE source_ref END,
               updated_at_ms = MAX(updated_at_ms, ?10, ?6), revision = revision + 1
             WHERE owner_id = ?1 AND id = ?2 AND revision = ?3 AND revision < {MAX_REVISION}
               AND (deleted_at_ms IS NOT NULL) = ?7
             RETURNING id"
        ),
    };
    let mut values = vec![
        owner.into(),
        id.into(),
        (revision as f64).into(),
        body.into(),
        images_value,
        created.into(),
        deleted.into(),
        source_value,
        ref_value,
        now.into(),
    ];
    // Only a new Fog records how it was created.
    if matches!(expect, Expect::Absent) {
        values.push(digest.into());
    }
    Ok(db.prepare(sql).bind(&values)?)
}

fn put_drop(
    db: &D1Database,
    owner: &str,
    id: &str,
    row: &drops::ImportRow,
    created_at_ms: u64,
    expect: &Expect,
    now: f64,
) -> ApiResult<D1PreparedStatement> {
    let created = created_at_ms as f64;
    let bookmarked = if row.is_bookmarked { 1.0 } else { 0.0 };
    Ok(match expect {
        Expect::Absent => db
            .prepare(
                "INSERT INTO drops
                 (owner_id, id, title, body, tags_json, is_bookmarked, create_hash,
                  created_at_ms, updated_at_ms, revision, aliases_json)
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, MAX(?8, ?9), 1, ?10)
                 ON CONFLICT(owner_id, id) DO NOTHING RETURNING id",
            )
            .bind(&[
                owner.into(),
                id.into(),
                row.title.as_str().into(),
                row.body.as_str().into(),
                row.tags_json.as_str().into(),
                bookmarked.into(),
                row.create_hash.as_str().into(),
                created.into(),
                now.into(),
                row.aliases_json.as_str().into(),
            ])?,
        Expect::Live { revision } | Expect::Deleted { revision } => {
            let deleted = matches!(expect, Expect::Deleted { .. });
            db.prepare(format!(
                "UPDATE drops SET title = ?4, body = ?5, tags_json = ?6, is_bookmarked = ?7,
                   aliases_json = ?8, deleted_at_ms = NULL,
                   created_at_ms = CASE WHEN ?10 THEN ?9 ELSE created_at_ms END,
                   updated_at_ms = MAX(updated_at_ms, ?11), revision = revision + 1
                 WHERE owner_id = ?1 AND id = ?2 AND revision = ?3 AND revision < {MAX_REVISION}
                   AND (deleted_at_ms IS NOT NULL) = ?10
                 RETURNING id"
            ))
            .bind(&[
                owner.into(),
                id.into(),
                (*revision as f64).into(),
                row.title.as_str().into(),
                row.body.as_str().into(),
                row.tags_json.as_str().into(),
                bookmarked.into(),
                row.aliases_json.as_str().into(),
                created.into(),
                deleted.into(),
                now.into(),
            ])?
        }
    })
}

/// `PUT /api/v1/import/images/fog/{fog}/{image}`: stores one Fog image from
/// the ZIP. The image ID is the SHA-256 of its bytes, as in the Fog's own
/// image list, so the same upload twice is harmless.
async fn put_fog_image(
    env: &Env,
    owner: &str,
    rest: &str,
    req: &mut Request,
) -> ApiResult<Response> {
    let (fog, image) = rest.split_once('/').ok_or(NOT_FOUND)?;
    if !valid_id(fog) || !valid_image_id(image) {
        return Err(NOT_FOUND);
    }
    let bytes = req.bytes().await.map_err(|_| INVALID)?;
    let (meta, bytes) = images::parse_bytes(bytes)?;
    if meta.id != image {
        return Err(ApiError(
            422,
            "image_mismatch",
            "The image does not match its ID",
        ));
    }
    let bucket = images::bucket(env)?;
    let key = images::key(owner, fog, image);
    if bucket.head(&key).await?.is_none() {
        bucket.put(key, bytes).execute().await?;
    }
    no_content()
}

/// `PUT /api/v1/import/images/mastodon/{account}/{post}/{image}/{nonce}?origin=…`:
/// stores one saved thumbnail of an archived Mastodon post from the ZIP,
/// under the nonce the app gives the post's `put` write too.
async fn put_mastodon_image(
    env: &Env,
    owner: &str,
    rest: &str,
    req: &mut Request,
) -> ApiResult<Response> {
    let parts: Vec<&str> = rest.split('/').collect();
    let [account, post, image, nonce] = parts[..] else {
        return Err(NOT_FOUND);
    };
    let url = req.url()?;
    let mut origin = None;
    for (key, value) in url.query_pairs() {
        if key != "origin" || origin.is_some() {
            return Err(INVALID);
        }
        origin = mastodon_oauth::import_origin(&value);
    }
    let origin = origin.ok_or(INVALID)?;
    let key = mastodon_oauth::import_image_key(owner, &origin, account, post, image, nonce)
        .ok_or(NOT_FOUND)?;
    let bytes = req.bytes().await.map_err(|_| INVALID)?;
    if bytes.len() > mastodon_oauth::IMPORT_IMAGE_BYTES {
        return Err(ApiError(
            413,
            "image_limit",
            "Saved thumbnails are at most 512 KiB",
        ));
    }
    let (_, bytes) = images::parse_bytes(bytes)?;
    let bucket = images::bucket(env)?;
    if bucket.head(&key).await?.is_none() {
        bucket.put(key, bytes).execute().await?;
    }
    no_content()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn image_ids_are_lowercase_sha256() {
        assert!(valid_image_id(&"a".repeat(64)));
        assert!(!valid_image_id(&"A".repeat(64)));
        assert!(!valid_image_id("abc"));
    }
}
