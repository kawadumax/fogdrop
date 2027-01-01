//! Append-only posting from outside tools, such as an AI routine that posts a
//! daily summary.
//!
//! There is no deployment switch: nothing is accepted until the signed-in
//! owner issues a posting token, and posting stops when the owner turns the
//! source off in `source_settings` or revokes the token. A posting token
//! belongs to one source (`ingest:<slug>`) and can only add Fogs there: it
//! cannot read, edit or delete anything, and it is not accepted by any other
//! route. Tokens are issued and revoked through the owner routes below, never
//! by a device.
use super::{
    ApiError, ApiResult, BAD_ID, JSON_LIMIT, URL_SAFE_NO_PAD, access, device_auth, fingerprint,
    json_response, no_content, read_bounded_json, time, unsupported, valid_id, validate_body,
};
use base64::Engine;
use serde::{Deserialize, Serialize};
use serde_json::json;
use worker::wasm_bindgen::{JsCast, JsValue};
use worker::{D1Database, Env, Method, Request, Response};

pub(super) const POST: &str = "/api/v1/ingest/fogs";
const MANAGE: &str = "/api/v1/ingest-tokens";
const SOURCES: &str = "/api/v1/ingest-sources/";
const TOKEN_PREFIX: &str = "fdi_";
const SOURCE_PREFIX: &str = "ingest:";
const MAX_TOKENS: u32 = 10;
/// Fogs one source may add in any 24 hours.
const DAILY_LIMIT: u32 = 100;
const DAY_MS: f64 = 24.0 * 60.0 * 60.0 * 1000.0;
/// `last_used_at_ms` is refreshed at most this often, to avoid a write per post.
const USE_STAMP_MS: f64 = 60.0 * 60.0 * 1000.0;
pub(crate) const MAX_EXTERNAL_ID: usize = 128;
const MAX_LABEL: usize = 128;

const UNAVAILABLE: ApiError = ApiError(404, "not_found", "Not found");
const DISABLED: ApiError = ApiError(403, "source_disabled", "This source is turned off");
const RATE: ApiError = ApiError(429, "rate_limited", "Too many posts");
const DAILY: ApiError = ApiError(429, "daily_limit", "This source reached its daily limit");
const BAD_FIELD: ApiError = ApiError(
    422,
    "invalid_field",
    "Check the label, source and external_id fields",
);

pub(super) fn is_management(path: &str) -> bool {
    path == MANAGE || path.starts_with("/api/v1/ingest-tokens/") || path.starts_with(SOURCES)
}

fn now_ms() -> f64 {
    time().floor()
}

/// One line of plain text: no control characters, within `max` bytes.
pub(crate) fn plain_text(value: &str, max: usize) -> bool {
    !value.trim().is_empty() && value.len() <= max && !value.chars().any(char::is_control)
}

/// `[a-z0-9]` then up to 31 of `[a-z0-9-]`.
pub(crate) fn valid_slug(slug: &str) -> bool {
    let bytes = slug.as_bytes();
    (1..=32).contains(&bytes.len())
        && (bytes[0].is_ascii_lowercase() || bytes[0].is_ascii_digit())
        && bytes
            .iter()
            .all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || *b == b'-')
}

/// Token ids are 16 random bytes in base64url, as issued below.
fn valid_token_id(id: &str) -> bool {
    id.len() == 22
        && URL_SAFE_NO_PAD
            .decode(id)
            .is_ok_and(|bytes| bytes.len() == 16)
}

/// The 43-character secret after `fdi_`, or a refusal. The prefix keeps posting
/// tokens apart from device tokens and lets secret scanners recognise them.
fn bearer_secret(header: &str) -> ApiResult<&str> {
    header
        .strip_prefix("Bearer ")
        .and_then(|token| token.strip_prefix(TOKEN_PREFIX))
        .ok_or(access::DENY)
}

