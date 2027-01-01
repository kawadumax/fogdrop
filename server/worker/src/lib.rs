use base64::{Engine, engine::general_purpose::URL_SAFE_NO_PAD};
use futures_util::StreamExt;
use serde::{Deserialize, Serialize};
use serde_json::json;
use sha2::{Digest, Sha256};
use subtle::ConstantTimeEq;
use worker::wasm_bindgen::JsValue;
use worker::*;

mod access;
mod app_update;
mod article_preview;
mod device_auth;
mod drop_activity;
mod drop_names;
mod drops;
mod export;
mod fog_refs;
mod images;
mod import;
mod ingest;
mod mastodon_oauth;
mod owner_users;
mod secret_box;
mod session;
mod weather;

const OWNER: &str = "local-owner";
const COLLECTION: &str = "/api/v1/fogs";
const BODY_LIMIT: usize = 16_384;
const JSON_LIMIT: usize = BODY_LIMIT * 6 + 1_024;
const MAX_REVISION: u64 = 9_007_199_254_740_991;

struct ApiError(u16, &'static str, &'static str);
type ApiResult<T> = std::result::Result<T, ApiError>;

impl From<worker::Error> for ApiError {
    fn from(_: worker::Error) -> Self {
        // D1 may include statements or data in errors; do not log or return them.
        Self(500, "internal_error", "The request could not be completed")
    }
}

impl ApiError {
    fn response(&self) -> worker::Result<Response> {
        json_response(
            self.0,
            &json!({ "error": { "code": self.1, "message": self.2 } }),
        )
    }
}

const BAD_JSON: ApiError = ApiError(400, "invalid_json", "Expected a valid JSON object");
const BAD_ID: ApiError = ApiError(400, "invalid_id", "Use a canonical UUID v4 or v7");
const NOT_FOUND: ApiError = ApiError(404, "not_found", "Fog not found");
const TOO_LARGE: ApiError = ApiError(413, "body_too_large", "The request body is too large");
const CONFLICT: ApiError = ApiError(
    412,
    "revision_conflict",
    "The Fog changed; fetch it before retrying",
);

#[derive(Debug, Serialize, Deserialize)]
struct Fog {
    id: String,
    body: String,
    created_at_ms: u64,
    updated_at_ms: u64,
    revision: u64,
    #[serde(
        default,
        rename(serialize = "images"),
        serialize_with = "serialize_images"
    )]
    images_json: Option<String>,
}

fn serialize_images<S: serde::Serializer>(
    value: &Option<String>,
    serializer: S,
) -> std::result::Result<S::Ok, S::Error> {
    value
        .as_deref()
        .map_or_else(|| Ok(vec![]), serde_json::from_str::<Vec<images::Image>>)
        .map_err(serde::ser::Error::custom)?
        .serialize(serializer)
}

