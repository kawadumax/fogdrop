//! Bounded, credential-free Mastodon preview-image proxy and private snapshots.
use super::{
    AbortSignal, ApiError, ApiResult, Config, D1Database, Env, Fetch, Headers, INTERNAL, Request,
    RequestInit, RequestRedirect, Response, Session, StreamExt, Url, Value, crypto, json, now,
    numeric, random,
};
use crate::{NOT_FOUND, fingerprint, images};
use base64::Engine;
use serde::{Deserialize, Serialize};

const MAX_BYTES: usize = 512 * 1024;
const MAX_ATTACHMENTS: usize = 4;
const ATTEMPTS_PER_REFRESH: usize = 4;
const MEDIA_INVALID: ApiError = ApiError(
    422,
    "mastodon_image_unsupported",
    "Unsupported Mastodon image",
);

pub(super) struct Candidate {
    id: String,
    url: Url,
    alt: Option<String>,
}

impl Candidate {
    pub(super) fn id(&self) -> &str {
        &self.id
    }
}

#[derive(Serialize, Deserialize)]
pub(super) struct Saved {
    id: String,
    alt: Option<String>,
    mime: String,
    nonce: String,
}

impl Saved {
    pub(super) fn id(&self) -> &str {
        &self.id
    }
}

fn approved_url(config: &Config, raw: &str) -> Option<Url> {
    if raw.len() > 2048 {
        return None;
    }
    let uri = Url::parse(raw).ok()?;
    if uri.scheme() != "https"
        || uri.port().is_some()
        || uri.password().is_some()
        || !uri.username().is_empty()
        || uri.fragment().is_some()
        || uri.path() == "/"
    {
        return None;
    }
    let origin = uri.origin();
    (origin == config.home.origin()
        || config
            .media
            .as_ref()
            .is_some_and(|url| url.origin() == origin))
    .then_some(uri)
}

pub(super) fn candidates(config: &Config, raw: &Value) -> Vec<Candidate> {
    let Some(attachments) = raw.get("media_attachments").and_then(Value::as_array) else {
        return Vec::new();
    };
    let mut seen = Vec::<String>::new();
    attachments
        .iter()
        .take(MAX_ATTACHMENTS)
        .filter_map(|entry| {
            let id = entry.get("id")?.as_str()?;
            if !numeric(id)
                || seen.iter().any(|value| value == id)
                || entry.get("type")?.as_str()? != "image"
            {
                return None;
            }
            let url = approved_url(config, entry.get("preview_url")?.as_str()?)?;
            let alt = entry
                .get("description")
                .and_then(Value::as_str)
                .map(|s| s.trim().chars().take(1500).collect::<String>())
                .filter(|s| !s.is_empty());
            seen.push(id.to_owned());
            Some(Candidate {
                id: id.to_owned(),
                url,
                alt,
            })
        })
        .collect()
}

pub(super) fn live_refs(items: &[Candidate]) -> Value {
    Value::Array(
        items
            .iter()
            .map(|x| json!({"id": x.id, "alt": x.alt}))
            .collect(),
    )
}

pub(super) fn saved_refs(raw: &Value) -> Vec<Saved> {
    raw.get("saved_images")
        .cloned()
        .and_then(|v| serde_json::from_value::<Vec<Saved>>(v).ok())
        .unwrap_or_default()
        .into_iter()
        .take(MAX_ATTACHMENTS)
        .filter(|x| {
            numeric(&x.id)
                && x.nonce.len() == 22
                && super::opaque(&x.nonce, 22)
                && matches!(x.mime.as_str(), "image/jpeg" | "image/png")
        })
        .collect()
}

pub(super) fn project_saved(mut row: Value) -> Value {
    let exposed = Value::Array(
        saved_refs(&row)
            .into_iter()
            .map(|x| json!({"id": x.id, "alt": x.alt}))
            .collect(),
    );
    if let Some(obj) = row.as_object_mut() {
        obj.remove("saved_images");
        obj.insert("image_refs".to_owned(), exposed);
        obj.insert("archived".to_owned(), Value::Bool(true));
    }
    row
}

