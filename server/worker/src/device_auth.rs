//! Paired Android devices: pairing, device tokens and the shared product routes.
//! Device management stays with the owner's browser login.
use super::{
    ApiError, ApiResult, Digest, Env, Method, Request, Response, Sha256, URL_SAFE_NO_PAD, Url,
    access, json, json_response, mastodon_oauth, no_content, read_bounded_json, unsupported,
};
use base64::Engine;
use serde::{Deserialize, Serialize};
use worker::wasm_bindgen::JsCast;
use worker::web_sys::WorkerGlobalScope;

const MANAGE: &str = "/api/v1/devices";
pub(super) const EXCHANGE: &str = "/api/v1/device-session";
const PAIR_LIFETIME: u64 = 5 * 60 * 1000;
const TOKEN_LIFETIME: u64 = 30 * 24 * 60 * 60 * 1000;
const UNAVAILABLE: ApiError = ApiError(404, "not_found", "Not found");
const INTERNAL: ApiError = ApiError(500, "internal_error", "Device authentication unavailable");

const REDEEM: &str = "UPDATE native_devices
    SET pair_hash = NULL, token_hash = ?1, token_expires_at_ms = ?2
    WHERE pair_hash = ?3 AND pair_expires_at_ms > ?4 AND token_hash IS NULL
    RETURNING id";
const AUTHORIZE: &str = "SELECT owner_id, token_expires_at_ms FROM native_devices
    WHERE token_hash = ?1 AND token_expires_at_ms > ?2";
// Moves the expiry forward only; a concurrent request may have done it already.
const EXTEND: &str = "UPDATE native_devices SET token_expires_at_ms = ?1
    WHERE token_hash = ?2 AND token_expires_at_ms < ?1";
/// The response header that tells the app when its token now expires (#204).
pub(super) const EXPIRES_HEADER: &str = "X-Fogdrop-Token-Expires";
const REVOKE: &str = "DELETE FROM native_devices WHERE owner_id = ?1 AND id = ?2 RETURNING id";

pub(super) fn canonical_https(value: &str) -> bool {
    Url::parse(value)
        .is_ok_and(|url| url.scheme() == "https" && url.origin().ascii_serialization() == value)
}

pub(super) fn is_management(path: &str) -> bool {
    path == MANAGE || path.starts_with("/api/v1/devices/")
}

pub(super) fn fresh_secret<const N: usize>() -> ApiResult<String> {
    let global: WorkerGlobalScope = js_sys::global().unchecked_into();
    let mut bytes = [0; N];
    global
        .crypto()
        .map_err(|_| INTERNAL)?
        .get_random_values_with_u8_array(&mut bytes)
        .map_err(|_| INTERNAL)?;
    Ok(URL_SAFE_NO_PAD.encode(bytes))
}

pub(super) fn digest(secret: &str) -> ApiResult<String> {
    if secret.len() != 43
        || !URL_SAFE_NO_PAD
            .decode(secret)
            .is_ok_and(|bytes| bytes.len() == 32)
    {
        return Err(access::DENY);
    }
    Ok(format!("{:x}", Sha256::digest(secret.as_bytes())))
}

fn now_ms() -> u64 {
    js_sys::Date::now() as u64
}

#[derive(Deserialize)]
struct Id {
    id: String,
}

#[derive(Deserialize, Serialize)]
struct Device {
    id: String,
    created_at_ms: u64,
    token_expires_at_ms: Option<u64>,
}

#[derive(Deserialize)]
struct Identity {
    owner_id: String,
    token_expires_at_ms: u64,
}

