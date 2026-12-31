//! Owner login for FOGDROP_AUTH_MODE=session.
//!
//! Self-hosted installs should not need a Cloudflare Access application with
//! path exceptions. Only the login page and the login/logout endpoints are
//! public; everything else needs the session cookie issued here (browsers) or
//! a paired device token (the Android app, see device_auth).
//!
//! The password lives in the D1 `users` table (see owner_users). A new
//! install sets it on /setup with the secret FOGDROP_SETUP_CODE; changing that
//! secret later opens /setup once more to reset a forgotten password. An
//! install that still has the older secret FOGDROP_OWNER_PASSWORD_HASH moves it
//! into D1 on its first successful login, and the secret is ignored after.
//!
//! The owner ID is the same as under Access, so switching modes keeps data.
use super::{ApiError, ApiResult, StreamExt, Url, device_auth, owner_users, unsupported};
use worker::{D1Database, Env, Method, Request, Response};

pub(super) const OWNER: &str = "access-owner";
pub(super) const LOGIN_PAGE: &str = "/login";
const LOGIN: &str = "/api/v1/session";
const LOGOUT: &str = "/api/v1/session/logout";
const SETUP_PAGE: &str = "/setup";
const SETUP: &str = "/api/v1/setup";
const COOKIE: &str = "__Host-fogdrop-owner";
const LIFETIME_MS: u64 = 30 * 24 * 60 * 60 * 1000;
const LOGIN_FORM_LIMIT: usize = 1024;
/// Three fields of up to 512 bytes each, percent-encoded.
const SETUP_FORM_LIMIT: usize = 8 * 1024;
/// The secret a new install used before the password moved to D1.
const LEGACY_SECRET: &str = "FOGDROP_OWNER_PASSWORD_HASH";
const SETUP_CODE: &str = "FOGDROP_SETUP_CODE";

pub(super) const DENY: ApiError = ApiError(401, "unauthorized", "Authentication required");
const FORBIDDEN: ApiError = ApiError(403, "forbidden", "Cross-origin request refused");
const INTERNAL: ApiError = ApiError(500, "internal_error", "Login is not configured");
const BAD_FORM: ApiError = ApiError(400, "invalid_form", "Expected a login form");

const INSERT: &str =
    "INSERT INTO owner_sessions (token_hash, owner_id, created_at_ms, expires_at_ms)
    VALUES (?1, ?2, ?3, ?4)";
const PRUNE: &str = "DELETE FROM owner_sessions WHERE expires_at_ms <= ?1";
const AUTHORIZE: &str = "SELECT owner_id FROM owner_sessions
    WHERE token_hash = ?1 AND expires_at_ms > ?2";
const REVOKE: &str = "DELETE FROM owner_sessions WHERE token_hash = ?1";
const REVOKE_OWNER: &str = "DELETE FROM owner_sessions WHERE owner_id = ?1";

pub(super) fn handles(path: &str) -> bool {
    matches!(path, LOGIN_PAGE | LOGIN | LOGOUT | SETUP_PAGE | SETUP)
}

fn origin(env: &Env) -> ApiResult<String> {
    let origin = env
        .var("FOGDROP_ORIGIN")
        .map(|v| v.to_string())
        .map_err(|_| INTERNAL)?;
    if !device_auth::canonical_https(&origin) {
        return Err(INTERNAL);
    }
    Ok(origin)
}

/// Same rules as Access mode: the request must reach the configured origin,
/// and state-changing requests must say they came from it.
fn check_origin(request: &Request, origin: &str) -> ApiResult<()> {
    if request.url()?.origin().ascii_serialization() != origin {
        return Err(DENY);
    }
    if matches!(
        request.method(),
        Method::Post | Method::Put | Method::Patch | Method::Delete
    ) && request.headers().get("Origin")?.as_deref() != Some(origin)
    {
        return Err(FORBIDDEN);
    }
    Ok(())
}

