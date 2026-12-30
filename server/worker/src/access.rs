//! Verify Cloudflare Access application assertions before touching assets or D1.
//! Static Assets routing doesn't forward ctx.access to this Worker.
use super::{ApiError, ApiResult, StreamExt, URL_SAFE_NO_PAD};
use base64::Engine;
use serde::Deserialize;
use std::cell::RefCell;
use worker::wasm_bindgen::{JsCast, JsValue};
use worker::wasm_bindgen_futures::JsFuture;
use worker::{AbortSignal, Env, Fetch, Method, Request, RequestInit, RequestRedirect, web_sys};

const CERT_PATH: &str = "/cdn-cgi/access/certs";
const CACHE_MS: f64 = 120_000.0;
const RSA: &str = "RSASSA-PKCS1-v1_5";
const MAX_JWKS: usize = 64 * 1024;

pub(super) const DENY: ApiError = ApiError(401, "unauthorized", "Authentication required");
const OWNER_DENY: ApiError = ApiError(403, "forbidden", "This account does not have access");

pub(super) struct Config {
    issuer: String,
    audience: String,
    owner_email: String,
    origin: String,
}

fn read(env: &Env, key: &str) -> ApiResult<String> {
    env.var(key).map(|v| v.to_string()).map_err(|_| DENY)
}

impl Config {
    pub(super) fn read(env: &Env) -> ApiResult<Self> {
        let config = Self {
            issuer: read(env, "ACCESS_ISSUER")?,
            audience: read(env, "ACCESS_AUDIENCE")?,
            owner_email: read(env, "ACCESS_OWNER_EMAIL")?,
            origin: read(env, "FOGDROP_ORIGIN")?,
        };
        if !valid_issuer(&config.issuer)
            || config.audience.len() != 64
            || !config.audience.bytes().all(|b| b.is_ascii_hexdigit())
            || !config.owner_email.contains('@')
            || config.owner_email.len() > 254
            || !config.origin.starts_with("https://")
        {
            return Err(DENY);
        }
        Ok(config)
    }

    pub(super) fn check_origin(&self, request: &Request) -> ApiResult<()> {
        if request.url()?.origin().ascii_serialization() != self.origin {
            return Err(DENY);
        }
        if matches!(
            request.method(),
            Method::Post | Method::Put | Method::Patch | Method::Delete
        ) && request.headers().get("Origin")?.as_deref() != Some(&self.origin)
        {
            return Err(OWNER_DENY);
        }
        Ok(())
    }
}

fn valid_issuer(s: &str) -> bool {
    s.strip_prefix("https://")
        .and_then(|rest| rest.strip_suffix(".cloudflareaccess.com"))
        .is_some_and(|team| {
            !team.is_empty()
                && team.len() <= 63
                && team
                    .bytes()
                    .all(|c| c.is_ascii_lowercase() || c.is_ascii_digit() || c == b'-')
                && !team.starts_with('-')
                && !team.ends_with('-')
        })
}

#[derive(Deserialize)]
struct Header {
    alg: String,
    kid: String,
    #[serde(default)]
    crit: Option<serde_json::Value>,
    #[serde(default)]
    b64: Option<serde_json::Value>,
}

#[derive(Deserialize)]
struct Claims {
    iss: String,
    aud: Vec<String>,
    exp: u64,
    iat: u64,
    nbf: Option<u64>,
    sub: String,
    email: Option<String>,
}

struct Assertion<'a> {
    kid: String,
    signing_input: &'a [u8],
    signature: Vec<u8>,
}

impl<'a> Assertion<'a> {
    fn checked(token: &'a str, config: &Config, now: u64) -> ApiResult<Self> {
        if token.len() > 8192 {
            return Err(DENY);
        }
        let (input, signature) = token.rsplit_once('.').ok_or(DENY)?;
        let (header, payload) = input.split_once('.').ok_or(DENY)?;
        let decode = |part: &str| URL_SAFE_NO_PAD.decode(part).map_err(|_| DENY);
        let header: Header = serde_json::from_slice(&decode(header)?).map_err(|_| DENY)?;
        if header.alg != "RS256"
            || !valid_kid(&header.kid)
            || header.crit.is_some()
            || header.b64.is_some()
        {
            return Err(DENY);
        }
        let claims: Claims = serde_json::from_slice(&decode(payload)?).map_err(|_| DENY)?;
        if claims.iss != config.issuer
            || !claims.aud.iter().any(|aud| aud == &config.audience)
            || claims.exp <= now
            || claims.iat > now + 30
            || claims.exp <= claims.iat
            || claims.nbf.is_some_and(|nbf| nbf > now + 30)
            || claims.sub.is_empty()
            || claims.sub.len() > 256
        {
            return Err(DENY);
        }
        // The server never trusts an email header. This claim will not grant
        // access unless the JWT's signature also verifies against the team key.
        if !claims
            .email
            .is_some_and(|email| email.eq_ignore_ascii_case(&config.owner_email))
        {
            return Err(DENY);
        }
        Ok(Self {
            kid: header.kid,
            signing_input: input.as_bytes(),
            signature: decode(signature)?,
        })
    }
}

