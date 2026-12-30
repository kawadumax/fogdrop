//! In-app updates for the Android app (#111).
//!
//! The app asks its own Worker where to look for a newer APK. The Worker's
//! `FOGDROP_APP_UPDATE_SOURCE` decides the answer:
//!
//! - `r2`: the newest build is described in the `IMAGES` bucket under
//!   `app-updates/android/`, and the APK is served from there to the signed-in
//!   app only (Dogfood, preview, hosted builds).
//! - `github:<owner>/<repo>`: the app checks that public repository's
//!   Releases itself, so a self-hosted Worker needs no upload.
//! - `off`: no update check.
//! - unset: the app uses the default it was built with.

use serde::{Deserialize, Serialize};
use serde_json::json;
use worker::{Env, Method, Request, Response};

use crate::{ApiError, ApiResult, NOT_FOUND, json_response, unsupported};

pub const PATH: &str = "/api/v1/app/update";
const APK_PREFIX: &str = "/api/v1/app/update/android/";
const MANIFEST_KEY: &str = "app-updates/android/latest.json";
const MANIFEST_LIMIT: u64 = 4_096;
const APK_LIMIT: u64 = 256 * 1024 * 1024;
const UNAVAILABLE: ApiError = ApiError(
    503,
    "update_unavailable",
    "The update storage is unavailable",
);
const MISCONFIGURED: ApiError = ApiError(
    500,
    "update_misconfigured",
    "The update source setting is invalid",
);

pub fn handles(path: &str) -> bool {
    path == PATH || path.starts_with(APK_PREFIX)
}

#[derive(Debug, PartialEq)]
enum Source {
    AppDefault,
    Off,
    R2,
    GitHub(String),
}

fn parse_source(value: Option<&str>) -> Option<Source> {
    match value.map(str::trim) {
        None | Some("") => Some(Source::AppDefault),
        Some("off") => Some(Source::Off),
        Some("r2") => Some(Source::R2),
        Some(other) => other
            .strip_prefix("github:")
            .filter(|repo| valid_repo(repo))
            .map(|repo| Source::GitHub(repo.to_owned())),
    }
}

fn valid_repo(repo: &str) -> bool {
    let mut parts = repo.split('/');
    let name = |part: Option<&str>| {
        part.is_some_and(|p| {
            !p.is_empty()
                && p.len() <= 100
                && p != "."
                && p != ".."
                && p.chars()
                    .all(|c| c.is_ascii_alphanumeric() || matches!(c, '-' | '_' | '.'))
        })
    };
    name(parts.next()) && name(parts.next()) && parts.next().is_none()
}

/// What the upload step writes to `app-updates/android/latest.json`.
#[derive(Debug, Deserialize, Serialize, PartialEq)]
#[serde(deny_unknown_fields)]
struct Manifest {
    package: String,
    version_code: u32,
    version_name: String,
    sha256: String,
    size: u64,
}

impl Manifest {
    fn valid(&self) -> bool {
        let package_ok = !self.package.is_empty()
            && self.package.len() <= 128
            && self
                .package
                .chars()
                .all(|c| c.is_ascii_alphanumeric() || matches!(c, '.' | '_'));
        package_ok
            && self.version_code > 0
            && !self.version_name.is_empty()
            && self.version_name.len() <= 64
            && !self.version_name.chars().any(char::is_control)
            && self.sha256.len() == 64
            && self
                .sha256
                .chars()
                .all(|c| c.is_ascii_digit() || ('a'..='f').contains(&c))
            && self.size > 0
            && self.size <= APK_LIMIT
    }

    fn apk_key(&self) -> String {
        apk_key(self.version_code)
    }
}

fn apk_key(version_code: u32) -> String {
    format!("app-updates/android/{version_code}.apk")
}

pub async fn route(env: &Env, path: &str, request: &Request) -> ApiResult<Response> {
    if !matches!(request.method(), Method::Get) {
        return unsupported("GET");
    }
    let setting = env
        .var("FOGDROP_APP_UPDATE_SOURCE")
        .ok()
        .map(|v| v.to_string());
    let source = parse_source(setting.as_deref()).ok_or(MISCONFIGURED)?;
    if path == PATH {
        return check(env, source).await;
    }
    // Only the r2 source serves files.
    if source != Source::R2 {
        return Err(NOT_FOUND);
    }
    let version = path
        .strip_prefix(APK_PREFIX)
        .and_then(|rest| rest.strip_suffix(".apk"))
        .filter(|code| !code.starts_with('0') && code.len() <= 10)
        .and_then(|code| code.parse::<u32>().ok())
        .ok_or(NOT_FOUND)?;
    download(env, version).await
}