/// Checks the owner's session cookie. `same_origin_only` also refuses requests
/// that the browser marks as coming from another site; leave it off where a
/// top-level navigation from elsewhere is expected (OAuth callbacks).
pub(super) async fn authorize(
    request: &Request,
    env: &Env,
    same_origin_only: bool,
) -> ApiResult<&'static str> {
    check_origin(request, &origin(env)?)?;
    if same_origin_only
        && request
            .headers()
            .get("Sec-Fetch-Site")?
            .is_some_and(|site| site != "same-origin")
    {
        return Err(FORBIDDEN);
    }
    let header = request.headers().get("Cookie")?.ok_or(DENY)?;
    let token = session_cookie(&header).ok_or(DENY)?;
    let row = env
        .d1("DB")?
        .prepare(AUTHORIZE)
        .bind(&[device_auth::digest(token)?.into(), (now_ms() as f64).into()])?
        .first::<serde_json::Value>(None)
        .await?
        .ok_or(DENY)?;
    if row.get("owner_id").and_then(|v| v.as_str()) != Some(OWNER) {
        return Err(DENY);
    }
    Ok(OWNER)
}

/// Where an unauthenticated browser page load should go instead of a 401.
pub(super) fn login_redirect() -> ApiResult<Response> {
    redirect(LOGIN_PAGE, None)
}

pub(super) async fn route(request: &mut Request, env: &Env, path: &str) -> ApiResult<Response> {
    let origin = origin(env)?;
    check_origin(request, &origin)?;
    match path {
        LOGIN_PAGE => match request.method() {
            Method::Get | Method::Head => login_page(request, env).await,
            _ => unsupported("GET, HEAD"),
        },
        LOGIN => match request.method() {
            Method::Post => login(request, env).await,
            _ => unsupported("POST"),
        },
        LOGOUT => match request.method() {
            Method::Post => logout(request, env).await,
            _ => unsupported("POST"),
        },
        SETUP_PAGE => match request.method() {
            Method::Get | Method::Head => setup_page(request, env).await,
            _ => unsupported("GET, HEAD"),
        },
        SETUP => match request.method() {
            Method::Post => setup(request, env).await,
            _ => unsupported("POST"),
        },
        _ => Err(DENY),
    }
}

/// Caps the whole endpoint and each client address. A missing binding is an
/// error, so login and setup fail closed before any password work happens.
async fn within_limit(request: &Request, env: &Env) -> ApiResult<bool> {
    let limiter = env.rate_limiter("LOGIN_LIMIT")?;
    let ip = request
        .headers()
        .get("CF-Connecting-IP")?
        .unwrap_or_default();
    Ok(limiter.limit("login".to_owned()).await?.success
        && limiter.limit(format!("ip:{ip}")).await?.success)
}

fn legacy_hash(env: &Env) -> Option<String> {
    env.secret(LEGACY_SECRET).ok().map(|v| v.to_string())
}

fn configured_code(env: &Env) -> Option<String> {
    owner_users::setup_code(env.secret(SETUP_CODE).ok().map(|v| v.to_string()))
}

async fn login(request: &mut Request, env: &Env) -> ApiResult<Response> {
    if !within_limit(request, env).await? {
        return redirect(LOGIN_PAGE, Some("rate"));
    }
    let db = env.d1("DB")?;
    // D1 first. The old secret only counts until the account exists.
    let account = owner_users::find(&db, OWNER).await?;
    let legacy = match account {
        Some(_) => None,
        None => Some(legacy_hash(env)),
    };
    if let Some(None) = legacy {
        return redirect(SETUP_PAGE, None);
    }
    let form = read_form(request, LOGIN_FORM_LIMIT).await?;
    let password = form_value(&form, "password").ok_or(ApiError(
        400,
        "invalid_form",
        "Expected a password field",
    ))?;
    if password.is_empty() || password.len() > owner_users::MAX_PASSWORD {
        return redirect(LOGIN_PAGE, Some("1"));
    }
    let stored = match (&account, &legacy) {
        (Some(account), _) => account.password_hash.as_str(),
        (None, Some(Some(hash))) => hash.trim(),
        _ => return Err(INTERNAL),
    };
    if !owner_users::verify(stored, &password).await? {
        return redirect(LOGIN_PAGE, Some("1"));
    }
    let now = now_ms();
    if account.is_none() {
        owner_users::adopt(&db, OWNER, stored, now).await?;
    }
    start_session(&db, now).await
}

/// Issues a new session cookie and sends the browser to the app.
async fn start_session(db: &D1Database, now: u64) -> ApiResult<Response> {
    let token = device_auth::fresh_secret::<32>()?;
    db.prepare(PRUNE)
        .bind(&[(now as f64).into()])?
        .run()
        .await?;
    db.prepare(INSERT)
        .bind(&[
            device_auth::digest(&token)?.into(),
            OWNER.into(),
            (now as f64).into(),
            ((now + LIFETIME_MS) as f64).into(),
        ])?
        .run()
        .await?;
    let mut response = redirect("/", None)?;
    response.headers_mut().append(
        "Set-Cookie",
        &format!(
            "{COOKIE}={token}; Path=/; Max-Age={}; HttpOnly; Secure; SameSite=Lax",
            LIFETIME_MS / 1000
        ),
    )?;
    Ok(response)
}