#[derive(Deserialize)]
struct StoredFog {
    #[serde(flatten)]
    fog: Fog,
    create_hash: String,
    deleted_at_ms: Option<u64>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct CreateFog {
    id: String,
    body: String,
    /// The names the body refers to with `#tag` or `[[link]]` (#181).
    #[serde(default)]
    refs: Option<Vec<String>>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct CreateFogWithImages {
    id: String,
    body: String,
    images: Vec<String>,
    #[serde(default)]
    refs: Option<Vec<String>>,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct EditFog {
    body: String,
    #[serde(default)]
    refs: Option<Vec<String>>,
}

#[derive(Serialize)]
struct Page {
    items: Vec<Fog>,
    next_cursor: Option<String>,
    #[serde(skip_serializing_if = "Vec::is_empty")]
    read_only_ids: Vec<String>,
}

#[derive(Deserialize, Serialize)]
struct Cursor(u8, u64, String);

impl Cursor {
    fn decode(token: &str) -> ApiResult<Self> {
        let error = || ApiError(400, "invalid_cursor", "The timeline cursor is invalid");
        if token.len() > 128 {
            return Err(error());
        }
        let bytes = URL_SAFE_NO_PAD.decode(token).map_err(|_| error())?;
        let cursor: Self = serde_json::from_slice(&bytes).map_err(|_| error())?;
        if cursor.0 != 1 || cursor.1 > MAX_REVISION || !valid_id(&cursor.2) {
            return Err(error());
        }
        Ok(cursor)
    }

    fn encode(fog: &Fog) -> String {
        Self::encode_key(fog.created_at_ms, &fog.id)
    }

    fn encode_key(created_at_ms: u64, id: &str) -> String {
        // Serializing this tuple of primitive, bounded values cannot fail.
        URL_SAFE_NO_PAD.encode(
            serde_json::to_vec(&Self(1, created_at_ms, id.to_owned())).expect("cursor serializes"),
        )
    }
}

fn valid_id(id: &str) -> bool {
    uuid::Uuid::try_parse(id).is_ok_and(|uuid| {
        uuid.get_variant() == uuid::Variant::RFC4122
            && matches!(uuid.get_version_num(), 4 | 7)
            && uuid.hyphenated().to_string() == id
    })
}

fn empty_if_blank(body: &str) -> &str {
    if body.trim().is_empty() { "" } else { body }
}

fn validate_body(body: &str, has_images: bool) -> ApiResult<()> {
    if body.len() > BODY_LIMIT {
        return Err(TOO_LARGE);
    }
    if (!has_images && body.trim().is_empty()) || body.contains('\0') {
        return Err(ApiError(
            422,
            "invalid_body",
            "Enter non-blank text without NUL characters",
        ));
    }
    Ok(())
}

fn parse_revision(value: Option<&str>) -> ApiResult<u64> {
    let value = value.ok_or(ApiError(
        428,
        "revision_required",
        "Send the current ETag as If-Match",
    ))?;
    let error = || {
        ApiError(
            400,
            "invalid_revision",
            "Expected one quoted revision in If-Match",
        )
    };
    let raw = value
        .strip_prefix('"')
        .and_then(|s| s.strip_suffix('"'))
        .ok_or_else(error)?;
    let revision = raw.parse::<u64>().map_err(|_| error())?;
    if revision == 0 || revision > MAX_REVISION || revision.to_string() != raw {
        return Err(error());
    }
    Ok(revision)
}

fn time() -> f64 {
    js_sys::Date::now()
}

fn fingerprint(body: &str) -> String {
    format!("{:x}", Sha256::digest(body.as_bytes()))
}

const INSTANCE: &str = "/api/v1/instance";

#[derive(Serialize, Debug, PartialEq)]
struct Instance {
    service: &'static str,
    device_pairing: bool,
}

impl Instance {
    fn new(device_pairing: bool) -> Self {
        Self {
            service: "fogdrop",
            device_pairing,
        }
    }
}

fn json_response(status: u16, data: &impl Serialize) -> worker::Result<Response> {
    let mut response = Response::from_json(data)?.with_status(status);
    response
        .headers_mut()
        .set("Cache-Control", "private, no-store")?;
    response
        .headers_mut()
        .set("X-Content-Type-Options", "nosniff")?;
    Ok(response)
}

fn fog_response(fog: Fog, status: u16) -> ApiResult<Response> {
    let mut response = json_response(status, &fog)?;
    response
        .headers_mut()
        .set("ETag", &format!("\"{}\"", fog.revision))?;
    if status == 201 {
        response
            .headers_mut()
            .set("Location", &format!("{COLLECTION}/{}", fog.id))?;
    }
    Ok(response)
}

fn no_content() -> ApiResult<Response> {
    let mut response = Response::empty()?.with_status(204);
    response
        .headers_mut()
        .set("Cache-Control", "private, no-store")?;
    Ok(response)
}

fn unsupported(allow: &str) -> ApiResult<Response> {
    let mut response = ApiError(405, "method_not_allowed", "Method not allowed").response()?;
    response.headers_mut().set("Allow", allow)?;
    Ok(response)
}

fn authorize_local(req: &Request, env: &Env) -> ApiResult<&'static str> {
    let deny = || ApiError(401, "unauthorized", "Authentication required");
    let url = req.url()?;
    if url.scheme() != "http"
        || url.host_str() != Some("127.0.0.1")
        || !env.var("FOGDROP_LOCAL").is_ok_and(|v| v.to_string() == "1")
    {
        return Err(deny());
    }
    let token = env
        .secret("FOGDROP_LOCAL_TOKEN")
        .map_err(|_| deny())?
        .to_string();
    if token.len() < 32 {
        return Err(deny());
    }
    let got = req.headers().get("Authorization")?.ok_or_else(deny)?;
    // Fixed-size hashes avoid timing dependent comparisons of the token contents.
    let expected = Sha256::digest(format!("Bearer {token}").as_bytes());
    let got = Sha256::digest(got.as_bytes());
    if !bool::from(expected.as_slice().ct_eq(got.as_slice())) {
        return Err(deny());
    }
    Ok(OWNER)
}

async fn read_json<T: serde::de::DeserializeOwned>(req: &mut Request) -> ApiResult<T> {
    read_bounded_json(req, JSON_LIMIT).await
}

async fn read_bounded_json<T: serde::de::DeserializeOwned>(
    req: &mut Request,
    limit: usize,
) -> ApiResult<T> {
    let content_type = req.headers().get("Content-Type")?.unwrap_or_default();
    if !content_type
        .split(';')
        .next()
        .is_some_and(|s| s.trim().eq_ignore_ascii_case("application/json"))
    {
        return Err(ApiError(
            415,
            "unsupported_media_type",
            "Use application/json",
        ));
    }
    if let Some(length) = req.headers().get("Content-Length")?
        && length.parse::<u64>().map_err(|_| BAD_JSON)? > limit as u64
    {
        return Err(TOO_LARGE);
    }
    let mut bytes = Vec::new();
    let mut stream = req.stream().map_err(|_| BAD_JSON)?;
    while let Some(next) = stream.next().await {
        let buf = next.map_err(|_| BAD_JSON)?;
        if buf.len() > limit - bytes.len() {
            return Err(TOO_LARGE);
        }
        bytes.extend_from_slice(&buf);
    }
    serde_json::from_slice(&bytes).map_err(|_| BAD_JSON)
}

const COLUMNS: &str = "id, body, created_at_ms, updated_at_ms, revision, images_json";

async fn stored(db: &D1Database, owner: &str, id: &str) -> ApiResult<Option<StoredFog>> {
    Ok(db
        .prepare(format!(
            "SELECT {COLUMNS}, create_hash, deleted_at_ms FROM fogs WHERE owner_id = ?1 AND id = ?2"
        ))
        .bind(&[owner.into(), id.into()])?
        .first(None)
        .await?)
}

async fn create(db: &D1Database, owner: &str, request: &mut Request) -> ApiResult<Response> {
    let data: CreateFog = read_json(request).await?;
    if !valid_id(&data.id) {
        return Err(BAD_ID);
    }
    validate_body(&data.body, false)?;
    let digest = fingerprint(&data.body);
    let written = insert_fog(db, owner, &data.id, &data.body, &digest, None).await?;
    with_refs(db, owner, data.refs.as_deref(), written).await
}

/// Responds with a written Fog, after keeping the names its body refers to
/// when the request sent them. A Fog sent without names, or whose names
/// could not be kept, waits for the app to read it again: the Fog itself is
/// already written, so its response never fails over its names.
async fn with_refs(
    db: &D1Database,
    owner: &str,
    refs: Option<&[String]>,
    (fog, status): (Fog, u16),
) -> ApiResult<Response> {
    if let Some(refs) = refs
        && fog_refs::replace(db, owner, &fog.id, fog.revision, refs)
            .await
            .is_err()
    {
        console_warn!("fog_refs: names not kept; the Fog stays pending");
    }
    fog_response(fog, status)
}

async fn create_with_images(env: &Env, owner: &str, request: &mut Request) -> ApiResult<Response> {
    let data: CreateFogWithImages = read_bounded_json(request, images::UPLOAD_JSON_LIMIT).await?;
    if !valid_id(&data.id) {
        return Err(BAD_ID);
    }
    validate_body(&data.body, true)?;
    let images = images::parse(data.images)?;
    let image_metadata: Vec<_> = images.iter().map(|(meta, _)| meta).collect();
    let images_json = serde_json::to_string(&image_metadata).expect("image metadata serializes");
    let body = empty_if_blank(&data.body);
    let fingerprint_input = format!("{body}\0{images_json}");
    let digest = fingerprint(&fingerprint_input);
    let db = env.d1("DB")?;
    if let Some(existing) = stored(&db, owner, &data.id).await? {
        let written = existing_create_response(existing, &digest)?;
        return with_refs(&db, owner, data.refs.as_deref(), written).await;
    }
    let bucket = images::bucket(env)?;
    // Objects are not readable through the API until D1 links them to the Fog.
    // The content digest makes a retry after a network interruption idempotent.
    for (meta, bytes) in images {
        bucket
            .put(images::key(owner, &data.id, &meta.id), bytes)
            .execute()
            .await?;
    }
    let written = insert_fog(&db, owner, &data.id, body, &digest, Some(&images_json)).await?;
    with_refs(&db, owner, data.refs.as_deref(), written).await
}

async fn insert_fog(
    db: &D1Database,
    owner: &str,
    id: &str,
    body: &str,
    digest: &str,
    images_json: Option<&str>,
) -> ApiResult<(Fog, u16)> {
    let inserted = db
        .prepare(format!(
            "INSERT INTO fogs
        (owner_id, id, body, create_hash, created_at_ms, updated_at_ms, revision, images_json)
        VALUES (?1, ?2, ?3, ?4, ?5, ?5, 1, ?6)
        ON CONFLICT(owner_id, id) DO NOTHING RETURNING {COLUMNS}"
        ))
        .bind(&[
            owner.into(),
            id.into(),
            body.into(),
            digest.into(),
            time().into(),
            images_json.map_or(JsValue::NULL, JsValue::from),
        ])?
        .first::<Fog>(None)
        .await?;
    if let Some(fog) = inserted {
        return Ok((fog, 201));
    }
    let existing = stored(db, owner, id).await?.ok_or(NOT_FOUND)?;
    existing_create_response(existing, digest)
}

fn existing_create_response(existing: StoredFog, digest: &str) -> ApiResult<(Fog, u16)> {
    if existing.create_hash != digest {
        return Err(ApiError(
            409,
            "id_in_use",
            "This Fog ID belongs to a different create request",
        ));
    }
    if existing.deleted_at_ms.is_some() {
        return Err(ApiError(410, "fog_deleted", "This Fog has been deleted"));
    }
    Ok((existing.fog, 200))
}

async fn edit(
    db: &D1Database,
    owner: &str,
    id: &str,
    request: &mut Request,
) -> ApiResult<Response> {
    let revision = parse_revision(request.headers().get("If-Match")?.as_deref())?;
    let data: EditFog = read_json(request).await?;
    let existing = stored(db, owner, id)
        .await?
        .filter(|row| row.deleted_at_ms.is_none())
        .ok_or(NOT_FOUND)?;
    validate_body(&data.body, existing.fog.images_json.is_some())?;
    let body = empty_if_blank(&data.body);
    let updated = db.prepare(format!("UPDATE fogs SET body = ?4, updated_at_ms = MAX(updated_at_ms, ?5), revision = revision + 1
        WHERE owner_id = ?1 AND id = ?2 AND revision = ?3 AND deleted_at_ms IS NULL AND revision < {MAX_REVISION}
        RETURNING {COLUMNS}"))
        .bind(&[owner.into(), id.into(), (revision as f64).into(), body.into(), time().into()])?
        .first::<Fog>(None).await?;
    if let Some(fog) = updated {
        return with_refs(db, owner, data.refs.as_deref(), (fog, 200)).await;
    }
    let existing = stored(db, owner, id)
        .await?
        .filter(|row| row.deleted_at_ms.is_none())
        .ok_or(NOT_FOUND)?;
    if existing.fog.revision == revision + 1 && existing.fog.body == body {
        return with_refs(db, owner, data.refs.as_deref(), (existing.fog, 200)).await;
    }
    Err(CONFLICT)
}

async fn delete(
    env: &Env,
    db: &D1Database,
    owner: &str,
    id: &str,
    request: &Request,
) -> ApiResult<Response> {
    let revision = parse_revision(request.headers().get("If-Match")?.as_deref())?;
    let updated = db.prepare(format!("UPDATE fogs SET body = '', deleted_at_ms = MAX(updated_at_ms, ?4),
        updated_at_ms = MAX(updated_at_ms, ?4), revision = revision + 1
        WHERE owner_id = ?1 AND id = ?2 AND revision = ?3 AND deleted_at_ms IS NULL AND revision < {MAX_REVISION}
        RETURNING id"))
        .bind(&[owner.into(), id.into(), (revision as f64).into(), time().into()])?
        .first::<String>(Some("id")).await?;
    let existing = stored(db, owner, id).await?.ok_or(NOT_FOUND)?;
    if updated.is_some()
        || (existing.deleted_at_ms.is_some() && existing.fog.revision == revision + 1)
    {
        if let Some(metadata) = existing.fog.images_json {
            let list: Vec<images::Image> = serde_json::from_str(&metadata)
                .map_err(|_| ApiError(500, "internal_error", "Image metadata could not be read"))?;
            let bucket = images::bucket(env)?;
            for image in list {
                bucket.delete(images::key(owner, id, &image.id)).await?;
            }
        }
        return no_content();
    }
    if existing.deleted_at_ms.is_some() {
        return Err(NOT_FOUND);
    }
    Err(CONFLICT)
}

fn page_parameters(request: &Request) -> ApiResult<(usize, Option<Cursor>)> {
    let (limit, cursor, _) = page_parameters_with_bounds(request, false)?;
    Ok((limit, cursor))
}

type PageParameters = (usize, Option<Cursor>, Option<(u64, u64)>);

fn page_parameters_with_bounds(
    request: &Request,
    range_supported: bool,
) -> ApiResult<PageParameters> {
    let mut limit = None;
    let mut cursor = None;
    let mut from = None;
    let mut before = None;
    const INVALID_RANGE: ApiError =
        ApiError(400, "invalid_range", "Use both bounds for a calendar day");
    let bound = |value: &str| {
        value
            .parse::<u64>()
            .ok()
            .filter(|v| *v <= MAX_REVISION)
            .ok_or(INVALID_RANGE)
    };
    for (key, value) in request.url()?.query_pairs() {
        match key.as_ref() {
            "limit" if limit.is_none() => {
                limit = Some(
                    value
                        .parse::<usize>()
                        .ok()
                        .filter(|x| (1..=100).contains(x))
                        .ok_or(ApiError(
                            400,
                            "invalid_limit",
                            "Limit must be between 1 and 100",
                        ))?,
                )
            }
            "cursor" if cursor.is_none() => cursor = Some(Cursor::decode(&value)?),
            "created_from_ms" if range_supported && from.is_none() => from = Some(bound(&value)?),
            "created_before_ms" if range_supported && before.is_none() => {
                before = Some(bound(&value)?)
            }
            _ => {
                return Err(ApiError(
                    400,
                    "invalid_query",
                    "Unknown or duplicate query parameter",
                ));
            }
        }
    }
    let bounds = match (from, before) {
        (None, None) => None,
        (Some(start), Some(end)) if end > start && end - start <= 172_800_000 => Some((start, end)),
        _ => return Err(INVALID_RANGE),
    };
    Ok((limit.unwrap_or(30), cursor, bounds))
}

async fn list(
    db: &D1Database,
    owner: &str,
    request: &Request,
    include_images: bool,
) -> ApiResult<Response> {
    let (limit, cursor, bounds) = page_parameters_with_bounds(request, true)?;
    let mut sql =
        format!("SELECT {COLUMNS} FROM fogs WHERE owner_id = ?1 AND deleted_at_ms IS NULL");
    let mut values = vec![JsValue::from(owner)];
    if let Some((start, end)) = bounds {
        sql.push_str(" AND created_at_ms >= ? AND created_at_ms < ?");
        values.push((start as f64).into());
        values.push((end as f64).into());
    }
    if let Some(Cursor(_, stamp, id)) = cursor {
        sql.push_str(" AND (created_at_ms, id) < (?, ?)");
        values.push((stamp as f64).into());
        values.push(id.into());
    }
    sql.push_str(" ORDER BY created_at_ms DESC, id DESC LIMIT ?");
    values.push(((limit + 1) as f64).into());
    let stmt = db.prepare(sql).bind(&values)?;
    let mut items = stmt.all().await?.results::<Fog>()?;
    let more = items.len() > limit;
    items.truncate(limit);
    let mut read_only_ids = Vec::new();
    if !include_images {
        for fog in &mut items {
            if fog.images_json.take().is_some() {
                read_only_ids.push(fog.id.clone());
            }
        }
    }
    let next_cursor = more.then(|| Cursor::encode(items.last().expect("page is nonempty")));
    Ok(json_response(
        200,
        &Page {
            items,
            next_cursor,
            read_only_ids,
        },
    )?)
}

async fn route(mut request: Request, env: Env) -> ApiResult<Response> {
    let path = request.path();
    let access_mode = env.var("FOGDROP_AUTH_MODE").ok().map(|v| v.to_string());
    let ingress = env
        .var("FOGDROP_DEVICE_INGRESS")
        .ok()
        .map(|v| v.to_string());
    let path_ingress = ingress.as_deref() == Some("combined_path");
    // Both owner modes sit behind an origin check; "session" replaces the
    // Cloudflare Access application with the Worker's own login.
    let session_mode = access_mode.as_deref() == Some("session");
    let owner_mode = session_mode || access_mode.as_deref() == Some("access");
    // Public and credential-free: lets a self-hosted app check that an
    // address the user typed is a Fogdrop Worker before pairing (#146).
    if path == INSTANCE {
        return match request.method() {
            Method::Get | Method::Head => {
                let origin = env.var("FOGDROP_ORIGIN").ok().map(|v| v.to_string());
                let same_origin = match origin.as_deref() {
                    Some(origin) => request.url()?.origin().ascii_serialization() == origin,
                    None => false,
                };
                let unified = env
                    .var("FOGDROP_UNIFIED_API")
                    .ok()
                    .is_some_and(|value| value.to_string() == "1");
                Ok(json_response(
                    200,
                    &Instance::new(owner_mode && path_ingress && unified && same_origin),
                )?)
            }
            _ => unsupported("GET, HEAD"),
        };
    }
    let connection_base = if path_ingress {
        let origin = env.var("FOGDROP_ORIGIN").ok().map(|v| v.to_string());
        let origin = origin.as_deref().ok_or(NOT_FOUND)?;
        if !owner_mode
            || !device_auth::canonical_https(origin)
            || request.url()?.origin().ascii_serialization() != origin
        {
            return Err(NOT_FOUND);
        }
        if path == "/device" {
            return Err(NOT_FOUND);
        }
        if let Some(native_path) = path.strip_prefix("/device/") {
            let native_path = format!("/{native_path}");
            return device_auth::native(&mut request, &env, &native_path).await;
        }
        Some(format!("{origin}/device"))
    } else {
        // "web" is the same as no setting. The separate device-only Worker
        // ("native") was removed with the text-only Android client.
        match ingress.as_deref() {
            Some("web") | None => None,
            Some(_) => return Err(NOT_FOUND),
        }
    };
    // Posting tokens carry their own credential and never reach owner routes.
    if path == ingest::POST {
        return ingest::post(&mut request, &env).await;
    }
    // Mastodon's redirect may land in a browser without a Fogdrop login (the
    // Android app opens the system browser); the one-time state names the owner.
    if owner_mode && path == mastodon_oauth::CALLBACK {
        return mastodon_oauth::public_callback(&env, &request).await;
    }
    if session_mode && session::handles(&path) {
        return session::route(&mut request, &env, &path).await;
    }
    // Staged rollout: one canonical product URL for both credentials. Keep
    // the old /device alias until existing Android installations migrate.
    let unified = path_ingress
        && env
            .var("FOGDROP_UNIFIED_API")
            .ok()
            .is_some_and(|value| value.to_string() == "1");
    if unified {
        use device_auth::SharedRoute;
        if let Some(route) = SharedRoute::for_path(&path) {
            if route == SharedRoute::Exchange || request.headers().get("Authorization")?.is_some() {
                return device_auth::native(&mut request, &env, &path).await;
            }
            let owner = if session_mode {
                session::authorize(&request, &env, true).await?
            } else {
                access::authorize_shared_browser(&request, &access::Config::read(&env)?).await?
            };
            return match route {
                SharedRoute::Product => product_route(&env, owner, &path, &mut request).await,
                SharedRoute::Mastodon => mastodon_oauth::route(&env, owner, &path, &request).await,
                SharedRoute::Exchange => Err(NOT_FOUND),
            };
        }
    }
    let owner = match access_mode.as_deref() {
        Some("access") => {
            let config = access::Config::read(&env)?;
            let owner = access::authorize(&request, &config).await?;
            if !is_api_path(&path) {
                return web_asset(request, &env).await;
            }
            owner
        }
        Some("session") => {
            let api = is_api_path(&path);
            let owner = match session::authorize(&request, &env, false).await {
                Ok(owner) => owner,
                // A page load without a session goes to the login form;
                // API calls get a plain 401 for the app to handle.
                Err(error)
                    if error.0 == 401
                        && !api
                        && matches!(request.method(), Method::Get | Method::Head) =>
                {
                    return session::login_redirect();
                }
                Err(error) => return Err(error),
            };
            if !api {
                return web_asset(request, &env).await;
            }
            owner
        }
        Some(_) => return Err(access::DENY),
        None => authorize_local(&request, &env)?,
    };
    if device_auth::is_management(&path) {
        return device_auth::manage(
            &request,
            &env,
            owner,
            connection_base.as_deref().ok_or(NOT_FOUND)?,
        )
        .await;
    }
    if let Some(section) = path.strip_prefix(export::PREFIX) {
        if !owner_mode {
            return Err(NOT_FOUND);
        }
        return export::route(&env, owner, section, &request).await;
    }
    if let Some(rest) = path.strip_prefix(import::PREFIX) {
        if !owner_mode {
            return Err(NOT_FOUND);
        }
        return import::route(&env, owner, rest, &mut request).await;
    }
    if mastodon_oauth::handles(&path) && owner_mode {
        return mastodon_oauth::route(&env, owner, &path, &request).await;
    }
    product_route(&env, owner, &path, &mut request).await
}

fn is_api_path(path: &str) -> bool {
    path.starts_with("/api/") || path == "/api"
}

async fn web_asset(request: Request, env: &Env) -> ApiResult<Response> {
    if !matches!(request.method(), Method::Get | Method::Head) {
        return unsupported("GET, HEAD");
    }
    let response = env.service("WEB")?.fetch_request(request).await?;
    let headers = response.headers().clone();
    headers.set("Cache-Control", "private, no-store")?;
    headers.set("X-Content-Type-Options", "nosniff")?;
    Ok(response.with_headers(headers))
}

async fn product_route(
    env: &Env,
    owner: &str,
    path: &str,
    request: &mut Request,
) -> ApiResult<Response> {
    if path == article_preview::THUMBNAIL_PATH {
        return article_preview::thumbnail(request).await;
    }
    if app_update::handles(path) {
        return app_update::route(env, path, request).await;
    }
    if path == article_preview::PATH {
        return article_preview::route(request).await;
    }
    if ingest::is_management(path) {
        return ingest::manage(request, env, owner, path).await;
    }
    if weather::handles(path) {
        return weather::route(&env.d1("DB")?, owner, path, request).await;
    }
    if drop_activity::handles(path) {
        return drop_activity::route(&env.d1("DB")?, owner, path, request).await;
    }
    if drops::handles(path) {
        let db = env.d1("DB")?;
        return drops::route(&db, owner, path, request).await;
    }
    if path == fog_refs::REFERENCING || path == fog_refs::PENDING {
        if request.method() != Method::Get {
            return unsupported("GET");
        }
        let db = env.d1("DB")?;
        return if path == fog_refs::PENDING {
            fog_refs::pending(&db, owner, request).await
        } else {
            fog_refs::referencing(&db, owner, request).await
        };
    }
    if let Some(fog_id) = fog_refs::item_path(path) {
        if request.method() != Method::Put {
            return unsupported("PUT");
        }
        if !valid_id(fog_id) {
            return Err(BAD_ID);
        }
        let db = env.d1("DB")?;
        return fog_refs::put(&db, owner, fog_id, request).await;
    }
    if path == "/api/v1/fogs/with-images" {
        return match request.method() {
            Method::Post => create_with_images(env, owner, request).await,
            _ => unsupported("POST"),
        };
    }
    if let Some((fog_id, image_id)) = path
        .strip_prefix("/api/v1/fogs/")
        .and_then(|suffix| suffix.split_once("/images/"))
    {
        if request.method() != Method::Get {
            return unsupported("GET");
        }
        if !valid_id(fog_id)
            || image_id.len() != 64
            || !image_id
                .bytes()
                .all(|b| b.is_ascii_digit() || (b'a'..=b'f').contains(&b))
        {
            return Err(NOT_FOUND);
        }
        let db = env.d1("DB")?;
        let row = stored(&db, owner, fog_id)
            .await?
            .filter(|row| row.deleted_at_ms.is_none())
            .ok_or(NOT_FOUND)?;
        let metadata = row.fog.images_json.ok_or(NOT_FOUND)?;
        let list: Vec<images::Image> = serde_json::from_str(&metadata)
            .map_err(|_| ApiError(500, "internal_error", "Image metadata could not be read"))?;
        let image = list
            .iter()
            .find(|img| img.id == image_id)
            .ok_or(NOT_FOUND)?;
        return images::fetch(&images::bucket(env)?, owner, fog_id, image).await;
    }
    if path == COLLECTION {
        let db = env.d1("DB")?;
        return match request.method() {
            Method::Get => list(&db, owner, request, true).await,
            Method::Post => create(&db, owner, request).await,
            _ => unsupported("GET, POST"),
        };
    }
    let id = path
        .strip_prefix("/api/v1/fogs/")
        .filter(|id| !id.contains('/'))
        .ok_or(NOT_FOUND)?;
    if !valid_id(id) {
        return Err(BAD_ID);
    }
    let db = env.d1("DB")?;
    match request.method() {
        Method::Get => fog_response(
            stored(&db, owner, id)
                .await?
                .filter(|row| row.deleted_at_ms.is_none())
                .ok_or(NOT_FOUND)?
                .fog,
            200,
        ),
        Method::Patch => edit(&db, owner, id, request).await,
        Method::Delete => delete(env, &db, owner, id, request).await,
        _ => unsupported("GET, PATCH, DELETE"),
    }
}

#[event(fetch)]
async fn main(request: Request, env: Env, _ctx: Context) -> worker::Result<Response> {
    match route(request, env).await {
        Ok(response) => Ok(response),
        Err(error) => error.response(),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    const ID: &str = "44444444-4444-4444-8444-444444442f58";

    #[test]
    fn instance_answer_names_the_service() {
        assert_eq!(
            serde_json::to_value(Instance::new(true)).unwrap(),
            json!({"service": "fogdrop", "device_pairing": true})
        );
        assert_eq!(
            serde_json::to_value(Instance::new(false)).unwrap(),
            json!({"service": "fogdrop", "device_pairing": false})
        );
    }

    #[test]
    fn canonical_id() {
        assert!(valid_id(ID));
        assert!(!valid_id(&ID.to_uppercase()));
        assert!(!valid_id(&ID.replace('-', "")));
    }

    #[test]
    fn bounded_text_keeps_original_bytes() {
        assert!(validate_body(" 世界\r\n  ", false).is_ok());
        assert!(validate_body(&"界".repeat(BODY_LIMIT / 3), false).is_ok());
        assert!(validate_body(&"界".repeat(BODY_LIMIT / 3 + 1), false).is_err());
        assert!(validate_body("　\n ", false).is_err());
        assert!(validate_body("f\0g", false).is_err());
    }

    #[test]
    fn quoted_precondition() {
        assert_eq!(parse_revision(Some("\"31\"")).ok(), Some(31));
        for bad in [
            "\"0\"",
            "\"01\"",
            "W/\"1\"",
            "\"1\", \"2\"",
            "*",
            "\"9007199254740992\"",
        ] {
            assert!(parse_revision(Some(bad)).is_err(), "{bad}");
        }
        assert_eq!(parse_revision(None).err().map(|e| e.0), Some(428));
    }

    #[test]
    fn cursor_roundtrip_and_version() {
        let fog = Fog {
            id: ID.into(),
            body: String::new(),
            created_at_ms: 320,
            updated_at_ms: 321,
            revision: 2,
            images_json: None,
        };
        let c = Cursor::decode(&Cursor::encode(&fog)).ok().unwrap();
        assert_eq!((c.0, c.1, c.2.as_str()), (1, 320, ID));
        assert!(Cursor::decode(&"a".repeat(150)).is_err());
        assert!(Cursor::decode(&URL_SAFE_NO_PAD.encode(format!("[2,320,\"{ID}\"]"))).is_err());
    }
}
