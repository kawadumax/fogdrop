//! Owner accounts kept in D1 for FOGDROP_AUTH_MODE=session.
//!
//! Password rules, hashing and the `users` table live here, apart from the
//! HTTP handling in session.rs, so another Worker can reuse them with its own
//! owner IDs. This Worker has one account, whose ID is the owner ID that every
//! data table already uses.
use super::{ApiError, ApiResult, URL_SAFE_NO_PAD};
use base64::Engine;
use subtle::ConstantTimeEq;
use worker::D1Database;
use worker::wasm_bindgen::{JsCast, JsValue};
use worker::wasm_bindgen_futures::JsFuture;
use worker::web_sys::{CryptoKey, WorkerGlobalScope};

pub(super) const MIN_PASSWORD: usize = 12;
pub(super) const MAX_PASSWORD: usize = 512;
/// Shorter setup codes are treated as not set, so a guessable value never
/// opens /setup.
pub(super) const MIN_SETUP_CODE: usize = 16;
/// Workers' WebCrypto refuses PBKDF2 above 100,000 iterations.
const MAX_ITERATIONS: u32 = 100_000;
const MIN_ITERATIONS: u32 = 10_000;
const PASSWORD_ITERATIONS: u32 = MAX_ITERATIONS;
/// The setup code mark only answers "was this code used already"; the code
/// itself is a long secret, so the cheaper floor keeps /setup within CPU limits.
const CODE_ITERATIONS: u32 = MIN_ITERATIONS;
const SALT_BYTES: usize = 16;

const INTERNAL: ApiError = ApiError(500, "internal_error", "Login is not configured");

const FIND: &str = "SELECT password_hash, setup_code_hash FROM users WHERE id = ?1";
const INSERT: &str = "INSERT OR IGNORE INTO users
    (id, password_hash, setup_code_hash, created_at_ms, updated_at_ms)
    VALUES (?1, ?2, ?3, ?4, ?4)";
/// Compare-and-set on the previous mark, so one setup code resets only once
/// even when two requests race.
const RESET: &str = "UPDATE users
    SET password_hash = ?2, setup_code_hash = ?3, updated_at_ms = ?4
    WHERE id = ?1 AND setup_code_hash IS ?5";

#[derive(Debug, serde::Deserialize)]
pub(super) struct Account {
    pub(super) password_hash: String,
    pub(super) setup_code_hash: Option<String>,
}

pub(super) async fn find(db: &D1Database, id: &str) -> ApiResult<Option<Account>> {
    Ok(db.prepare(FIND).bind(&[id.into()])?.first(None).await?)
}

/// Copies a hash that was checked against the old secret into D1. Does
/// nothing when the account already exists.
pub(super) async fn adopt(
    db: &D1Database,
    id: &str,
    password_hash: &str,
    now: u64,
) -> ApiResult<()> {
    db.prepare(INSERT)
        .bind(&[
            id.into(),
            password_hash.into(),
            JsValue::NULL,
            (now as f64).into(),
        ])?
        .run()
        .await?;
    Ok(())
}

/// Creates the account on first setup. False when it already exists.
pub(super) async fn create(
    db: &D1Database,
    id: &str,
    password_hash: &str,
    code_hash: &str,
    now: u64,
) -> ApiResult<bool> {
    let result = db
        .prepare(INSERT)
        .bind(&[
            id.into(),
            password_hash.into(),
            code_hash.into(),
            (now as f64).into(),
        ])?
        .run()
        .await?;
    Ok(changed(&result))
}

/// Replaces the password with a new setup code. False when another request
/// changed the account first.
pub(super) async fn reset(
    db: &D1Database,
    id: &str,
    account: &Account,
    password_hash: &str,
    code_hash: &str,
    now: u64,
) -> ApiResult<bool> {
    let previous = match account.setup_code_hash.as_deref() {
        Some(hash) => hash.into(),
        None => JsValue::NULL,
    };
    let result = db
        .prepare(RESET)
        .bind(&[
            id.into(),
            password_hash.into(),
            code_hash.into(),
            (now as f64).into(),
            previous,
        ])?
        .run()
        .await?;
    Ok(changed(&result))
}