/// First setup and password reset. Both need the setup code from the
/// Worker's secrets, so only someone who can change those secrets gets in.
/// Each code works once: a reset needs a new code.
async fn setup(request: &mut Request, env: &Env) -> ApiResult<Response> {
    if !within_limit(request, env).await? {
        return redirect(SETUP_PAGE, Some("rate"));
    }
    let Some(code) = configured_code(env) else {
        return redirect(SETUP_PAGE, None);
    };
    let form = read_form(request, SETUP_FORM_LIMIT).await?;
    let field = |name| {
        form_value(&form, name).ok_or(ApiError(400, "invalid_form", "Expected a setup form"))
    };
    let (typed, password, confirm) = (field("code")?, field("password")?, field("confirm")?);
    if !owner_users::same_code(&typed, &code) {
        return redirect(SETUP_PAGE, Some("code"));
    }
    if let Err(reason) = owner_users::check_new_password(&password, &confirm) {
        return redirect(SETUP_PAGE, Some(reason));
    }
    let db = env.d1("DB")?;
    let account = owner_users::find(&db, OWNER).await?;
    if let Some(account) = &account
        && let Some(mark) = &account.setup_code_hash
        && owner_users::verify(mark, &code).await?
    {
        return redirect(SETUP_PAGE, Some("used"));
    }
    let password_hash = owner_users::hash_password(&password).await?;
    let code_hash = owner_users::hash_setup_code(&code).await?;
    let now = now_ms();
    let saved = match &account {
        None => owner_users::create(&db, OWNER, &password_hash, &code_hash, now).await?,
        Some(account) => {
            owner_users::reset(&db, OWNER, account, &password_hash, &code_hash, now).await?
        }
    };
    if !saved {
        return redirect(SETUP_PAGE, Some("used"));
    }
    // A reset signs out every browser; paired devices keep working.
    db.prepare(REVOKE_OWNER)
        .bind(&[OWNER.into()])?
        .run()
        .await?;
    start_session(&db, now).await
}

async fn logout(request: &Request, env: &Env) -> ApiResult<Response> {
    if let Some(header) = request.headers().get("Cookie")?
        && let Some(token) = session_cookie(&header)
        && let Ok(hash) = device_auth::digest(token)
    {
        env.d1("DB")?
            .prepare(REVOKE)
            .bind(&[hash.into()])?
            .run()
            .await?;
    }
    let mut response = redirect(LOGIN_PAGE, None)?;
    response.headers_mut().append(
        "Set-Cookie",
        &format!("{COOKIE}=; Path=/; Max-Age=0; HttpOnly; Secure; SameSite=Lax"),
    )?;
    Ok(response)
}

fn redirect(path: &str, error: Option<&str>) -> ApiResult<Response> {
    let location = match error {
        Some(code) => format!("{path}?error={code}"),
        None => path.to_owned(),
    };
    let mut response = Response::empty()?.with_status(303);
    let headers = response.headers_mut();
    headers.set("Location", &location)?;
    headers.set("Cache-Control", "private, no-store")?;
    headers.set("X-Content-Type-Options", "nosniff")?;
    Ok(response)
}

async fn login_page(request: &Request, env: &Env) -> ApiResult<Response> {
    // Nothing to log in to yet: a new install goes to its first setup.
    if legacy_hash(env).is_none() && owner_users::find(&env.d1("DB")?, OWNER).await?.is_none() {
        return redirect(SETUP_PAGE, None);
    }
    page(login_html(error_code(request)?.as_deref()))
}

async fn setup_page(request: &Request, env: &Env) -> ApiResult<Response> {
    let exists = owner_users::find(&env.d1("DB")?, OWNER).await?.is_some();
    let state = match configured_code(env) {
        Some(_) if exists => SetupState::Reset,
        Some(_) => SetupState::First,
        // Without a code there is nothing to do here once a password exists.
        None if exists || legacy_hash(env).is_some() => return redirect(LOGIN_PAGE, None),
        None => SetupState::NoCode,
    };
    page(setup_html(state, error_code(request)?.as_deref()))
}

