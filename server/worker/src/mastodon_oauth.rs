//! Confidential OAuth client for an operator-configured Mastodon origin.
//!
//! The client is either given as Worker secrets or, when they are not set,
//! registered on the instance with `POST /api/v1/apps` at the first sign-in
//! and kept in D1 (`mastodon_apps`).
use super::{ApiError, ApiResult, StreamExt, URL_SAFE_NO_PAD, json_response, time, unsupported};
use crate::secret_box::SecretBox;
use base64::Engine;

#[path = "mastodon_media.rs"]
mod media;
use serde::{Deserialize, Serialize, de::DeserializeOwned};
use serde_json::{Value, json};
use sha2::{Digest, Sha256};
use subtle::ConstantTimeEq;
use worker::wasm_bindgen::{JsCast, JsValue};
use worker::web_sys::{self, Crypto, WorkerGlobalScope};
use worker::{
    AbortSignal, D1Database, Env, Fetch, Headers, Method, Request, RequestInit, RequestRedirect,
    Response, Url,
};

const BASE: &str = "/api/v1/mastodon/oauth";
pub(super) const CALLBACK: &str = "/api/v1/mastodon/oauth/callback";
// Cookies of the former per-browser sign-in; only ever cleared now.
const FLOW: &str = "__Host-fogdrop-mastodon-flow";
const SESSION: &str = "__Host-fogdrop-mastodon-session";
const FLOW_SECONDS: u64 = 600;
// `mastodon_oauth_sessions` holds one row per owner for the connection, which
// every device and browser shares, and short-lived rows for sign-ins in
// progress (`flow:` + hash of the state). Mastodon tokens do not expire on
// their own, so the connection lasts until it is disconnected.
const CONNECTION: &str = "connection";
const CONNECTION_EXPIRES: u64 = 253_402_300_799;
const FLOW_PREFIX: &str = "flow:";
const SCOPE: &str = "read:accounts read:statuses";
const MAX_RESPONSE: usize = 768 * 1024;
const PAGE: usize = 40;
// Pages read after the newest saved post, so gaps between visits are filled.
const CATCH_UP_PAGES: usize = 5;
const UNAVAILABLE: ApiError =
    ApiError(503, "mastodon_unavailable", "Mastodon OAuth is unavailable");
const INVALID: ApiError = ApiError(
    400,
    "mastodon_invalid_flow",
    "Restart Mastodon authorization",
);
const UPSTREAM: ApiError = ApiError(
    502,
    "mastodon_upstream",
    "Mastodon did not complete the request",
);
const DISCONNECTED: ApiError = ApiError(401, "mastodon_disconnected", "Reconnect Mastodon");
const INTERNAL: ApiError = ApiError(500, "mastodon_internal", "Mastodon authorization failed");
const FORBIDDEN: ApiError = ApiError(403, "mastodon_forbidden", "Request origin is not allowed");

pub(super) fn handles(path: &str) -> bool {
    path == BASE || path.starts_with("/api/v1/mastodon/oauth/")
}

struct App {
    client: String,
    secret: String,
}

struct Config {
    home: Url,
    media: Option<Url>,
    origin: String,
    /// `None` until the registered app is read from D1 ([`Config::with_app`]).
    app: Option<App>,
    seal: SecretBox,
}

impl Config {
    fn read(env: &Env) -> ApiResult<Option<Self>> {
        let Ok(home) = env.var("FOGDROP_MASTODON_ORIGIN") else {
            return Ok(None);
        };
        let home = origin_url(&home.to_string()).ok_or(UNAVAILABLE)?;
        let raw_origin = env
            .var("FOGDROP_ORIGIN")
            .map_err(|_| UNAVAILABLE)?
            .to_string();
        let origin = origin_url(&raw_origin)
            .ok_or(UNAVAILABLE)?
            .origin()
            .ascii_serialization();
        let secret_var = |name: &str| -> ApiResult<Option<String>> {
            let Ok(value) = env.secret(name) else {
                return Ok(None);
            };
            let value = value.to_string();
            if !opaque(&value, 512) {
                return Err(UNAVAILABLE);
            }
            Ok(Some(value))
        };
        // Both or neither: without them the Worker registers its own app.
        let app = match (
            secret_var("FOGDROP_MASTODON_CLIENT_ID")?,
            secret_var("FOGDROP_MASTODON_CLIENT_SECRET")?,
        ) {
            (Some(client), Some(secret)) => Some(App { client, secret }),
            (None, None) => None,
            _ => return Err(UNAVAILABLE),
        };
        // Without the data key nothing can be kept, so the feature is off.
        let seal = SecretBox::read(env).ok_or(UNAVAILABLE)?;
        if home.origin().ascii_serialization() == origin {
            return Err(UNAVAILABLE);
        }
        let media = env
            .var("FOGDROP_MASTODON_MEDIA_ORIGIN")
            .ok()
            .and_then(|configured| origin_url(&configured.to_string()))
            .filter(|uri| uri.origin().ascii_serialization() != origin);
        Ok(Some(Self {
            home,
            media,
            origin,
            app,
            seal,
        }))
    }

    /// Uses the app from the Worker secrets, else the one registered before.
    /// With `register`, registers one on the instance when there is none.
    async fn with_app(mut self, db: &D1Database, register: bool) -> ApiResult<Self> {
        if self.app.is_none() {
            self.app = registered_app(&self, db, register).await?;
        }
        Ok(self)
    }

    fn app(&self) -> ApiResult<&App> {
        self.app.as_ref().ok_or(UNAVAILABLE)
    }

    fn client(&self) -> &str {
        self.app.as_ref().map_or("", |app| app.client.as_str())
    }

    fn remote(&self, path: &str) -> Url {
        // Call sites provide only an audited path or a validated numeric ID.
        let mut url = self.home.clone();
        url.set_path(path);
        url
    }

    fn redirect_uri(&self) -> String {
        format!("{}{CALLBACK}", self.origin)
    }

    fn binding(&self, purpose: &str, owner: &str) -> String {
        format!(
            "fogdrop-mastodon-v1\n{purpose}\n{owner}\n{}\n{}\n{}",
            self.origin,
            self.home.origin().ascii_serialization(),
            self.client()
        )
    }

    fn app_binding(&self, client: &str) -> String {
        format!(
            "fogdrop-mastodon-app-v1\n{}\n{}\n{client}",
            self.origin,
            self.home.origin().ascii_serialization(),
        )
    }
}

#[derive(Deserialize)]
struct AppRow {
    client_id: String,
    sealed_secret: String,
}

#[derive(Deserialize)]
struct Registered {
    client_id: String,
    client_secret: String,
}

const APP_NAME: &str = "Fogdrop";

/// The app registered for this instance and callback, if it can be read.
async fn stored_app(config: &Config, db: &D1Database) -> ApiResult<Option<App>> {
    let row = db.prepare("SELECT client_id, sealed_secret FROM mastodon_apps WHERE origin = ?1 AND redirect_uri = ?2")
        .bind(&[config.home.origin().ascii_serialization().into(), config.redirect_uri().into()])?
        .first::<AppRow>(None).await?;
    let Some(row) = row else { return Ok(None) };
    // A row sealed with another data key cannot be used; it is replaced.
    let secret = config
        .seal
        .open(&config.app_binding(&row.client_id), &row.sealed_secret)
        .await
        .ok()
        .flatten()
        .and_then(|bytes| String::from_utf8(bytes).ok());
    Ok(secret.map(|secret| App {
        client: row.client_id,
        secret,
    }))
}