fn new_fog_id() -> ApiResult<String> {
    const FAILED: ApiError = ApiError(500, "internal_error", "Could not create an id");
    let global: web_sys::WorkerGlobalScope = js_sys::global().unchecked_into();
    let mut random = [0u8; 10];
    global
        .crypto()
        .map_err(|_| FAILED)?
        .get_random_values_with_u8_array(&mut random)
        .map_err(|_| FAILED)?;
    let id = uuid::Builder::from_unix_timestamp_millis(now_ms() as u64, &random)
        .into_uuid()
        .hyphenated()
        .to_string();
    Ok(id)
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct IngestFog {
    body: String,
    #[serde(default)]
    external_id: Option<String>,
    #[serde(default)]
    id: Option<String>,
}

#[derive(Deserialize)]
struct Grant {
    id: String,
    owner_id: String,
    source_id: String,
    source_enabled: Option<u8>,
    source_label: Option<String>,
    last_used_at_ms: Option<f64>,
}

#[derive(Deserialize)]
struct Posted {
    id: String,
    created_at_ms: u64,
    deleted_at_ms: Option<u64>,
}

#[derive(Deserialize)]
struct Count {
    n: u32,
}

#[derive(Serialize)]
struct Source {
    id: String,
    label: String,
}

fn source_view(source_id: &str, label: Option<String>) -> Source {
    let label = label.unwrap_or_else(|| {
        source_id
            .strip_prefix(SOURCE_PREFIX)
            .unwrap_or(source_id)
            .to_owned()
    });
    Source {
        id: source_id.to_owned(),
        label,
    }
}

fn posted_response(status: u16, row: Posted, source: Source) -> ApiResult<Response> {
    Ok(json_response(
        status,
        &json!({ "id": row.id, "created_at_ms": row.created_at_ms, "source": source }),
    )?)
}

async fn by_external_id(
    db: &D1Database,
    grant: &Grant,
    external_id: &str,
) -> ApiResult<Option<Posted>> {
    Ok(db
        .prepare(
            "SELECT id, created_at_ms, deleted_at_ms FROM fogs
            WHERE owner_id = ?1 AND source_id = ?2 AND source_ref = ?3",
        )
        .bind(&[
            grant.owner_id.as_str().into(),
            grant.source_id.as_str().into(),
            external_id.into(),
        ])?
        .first::<Posted>(None)
        .await?)
}

/// The same external_id keeps the first post; it is never overwritten.
fn existing(row: Posted, grant: &Grant) -> ApiResult<Response> {
    if row.deleted_at_ms.is_some() {
        return Err(ApiError(410, "fog_deleted", "This post was deleted"));
    }
    posted_response(
        200,
        row,
        source_view(&grant.source_id, grant.source_label.clone()),
    )
}

/// `POST /api/v1/ingest/fogs` with `Authorization: Bearer fdi_…`.
pub(super) async fn post(req: &mut Request, env: &Env) -> ApiResult<Response> {
    if req.method() != Method::Post {
        return unsupported("POST");
    }
    // Server-side tools only: a token must not live in a web page.
    if req.headers().get("Origin")?.is_some() {
        return Err(access::DENY);
    }
    let header = req.headers().get("Authorization")?.ok_or(access::DENY)?;
    let token_hash = device_auth::digest(bearer_secret(&header)?)?;
    // Optional: deployments that predate INGEST_LIMIT still have the per-source
    // daily cap below, and a token that matches nothing stops at one lookup.
    if let Ok(limiter) = env.rate_limiter("INGEST_LIMIT")
        && !limiter.limit(token_hash[..16].to_owned()).await?.success
    {
        return Err(RATE);
    }
    let db = env.d1("DB")?;
    let now = now_ms();
    let grant = db
        .prepare(
            "SELECT t.id, t.owner_id, t.source_id, t.last_used_at_ms,
                s.enabled AS source_enabled,
                json_extract(s.configuration, '$.label') AS source_label
            FROM ingest_tokens t
            LEFT JOIN source_settings s
                ON s.owner_id = t.owner_id AND s.source_id = t.source_id
            WHERE t.token_hash = ?1 AND t.revoked_at_ms IS NULL
                AND (t.expires_at_ms IS NULL OR t.expires_at_ms > ?2)",
        )
        .bind(&[token_hash.into(), now.into()])?
        .first::<Grant>(None)
        .await?
        .ok_or(access::DENY)?;
    if grant.source_enabled != Some(1) {
        return Err(DISABLED);
    }

    let data: IngestFog = read_bounded_json(req, JSON_LIMIT).await?;
    validate_body(&data.body, false)?;
    let external_id = match data.external_id.as_deref() {
        Some(value) if plain_text(value, MAX_EXTERNAL_ID) => Some(value),
        Some(_) => return Err(BAD_FIELD),
        None => None,
    };
    let id = match data.id {
        Some(id) if valid_id(&id) => id,
        Some(_) => return Err(BAD_ID),
        None => new_fog_id()?,
    };

    if let Some(external_id) = external_id
        && let Some(row) = by_external_id(&db, &grant, external_id).await?
    {
        return existing(row, &grant);
    }

    let recent = db
        .prepare(
            "SELECT count(*) AS n FROM fogs
            WHERE owner_id = ?1 AND source_id = ?2 AND created_at_ms > ?3",
        )
        .bind(&[
            grant.owner_id.as_str().into(),
            grant.source_id.as_str().into(),
            (now - DAY_MS).into(),
        ])?
        .first::<Count>(None)
        .await?
        .map_or(0, |row| row.n);
    if recent >= DAILY_LIMIT {
        return Err(DAILY);
    }

    let inserted = db
        .prepare(
            "INSERT INTO fogs
            (owner_id, id, body, create_hash, created_at_ms, updated_at_ms, revision,
             source_id, source_ref)
            VALUES (?1, ?2, ?3, ?4, ?5, ?5, 1, ?6, ?7)
            ON CONFLICT DO NOTHING
            RETURNING id, created_at_ms, deleted_at_ms",
        )
        .bind(&[
            grant.owner_id.as_str().into(),
            id.as_str().into(),
            data.body.as_str().into(),
            fingerprint(&data.body).into(),
            now.into(),
            grant.source_id.as_str().into(),
            external_id.map_or(JsValue::NULL, JsValue::from),
        ])?
        .first::<Posted>(None)
        .await?;

    if grant
        .last_used_at_ms
        .is_none_or(|used| used < now - USE_STAMP_MS)
    {
        db.prepare("UPDATE ingest_tokens SET last_used_at_ms = ?2 WHERE id = ?1")
            .bind(&[grant.id.as_str().into(), now.into()])?
            .run()
            .await?;
    }

    match inserted {
        Some(row) => posted_response(201, row, source_view(&grant.source_id, grant.source_label)),
        None => {
            // Lost a race on the same external_id, or the id is taken.
            if let Some(external_id) = external_id
                && let Some(row) = by_external_id(&db, &grant, external_id).await?
            {
                return existing(row, &grant);
            }
            Err(ApiError(409, "id_in_use", "This Fog ID is already in use"))
        }
    }
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct NewToken {
    label: String,
    source: String,
    #[serde(default)]
    source_label: Option<String>,
}

#[derive(Deserialize, Serialize)]
struct TokenRow {
    id: String,
    label: String,
    source_id: String,
    #[serde(skip_serializing)]
    source_label: Option<String>,
    #[serde(skip_serializing)]
    source_enabled: Option<u8>,
    created_at_ms: u64,
    last_used_at_ms: Option<u64>,
}

#[derive(Deserialize)]
struct Id {
    id: String,
}

#[derive(Deserialize)]
struct SourceRow {
    source_id: String,
    enabled: u8,
    label: Option<String>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct SourceSwitch {
    enabled: bool,
}

fn source_json(row: SourceRow) -> serde_json::Value {
    let source = source_view(&row.source_id, row.label);
    json!({ "id": source.id, "label": source.label, "enabled": row.enabled == 1 })
}

/// For the owner, from the Web app or a paired device: list, issue and revoke
/// posting tokens, and turn each posting source on or off.
pub(super) async fn manage(
    req: &mut Request,
    env: &Env,
    owner: &str,
    path: &str,
) -> ApiResult<Response> {
    let db = env.d1("DB")?;
    let now = now_ms();
    if path == MANAGE {
        return match req.method() {
            Method::Get => list(&db, owner).await,
            Method::Post => issue(req, &db, owner, now).await,
            _ => unsupported("GET, POST"),
        };
    }
    if let Some(slug) = path.strip_prefix(SOURCES) {
        if !valid_slug(slug) {
            return Err(UNAVAILABLE);
        }
        if req.method() != Method::Patch {
            return unsupported("PATCH");
        }
        let data: SourceSwitch = read_bounded_json(req, 64).await?;
        let row = db
            .prepare(
                "UPDATE source_settings
                SET enabled = ?3, revision = revision + 1, updated_at_ms = ?4
                WHERE owner_id = ?1 AND source_id = ?2
                RETURNING source_id, enabled,
                    json_extract(configuration, '$.label') AS label",
            )
            .bind(&[
                owner.into(),
                format!("{SOURCE_PREFIX}{slug}").into(),
                (if data.enabled { 1.0 } else { 0.0 }).into(),
                now.into(),
            ])?
            .first::<SourceRow>(None)
            .await?
            .ok_or(UNAVAILABLE)?;
        return Ok(json_response(200, &source_json(row))?);
    }

    let id = path
        .strip_prefix("/api/v1/ingest-tokens/")
        .filter(|id| valid_token_id(id))
        .ok_or(UNAVAILABLE)?;
    if req.method() != Method::Delete {
        return unsupported("DELETE");
    }
    db.prepare(
        "UPDATE ingest_tokens SET revoked_at_ms = ?3
        WHERE owner_id = ?1 AND id = ?2 AND revoked_at_ms IS NULL RETURNING id",
    )
    .bind(&[owner.into(), id.into(), now.into()])?
    .first::<Id>(None)
    .await?
    .ok_or(UNAVAILABLE)?;
    no_content()
}

/// Active tokens, newest first, and every posting source with its switch.
async fn list(db: &D1Database, owner: &str) -> ApiResult<Response> {
    let tokens: Vec<_> = db
        .prepare(
            "SELECT t.id, t.label, t.source_id, t.created_at_ms, t.last_used_at_ms,
                s.enabled AS source_enabled,
                json_extract(s.configuration, '$.label') AS source_label
            FROM ingest_tokens t
            LEFT JOIN source_settings s
                ON s.owner_id = t.owner_id AND s.source_id = t.source_id
            WHERE t.owner_id = ?1 AND t.revoked_at_ms IS NULL
            ORDER BY t.created_at_ms DESC LIMIT 50",
        )
        .bind(&[owner.into()])?
        .all()
        .await?
        .results::<TokenRow>()?
        .into_iter()
        .map(|row| {
            let source = source_view(&row.source_id, row.source_label);
            json!({
                "id": row.id,
                "label": row.label,
                "source": {
                    "id": source.id,
                    "label": source.label,
                    "enabled": row.source_enabled == Some(1),
                },
                "created_at_ms": row.created_at_ms,
                "last_used_at_ms": row.last_used_at_ms,
            })
        })
        .collect();
    let sources: Vec<_> = db
        .prepare(
            "SELECT source_id, enabled, json_extract(configuration, '$.label') AS label
            FROM source_settings
            WHERE owner_id = ?1 AND source_id LIKE 'ingest:%'
            ORDER BY updated_at_ms DESC LIMIT 50",
        )
        .bind(&[owner.into()])?
        .all()
        .await?
        .results::<SourceRow>()?
        .into_iter()
        .map(source_json)
        .collect();
    Ok(json_response(
        200,
        &json!({ "tokens": tokens, "sources": sources }),
    )?)
}

async fn issue(req: &mut Request, db: &D1Database, owner: &str, now: f64) -> ApiResult<Response> {
    let data: NewToken = read_bounded_json(req, 1024).await?;
    if !plain_text(&data.label, MAX_LABEL)
        || !valid_slug(&data.source)
        || data
            .source_label
            .as_deref()
            .is_some_and(|label| !plain_text(label, MAX_LABEL))
    {
        return Err(BAD_FIELD);
    }
    let source_id = format!("{SOURCE_PREFIX}{}", data.source);
    let source_label = data.source_label.unwrap_or_else(|| data.source.clone());
    // A new source starts turned on. An existing one keeps its label and state.
    db.prepare(
        "INSERT INTO source_settings
        (owner_id, source_id, enabled, configuration, revision, updated_at_ms)
        VALUES (?1, ?2, 1, json_object('kind', 'ingest', 'label', ?3), 1, ?4)
        ON CONFLICT(owner_id, source_id) DO NOTHING",
    )
    .bind(&[
        owner.into(),
        source_id.as_str().into(),
        source_label.as_str().into(),
        now.into(),
    ])?
    .run()
    .await?;

    let secret = device_auth::fresh_secret::<32>()?;
    let token_id = device_auth::fresh_secret::<16>()?;
    let inserted = db
        .prepare(
            "INSERT INTO ingest_tokens
            (id, owner_id, source_id, label, token_hash, created_at_ms)
            SELECT ?1, ?2, ?3, ?4, ?5, ?6 WHERE
            (SELECT count(*) FROM ingest_tokens
             WHERE owner_id = ?2 AND revoked_at_ms IS NULL) < ?7
            RETURNING id",
        )
        .bind(&[
            token_id.as_str().into(),
            owner.into(),
            source_id.as_str().into(),
            data.label.as_str().into(),
            device_auth::digest(&secret)?.into(),
            now.into(),
            (MAX_TOKENS as f64).into(),
        ])?
        .first::<Id>(None)
        .await?
        .ok_or(ApiError(409, "token_limit", "Revoke a posting token first"))?;
    let label = db
        .prepare(
            "SELECT json_extract(configuration, '$.label') AS label FROM source_settings
            WHERE owner_id = ?1 AND source_id = ?2",
        )
        .bind(&[owner.into(), source_id.as_str().into()])?
        .first::<serde_json::Value>(None)
        .await?
        .and_then(|row| row.get("label").and_then(|v| v.as_str()).map(str::to_owned));
    Ok(json_response(
        201,
        &json!({
            "id": inserted.id,
            // Shown once. Only its digest is stored.
            "token": format!("{TOKEN_PREFIX}{secret}"),
            "label": data.label,
            "source": source_view(&source_id, label),
        }),
    )?)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn slugs_are_short_lowercase_words() {
        assert!(valid_slug("daily-summary"));
        assert!(valid_slug("ai2"));
        assert!(!valid_slug(""));
        assert!(!valid_slug("-daily"));
        assert!(!valid_slug("Daily"));
        assert!(!valid_slug("daily_summary"));
        assert!(!valid_slug("まとめ"));
        assert!(!valid_slug(&"a".repeat(33)));
    }

    #[test]
    fn only_prefixed_bearer_tokens_are_read() {
        let secret = "A".repeat(43);
        assert_eq!(
            bearer_secret(&format!("Bearer fdi_{secret}")).ok(),
            Some(secret.as_str())
        );
        assert!(bearer_secret(&format!("Bearer {secret}")).is_err());
        assert!(bearer_secret(&format!("fdi_{secret}")).is_err());
        assert!(bearer_secret(&format!("Basic fdi_{secret}")).is_err());
    }

    #[test]
    fn labels_and_external_ids_are_one_plain_line() {
        assert!(plain_text("daily-summary-2026-12-12", MAX_EXTERNAL_ID));
        assert!(plain_text("夜のまとめAI", MAX_LABEL));
        assert!(!plain_text("   ", MAX_LABEL));
        assert!(!plain_text("two\nlines", MAX_LABEL));
        assert!(!plain_text(
            &"x".repeat(MAX_EXTERNAL_ID + 1),
            MAX_EXTERNAL_ID
        ));
    }

    #[test]
    fn source_label_falls_back_to_the_slug() {
        assert_eq!(source_view("ingest:daily", None).label, "daily");
        assert_eq!(
            source_view("ingest:daily", Some("AIの日次まとめ".into())).label,
            "AIの日次まとめ"
        );
    }

    #[test]
    fn token_ids_are_sixteen_bytes() {
        assert!(valid_token_id("AAAAAAAAAAAAAAAAAAAAAA"));
        assert!(!valid_token_id("AAAAAAAAAAAAAAAAAAAAA"));
        assert!(!valid_token_id("AAAAAAAAAAAAAAAAAAAA/A"));
    }

    #[test]
    fn only_management_is_a_shared_product_route() {
        assert!(device_auth::SharedRoute::for_path(POST).is_none());
        // Management is a product route (Web owner or paired device); posting is not.
        assert_eq!(
            device_auth::SharedRoute::for_path(MANAGE),
            Some(device_auth::SharedRoute::Product)
        );
        assert!(is_management(MANAGE));
        assert!(is_management("/api/v1/ingest-tokens/abc"));
        assert!(is_management("/api/v1/ingest-sources/daily"));
        assert!(!is_management(POST));
    }
}