fn error_code(request: &Request) -> ApiResult<Option<String>> {
    Ok(request
        .url()?
        .query_pairs()
        .find(|(key, _)| key == "error")
        .map(|(_, value)| value.into_owned()))
}

fn page(html: String) -> ApiResult<Response> {
    let mut response = Response::from_html(html)?;
    let headers = response.headers_mut();
    headers.set("Cache-Control", "private, no-store")?;
    headers.set("X-Content-Type-Options", "nosniff")?;
    // Not "no-referrer": with it, browsers send `Origin: null` on the form
    // POST and check_origin refuses it. "same-origin" still sends no
    // referrer to other sites.
    headers.set("Referrer-Policy", "same-origin")?;
    headers.set(
        "Content-Security-Policy",
        "default-src 'none'; style-src 'unsafe-inline'; form-action 'self'; \
         frame-ancestors 'none'; base-uri 'none'",
    )?;
    Ok(response)
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum SetupState {
    /// No account yet and a setup code is set.
    First,
    /// An account exists and a setup code is set.
    Reset,
    /// A new install without FOGDROP_SETUP_CODE.
    NoCode,
}

const RATE_MESSAGE: &str =
    "<p class=\"error\">試行が多すぎます。少し待ってからやり直してください。</p>";

// Fixed strings only: nothing from the request is echoed into the pages.
fn login_html(error: Option<&str>) -> String {
    let message = match error {
        Some("rate") => RATE_MESSAGE,
        Some(_) => "<p class=\"error\">パスワードが違います。</p>",
        None => "",
    };
    layout(&format!(
        r#"<form method="post" action="{LOGIN}">
<h1>Fogdrop</h1>
{message}
<label for="password">パスワード</label>
<input id="password" name="password" type="password" autocomplete="current-password" required autofocus>
<button type="submit">ログイン</button>
</form>"#
    ))
}

fn setup_html(state: SetupState, error: Option<&str>) -> String {
    let (title, lead) = match state {
        SetupState::First => (
            "はじめての設定",
            "セットアップで表示された合言葉（または Cloudflare のダッシュボードで決めた FOGDROP_SETUP_CODE）と、これから使うパスワードを入れてください。",
        ),
        SetupState::Reset => (
            "パスワードの再設定",
            "新しくした合言葉（FOGDROP_SETUP_CODE）と、新しいパスワードを入れてください。ほかのブラウザーはログアウトします。ペアリング済みの端末とデータはそのままです。",
        ),
        SetupState::NoCode => {
            return layout(&format!(
                r#"<main>
<h1>Fogdrop</h1>
<p>まだパスワードがありません。Cloudflare のダッシュボードで、この Worker のシークレット <code>{SETUP_CODE}</code> に {} 文字以上の合言葉を設定してから、このページを開き直してください。</p>
</main>"#,
                owner_users::MIN_SETUP_CODE
            ));
        }
    };
    let message = match error {
        Some("rate") => RATE_MESSAGE,
        Some("code") => "<p class=\"error\">合言葉が違います。</p>",
        Some("mismatch") => "<p class=\"error\">確認用のパスワードが一致しません。</p>",
        Some("length") => "<p class=\"error\">パスワードは 12 文字以上にしてください。</p>",
        Some("used") => {
            "<p class=\"error\">この合言葉はもう使われています。ダッシュボードで新しい合言葉にしてから、やり直してください。</p>"
        }
        Some(_) => "<p class=\"error\">設定できませんでした。</p>",
        None => "",
    };
    layout(&format!(
        r#"<form method="post" action="{SETUP}">
<h1>{title}</h1>
<p>{lead}</p>
{message}
<label for="code">合言葉</label>
<input id="code" name="code" type="password" autocomplete="off" required autofocus>
<label for="password">新しいパスワード（{min} 文字以上）</label>
<input id="password" name="password" type="password" autocomplete="new-password" minlength="{min}" required>
<label for="confirm">新しいパスワード（確認）</label>
<input id="confirm" name="confirm" type="password" autocomplete="new-password" minlength="{min}" required>
<button type="submit">設定してログイン</button>
</form>"#,
        min = owner_users::MIN_PASSWORD
    ))
}

fn layout(body: &str) -> String {
    format!(
        r#"<!doctype html>
<html lang="ja">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="robots" content="noindex">
<title>Fogdrop</title>
<style>
body {{ font-family: system-ui, sans-serif; display: grid; place-items: center; min-height: 100vh; margin: 0; background: #f5f6f8; color: #1d2330; }}
form, main {{ background: #fff; padding: 2rem; border-radius: 12px; width: min(22rem, 90vw); box-shadow: 0 1px 4px rgba(0,0,0,.08); }}
h1 {{ font-size: 1.25rem; margin: 0 0 1rem; }}
p {{ line-height: 1.5; }}
label {{ display: block; margin-bottom: .5rem; }}
input {{ width: 100%; box-sizing: border-box; padding: .6rem; font-size: 1rem; margin-bottom: 1rem; }}
button {{ width: 100%; padding: .6rem; font-size: 1rem; }}
.error {{ color: #b3261e; }}
@media (prefers-color-scheme: dark) {{ body {{ background: #15181e; color: #e6e8ec; }} form, main {{ background: #1f232b; }} }}
</style>
</head>
<body>
{body}
</body>
</html>
"#
    )
}

async fn read_form(request: &mut Request, limit: usize) -> ApiResult<String> {
    let content_type = request.headers().get("Content-Type")?.unwrap_or_default();
    if !content_type.split(';').next().is_some_and(|s| {
        s.trim()
            .eq_ignore_ascii_case("application/x-www-form-urlencoded")
    }) {
        return Err(ApiError(
            415,
            "unsupported_media_type",
            "Use application/x-www-form-urlencoded",
        ));
    }
    let mut bytes = Vec::new();
    let mut stream = request.stream().map_err(|_| BAD_FORM)?;
    while let Some(next) = stream.next().await {
        let buf = next.map_err(|_| BAD_FORM)?;
        if buf.len() > limit - bytes.len() {
            return Err(ApiError(
                413,
                "body_too_large",
                "The request body is too large",
            ));
        }
        bytes.extend_from_slice(&buf);
    }
    String::from_utf8(bytes).map_err(|_| BAD_FORM)
}

/// Decodes one field of an urlencoded body. A repeated field is refused.
fn form_value(body: &str, name: &str) -> Option<String> {
    if body.contains('#') {
        return None;
    }
    let url = Url::parse(&format!("https://form.invalid/?{body}")).ok()?;
    let mut values = url
        .query_pairs()
        .filter(|(key, _)| key == name)
        .map(|(_, value)| value.into_owned());
    let first = values.next()?;
    values.next().is_none().then_some(first)
}

/// Finds the one session cookie. Two cookies with the same name are refused.
fn session_cookie(header: &str) -> Option<&str> {
    if header.len() > 24 * 1024 {
        return None;
    }
    let mut values = header.split(';').filter_map(|part| {
        let (key, value) = part.trim().split_once('=')?;
        (key == COOKIE).then_some(value)
    });
    let first = values.next()?;
    values.next().is_none().then_some(first)
}

fn now_ms() -> u64 {
    js_sys::Date::now() as u64
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reads_one_session_cookie() {
        let token = "a".repeat(43);
        assert_eq!(
            session_cookie(&format!("theme=dark; {COOKIE}={token}")),
            Some(token.as_str())
        );
        assert_eq!(session_cookie("theme=dark"), None);
        assert_eq!(
            session_cookie(&format!("{COOKIE}={token}; {COOKIE}={token}")),
            None
        );
        assert_eq!(session_cookie(&"x".repeat(25 * 1024)), None);
    }

    #[test]
    fn decodes_the_password_field() {
        assert_eq!(
            form_value("password=p%40ss+word%21", "password").as_deref(),
            Some("p@ss word!")
        );
        assert_eq!(form_value("other=1", "password"), None);
        assert_eq!(form_value("password=a&password=b", "password"), None);
        assert_eq!(form_value("password=a#b", "password"), None);
    }

    #[test]
    fn pages_echo_nothing_from_the_request() {
        let page = login_html(Some("<script>"));
        assert!(!page.contains("<script>"));
        assert!(page.contains("パスワードが違います"));
        assert!(login_html(Some("rate")).contains("試行が多すぎます"));
        assert!(page.contains(&format!("action=\"{LOGIN}\"")));
        let setup = setup_html(SetupState::First, Some("<script>"));
        assert!(!setup.contains("<script>"));
        assert!(setup.contains(&format!("action=\"{SETUP}\"")));
        assert!(setup_html(SetupState::Reset, Some("used")).contains("もう使われています"));
        assert!(!setup_html(SetupState::NoCode, None).contains("<form"));
    }
}