/// Registers Fogdrop on the instance (`POST /api/v1/apps`) with only the
/// callback and scopes it uses, and keeps the client in D1.
async fn registered_app(
    config: &Config,
    db: &D1Database,
    register: bool,
) -> ApiResult<Option<App>> {
    if let Some(app) = stored_app(config, db).await? {
        return Ok(Some(app));
    }
    if !register {
        return Ok(None);
    }
    let redirect = config.redirect_uri();
    let app: Registered = fetch_json(
        config.remote("/api/v1/apps"),
        None,
        Some(&[
            ("client_name", APP_NAME),
            ("redirect_uris", &redirect),
            ("scopes", SCOPE),
        ]),
    )
    .await?;
    if !opaque(&app.client_id, 512) || !opaque(&app.client_secret, 512) {
        return Err(UPSTREAM);
    }
    let sealed = config
        .seal
        .seal(
            &config.app_binding(&app.client_id),
            app.client_secret.as_bytes(),
        )
        .await?;
    let origin = config.home.origin().ascii_serialization();
    db.batch(vec![
        // Only an unreadable row can be here; a readable one was used above.
        db.prepare("DELETE FROM mastodon_apps WHERE origin = ?1 AND redirect_uri = ?2 AND created_ms < ?3")
            .bind(&[origin.as_str().into(), redirect.as_str().into(), time().into()])?,
        db.prepare("INSERT INTO mastodon_apps (origin, redirect_uri, client_id, sealed_secret, created_ms) VALUES (?1, ?2, ?3, ?4, ?5) ON CONFLICT(origin, redirect_uri) DO NOTHING")
            .bind(&[origin.as_str().into(), redirect.as_str().into(), app.client_id.as_str().into(), sealed.into(), time().into()])?,
    ]).await?;
    // Two sign-ins started at once keep whichever app was saved first.
    stored_app(config, db).await?.ok_or(INTERNAL).map(Some)
}

fn origin_url(input: &str) -> Option<Url> {
    let url = Url::parse(input).ok()?;
    let host = url.domain()?;
    if url.scheme() != "https"
        || url.port().is_some()
        || url.password().is_some()
        || !url.username().is_empty()
        || url.path() != "/"
        || url.query().is_some()
        || url.fragment().is_some()
        || !host.contains('.')
        || host.ends_with('.')
        || [
            ".localhost",
            ".local",
            ".lan",
            ".internal",
            ".home",
            ".onion",
            ".test",
            ".invalid",
            ".arpa",
        ]
        .into_iter()
        .any(|suffix| host.ends_with(suffix))
    {
        return None;
    }
    Some(url)
}

fn opaque(text: &str, max: usize) -> bool {
    !text.is_empty()
        && text.len() <= max
        && text
            .bytes()
            .all(|b| b.is_ascii_alphanumeric() || b"-._~".contains(&b))
}

fn numeric(id: &str) -> bool {
    !id.is_empty() && id.len() <= 32 && id.bytes().all(|b| b.is_ascii_digit())
}

#[derive(Serialize, Deserialize)]
struct Flow {
    state: String,
    verifier: String,
    expires: u64,
    /// Started from the Android app: finish on a page that says to go back.
    #[serde(default)]
    app: bool,
}

#[derive(Serialize, Deserialize)]
struct Account {
    id: String,
    username: String,
}

#[derive(Serialize, Deserialize)]
struct Session {
    token: String,
    account: Account,
    expires: u64,
}

#[derive(Deserialize)]
struct Grant {
    access_token: String,
    token_type: String,
    scope: String,
}

fn crypto() -> ApiResult<Crypto> {
    let global: WorkerGlobalScope = js_sys::global().unchecked_into();
    global.crypto().map_err(|_| INTERNAL)
}

fn random<const N: usize>(crypto: &Crypto) -> ApiResult<[u8; N]> {
    let mut bytes = [0; N];
    crypto
        .get_random_values_with_u8_array(&mut bytes)
        .map_err(|_| INTERNAL)?;
    Ok(bytes)
}

async fn seal(
    config: &Config,
    purpose: &str,
    owner: &str,
    data: &impl Serialize,
) -> ApiResult<String> {
    let data = serde_json::to_vec(data).map_err(|_| INTERNAL)?;
    config
        .seal
        .seal(&config.binding(purpose, owner), &data)
        .await
}

async fn unseal<T: DeserializeOwned>(
    config: &Config,
    purpose: &str,
    owner: &str,
    raw: &str,
) -> ApiResult<T> {
    let data = config
        .seal
        .open(&config.binding(purpose, owner), raw)
        .await?
        .ok_or(INVALID)?;
    serde_json::from_slice(&data).map_err(|_| INVALID)
}

fn now() -> u64 {
    (time() / 1000.0) as u64
}

fn set_cookie(res: &mut Response, name: &str, value: &str, seconds: u64) -> ApiResult<()> {
    res.headers_mut().append(
        "Set-Cookie",
        &format!("{name}={value}; Path=/; Max-Age={seconds}; HttpOnly; Secure; SameSite=Lax"),
    )?;
    Ok(())
}

fn no_store(res: &mut Response) -> ApiResult<()> {
    res.headers_mut()
        .set("Cache-Control", "private, no-store")?;
    res.headers_mut().set("Referrer-Policy", "no-referrer")?;
    Ok(())
}

/// Back to the Web app, which reads `mastodon_oauth` to show the result.
fn ui_response(status: &str) -> ApiResult<Response> {
    let mut res = Response::empty()?.with_status(303);
    res.headers_mut()
        .set("Location", &format!("/?mastodon_oauth={status}"))?;
    no_store(&mut res)?;
    set_cookie(&mut res, FLOW, "", 0)?;
    set_cookie(&mut res, SESSION, "", 0)?;
    Ok(res)
}

/// Mastodon's own mark, shown beside Fogdrop's on the page below.
const MASTODON_MARK: &str = "M63 45.3v-20c0-4.1-1-7.3-3.2-9.7-2.1-2.4-5-3.7-8.5-3.7-4.1 0-7.2 1.6-9.3 4.7l-2 3.3-2-3.3c-2-3.1-5.1-4.7-9.2-4.7-3.5 0-6.4 1.3-8.6 3.7-2.1 2.4-3.1 5.6-3.1 9.7v20h8V25.9c0-4.1 1.7-6.2 5.2-6.2 3.8 0 5.8 2.5 5.8 7.4V37.7H44V27.1c0-4.9 1.9-7.4 5.8-7.4 3.5 0 5.2 2.1 5.2 6.2V45.3h8ZM74.7 16.6c.6 6 .1 15.7.1 17.3 0 .5-.1 4.8-.1 5.3-.7 11.5-8 16-15.6 17.5-.1 0-.2 0-.3 0-4.9 1-10 1.2-14.9 1.4-1.2 0-2.4 0-3.6 0-4.8 0-9.7-.6-14.4-1.7-.1 0-.1 0-.1 0s-.1 0-.1 0 0 .1 0 .1 0 0 0 0c.1 1.6.4 3.1 1 4.5.6 1.7 2.9 5.7 11.4 5.7 5 0 9.9-.6 14.8-1.7 0 0 0 0 0 0 .1 0 .1 0 .1 0 0 .1 0 .1 0 .1.1 0 .1 0 .1.1v5.6s0 .1-.1.1c0 0 0 0 0 .1-1.6 1.1-3.7 1.7-5.6 2.3-.8.3-1.6.5-2.4.7-7.5 1.7-15.4 1.3-22.7-1.2-6.8-2.4-13.8-8.2-15.5-15.2-.9-3.8-1.6-7.6-1.9-11.5-.6-5.8-.6-11.7-.8-17.5C3.9 24.5 4 20 4.9 16 6.7 7.9 14.1 2.2 22.3 1c1.4-.2 4.1-1 16.5-1h.1C51.4 0 56.7.8 58.1 1c8.4 1.2 15.5 7.5 16.6 15.6Z";