fn changed(result: &worker::D1Result) -> bool {
    result
        .meta()
        .ok()
        .flatten()
        .and_then(|meta| meta.changes)
        .is_some_and(|changes| changes > 0)
}

/// Why a new password is refused, as the code the setup page shows.
pub(super) fn check_new_password(password: &str, confirm: &str) -> Result<(), &'static str> {
    if password != confirm {
        return Err("mismatch");
    }
    let chars = password.chars().count();
    if chars < MIN_PASSWORD || password.len() > MAX_PASSWORD {
        return Err("length");
    }
    Ok(())
}

/// The configured setup code, or None when it is missing or too short.
pub(super) fn setup_code(value: Option<String>) -> Option<String> {
    let value = value?.trim().to_owned();
    (value.chars().count() >= MIN_SETUP_CODE).then_some(value)
}

/// Compares a typed setup code with the configured one in constant time.
pub(super) fn same_code(typed: &str, configured: &str) -> bool {
    bool::from(typed.trim().as_bytes().ct_eq(configured.as_bytes()))
}

pub(super) async fn hash_password(password: &str) -> ApiResult<String> {
    hash(password, PASSWORD_ITERATIONS).await
}

pub(super) async fn hash_setup_code(code: &str) -> ApiResult<String> {
    hash(code, CODE_ITERATIONS).await
}

/// Checks a value against a stored hash. A stored value in the wrong format
/// is a configuration error, not a wrong password.
pub(super) async fn verify(stored: &str, value: &str) -> ApiResult<bool> {
    let stored = PasswordHash::parse(stored).ok_or(INTERNAL)?;
    let derived = pbkdf2(value.as_bytes(), &stored.salt, stored.iterations).await?;
    Ok(bool::from(derived.as_slice().ct_eq(stored.hash.as_slice())))
}

async fn hash(value: &str, iterations: u32) -> ApiResult<String> {
    let mut salt = [0; SALT_BYTES];
    let global: WorkerGlobalScope = js_sys::global().unchecked_into();
    global
        .crypto()
        .map_err(|_| INTERNAL)?
        .get_random_values_with_u8_array(&mut salt)
        .map_err(|_| INTERNAL)?;
    let derived = pbkdf2(value.as_bytes(), &salt, iterations).await?;
    Ok(PasswordHash {
        iterations,
        salt: salt.to_vec(),
        hash: derived,
    }
    .format())
}

/// `pbkdf2-sha256$<iterations>$<salt>$<hash>`, salt and hash in base64url
/// without padding. Also made by scripts/set-owner-password.mjs.
#[derive(Debug, PartialEq, Eq)]
struct PasswordHash {
    iterations: u32,
    salt: Vec<u8>,
    hash: Vec<u8>,
}

impl PasswordHash {
    fn parse(value: &str) -> Option<Self> {
        let mut parts = value.trim().split('$');
        if parts.next()? != "pbkdf2-sha256" {
            return None;
        }
        let iterations: u32 = parts.next()?.parse().ok()?;
        let salt = URL_SAFE_NO_PAD.decode(parts.next()?).ok()?;
        let hash = URL_SAFE_NO_PAD.decode(parts.next()?).ok()?;
        if parts.next().is_some()
            || !(MIN_ITERATIONS..=MAX_ITERATIONS).contains(&iterations)
            || !(16..=64).contains(&salt.len())
            || hash.len() != 32
        {
            return None;
        }
        Some(Self {
            iterations,
            salt,
            hash,
        })
    }

    fn format(&self) -> String {
        format!(
            "pbkdf2-sha256${}${}${}",
            self.iterations,
            URL_SAFE_NO_PAD.encode(&self.salt),
            URL_SAFE_NO_PAD.encode(&self.hash)
        )
    }
}