fn key(config: &Config, owner: &str, account: &str, post: &str, image: &Saved) -> String {
    archive_key(
        &config.home.origin().ascii_serialization(),
        owner,
        account,
        post,
        image,
    )
}

/// The R2 key of a saved image that a backup import brings back.
pub(super) fn import_key(
    origin: &str,
    owner: &str,
    account: &str,
    post: &str,
    id: &str,
    nonce: &str,
) -> String {
    let image = Saved {
        id: id.to_owned(),
        alt: None,
        mime: String::new(),
        nonce: nonce.to_owned(),
    };
    archive_key(origin, owner, account, post, &image)
}

pub(super) const MAX_IMPORT_BYTES: usize = MAX_BYTES;

fn archive_key(origin: &str, owner: &str, account: &str, post: &str, image: &Saved) -> String {
    format!(
        "mastodon/{}/{}/{account}/{post}/{}/{}",
        fingerprint(owner),
        fingerprint(origin),
        image.id,
        image.nonce
    )
}

async fn raster(url: &Url) -> ApiResult<(Vec<u8>, &'static str)> {
    let mut init = RequestInit::new();
    let headers = Headers::new();
    headers.set("Accept", "image/jpeg, image/png")?;
    headers.set("Cache-Control", "no-store")?;
    init.with_headers(headers);
    init.with_redirect(RequestRedirect::Manual);
    let req = Request::new_with_init(url.as_str(), &init).map_err(|_| NOT_FOUND)?;
    let signal = AbortSignal::from(super::web_sys::AbortSignal::timeout_with_u32(5000));
    let mut res = Fetch::Request(req)
        .send_with_signal(&signal)
        .await
        .map_err(|_| NOT_FOUND)?;
    if res.status_code() != 200 {
        return Err(NOT_FOUND);
    }
    let content = res.headers().get("Content-Type")?.unwrap_or_default();
    let mime = match content.split(';').next().unwrap_or_default().trim() {
        "image/jpeg" => "image/jpeg",
        "image/png" => "image/png",
        _ => return Err(MEDIA_INVALID),
    };
    if res
        .headers()
        .get("Content-Length")?
        .and_then(|s| s.parse::<usize>().ok())
        .is_some_and(|length| length > MAX_BYTES)
    {
        return Err(MEDIA_INVALID);
    }
    let mut bytes = Vec::new();
    let mut stream = res.stream().map_err(|_| MEDIA_INVALID)?;
    while let Some(chunk) = stream.next().await {
        let chunk = chunk.map_err(|_| MEDIA_INVALID)?;
        if chunk.len() > MAX_BYTES - bytes.len() {
            return Err(MEDIA_INVALID);
        }
        bytes.extend_from_slice(&chunk);
    }
    validate_raster(&bytes, mime)?;
    Ok((bytes, mime))
}

fn validate_raster(bytes: &[u8], mime: &str) -> ApiResult<()> {
    let dimensions = match mime {
        "image/png" => {
            let mut left = bytes.get(8..).ok_or(MEDIA_INVALID)?;
            let mut end = false;
            while let Some(head) = left.get(..8) {
                let length =
                    u32::from_be_bytes(head[..4].try_into().map_err(|_| MEDIA_INVALID)?) as usize;
                let name = &head[4..];
                if matches!(name, b"acTL" | b"fcTL" | b"fdAT") {
                    return Err(MEDIA_INVALID);
                }
                let consumed = length.checked_add(12).ok_or(MEDIA_INVALID)?;
                left = left.get(consumed..).ok_or(MEDIA_INVALID)?;
                if name == b"IEND" {
                    end = length == 0 && left.is_empty();
                    break;
                }
            }
            if !end {
                return Err(MEDIA_INVALID);
            }
            images::png_size(bytes)
        }
        "image/jpeg" => images::jpeg_size(bytes),
        _ => None,
    };
    if !dimensions.is_some_and(|(w, h)| (1..=2048).contains(&w) && (1..=2048).contains(&h)) {
        return Err(MEDIA_INVALID);
    }
    Ok(())
}