fn valid_kid(s: &str) -> bool {
    s.len() == 64 && s.bytes().all(|b| b.is_ascii_hexdigit())
}

#[derive(Clone, Deserialize)]
struct Key {
    kid: String,
    kty: String,
    alg: String,
    #[serde(rename = "use")]
    purpose: String,
    n: String,
    e: String,
}

impl Key {
    fn valid(&self) -> bool {
        valid_kid(&self.kid)
            && self.kty == "RSA"
            && self.alg == "RS256"
            && self.purpose == "sig"
            && self.e == "AQAB"
            && URL_SAFE_NO_PAD
                .decode(&self.n)
                .is_ok_and(|n| (256..=512).contains(&n.len()) && n[0] & 0x80 != 0)
    }
}

#[derive(Deserialize)]
struct Jwks {
    keys: Vec<Key>,
}

struct Cached {
    issuer: String,
    until: f64,
    keys: Vec<Key>,
}

thread_local! {
    static JWKS: RefCell<Option<Cached>> = const { RefCell::new(None) };
}

async fn fetch_key(issuer: &str, kid: &str) -> ApiResult<Key> {
    let now = js_sys::Date::now();
    let cached = JWKS.with_borrow(|slot| {
        slot.as_ref()
            .filter(|entry| entry.issuer == issuer && entry.until > now)
            .map(|entry| entry.keys.iter().find(|key| key.kid == kid).cloned())
    });
    // Negative cache also limits traffic when an attacker presents an unknown kid.
    // A newly rotated key can take up to two minutes to be seen by an active isolate.
    if let Some(key) = cached {
        return key.ok_or(DENY);
    }

    let mut init = RequestInit::new();
    init.with_redirect(RequestRedirect::Manual);
    let url = format!("{issuer}{CERT_PATH}");
    let request = Request::new_with_init(&url, &init).map_err(|_| DENY)?;
    let signal = AbortSignal::from(web_sys::AbortSignal::timeout_with_u32(3000));
    let mut response = Fetch::Request(request)
        .send_with_signal(&signal)
        .await
        .map_err(|_| DENY)?;
    if response.status_code() != 200 {
        return Err(DENY);
    }

    let mut bytes = Vec::new();
    let mut stream = response.stream().map_err(|_| DENY)?;
    while let Some(chunk) = stream.next().await {
        let chunk = chunk.map_err(|_| DENY)?;
        if chunk.len() > MAX_JWKS - bytes.len() {
            return Err(DENY);
        }
        bytes.extend_from_slice(&chunk);
    }
    let jwks: Jwks = serde_json::from_slice(&bytes).map_err(|_| DENY)?;
    let keys: Vec<Key> = jwks.keys.into_iter().filter(Key::valid).collect();
    if keys.is_empty()
        || keys.len() > 8
        || keys
            .iter()
            .enumerate()
            .any(|(index, key)| keys[..index].iter().any(|prior| prior.kid == key.kid))
    {
        return Err(DENY);
    }
    let found = keys.iter().find(|key| key.kid == kid).cloned();
    JWKS.with_borrow_mut(|slot| {
        *slot = Some(Cached {
            issuer: issuer.into(),
            until: now + CACHE_MS,
            keys,
        })
    });
    found.ok_or(DENY)
}

async fn verify_signature(assertion: &Assertion<'_>, key: &Key) -> ApiResult<()> {
    let global: web_sys::WorkerGlobalScope = js_sys::global().unchecked_into();
    let subtle = global.crypto().map_err(|_| DENY)?.subtle();
    let jwk: js_sys::Object = js_sys::JSON::parse(
        &serde_json::json!({"kty":"RSA", "n":key.n, "e":key.e, "alg":"RS256","use":"sig"})
            .to_string(),
    )
    .map_err(|_| DENY)?
    .unchecked_into();
    let algorithm: js_sys::Object =
        js_sys::JSON::parse(&serde_json::json!({"name":RSA, "hash":"SHA-256"}).to_string())
            .map_err(|_| DENY)?
            .unchecked_into();
    let usage = js_sys::Array::of1(&JsValue::from_str("verify"));
    let public_key: web_sys::CryptoKey = JsFuture::from(
        subtle
            .import_key_with_object("jwk", &jwk, &algorithm, false, &usage)
            .map_err(|_| DENY)?,
    )
    .await
    .map_err(|_| DENY)?
    .dyn_into()
    .map_err(|_| DENY)?;
    let valid = JsFuture::from(
        subtle
            .verify_with_str_and_u8_array_and_u8_array(
                RSA,
                &public_key,
                &assertion.signature,
                assertion.signing_input,
            )
            .map_err(|_| DENY)?,
    )
    .await
    .map_err(|_| DENY)?
    .as_bool();
    if valid != Some(true) {
        return Err(DENY);
    }
    Ok(())
}