/// The browser the Android app opened has no Fogdrop login, so it gets a
/// plain page instead of the Web app. Its colours follow the app's palette
/// (app/lib/theme/app_palette.dart), light and dark.
fn app_page(connected: bool) -> ApiResult<Response> {
    let (title, lead, title_en, lead_en, link) = if connected {
        (
            "Mastodonとつながりました",
            "Fogdropに戻ってください。このページは閉じてかまいません。",
            "Mastodon is connected",
            "Go back to Fogdrop. You can close this page.",
            "→",
        )
    } else {
        (
            "Mastodonとつなげませんでした",
            "Fogdropの設定から、もう一度お試しください。",
            "Could not connect Mastodon",
            "Try again from Fogdrop's settings.",
            "×",
        )
    };
    let html = format!(
        r#"<!doctype html>
<html lang="ja">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="robots" content="noindex">
<meta name="color-scheme" content="light dark">
<title>Fogdrop</title>
<style>
:root {{ --bg: #FFF8F0; --card: #FFFCF8; --line: #EADACC; --text: #2E201A; --muted: #604D43; --accent: #77452F; }}
@media (prefers-color-scheme: dark) {{ :root {{ --bg: #1B1411; --card: #291F1A; --line: #3F3028; --text: #F7E8DE; --muted: #D7C1B4; --accent: #F4BF98; }} }}
body {{ margin: 0; min-height: 100vh; display: grid; place-items: center; background: var(--bg); color: var(--text); font-family: system-ui, -apple-system, "Hiragino Sans", "Noto Sans JP", sans-serif; }}
main {{ box-sizing: border-box; width: min(22rem, calc(100vw - 2rem)); padding: 2rem 1.5rem; background: var(--card); border: 1px solid var(--line); border-radius: 16px; text-align: center; }}
.marks {{ display: flex; align-items: center; justify-content: center; gap: .75rem; margin-bottom: 1.25rem; color: var(--muted); font-size: 1.25rem; }}
.marks img, .marks svg {{ width: 48px; height: 48px; }}
.marks img {{ border-radius: 12px; }}
.marks svg {{ color: #6364FF; }}
h1 {{ font-size: 1.15rem; margin: 0 0 .75rem; color: var(--accent); }}
p {{ margin: 0; line-height: 1.6; }}
.en {{ margin-top: 1rem; padding-top: 1rem; border-top: 1px solid var(--line); color: var(--muted); font-size: .9rem; }}
</style>
</head>
<body>
<main>
<div class="marks" aria-hidden="true"><img src="/icons/Icon-192.png" alt=""><span>{link}</span><svg viewBox="0 0 79 75"><path d="{MASTODON_MARK}" fill="currentColor"/></svg></div>
<h1>{title}</h1>
<p>{lead}</p>
<p class="en" lang="en">{title_en}. {lead_en}</p>
</main>
</body>
</html>
"#
    );
    let mut res = Response::from_html(html)?.with_status(if connected { 200 } else { 400 });
    no_store(&mut res)?;
    res.headers_mut().set("X-Content-Type-Options", "nosniff")?;
    res.headers_mut().set(
        "Content-Security-Policy",
        "default-src 'none'; style-src 'unsafe-inline'; img-src 'self'; frame-ancestors 'none'; base-uri 'none'",
    )?;
    Ok(res)
}

fn flow_key(state: &str) -> String {
    format!("{FLOW_PREFIX}{}", session_hash(state))
}

async fn start(
    config: &Config,
    db: &D1Database,
    owner: &str,
    req: &Request,
) -> ApiResult<Response> {
    let mut app = false;
    for (key, value) in req.url()?.query_pairs() {
        match (key.as_ref(), value.as_ref()) {
            ("client", "app") if !app => app = true,
            _ => return Err(INVALID),
        }
    }
    let crypto = crypto()?;
    let state = URL_SAFE_NO_PAD.encode(random::<32>(&crypto)?);
    let verifier = URL_SAFE_NO_PAD.encode(random::<32>(&crypto)?);
    let challenge = URL_SAFE_NO_PAD.encode(Sha256::digest(verifier.as_bytes()));
    let flow = Flow {
        state,
        verifier,
        expires: now() + FLOW_SECONDS,
        app,
    };
    let mut url = config.remote("/oauth/authorize");
    url.query_pairs_mut().extend_pairs([
        ("response_type", "code"),
        ("client_id", config.app()?.client.as_str()),
        ("redirect_uri", &config.redirect_uri()),
        ("scope", SCOPE),
        ("state", &flow.state),
        ("code_challenge", &challenge),
        ("code_challenge_method", "S256"),
    ]);
    // The sign-in may finish in a browser without a Fogdrop login (the
    // Android app opens the system browser), so the flow is kept here, not
    // in a cookie. The random state is the only key to it and works once.
    let key = flow_key(&flow.state);
    let sealed = seal(config, FLOW_PREFIX, owner, &flow).await?;
    db.batch(vec![
        db.prepare("DELETE FROM mastodon_oauth_sessions WHERE owner_id = ?1 AND expires_s <= ?2")
            .bind(&[owner.into(), (now() as f64).into()])?,
        db.prepare("INSERT INTO mastodon_oauth_sessions (owner_id, session_hash, sealed_session, expires_s) VALUES (?1, ?2, ?3, ?4)")
            .bind(&[owner.into(), key.into(), sealed.into(), (flow.expires as f64).into()])?,
    ]).await?;
    Ok(json_response(
        200,
        &json!({"authorization_url":url.as_str()}),
    )?)
}

fn same_state(actual: &str, expected: &str) -> bool {
    let actual = Sha256::digest(actual.as_bytes());
    let expected = Sha256::digest(expected.as_bytes());
    bool::from(actual.ct_eq(&expected))
}

fn granted(scope: &str) -> bool {
    let values: Vec<_> = scope.split_ascii_whitespace().collect();
    values.len() == 2 && values.contains(&"read:accounts") && values.contains(&"read:statuses")
}

fn callback_params(req: &Request) -> ApiResult<(String, String)> {
    let url = req.url()?;
    let mut code = None;
    let mut state = None;
    for (key, value) in url.query_pairs() {
        match key.as_ref() {
            "code" if code.is_none() && opaque(&value, 512) => code = Some(value.into_owned()),
            "state" if state.is_none() && value.len() == 43 && opaque(&value, 43) => {
                state = Some(value.into_owned())
            }
            _ => return Err(INVALID),
        }
    }
    Ok((code.ok_or(INVALID)?, state.ok_or(INVALID)?))
}

#[derive(Deserialize)]
struct FlowRow {
    owner_id: String,
    sealed_session: String,
}

/// Mastodon's redirect. It needs no Fogdrop login: the state names the
/// owner's sign-in in progress, and is used up on the first request.
pub(super) async fn public_callback(env: &Env, req: &Request) -> ApiResult<Response> {
    if req.method() != Method::Get {
        return unsupported("GET");
    }
    let config = Config::read(env)?.ok_or(UNAVAILABLE)?;
    if req.url()?.origin().ascii_serialization() != config.origin {
        return Err(FORBIDDEN);
    }
    let db = env.d1("DB")?;
    let config = config.with_app(&db, false).await?;
    let Ok((code, state)) = callback_params(req) else {
        return app_page(false);
    };
    let row = db.prepare("DELETE FROM mastodon_oauth_sessions WHERE session_hash = ?1 AND expires_s > ?2 RETURNING owner_id, sealed_session")
        .bind(&[flow_key(&state).into(), (now() as f64).into()])?
        .first::<FlowRow>(None).await?;
    let Some(row) = row else {
        return app_page(false);
    };
    let owner = row.owner_id.as_str();
    let flow: Option<Flow> = unseal(&config, FLOW_PREFIX, owner, &row.sealed_session)
        .await
        .ok();
    let Some(flow) = flow.filter(|f| f.expires > now() && same_state(&state, &f.state)) else {
        return app_page(false);
    };
    let finish = |connected: bool| {
        if flow.app {
            app_page(connected)
        } else {
            ui_response(if connected { "connected" } else { "failed" })
        }
    };
    let Ok(session) = exchange(&config, &code, &flow).await else {
        return finish(false);
    };
    connect(&config, &db, owner, &session).await?;
    finish(true)
}

/// Keep one connection per owner and save its posts from now on.
async fn connect(
    config: &Config,
    db: &D1Database,
    owner: &str,
    session: &Session,
) -> ApiResult<()> {
    let sealed = seal(config, CONNECTION, owner, session).await?;
    let origin = config.home.origin().ascii_serialization();
    db.batch(vec![
        // Replaces an earlier connection and the former per-browser sessions.
        db.prepare("DELETE FROM mastodon_oauth_sessions WHERE owner_id = ?1 AND (session_hash NOT LIKE 'flow:%' OR expires_s <= ?2)")
            .bind(&[owner.into(), (now() as f64).into()])?,
        db.prepare("INSERT INTO mastodon_oauth_sessions (owner_id, session_hash, sealed_session, expires_s) VALUES (?1, ?2, ?3, ?4)")
            .bind(&[owner.into(), CONNECTION.into(), sealed.into(), (session.expires as f64).into()])?,
        db.prepare("INSERT INTO mastodon_archive_settings (owner_id, origin, account_id, username, activated_ms, enabled) VALUES (?1, ?2, ?3, ?4, ?5, 1) ON CONFLICT(owner_id, origin, account_id) DO UPDATE SET enabled = 1, username = excluded.username, activated_ms = excluded.activated_ms")
            .bind(&[owner.into(), origin.into(), session.account.id.as_str().into(), session.account.username.as_str().into(), time().into()])?,
    ]).await?;
    Ok(())
}

async fn exchange(config: &Config, code: &str, flow: &Flow) -> ApiResult<Session> {
    let app = config.app()?;
    let grant: Grant = fetch_json(
        config.remote("/oauth/token"),
        None,
        Some(&[
            ("grant_type", "authorization_code"),
            ("client_id", &app.client),
            ("client_secret", &app.secret),
            ("redirect_uri", &config.redirect_uri()),
            ("code", code),
            ("code_verifier", &flow.verifier),
        ]),
    )
    .await?;
    if !grant.token_type.eq_ignore_ascii_case("Bearer")
        || !opaque(&grant.access_token, 1024)
        || !granted(&grant.scope)
    {
        return Err(UPSTREAM);
    }
    let account: Account = fetch_json(
        config.remote("/api/v1/accounts/verify_credentials"),
        Some(&grant.access_token),
        None,
    )
    .await?;
    if !numeric(&account.id) || !opaque(&account.username, 64) {
        return Err(UPSTREAM);
    }
    Ok(Session {
        token: grant.access_token,
        account,
        expires: CONNECTION_EXPIRES,
    })
}

async fn request_remote(
    url: Url,
    token: Option<&str>,
    form: Option<&[(&str, &str)]>,
) -> ApiResult<Response> {
    let mut init = RequestInit::new();
    let headers = Headers::new();
    headers.set("Accept", "application/json")?;
    if let Some(token) = token {
        headers.set("Authorization", &format!("Bearer {token}"))?;
    }
    if let Some(form) = form {
        // URL search parameters provide application/x-www-form-urlencoded bytes.
        let mut encoded = Url::parse("https://unused.invalid/").map_err(|_| INTERNAL)?;
        encoded.query_pairs_mut().extend_pairs(form);
        init.with_method(Method::Post);
        init.with_body(Some(JsValue::from_str(encoded.query().unwrap_or_default())));
        headers.set("Content-Type", "application/x-www-form-urlencoded")?;
    }
    init.with_headers(headers);
    init.with_redirect(RequestRedirect::Manual);
    let request = Request::new_with_init(url.as_str(), &init).map_err(|_| UPSTREAM)?;
    let signal = AbortSignal::from(web_sys::AbortSignal::timeout_with_u32(7000));
    Fetch::Request(request)
        .send_with_signal(&signal)
        .await
        .map_err(|_| UPSTREAM)
}

async fn fetch_json<T: DeserializeOwned>(
    url: Url,
    token: Option<&str>,
    form: Option<&[(&str, &str)]>,
) -> ApiResult<T> {
    let res = request_remote(url, token, form).await?;
    decode_remote_json(res, token.is_some()).await
}

async fn decode_remote_json<T: DeserializeOwned>(
    mut res: Response,
    authenticated: bool,
) -> ApiResult<T> {
    if authenticated && matches!(res.status_code(), 401 | 403) {
        return Err(DISCONNECTED);
    }
    if res.status_code() != 200
        || !res
            .headers()
            .get("Content-Type")?
            .unwrap_or_default()
            .split(';')
            .next()
            .is_some_and(|s| s.trim().eq_ignore_ascii_case("application/json"))
    {
        return Err(UPSTREAM);
    }
    let mut body = Vec::new();
    let mut stream = res.stream().map_err(|_| UPSTREAM)?;
    while let Some(chunk) = stream.next().await {
        let chunk = chunk.map_err(|_| UPSTREAM)?;
        if chunk.len() > MAX_RESPONSE - body.len() {
            return Err(UPSTREAM);
        }
        body.extend_from_slice(&chunk);
    }
    serde_json::from_slice(&body).map_err(|_| UPSTREAM)
}

fn session_hash(token: &str) -> String {
    URL_SAFE_NO_PAD.encode(Sha256::digest(token.as_bytes()))
}

/// The owner's connection, shared by every browser and paired device.
async fn session(
    config: &Config,
    db: &D1Database,
    owner: &str,
    hash: Option<&str>,
) -> ApiResult<Option<Session>> {
    let Some(hash) = hash else {
        return Ok(None);
    };
    let raw = db.prepare("SELECT sealed_session FROM mastodon_oauth_sessions WHERE owner_id = ?1 AND session_hash = ?2 AND expires_s > ?3")
        .bind(&[owner.into(), hash.into(), (now() as f64).into()])?
        .first::<String>(Some("sealed_session")).await?;
    let Some(raw) = raw else { return Ok(None) };
    let candidate: Option<Session> = unseal(config, hash, owner, &raw).await.ok();
    Ok(candidate.filter(|data| data.expires > now()))
}

fn safe_post(post: &Value, account_id: &str) -> Option<Value> {
    let visibility = post.get("visibility")?.as_str()?;
    let id = post.get("id")?.as_str()?;
    if !matches!(visibility, "public" | "private")
        || !numeric(id)
        || post.pointer("/account/id").and_then(Value::as_str) != Some(account_id)
        || post.get("reblog").is_some_and(|value| !value.is_null())
        || post
            .get("in_reply_to_id")
            .is_some_and(|value| !value.is_null())
    {
        return None;
    }
    let created = post.get("created_at")?.as_str()?;
    let body = post.get("content")?.as_str()?;
    if created.len() > 64 || body.len() > 96_000 {
        return None;
    }
    // Return only fields Fogdrop needs. No HTML is inserted into the browser DOM.
    Some(json!({
        "id": id, "created_at": created, "content": body, "visibility": visibility,
        "sensitive": post.get("sensitive").and_then(Value::as_bool).unwrap_or(false),
        "spoiler_text": post.get("spoiler_text").and_then(Value::as_str).filter(|s| s.len() <= 4000).unwrap_or_default(),
        "url": post.get("url").and_then(Value::as_str).filter(|s| s.len() <= 2000),
        "has_attachment": post.get("media_attachments").and_then(Value::as_array).is_some_and(|a| !a.is_empty()),
    }))
}

async fn fetch_page(
    config: &Config,
    connected: &Session,
    limit: usize,
    after: Option<&str>,
) -> ApiResult<Vec<Value>> {
    let mut url = config.remote(&format!(
        "/api/v1/accounts/{}/statuses",
        connected.account.id
    ));
    url.query_pairs_mut().extend_pairs([
        ("limit", limit.to_string().as_str()),
        ("exclude_reblogs", "true"),
        ("exclude_replies", "true"),
    ]);
    if let Some(after) = after {
        // min_id: the statuses right after this one, not merely the newest.
        url.query_pairs_mut().append_pair("min_id", after);
    }
    let data: Vec<Value> = fetch_json(url, Some(&connected.token), None).await?;
    if data.len() > limit {
        return Err(UPSTREAM);
    }
    Ok(data)
}

fn importable(
    config: &Config,
    connected: &Session,
    data: Vec<Value>,
) -> Vec<(Value, Vec<media::Candidate>)> {
    data.into_iter()
        .filter_map(|post| {
            safe_post(&post, &connected.account.id)
                .map(|row| (row, media::candidates(config, &post)))
        })
        .collect()
}

/// Mastodon status IDs are decimal; longer means newer.
fn newer(a: &str, b: &str) -> bool {
    (a.len(), a) > (b.len(), b)
}

async fn fetch_posts(
    config: &Config,
    connected: &Session,
) -> ApiResult<Vec<(Value, Vec<media::Candidate>)>> {
    Ok(importable(
        config,
        connected,
        fetch_page(config, connected, 20, None).await?,
    ))
}

/// New posts since `after` (oldest first, up to a bound), or the latest page
/// on the first import. Earlier history is not backfilled.
async fn fetch_new_posts(
    config: &Config,
    connected: &Session,
    after: Option<String>,
) -> ApiResult<Vec<(Value, Vec<media::Candidate>)>> {
    let Some(mut cursor) = after else {
        return fetch_posts_page(config, connected).await;
    };
    let mut rows = Vec::new();
    for _ in 0..CATCH_UP_PAGES {
        let data = fetch_page(config, connected, PAGE, Some(&cursor)).await?;
        let full = data.len() == PAGE;
        let next = data
            .iter()
            .filter_map(|post| post.get("id").and_then(Value::as_str))
            .filter(|id| numeric(id) && newer(id, &cursor))
            .max_by(|a, b| (a.len(), *a).cmp(&(b.len(), *b)))
            .map(str::to_owned);
        rows.extend(importable(config, connected, data));
        match next {
            Some(next) if full => cursor = next,
            _ => break,
        }
    }
    Ok(rows)
}

async fn fetch_posts_page(
    config: &Config,
    connected: &Session,
) -> ApiResult<Vec<(Value, Vec<media::Candidate>)>> {
    Ok(importable(
        config,
        connected,
        fetch_page(config, connected, PAGE, None).await?,
    ))
}

async fn newest_saved(
    config: &Config,
    db: &D1Database,
    owner: &str,
    account: &str,
) -> ApiResult<Option<String>> {
    // Removed posts (payload NULL) count too: they were seen already.
    Ok(db.prepare("SELECT post_id FROM mastodon_archive WHERE owner_id = ?1 AND origin = ?2 AND account_id = ?3 ORDER BY length(post_id) DESC, post_id DESC LIMIT 1")
        .bind(&[owner.into(), config.home.origin().ascii_serialization().into(), account.into()])?
        .first::<String>(Some("post_id")).await?)
}

// Fetch exactly one status, never a URL supplied by the client. Only the
// connected account's importable statuses can be projected or archived.
async fn fetch_post(config: &Config, connected: &Session, id: &str) -> ApiResult<Value> {
    let upstream = config.remote(&format!("/api/v1/statuses/{id}"));
    let response = request_remote(upstream, Some(&connected.token), None).await?;
    if matches!(response.status_code(), 404 | 410) {
        return Err(crate::NOT_FOUND);
    }
    let raw: Value = decode_remote_json(response, true).await?;
    let row = safe_post(&raw, &connected.account.id).ok_or(crate::NOT_FOUND)?;
    if row.get("id").and_then(Value::as_str) != Some(id) {
        return Err(crate::NOT_FOUND);
    }
    Ok(raw)
}

const ARCHIVE_PAGE: usize = 20;
const ARCHIVE_RESPONSE_BYTES: usize = 510 * 1024;

#[derive(Deserialize)]
struct ArchiveRow {
    post_id: String,
    payload: String,
}

async fn archive_setting(
    config: &Config,
    db: &D1Database,
    owner: &str,
    account: &str,
) -> ApiResult<Option<i32>> {
    Ok(db.prepare("SELECT enabled FROM mastodon_archive_settings WHERE owner_id = ?1 AND origin = ?2 AND account_id = ?3")
        .bind(&[owner.into(), config.home.origin().ascii_serialization().into(), account.into()])?
        .first::<i32>(Some("enabled")).await?)
}

async fn last_archive_account(
    config: &Config,
    db: &D1Database,
    owner: &str,
) -> ApiResult<Option<Account>> {
    Ok(db.prepare("SELECT account_id AS id, username FROM mastodon_archive_settings WHERE owner_id = ?1 AND origin = ?2 ORDER BY activated_ms DESC, account_id DESC LIMIT 1")
        .bind(&[owner.into(), config.home.origin().ascii_serialization().into()])?
        .first::<Account>(None).await?)
}

async fn read_archive(
    config: &Config,
    db: &D1Database,
    owner: &str,
    account: &str,
    before: Option<&str>,
) -> ApiResult<Response> {
    let origin = config.home.origin().ascii_serialization();
    let before = before.unwrap_or("");
    let records = db.prepare(
        "SELECT post_id, payload FROM mastodon_archive          WHERE owner_id = ?1 AND origin = ?2 AND account_id = ?3 AND payload IS NOT NULL          AND (?4 = '' OR length(post_id) < length(?4) OR (length(post_id) = length(?4) AND post_id < ?4))          ORDER BY length(post_id) DESC, post_id DESC LIMIT ?5"
    ).bind(&[owner.into(), origin.into(), account.into(), before.into(), ((ARCHIVE_PAGE + 1) as f64).into()])?
     .all().await?.results::<ArchiveRow>()?;
    let mut items = Vec::new();
    let mut last = None;
    let mut bytes = 0;
    let mut has_more = false;
    for row in records {
        if items.len() >= ARCHIVE_PAGE || bytes + row.payload.len() > ARCHIVE_RESPONSE_BYTES {
            has_more = true;
            break;
        }
        bytes += row.payload.len();
        items.push(media::project_saved(
            serde_json::from_str::<Value>(&row.payload).map_err(|_| INTERNAL)?,
        ));
        last = Some(row.post_id);
    }
    Ok(json_response(
        200,
        &json!({
            "items": items,
            "before": if has_more { last } else { None },
        }),
    )?)
}

async fn persist_posts(
    config: &Config,
    db: &D1Database,
    owner: &str,
    connected: &Session,
    hash: &str,
    rows: &[(Value, Vec<media::Candidate>)],
) -> ApiResult<()> {
    let origin = config.home.origin().ascii_serialization();
    let account = connected.account.id.as_str();
    let mut statements = Vec::with_capacity(rows.len());
    for (row, _) in rows {
        let post_id = row.get("id").and_then(Value::as_str).ok_or(INTERNAL)?;
        let payload = serde_json::to_string(row).map_err(|_| INTERNAL)?;
        statements.push(db.prepare(
            "INSERT INTO mastodon_archive (owner_id, origin, account_id, post_id, payload)              SELECT ?1, ?2, ?3, ?4, ?5              WHERE EXISTS (SELECT 1 FROM mastodon_archive_settings WHERE owner_id = ?1 AND origin = ?2 AND account_id = ?3 AND enabled = 1)              AND EXISTS (SELECT 1 FROM mastodon_oauth_sessions WHERE owner_id = ?1 AND session_hash = ?6 AND expires_s > ?7)              ON CONFLICT(owner_id, origin, account_id, post_id) DO UPDATE SET payload = CASE WHEN json_type(mastodon_archive.payload, '$.saved_images') = 'array' THEN json_set(excluded.payload, '$.saved_images', json_extract(mastodon_archive.payload, '$.saved_images')) ELSE excluded.payload END              WHERE mastodon_archive.payload IS NOT NULL"
        ).bind(&[owner.into(), origin.as_str().into(), account.into(), post_id.into(), payload.into(), hash.into(), (now() as f64).into()])?);
    }
    if !statements.is_empty() {
        db.batch(statements).await?;
    }
    Ok(())
}

async fn archive_route(
    config: &Config,
    env: &Env,
    db: &D1Database,
    owner: &str,
    suffix: &str,
    req: &Request,
    hash: Option<&str>,
) -> ApiResult<Response> {
    let connected = session(config, db, owner, hash).await?;
    let saved;
    let account = match connected.as_ref() {
        Some(s) => &s.account,
        None if suffix == "/archive" || suffix.starts_with("/archive/remove/") => {
            saved = last_archive_account(config, db, owner)
                .await?
                .ok_or(DISCONNECTED)?;
            &saved
        }
        None => return Err(DISCONNECTED),
    };
    let origin = config.home.origin().ascii_serialization();
    match (req.method(), suffix) {
        (Method::Get, "/archive") => {
            let url = req.url()?;
            let mut before = None;
            for (key, value) in url.query_pairs() {
                if key != "before" || before.is_some() || !numeric(&value) {
                    return Err(INVALID);
                }
                before = Some(value.into_owned());
            }
            read_archive(config, db, owner, &account.id, before.as_deref()).await
        }
        (Method::Post, "/archive/start") => {
            db.prepare("INSERT INTO mastodon_archive_settings (owner_id, origin, account_id, username, activated_ms, enabled) VALUES (?1, ?2, ?3, ?4, ?5, 1) ON CONFLICT(owner_id, origin, account_id) DO UPDATE SET enabled = 1, username = excluded.username, activated_ms = excluded.activated_ms")
                .bind(&[owner.into(), origin.into(), account.id.as_str().into(), account.username.as_str().into(), time().into()])?.run().await?;
            Ok(json_response(200, &json!({"enabled":true}))?)
        }
        (Method::Post, "/archive/pause") => {
            db.prepare("UPDATE mastodon_archive_settings SET enabled = 0 WHERE owner_id = ?1 AND origin = ?2 AND account_id = ?3")
                .bind(&[owner.into(), origin.into(), account.id.as_str().into()])?.run().await?;
            Ok(json_response(200, &json!({"enabled":false}))?)
        }
        (Method::Post, "/archive/refresh") => {
            if archive_setting(config, db, owner, &account.id).await? != Some(1) {
                return Err(ApiError(
                    409,
                    "mastodon_archive_paused",
                    "Mastodon archive is paused",
                ));
            }
            let connected = connected.as_ref().ok_or(DISCONNECTED)?;
            let after = newest_saved(config, db, owner, &account.id).await?;
            let fetched = fetch_new_posts(config, connected, after).await?;
            let hash = hash.ok_or(DISCONNECTED)?;
            persist_posts(config, db, owner, connected, hash, &fetched).await?;
            media::capture(config, env, db, owner, connected, hash, &fetched).await?;
            read_archive(config, db, owner, &account.id, None).await
        }
        (Method::Post, target) if target.starts_with("/archive/remove/") => {
            let id = target.strip_prefix("/archive/remove/").ok_or(INVALID)?;
            if !numeric(id) {
                return Err(INVALID);
            }
            // NULL removes the saved payload and permanently suppresses re-import
            // of this status, even when another refresh is already in flight.
            media::remove(config, env, db, owner, &account.id, id).await?;
            Ok(json_response(200, &json!({"removed":true}))?)
        }
        (_, "/archive") => unsupported("GET"),
        (_, "/archive/start" | "/archive/pause" | "/archive/refresh") => unsupported("POST"),
        _ => Err(ApiError(404, "not_found", "Unknown Mastodon archive route")),
    }
}

async fn refresh_post(
    config: &Config,
    env: &Env,
    db: &D1Database,
    owner: &str,
    id: &str,
    req: &Request,
    hash: Option<&str>,
) -> ApiResult<Response> {
    if !numeric(id) || req.url()?.query().is_some() {
        return Err(crate::NOT_FOUND);
    }
    let connected = session(config, db, owner, hash)
        .await?
        .ok_or(DISCONNECTED)?;
    let account = connected.account.id.as_str();
    let archiving = match archive_setting(config, db, owner, account).await? {
        None => false,
        Some(1) => true,
        Some(_) => {
            return Err(ApiError(
                409,
                "mastodon_archive_paused",
                "Mastodon archive is paused",
            ));
        }
    };
    // A deleted or unrelated saved card cannot be re-imported via this route.
    if archiving
        && media::payload(config, db, owner, account, id)
            .await?
            .is_none()
    {
        return Err(crate::NOT_FOUND);
    }
    let raw = fetch_post(config, &connected, id).await?;
    let mut row = safe_post(&raw, account).ok_or(crate::NOT_FOUND)?;
    let candidates = media::candidates(config, &raw);
    if archiving {
        let hash = hash.ok_or(DISCONNECTED)?;
        let fetched = [(row, candidates)];
        persist_posts(config, db, owner, &connected, hash, &fetched).await?;
        media::capture(config, env, db, owner, &connected, hash, &fetched).await?;
        let payload = media::payload(config, db, owner, account, id)
            .await?
            .ok_or(crate::NOT_FOUND)?;
        row = media::project_saved(serde_json::from_str::<Value>(&payload).map_err(|_| INTERNAL)?);
    } else {
        row["image_refs"] = media::live_refs(&candidates);
    }
    Ok(json_response(200, &json!({"items": [row]}))?)
}

async fn image_route(
    config: &Config,
    env: &Env,
    db: &D1Database,
    owner: &str,
    path: &str,
    req: &Request,
    hash: Option<&str>,
) -> ApiResult<Response> {
    use crate::NOT_FOUND;
    let (post, attachment) = path.split_once('/').ok_or(NOT_FOUND)?;
    if !numeric(post) || !numeric(attachment) || req.url()?.query().is_some() {
        return Err(NOT_FOUND);
    }
    let connected = session(config, db, owner, hash).await?;
    let stored;
    let account = match connected.as_ref() {
        Some(s) => &s.account,
        None => {
            stored = last_archive_account(config, db, owner)
                .await?
                .ok_or(NOT_FOUND)?;
            &stored
        }
    };
    if archive_setting(config, db, owner, &account.id)
        .await?
        .is_some()
    {
        // Once configured, paused or disconnected only snapshots are shown.
        // A removed post must never fall back to a live upstream request.
        let payload = media::payload(config, db, owner, &account.id, post)
            .await?
            .ok_or(NOT_FOUND)?;
        let row = serde_json::from_str(&payload).map_err(|_| INTERNAL)?;
        let image = media::saved_refs(&row)
            .into_iter()
            .find(|x| x.id() == attachment)
            .ok_or(NOT_FOUND)?;
        return media::saved_image(config, env, owner, &account.id, post, &image).await;
    }
    let connected = connected.ok_or(NOT_FOUND)?;
    let raw = fetch_post(config, &connected, post).await?;
    let candidate = media::candidates(config, &raw)
        .into_iter()
        .find(|x| x.id() == attachment)
        .ok_or(NOT_FOUND)?;
    media::live_image(&candidate).await
}

/// The canonical origin of a Mastodon instance from a backup, or None.
pub(crate) fn import_origin(input: &str) -> Option<String> {
    let origin = origin_url(&format!("{input}/"))?
        .origin()
        .ascii_serialization();
    (origin == input).then_some(origin)
}

/// Whether [id] is a Mastodon numeric ID as the archive stores them.
pub(crate) fn import_numeric(id: &str) -> bool {
    numeric(id)
}

/// The largest saved image a backup import accepts: the archive's own limit.
pub(crate) const IMPORT_IMAGE_BYTES: usize = media::MAX_IMPORT_BYTES;

/// The R2 key of saved image [id] of a post from a backup import, with the
/// opaque [nonce] the import chose, or None if a part is malformed.
pub(crate) fn import_image_key(
    owner: &str,
    origin: &str,
    account: &str,
    post: &str,
    id: &str,
    nonce: &str,
) -> Option<String> {
    (numeric(account) && numeric(post) && numeric(id) && nonce.len() == 22 && opaque(nonce, 22))
        .then(|| media::import_key(origin, owner, account, post, id, nonce))
}

/// An archived post from a backup import, checked the way the export shapes
/// it (see [export_post]), as the payload the archive stores. Its saved
/// images carry the MIME type and nonce the import gave them. Returns the
/// payload and the R2 keys of its images.
pub(crate) fn import_post(
    owner: &str,
    origin: &str,
    account: &str,
    post_id: &str,
    post: &Value,
) -> Option<(String, Vec<String>)> {
    let text = |key: &str, max: usize| {
        post.get(key)
            .and_then(Value::as_str)
            .filter(|value| value.len() <= max)
    };
    let flag = |key: &str| post.get(key).and_then(Value::as_bool);
    if text("id", 32)? != post_id {
        return None;
    }
    let visibility = text("visibility", 16).filter(|v| matches!(*v, "public" | "private"))?;
    let created = text("created_at", 64)?;
    if js_sys::Date::parse(created).is_nan() {
        return None;
    }
    let url = match post.get("url") {
        None | Some(Value::Null) => None,
        Some(Value::String(raw)) if raw.len() <= 2000 => Url::parse(raw).ok().filter(|url| {
            url.origin().ascii_serialization() == origin
                && url.username().is_empty()
                && url.password().is_none()
        }),
        Some(_) => return None,
    };
    let refs = post.get("image_refs").and_then(Value::as_array)?;
    if refs.len() > 4 {
        return None;
    }
    let mut saved = Vec::new();
    let mut keys = Vec::new();
    for item in refs {
        let id = item.get("id").and_then(Value::as_str)?;
        let nonce = item.get("nonce").and_then(Value::as_str)?;
        let mime = item
            .get("mime")
            .and_then(Value::as_str)
            .filter(|m| matches!(*m, "image/jpeg" | "image/png"))?;
        let alt = match item.get("alt") {
            None | Some(Value::Null) => None,
            Some(Value::String(alt)) if alt.len() <= 6000 => Some(alt.clone()),
            Some(_) => return None,
        };
        keys.push(import_image_key(
            owner, origin, account, post_id, id, nonce,
        )?);
        saved.push(json!({"id": id, "alt": alt, "mime": mime, "nonce": nonce}));
    }
    let payload = json!({
        "id": post_id,
        "created_at": created,
        "content": text("content", 96_000)?,
        "visibility": visibility,
        "sensitive": flag("sensitive")?,
        "spoiler_text": text("spoiler_text", 4_000)?,
        "url": url.map(|url| url.to_string()),
        "has_attachment": flag("has_attachment")?,
        "saved_images": saved,
    });
    Some((payload.to_string(), keys))
}

/// Export only portable post fields, not the stored R2 key material.
pub(super) fn export_post(row: Value) -> ApiResult<Value> {
    let mut row = media::project_saved(row);
    let object = row.as_object_mut().ok_or(INTERNAL)?;
    object.retain(|key, _| {
        matches!(
            key.as_str(),
            "id" | "created_at"
                | "content"
                | "visibility"
                | "sensitive"
                | "spoiler_text"
                | "url"
                | "has_attachment"
                | "image_refs"
        )
    });
    Ok(row)
}

/// Read an owner-scoped archived image without using (or requiring) OAuth.
pub(super) async fn export_image(
    env: &Env,
    db: &D1Database,
    owner: &str,
    req: &Request,
) -> ApiResult<Response> {
    use crate::NOT_FOUND;
    let url = req.url()?;
    let (mut origin, mut account, mut post, mut image) = (None, None, None, None);
    for (key, value) in url.query_pairs() {
        match key.as_ref() {
            "origin" if origin.is_none() && value.len() <= 512 => {
                origin = origin_url(&value).map(|origin| origin.origin().ascii_serialization());
            }
            "account" if account.is_none() && numeric(&value) => {
                account = Some(value.into_owned());
            }
            "post" if post.is_none() && numeric(&value) => {
                post = Some(value.into_owned());
            }
            "image" if image.is_none() && numeric(&value) => {
                image = Some(value.into_owned());
            }
            _ => return Err(NOT_FOUND),
        }
    }
    let (Some(origin), Some(account), Some(post), Some(image_id)) = (origin, account, post, image)
    else {
        return Err(NOT_FOUND);
    };
    let payload = media::archived_payload(db, owner, &origin, &account, &post)
        .await?
        .ok_or(NOT_FOUND)?;
    let row = serde_json::from_str::<Value>(&payload).map_err(|_| INTERNAL)?;
    let image = media::saved_refs(&row)
        .into_iter()
        .find(|image| image.id() == image_id)
        .ok_or(NOT_FOUND)?;
    media::export_saved_image(env, owner, &origin, &account, &post, &image).await
}

pub(super) async fn route(
    env: &Env,
    owner: &str,
    path: &str,
    req: &Request,
) -> ApiResult<Response> {
    let method = req.method();
    if path == CALLBACK {
        return public_callback(env, req).await;
    }
    if method == Method::Get
        && req
            .headers()
            .get("Sec-Fetch-Site")?
            .is_some_and(|site| site != "same-origin")
    {
        return Err(FORBIDDEN);
    }
    let config = Config::read(env)?;
    if path == BASE && method == Method::Get && config.is_none() {
        return Ok(json_response(200, &json!({"available":false}))?);
    }
    let config = config.ok_or(UNAVAILABLE)?;
    if req.url()?.origin().ascii_serialization() != config.origin
        || method == Method::Post
            && req.headers().get("Origin")?.as_deref() != Some(config.origin.as_str())
    {
        return Err(FORBIDDEN);
    }
    oauth_product_route(config, env, owner, path, req, Some(CONNECTION)).await
}

/// Mastodon's redirect is answered without Fogdrop credentials; a paired
/// device uses every other route, starting the sign-in included.
pub(super) fn browser_only(path: &str) -> bool {
    path == CALLBACK
}

/// Paired devices use the owner's sealed connection, but never receive it.
/// They may start a sign-in; it completes at the public callback.
pub(super) async fn paired_oauth_route(
    env: &Env,
    _db: &D1Database,
    owner: &str,
    path: &str,
    req: &Request,
) -> ApiResult<Response> {
    if !handles(path) || browser_only(path) {
        return Err(crate::NOT_FOUND);
    }
    let Some(config) = Config::read(env)? else {
        return Ok(json_response(200, &json!({"available": false}))?);
    };
    match oauth_product_route(config, env, owner, path, req, Some(CONNECTION)).await {
        Err(ApiError(401, "mastodon_disconnected", message)) => {
            Err(ApiError(409, "mastodon_disconnected", message))
        }
        result => result,
    }
}

async fn oauth_product_route(
    config: Config,
    env: &Env,
    owner: &str,
    path: &str,
    req: &Request,
    hash: Option<&str>,
) -> ApiResult<Response> {
    let method = req.method();
    let suffix = path.strip_prefix(BASE).ok_or(INVALID)?;
    let db = env.d1("DB")?;
    // Only starting a sign-in registers an app; reads never call Mastodon.
    let register = method == Method::Post && suffix == "/start";
    let config = &config.with_app(&db, register).await?;
    if suffix == "/archive" || suffix.starts_with("/archive/") {
        return archive_route(config, env, &db, owner, suffix, req, hash).await;
    }
    if let Some(path) = suffix.strip_prefix("/images/") {
        if method != Method::Get {
            return unsupported("GET");
        }
        return image_route(config, env, &db, owner, path, req, hash).await;
    }
    if let Some(id) = suffix
        .strip_prefix("/posts/")
        .and_then(|rest| rest.strip_suffix("/refresh"))
    {
        if method != Method::Post {
            return unsupported("POST");
        }
        return refresh_post(config, env, &db, owner, id, req, hash).await;
    }
    match (method, suffix) {
        (Method::Post, "/start") => start(config, &db, owner, req).await,
        (Method::Get, "") => {
            let connected = session(config, &db, owner, hash).await?;
            let host = config.home.host_str().ok_or(INTERNAL)?;
            let archive_setting = match connected.as_ref() {
                Some(s) => archive_setting(config, &db, owner, &s.account.id).await?,
                None => None,
            };
            let archive_handle = match connected.as_ref() {
                Some(s) if archive_setting.is_some() => {
                    Some(format!("@{}@{host}", s.account.username))
                }
                Some(_) => None,
                None => last_archive_account(config, &db, owner)
                    .await?
                    .map(|a| format!("@{}@{host}", a.username)),
            };
            Ok(json_response(
                200,
                &json!({
                    "available": true, "origin": config.home.origin().ascii_serialization(),
                    "handle": connected.map(|s| format!("@{}@{host}", s.account.username)),
                    "archive_handle": archive_handle, "archiving": archive_setting == Some(1),
                }),
            )?)
        }
        (Method::Get, "/posts") => {
            let connected = session(config, &db, owner, hash)
                .await?
                .ok_or(DISCONNECTED)?;
            let rows: Vec<Value> = fetch_posts(config, &connected)
                .await?
                .into_iter()
                .map(|(mut row, refs)| {
                    row["image_refs"] = media::live_refs(&refs);
                    row
                })
                .collect();
            Ok(json_response(200, &json!({"items": rows}))?)
        }
        (Method::Post, "/disconnect") => {
            let connected = session(config, &db, owner, hash).await?;
            // Invalidate the local capability before attempting remote revoke.
            // Saved posts stay; every device sees the disconnect at once.
            db.prepare("DELETE FROM mastodon_oauth_sessions WHERE owner_id = ?1")
                .bind(&[owner.into()])?
                .run()
                .await?;
            let revoked = if let (Some(connected), Some(app)) = (connected, config.app.as_ref()) {
                request_remote(
                    config.remote("/oauth/revoke"),
                    None,
                    Some(&[
                        ("client_id", &app.client),
                        ("client_secret", &app.secret),
                        ("token", &connected.token),
                    ]),
                )
                .await
                .is_ok_and(|r| r.status_code() == 200)
            } else {
                true
            };
            let mut res = json_response(200, &json!({"revoked":revoked}))?;
            set_cookie(&mut res, SESSION, "", 0)?;
            set_cookie(&mut res, FLOW, "", 0)?;
            Ok(res)
        }
        (_, "" | "/posts") => unsupported("GET"),
        (_, "/start" | "/disconnect") => unsupported("POST"),
        _ => Err(ApiError(404, "not_found", "Unknown Mastodon route")),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn canonical_https_remote_and_exact_read_scope() {
        assert!(origin_url("https://mastodon.social").is_some());
        for bad in [
            "http://mastodon.social",
            "https://mastodon.social/x",
            "https://mastodon.social/?x",
            "https://127.0.0.1",
            "https://[::1]",
            "https://example.local",
            "https://a:b@example.org",
            "https://example.org:8080",
            "https://example.org.",
            "https://example.org/#x",
        ] {
            assert!(origin_url(bad).is_none(), "{bad}");
        }
        assert!(granted("read:statuses read:accounts"));
        for bad in [
            "read",
            "read:accounts",
            "read:accounts read:statuses read:notifications",
            "write read:accounts read:statuses",
            "read:accounts read:accounts",
        ] {
            assert!(!granted(bad), "{bad}");
        }
        assert!(same_state("abcd", "abcd"));
        assert!(!same_state("abcd", "abcD"));
    }

    #[test]
    fn only_own_public_or_follower_only_statuses_leave_worker() {
        for (visibility, owner, allowed) in [
            ("public", "40", true),
            ("private", "40", true),
            ("direct", "40", false),
            ("unlisted", "40", false),
            ("private", "41", false),
        ] {
            let row = json!({"id":"42", "visibility":visibility, "account":{"id":owner,"email":"hidden"},
                "content":"<p>own content</p>","created_at":"2026-12-06T10:00:00Z","media_attachments":[]});
            let result = safe_post(&row, "40");
            assert_eq!(result.is_some(), allowed, "{visibility}/{owner}");
            if let Some(row) = result {
                assert!(row.get("account").is_none());
            }
        }
    }
}