fn respond(bytes: Vec<u8>, mime: &str) -> ApiResult<Response> {
    if bytes.len() > MAX_BYTES {
        return Err(MEDIA_INVALID);
    }
    let mut response = Response::from_bytes(bytes)?;
    let headers = response.headers_mut();
    headers.set("Content-Type", mime)?;
    headers.set("Cache-Control", "private, no-store")?;
    headers.set("X-Content-Type-Options", "nosniff")?;
    headers.set("Cross-Origin-Resource-Policy", "same-origin")?;
    headers.set("Content-Security-Policy", "default-src 'none'; sandbox")?;
    Ok(response)
}

pub(super) async fn live_image(candidate: &Candidate) -> ApiResult<Response> {
    let (bytes, mime) = raster(&candidate.url).await?;
    respond(bytes, mime)
}

pub(super) async fn saved_image(
    config: &Config,
    env: &Env,
    owner: &str,
    account: &str,
    post: &str,
    image: &Saved,
) -> ApiResult<Response> {
    export_saved_image(
        env,
        owner,
        &config.home.origin().ascii_serialization(),
        account,
        post,
        image,
    )
    .await
}

pub(super) async fn export_saved_image(
    env: &Env,
    owner: &str,
    origin: &str,
    account: &str,
    post: &str,
    image: &Saved,
) -> ApiResult<Response> {
    let object = images::bucket(env)?
        .get(archive_key(origin, owner, account, post, image))
        .execute()
        .await?
        .ok_or(NOT_FOUND)?;
    if object.size() > MAX_BYTES as u64 {
        return Err(MEDIA_INVALID);
    }
    respond(object.body().ok_or(NOT_FOUND)?.bytes().await?, &image.mime)
}

pub(super) async fn payload(
    config: &Config,
    db: &D1Database,
    owner: &str,
    account: &str,
    post: &str,
) -> ApiResult<Option<String>> {
    archived_payload(
        db,
        owner,
        &config.home.origin().ascii_serialization(),
        account,
        post,
    )
    .await
}

pub(super) async fn archived_payload(
    db: &D1Database,
    owner: &str,
    origin: &str,
    account: &str,
    post: &str,
) -> ApiResult<Option<String>> {
    Ok(db.prepare("SELECT payload FROM mastodon_archive WHERE owner_id = ?1 AND origin = ?2 AND account_id = ?3 AND post_id = ?4 AND payload IS NOT NULL")
        .bind(&[owner.into(), origin.into(), account.into(), post.into()])?
        .first::<String>(Some("payload")).await?)
}