pub(super) async fn authorize(request: &Request, config: &Config) -> ApiResult<&'static str> {
    config.check_origin(request)?;
    let token = request
        .headers()
        .get("Cf-Access-Jwt-Assertion")?
        .ok_or(DENY)?;
    authorize_token(&token, config).await
}

/// On the shared API, the browser may present its existing Access app cookie
/// instead of an assertion supplied by the edge.
pub(super) async fn authorize_shared_browser(
    request: &Request,
    config: &Config,
) -> ApiResult<&'static str> {
    config.check_origin(request)?;
    if request
        .headers()
        .get("Sec-Fetch-Site")?
        .is_some_and(|site| site != "same-origin")
    {
        return Err(OWNER_DENY);
    }
    if let Some(assertion) = request.headers().get("Cf-Access-Jwt-Assertion")? {
        return authorize_token(&assertion, config).await;
    }
    let raw = request.headers().get("Cookie")?.ok_or(DENY)?;
    if raw.len() > 24 * 1024 {
        return Err(DENY);
    }
    let mut tokens = raw
        .split(';')
        .filter_map(|part| part.trim().strip_prefix("CF_Authorization="));
    let token = tokens.next().ok_or(DENY)?;
    if tokens.next().is_some() {
        return Err(DENY);
    }
    authorize_token(token, config).await
}

async fn authorize_token(token: &str, config: &Config) -> ApiResult<&'static str> {
    let now = (js_sys::Date::now() / 1000.0) as u64;
    let assertion = Assertion::checked(token, config, now)?;
    let key = fetch_key(&config.issuer, &assertion.kid).await?;
    verify_signature(&assertion, &key).await?;
    Ok("access-owner")
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    const ISSUER: &str = "https://fogdrop-test.cloudflareaccess.com";
    const EMAIL: &str = "owner@example.org";
    const KID: &str = "6c3bffef71bb0a90c9cbef3b7c0d4a1c7b4b8b76b80292a623afd9dac45d1c65";

    fn config() -> Config {
        Config {
            issuer: ISSUER.into(),
            audience: "a".repeat(64),
            owner_email: EMAIL.into(),
            origin: "https://notes.example.org".into(),
        }
    }

    fn encode(value: &serde_json::Value) -> String {
        URL_SAFE_NO_PAD.encode(serde_json::to_vec(value).unwrap())
    }

    #[test]
    fn issuer_is_a_single_cloudflare_access_team() {
        assert!(valid_issuer(ISSUER));
        for issuer in [
            "https://a.b.cloudflareaccess.com",
            "https://a.cloudflareaccess.com/",
            "https://a.cloudflareaccess.com@elsewhere.net",
            "http://a.cloudflareaccess.com",
        ] {
            assert!(!valid_issuer(issuer));
        }
    }

    #[test]
    fn rejects_wrong_issuer_audience_owner_time_and_algorithm() {
        let config = config();
        let good = json!({"iss": ISSUER, "aud": [config.audience], "iat": 991, "exp": 1200, "sub": "id", "email": EMAIL});
        let header = encode(&json!({"alg": "RS256", "kid": KID}));
        let assertion = |claims: &serde_json::Value| format!("{header}.{}.AA", encode(claims));
        assert!(Assertion::checked(&assertion(&good), &config, 1000).is_ok());
        for (key, value) in [
            ("iss", json!("https://other.cloudflareaccess.com")),
            ("aud", json!(["other"])),
            ("iat", json!(1031)),
            ("exp", json!(1000)),
            ("nbf", json!(1031)),
            ("sub", json!("")),
            ("email", json!("other@example.org")),
            ("email", json!(null)),
        ] {
            let mut bad = good.clone();
            bad[key] = value;
            assert!(
                Assertion::checked(&assertion(&bad), &config, 1000).is_err(),
                "{key}"
            );
        }
        let none = format!(
            "{}.{}.AA",
            encode(&json!({"alg":"none", "kid":KID})),
            encode(&good)
        );
        assert!(Assertion::checked(&none, &config, 1000).is_err());
    }
}