async fn pbkdf2(password: &[u8], salt: &[u8], iterations: u32) -> ApiResult<Vec<u8>> {
    let global: WorkerGlobalScope = js_sys::global().unchecked_into();
    let subtle = global.crypto().map_err(|_| INTERNAL)?.subtle();
    let usages = js_sys::Array::new();
    usages.push(&JsValue::from_str("deriveBits"));
    let raw = js_sys::Uint8Array::from(password);
    let key: CryptoKey = JsFuture::from(
        subtle
            .import_key_with_str("raw", raw.as_ref(), "PBKDF2", false, usages.as_ref())
            .map_err(|_| INTERNAL)?,
    )
    .await
    .map_err(|_| INTERNAL)?
    .dyn_into()
    .map_err(|_| INTERNAL)?;
    let params = js_sys::Object::new();
    let set = |name: &str, value: &JsValue| {
        js_sys::Reflect::set(&params, &JsValue::from_str(name), value).map_err(|_| INTERNAL)
    };
    set("name", &JsValue::from_str("PBKDF2"))?;
    set("hash", &JsValue::from_str("SHA-256"))?;
    set("salt", js_sys::Uint8Array::from(salt).as_ref())?;
    set("iterations", &JsValue::from_f64(f64::from(iterations)))?;
    let bits = JsFuture::from(
        subtle
            .derive_bits_with_object(&params, &key, 256)
            .map_err(|_| INTERNAL)?,
    )
    .await
    .map_err(|_| INTERNAL)?;
    Ok(js_sys::Uint8Array::new(&bits).to_vec())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn encode(bytes: &[u8]) -> String {
        URL_SAFE_NO_PAD.encode(bytes)
    }

    #[test]
    fn parses_only_the_documented_hash_format() {
        let salt = encode(&[7; 16]);
        let hash = encode(&[9; 32]);
        let good = format!("pbkdf2-sha256$100000${salt}${hash}");
        let parsed = PasswordHash::parse(&good);
        assert_eq!(
            parsed,
            Some(PasswordHash {
                iterations: 100_000,
                salt: vec![7; 16],
                hash: vec![9; 32],
            })
        );
        assert_eq!(parsed.unwrap().format(), good);
        assert!(PasswordHash::parse(&format!("{good}\n")).is_some());
        for bad in [
            format!("pbkdf2-sha1$100000${salt}${hash}"),
            format!("pbkdf2-sha256$100001${salt}${hash}"),
            format!("pbkdf2-sha256$9999${salt}${hash}"),
            format!("pbkdf2-sha256$100000${}${hash}", encode(&[7; 8])),
            format!("pbkdf2-sha256$100000${salt}${}", encode(&[9; 16])),
            format!("pbkdf2-sha256$100000${salt}${hash}$extra"),
            format!("pbkdf2-sha256$100000${salt}"),
            "plain-password".to_owned(),
            String::new(),
        ] {
            assert_eq!(PasswordHash::parse(&bad), None, "{bad}");
        }
    }

    #[test]
    fn checks_new_passwords() {
        assert_eq!(check_new_password("twelve chars", "twelve chars"), Ok(()));
        assert_eq!(check_new_password("short", "short"), Err("length"));
        assert_eq!(
            check_new_password("twelve chars", "twelve charz"),
            Err("mismatch")
        );
        // Counted in characters, capped in bytes.
        assert_eq!(
            check_new_password(&"あ".repeat(12), &"あ".repeat(12)),
            Ok(())
        );
        let long = "x".repeat(MAX_PASSWORD + 1);
        assert_eq!(check_new_password(&long, &long), Err("length"));
    }

    #[test]
    fn short_setup_codes_count_as_unset() {
        assert_eq!(setup_code(None), None);
        assert_eq!(setup_code(Some("too short".into())), None);
        assert_eq!(setup_code(Some(" ".repeat(20))), None);
        let code = "a".repeat(MIN_SETUP_CODE);
        assert_eq!(setup_code(Some(format!("  {code}\n"))), Some(code.clone()));
        assert!(same_code(&format!("{code} "), &code));
        assert!(!same_code("a", &code));
    }
}