async fn check(env: &Env, source: Source) -> ApiResult<Response> {
    let body = match source {
        Source::AppDefault => json!({ "source": "app_default" }),
        Source::Off => json!({ "source": "off" }),
        Source::GitHub(repo) => json!({ "source": "github", "repository": repo }),
        Source::R2 => match read_manifest(env).await? {
            None => json!({ "source": "worker", "latest": null }),
            Some(manifest) => json!({
                "source": "worker",
                "latest": {
                    "package": manifest.package,
                    "version_code": manifest.version_code,
                    "version_name": manifest.version_name,
                    "sha256": manifest.sha256,
                    "size": manifest.size,
                    "download_path": format!("{APK_PREFIX}{}.apk", manifest.version_code),
                },
            }),
        },
    };
    Ok(json_response(200, &body)?)
}

async fn read_manifest(env: &Env) -> ApiResult<Option<Manifest>> {
    let bucket = env.bucket("IMAGES").map_err(|_| UNAVAILABLE)?;
    let Some(object) = bucket.get(MANIFEST_KEY).execute().await? else {
        return Ok(None);
    };
    if object.size() > MANIFEST_LIMIT {
        return Err(UNAVAILABLE);
    }
    let bytes = object.body().ok_or(UNAVAILABLE)?.bytes().await?;
    let manifest: Manifest = serde_json::from_slice(&bytes).map_err(|_| UNAVAILABLE)?;
    if !manifest.valid() {
        return Err(UNAVAILABLE);
    }
    Ok(Some(manifest))
}

async fn download(env: &Env, version: u32) -> ApiResult<Response> {
    // Only the version named in the manifest is served, so an old or
    // half-uploaded APK under the prefix is never handed out.
    let manifest = read_manifest(env).await?.ok_or(NOT_FOUND)?;
    if manifest.version_code != version {
        return Err(NOT_FOUND);
    }
    let bucket = env.bucket("IMAGES").map_err(|_| UNAVAILABLE)?;
    let object = bucket
        .get(manifest.apk_key())
        .execute()
        .await?
        .ok_or(NOT_FOUND)?;
    if object.size() != manifest.size {
        return Err(UNAVAILABLE);
    }
    let stream = object.body().ok_or(NOT_FOUND)?.stream()?;
    let mut response = Response::from_stream(stream)?;
    let headers = response.headers_mut();
    headers.set("Content-Type", "application/vnd.android.package-archive")?;
    headers.set("Content-Length", &manifest.size.to_string())?;
    headers.set("Cache-Control", "private, no-store")?;
    headers.set("X-Content-Type-Options", "nosniff")?;
    headers.set("Content-Security-Policy", "default-src 'none'; sandbox")?;
    Ok(response)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn source_setting() {
        assert_eq!(parse_source(None), Some(Source::AppDefault));
        assert_eq!(parse_source(Some(" ")), Some(Source::AppDefault));
        assert_eq!(parse_source(Some("off")), Some(Source::Off));
        assert_eq!(parse_source(Some("r2")), Some(Source::R2));
        assert_eq!(
            parse_source(Some("github:kawadumax/fogdrop")),
            Some(Source::GitHub("kawadumax/fogdrop".into()))
        );
        for bad in [
            "github:",
            "github:owner",
            "github:owner/repo/extra",
            "github:../repo",
            "github:owner/re po",
            "https://example.com",
            "R2",
        ] {
            assert_eq!(parse_source(Some(bad)), None, "{bad}");
        }
    }

    fn manifest() -> Manifest {
        Manifest {
            package: "com.conelab.fogdrop.dogfood".into(),
            version_code: 2011,
            version_name: "2011".into(),
            sha256: "a".repeat(64),
            size: 40_000_000,
        }
    }

    #[test]
    fn manifest_checks() {
        assert!(manifest().valid());
        assert_eq!(manifest().apk_key(), "app-updates/android/2011.apk");
        let cases: [fn(&mut Manifest); 6] = [
            |m| m.package = "com/evil".into(),
            |m| m.version_code = 0,
            |m| m.sha256 = "A".repeat(64),
            |m| m.sha256 = "a".repeat(63),
            |m| m.size = 0,
            |m| m.version_name = "a\nb".into(),
        ];
        for case in cases {
            let mut m = manifest();
            case(&mut m);
            assert!(!m.valid());
        }
        let extra =
            r#"{"package":"p","version_code":1,"version_name":"1","sha256":"","size":1,"x":1}"#;
        assert!(serde_json::from_str::<Manifest>(extra).is_err());
    }
}