pub(super) async fn capture(
    config: &Config,
    env: &Env,
    db: &D1Database,
    owner: &str,
    connected: &Session,
    hash: &str,
    entries: &[(Value, Vec<Candidate>)],
) -> ApiResult<()> {
    let Ok(bucket) = images::bucket(env) else {
        return Ok(());
    };
    let origin = config.home.origin().ascii_serialization();
    let account = connected.account.id.as_str();
    let crypto = crypto()?;
    let mut remaining = ATTEMPTS_PER_REFRESH;
    let count = entries.len();
    if count == 0 {
        return Ok(());
    }
    // Rotate the first inspected post each refresh window so an unavailable
    // upstream preview can't permanently starve later posts.
    let offset = (now() / 900) as usize % count;
    for (row, candidates) in entries.iter().cycle().skip(offset).take(count) {
        if remaining == 0 {
            break;
        }
        if candidates.is_empty() {
            continue;
        }
        let post = row.get("id").and_then(Value::as_str).ok_or(INTERNAL)?;
        let Some(raw) = payload(config, db, owner, account, post).await? else {
            continue;
        };
        let mut existing = saved_refs(&serde_json::from_str(&raw).map_err(|_| INTERNAL)?);
        for candidate in candidates {
            if remaining == 0 || existing.len() >= MAX_ATTACHMENTS {
                break;
            }
            if existing.iter().any(|x| x.id == candidate.id) {
                continue;
            }
            remaining -= 1;
            let Ok((bytes, mime)) = raster(&candidate.url).await else {
                continue;
            };
            let image = Saved {
                id: candidate.id.clone(),
                alt: candidate.alt.clone(),
                mime: mime.to_owned(),
                nonce: super::URL_SAFE_NO_PAD.encode(random::<16>(&crypto)?),
            };
            let object_key = key(config, owner, account, post, &image);
            if bucket.put(&object_key, bytes).execute().await.is_err() {
                continue;
            }
            let json = serde_json::to_string(&image).map_err(|_| INTERNAL)?;
            let attached = async {
                db.prepare(
                    "UPDATE mastodon_archive SET payload = json_insert(json_insert(payload, '$.saved_images', json('[]')), '$.saved_images[#]', json(?5))
                     WHERE owner_id = ?1 AND origin = ?2 AND account_id = ?3 AND post_id = ?4 AND payload IS NOT NULL
                     AND coalesce(json_array_length(payload, '$.saved_images'), 0) < 4
                     AND NOT EXISTS (SELECT 1 FROM json_each(payload, '$.saved_images') WHERE json_extract(value, '$.id') = ?6)
                     AND EXISTS (SELECT 1 FROM mastodon_archive_settings WHERE owner_id = ?1 AND origin = ?2 AND account_id = ?3 AND enabled = 1)
                     AND EXISTS (SELECT 1 FROM mastodon_oauth_sessions WHERE owner_id = ?1 AND session_hash = ?7 AND expires_s > ?8)
                     RETURNING post_id"
                ).bind(&[owner.into(), origin.as_str().into(), account.into(), post.into(), json.into(), candidate.id.as_str().into(), hash.into(), (now() as f64).into()])?
                 .first::<String>(Some("post_id")).await
            }.await;
            match attached {
                Ok(Some(_)) => existing.push(image),
                Ok(None) => {
                    bucket.delete(&object_key).await?;
                }
                Err(error) => {
                    // A commit may have succeeded before the response was lost;
                    // don't remove bytes while any authenticated row references them.
                    if let Ok(Some(row)) = payload(config, db, owner, account, post).await {
                        let row: Value = serde_json::from_str(&row).map_err(|_| INTERNAL)?;
                        if !saved_refs(&row).iter().any(|x| x.nonce == image.nonce) {
                            bucket.delete(&object_key).await?;
                        }
                    }
                    return Err(error.into());
                }
            }
        }
    }
    Ok(())
}

pub(super) async fn remove(
    config: &Config,
    env: &Env,
    db: &D1Database,
    owner: &str,
    account: &str,
    post: &str,
) -> ApiResult<()> {
    let origin = config.home.origin().ascii_serialization();
    for _ in 0..4 {
        let Some(raw) = payload(config, db, owner, account, post).await? else {
            return Ok(());
        };
        let row: Value = serde_json::from_str(&raw).map_err(|_| INTERNAL)?;
        let removed = db.prepare(
            "UPDATE mastodon_archive SET payload = NULL
             WHERE owner_id = ?1 AND origin = ?2 AND account_id = ?3 AND post_id = ?4 AND payload = ?5
             RETURNING post_id"
        ).bind(&[owner.into(), origin.as_str().into(), account.into(), post.into(), raw.into()])?
        .first::<String>(Some("post_id")).await?;
        if removed.is_none() {
            continue;
        }
        let refs = saved_refs(&row);
        if !refs.is_empty() {
            let bucket = images::bucket(env)?;
            // Logical delete happened first; no CDN or subsequent archive read
            // can serve these objects even if R2 cleanup temporarily fails.
            for image in &refs {
                bucket
                    .delete(key(config, owner, account, post, image))
                    .await?;
            }
        }
        return Ok(());
    }
    Err(super::ApiError(
        409,
        "mastodon_archive_busy",
        "Try removing the post again",
    ))
}