/// A token in use is extended to a full lifetime once less than half of it is
/// left (#204), so an active device writes this row about twice a month. A
/// device left unused still expires.
fn renewed_expiry(now: u64, expires: u64) -> Option<u64> {
    (expires.saturating_sub(now) < TOKEN_LIFETIME / 2).then_some(now + TOKEN_LIFETIME)
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct PairCode {
    code: String,
}

pub(super) async fn manage(
    req: &Request,
    env: &Env,
    owner: &str,
    connection_base: &str,
) -> ApiResult<Response> {
    let path = req.path();
    let db = env.d1("DB")?;
    let now = now_ms();
    if path == MANAGE {
        return match req.method() {
            Method::Get => {
                let devices = db
                    .prepare(
                        "SELECT id, created_at_ms, token_expires_at_ms
                    FROM native_devices WHERE owner_id = ?1
                    AND COALESCE(token_expires_at_ms, pair_expires_at_ms) > ?2
                    ORDER BY created_at_ms DESC LIMIT 12",
                    )
                    .bind(&[owner.into(), (now as f64).into()])?
                    .all()
                    .await?
                    .results::<Device>()?;
                Ok(json_response(200, &json!({"devices": devices}))?)
            }
            Method::Post => {
                let code = fresh_secret::<32>()?;
                let id = fresh_secret::<16>()?;
                let expires = now + PAIR_LIFETIME;
                db.prepare(
                    "DELETE FROM native_devices WHERE owner_id = ?1
                    AND COALESCE(token_expires_at_ms, pair_expires_at_ms) <= ?2",
                )
                .bind(&[owner.into(), (now as f64).into()])?
                .run()
                .await?;
                let inserted = db
                    .prepare(
                        "INSERT INTO native_devices
                    (id, owner_id, created_at_ms, pair_hash, pair_expires_at_ms)
                    SELECT ?1, ?2, ?3, ?4, ?5 WHERE
                    (SELECT count(*) FROM native_devices WHERE owner_id = ?2) < 12
                    RETURNING id",
                    )
                    .bind(&[
                        id.as_str().into(),
                        owner.into(),
                        (now as f64).into(),
                        digest(&code)?.into(),
                        (expires as f64).into(),
                    ])?
                    .first::<Id>(None)
                    .await?;
                let id = inserted
                    .ok_or(ApiError(409, "device_limit", "Remove a device first"))?
                    .id;
                Ok(json_response(
                    201,
                    &json!({
                        "id": id, "code": code, "expires_at_ms": expires, "origin": connection_base
                    }),
                )?)
            }
            _ => unsupported("GET, POST"),
        };
    }

    let id = path.strip_prefix("/api/v1/devices/").ok_or(UNAVAILABLE)?;
    if id.len() != 22
        || !URL_SAFE_NO_PAD
            .decode(id)
            .is_ok_and(|bytes| bytes.len() == 16)
    {
        return Err(UNAVAILABLE);
    }
    if req.method() != Method::Delete {
        return unsupported("DELETE");
    }
    db.prepare(REVOKE)
        .bind(&[owner.into(), id.into()])?
        .first::<Id>(None)
        .await?
        .ok_or(UNAVAILABLE)?;
    no_content()
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) enum SharedRoute {
    Exchange,
    Product,
    Mastodon,
}

impl SharedRoute {
    /// Where a paired device's request goes. Every API path except the few in
    /// [`device_denied`] reaches the same handlers as the Web app, so a new
    /// product API needs no change here or in the Android client.
    pub(super) fn for_path(path: &str) -> Option<Self> {
        if path == EXCHANGE {
            Some(Self::Exchange)
        } else if device_denied(path) || !path.starts_with("/api/v1/") {
            None
        } else if mastodon_oauth::handles(path) {
            Some(Self::Mastodon)
        } else {
            Some(Self::Product)
        }
    }
}

/// Paths a paired device may never use, even with a valid token: device
/// management (pairing and revoking), the owner login and setup, the backup
/// export and import, posting with an API token, and Mastodon's redirect back
/// to Fogdrop.
pub(super) fn device_denied(path: &str) -> bool {
    is_management(path)
        || super::session::handles(path)
        || path == "/api/v1/export"
        || path.starts_with(super::export::PREFIX)
        || path == "/api/v1/import"
        || path.starts_with(super::import::PREFIX)
        || path == super::ingest::POST
        || path.starts_with("/api/v1/ingest/")
        || mastodon_oauth::browser_only(path)
}

pub(super) async fn native(req: &mut Request, env: &Env, path: &str) -> ApiResult<Response> {
    if device_denied(path) || (path != EXCHANGE && SharedRoute::for_path(path).is_none()) {
        return Err(UNAVAILABLE);
    }
    // The app marks every request. Requests without the marker (the removed
    // text-only client) are refused after the credential check, so an
    // anonymous request still gets 401.
    let shared_route = if req.headers().get("X-Fogdrop-Device-Api")?.as_deref() == Some("shared-v1")
    {
        SharedRoute::for_path(path)
    } else {
        None
    };
    if req.headers().get("Origin")?.is_some() {
        return Err(access::DENY);
    }
    if path == EXCHANGE {
        if req.method() != Method::Post {
            return unsupported("POST");
        }
        // Single-owner preview: cap the entire exchange route, not just each IP.
        // Missing bindings fail closed, before a request reaches D1.
        if !env
            .rate_limiter("DEVICE_PAIR_LIMIT")?
            .limit("pair".to_owned())
            .await?
            .success
        {
            return Err(ApiError(429, "rate_limited", "Too many pairing attempts"));
        }
        let pair: PairCode = read_bounded_json(req, 256).await?;
        let pair_hash = digest(&pair.code)?;
        let token = fresh_secret::<32>()?;
        let now = now_ms();
        let expires = now + TOKEN_LIFETIME;
        let id = env
            .d1("DB")?
            .prepare(REDEEM)
            .bind(&[
                digest(&token)?.into(),
                (expires as f64).into(),
                pair_hash.into(),
                (now as f64).into(),
            ])?
            .first::<Id>(None)
            .await?
            .ok_or(access::DENY)?
            .id;
        return Ok(json_response(
            201,
            &json!({
                "id": id, "token": token, "expires_at_ms": expires
            }),
        )?);
    }
    // Every data route below uses the same device credential check.
    let authorization = req.headers().get("Authorization")?.ok_or(access::DENY)?;
    let digest = digest(authorization.strip_prefix("Bearer ").ok_or(access::DENY)?)?;
    if !env
        .rate_limiter("DEVICE_API_LIMIT")?
        .limit("fogs".to_owned())
        .await?
        .success
    {
        return Err(ApiError(429, "rate_limited", "Too many device requests"));
    }
    let db = env.d1("DB")?;
    let now = now_ms();
    let user = db
        .prepare(AUTHORIZE)
        .bind(&[digest.clone().into(), (now as f64).into()])?
        .first::<Identity>(None)
        .await?
        .ok_or(access::DENY)?;
    let mut expires = user.token_expires_at_ms;
    if let Some(renewed) = renewed_expiry(now, expires) {
        db.prepare(EXTEND)
            .bind(&[(renewed as f64).into(), digest.into()])?
            .run()
            .await?;
        expires = renewed;
    }
    let mut response = match shared_route {
        Some(SharedRoute::Product) => super::product_route(env, &user.owner_id, path, req).await,
        Some(SharedRoute::Mastodon) => {
            mastodon_oauth::paired_oauth_route(env, &db, &user.owner_id, path, req).await
        }
        Some(SharedRoute::Exchange) | None => Err(UNAVAILABLE),
    }?;
    // A response passed through from elsewhere may have read-only headers;
    // the app then learns the new expiry from its next request.
    let _ = response
        .headers_mut()
        .set(EXPIRES_HEADER, &expires.to_string());
    Ok(response)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_token_in_use_is_extended_once_half_its_lifetime_is_gone() {
        let now = 1_000 * TOKEN_LIFETIME;
        assert_eq!(renewed_expiry(now, now + TOKEN_LIFETIME), None);
        assert_eq!(renewed_expiry(now, now + TOKEN_LIFETIME / 2), None);
        assert_eq!(
            renewed_expiry(now, now + TOKEN_LIFETIME / 2 - 1),
            Some(now + TOKEN_LIFETIME)
        );
        assert_eq!(renewed_expiry(now, now + 1), Some(now + TOKEN_LIFETIME));
    }

    #[test]
    fn shared_device_reaches_every_api_path_except_the_denied_ones() {
        let id = "12345678-1234-4234-8234-123456789abc";
        for path in [
            "/api/v1/fogs".to_owned(),
            "/api/v1/fogs/with-images".to_owned(),
            format!("/api/v1/fogs/{id}"),
            format!("/api/v1/fogs/{id}/images/{}", "a".repeat(64)),
            "/api/v1/drops".to_owned(),
            "/api/v1/drops/daily".to_owned(),
            "/api/v1/weather/settings".to_owned(),
            "/api/v1/drop-activity/entries".to_owned(),
            "/api/v1/ingest-tokens".to_owned(),
            "/api/v1/ingest-sources/daily".to_owned(),
            super::super::article_preview::PATH.to_owned(),
            // A product API added later needs no change to reach the app.
            "/api/v1/some-future-api".to_owned(),
        ] {
            assert_eq!(
                SharedRoute::for_path(&path),
                Some(SharedRoute::Product),
                "{path}"
            );
        }
        for path in [
            "/api/v1/mastodon/oauth",
            "/api/v1/mastodon/oauth/start",
            "/api/v1/mastodon/oauth/posts",
            "/api/v1/mastodon/oauth/disconnect",
            "/api/v1/mastodon/oauth/archive/refresh",
            "/api/v1/mastodon/oauth/images/1/2",
        ] {
            assert_eq!(
                SharedRoute::for_path(path),
                Some(SharedRoute::Mastodon),
                "{path}"
            );
        }
        assert_eq!(SharedRoute::for_path(EXCHANGE), Some(SharedRoute::Exchange));
    }

    #[test]
    fn shared_device_never_reaches_management_login_backup_or_posting() {
        for path in [
            "/api/v1/devices",
            "/api/v1/devices/abc",
            "/api/v1/session",
            "/api/v1/session/logout",
            "/api/v1/setup",
            "/login",
            "/setup",
            "/api/v1/export",
            "/api/v1/export/manifest",
            "/api/v1/export/fogs",
            "/api/v1/ingest/fogs",
            "/api/v1/mastodon/oauth/callback",
            "/",
            "/index.html",
        ] {
            assert_eq!(SharedRoute::for_path(path), None, "{path}");
        }
        for path in [
            "/api/v1/devices",
            "/api/v1/session",
            "/api/v1/export/fogs",
            "/api/v1/ingest/fogs",
            "/api/v1/mastodon/oauth/callback",
        ] {
            assert!(device_denied(path), "{path}");
        }
        assert!(!device_denied("/api/v1/ingest-tokens"));
        assert!(!device_denied("/api/v1/fogs"));
    }

    #[test]
    fn accepts_only_canonical_256_bit_secrets() {
        let token = URL_SAFE_NO_PAD.encode([1; 32]);
        assert_eq!(digest(&token).ok().unwrap().len(), 64);
        assert!(digest("short").is_err());
        assert!(digest(&format!("{token}=")).is_err());
        assert!(digest(&format!("{token}\n")).is_err());
    }
}
