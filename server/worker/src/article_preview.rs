use futures_util::StreamExt;
use lol_html::{AsciiCompatibleEncoding, HtmlRewriter, Settings, element, text};
use serde::Deserialize;
use serde_json::json;
use worker::{
    AbortSignal, Cache, Fetch, Headers, Method, Request, RequestInit, RequestRedirect, Response,
    Url, url::Host,
};

use super::{ApiResult, NOT_FOUND, json_response, read_bounded_json, unsupported};

pub(crate) const PATH: &str = "/api/v1/article-preview";
pub(crate) const THUMBNAIL_PATH: &str = "/api/v1/article-preview/thumbnail";
const URL_LIMIT: usize = 2048;
// Image addresses are stored inside every Fog that shows them.
const IMAGE_URL_LIMIT: usize = 1024;
const THUMBNAIL_LIMIT: usize = 2 * 1024 * 1024;
const HTML_LIMIT: usize = 256 * 1024;
const MAX_REDIRECTS: usize = 3;
const FETCH_TIMEOUT_MS: u32 = 3500;
const CACHE_SECONDS: u32 = 86_400;
const CACHE_VERSION: &str = "v3";

// Any public web page may be previewed, like a Mastodon link card. The
// authenticated Worker must still never become a way into private networks:
// every address (including each redirect hop and every image) must pass
// `public_url`. Cloudflare's fetch does not reach private addresses behind a
// public name either, so a name is enough to check here.
const BLOCKED_SUFFIXES: &[&str] = &[
    "localhost",
    "localdomain",
    "local",
    "internal",
    "intranet",
    "lan",
    "home",
    "corp",
    "private",
    "arpa",
    "onion",
    "invalid",
    "test",
];

// Query keys that only track the reader. Everything else stays, because many
// articles live at addresses like `?p=123`.
const TRACKING_KEYS: &[&str] = &[
    "fbclid", "gclid", "dclid", "gbraid", "wbraid", "msclkid", "yclid", "igshid", "mc_cid",
    "mc_eid", "mkt_tok", "_hsenc", "_hsmi", "ref_src", "ref_url",
];

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct Input {
    url: String,
}

/// True for an http(s) address on a public domain name at its default port.
fn public_url(url: &Url) -> bool {
    if !matches!(url.scheme(), "https" | "http")
        || url.port().is_some()
        || !url.username().is_empty()
        || url.password().is_some()
    {
        return false;
    }
    // IP literals (including the numeric forms the URL parser normalizes,
    // such as 0x7f.1 or 2130706433) are never fetched.
    let Some(Host::Domain(host)) = url.host() else {
        return false;
    };
    let host = host.strip_suffix('.').unwrap_or(host);
    let labels: Vec<_> = host.split('.').collect();
    if labels.len() < 2
        || labels.iter().any(|label| {
            label.is_empty()
                || label.len() > 63
                || !label
                    .bytes()
                    .all(|c| c.is_ascii_alphanumeric() || c == b'-')
        })
        || labels
            .last()
            .is_some_and(|tld| tld.bytes().all(|c| c.is_ascii_digit()))
    {
        return false;
    }
    !BLOCKED_SUFFIXES.iter().any(|suffix| {
        host == *suffix
            || host
                .strip_suffix(suffix)
                .is_some_and(|rest| rest.ends_with('.'))
    })
}

fn parse_public(input: &str) -> Option<Url> {
    if input.len() > URL_LIMIT || input.contains(['\\', '\r', '\n', '\t', ' ']) {
        return None;
    }
    let mut url = Url::parse(input).ok()?;
    url.set_fragment(None);
    public_url(&url).then_some(url)
}

fn is_tracking(segment: &str) -> bool {
    let key = segment
        .split('=')
        .next()
        .unwrap_or_default()
        .to_ascii_lowercase();
    key.starts_with("utm_") || TRACKING_KEYS.contains(&key.as_str())
}

/// The page address to fetch, without its fragment or tracking parameters.
/// This does not change the original attachment URL saved by the editor.
fn preview_url(input: &str) -> Option<Url> {
    let mut url = parse_public(input)?;
    if let Some(query) = url.query() {
        let kept = query
            .split('&')
            .filter(|segment| !segment.is_empty() && !is_tracking(segment))
            .collect::<Vec<_>>()
            .join("&");
        url.set_query((!kept.is_empty()).then_some(kept.as_str()));
    }
    Some(url)
}

/// An image address taken from a page, resolved against the page it came from.
fn thumbnail_url(page: &Url, value: &str) -> Option<Url> {
    let value = value.trim();
    if value.is_empty() || value.len() > IMAGE_URL_LIMIT || value.starts_with("data:") {
        return None;
    }
    let url = parse_public(page.join(value).ok()?.as_str())?;
    (url.as_str().len() <= IMAGE_URL_LIMIT).then_some(url)
}

fn redirect_target(from: &Url, location: &str) -> Option<Url> {
    if location.len() > URL_LIMIT {
        return None;
    }
    parse_public(from.join(location.trim()).ok()?.as_str())
}

/// The first value found for each field, by preference: Open Graph, then
/// Twitter cards, then plain HTML.
#[derive(Default)]
struct OpenGraph {
    title: Option<String>,
    description: Option<String>,
    thumbnail: Option<String>,
    site_name: Option<String>,
    published: Option<String>,
}

#[derive(Default)]
struct Candidates {
    og_title: Option<String>,
    twitter_title: Option<String>,
    html_title: String,
    og_description: Option<String>,
    twitter_description: Option<String>,
    html_description: Option<String>,
    og_image: Option<String>,
    twitter_image: Option<String>,
    site_name: Option<String>,
    published: Option<String>,
}

fn clean_text(value: &str, limit: usize) -> Option<String> {
    let decoded = html_escape::decode_html_entities(value);
    let clean = decoded.split_whitespace().collect::<Vec<_>>().join(" ");
    (!clean.is_empty()).then(|| clean.chars().take(limit).collect())
}

/// An ISO 8601 date or date-time, kept as written (e.g. 2026-12-27T09:00:00+09:00).
fn published_date(value: &str) -> Option<String> {
    let value = value.trim();
    let bytes = value.as_bytes();
    let date = bytes.len() >= 10
        && bytes[..4].iter().all(u8::is_ascii_digit)
        && bytes[4] == b'-'
        && bytes[5..7].iter().all(u8::is_ascii_digit)
        && bytes[7] == b'-'
        && bytes[8..10].iter().all(u8::is_ascii_digit);
    let rest_ok = bytes[10.min(bytes.len())..]
        .iter()
        .all(|c| c.is_ascii_alphanumeric() || b":+-.".contains(c));
    (date && rest_ok && value.len() <= 40).then(|| value.to_owned())
}

fn set_once(field: &mut Option<String>, value: Option<String>) {
    if field.is_none() {
        *field = value;
    }
}

fn open_graph(page: &Url, html: &[u8], encoding: AsciiCompatibleEncoding) -> Option<OpenGraph> {
    let found = std::cell::RefCell::new(Candidates::default());
    {
        let mut parser = HtmlRewriter::new(
            Settings {
                element_content_handlers: vec![
                    element!("head meta[content]", |el| {
                        let Some(content) = el.get_attribute("content") else {
                            return Ok(());
                        };
                        let key = el
                            .get_attribute("property")
                            .or_else(|| el.get_attribute("name"))
                            .or_else(|| el.get_attribute("itemprop"))
                            .unwrap_or_default()
                            .to_ascii_lowercase();
                        let mut found = found.borrow_mut();
                        let image = || {
                            thumbnail_url(page, &html_escape::decode_html_entities(&content))
                                .map(|v| v.to_string())
                        };
                        match key.as_str() {
                            "og:title" => set_once(&mut found.og_title, clean_text(&content, 180)),
                            "twitter:title" => {
                                set_once(&mut found.twitter_title, clean_text(&content, 180))
                            }
                            "og:description" => {
                                set_once(&mut found.og_description, clean_text(&content, 240))
                            }
                            "twitter:description" => {
                                set_once(&mut found.twitter_description, clean_text(&content, 240))
                            }
                            "description" => {
                                set_once(&mut found.html_description, clean_text(&content, 240))
                            }
                            "og:image" | "og:image:secure_url" | "og:image:url" => {
                                set_once(&mut found.og_image, image())
                            }
                            "twitter:image" | "twitter:image:src" => {
                                set_once(&mut found.twitter_image, image())
                            }
                            "og:site_name" => {
                                set_once(&mut found.site_name, clean_text(&content, 80))
                            }
                            "article:published_time"
                            | "og:article:published_time"
                            | "datepublished" => {
                                set_once(&mut found.published, published_date(&content))
                            }
                            _ => {}
                        }
                        Ok(())
                    }),
                    text!("head title", |chunk| {
                        let mut found = found.borrow_mut();
                        if found.html_title.len() < 1024 {
                            found.html_title.push_str(chunk.as_str());
                        }
                        Ok(())
                    }),
                ],
                encoding,
                ..Settings::new()
            },
            |_: &[u8]| (),
        );
        parser.write(html).ok()?;
        parser.end().ok()?;
    }
    let found = found.into_inner();
    Some(OpenGraph {
        title: found
            .og_title
            .or(found.twitter_title)
            .or_else(|| clean_text(&found.html_title, 180)),
        description: found
            .og_description
            .or(found.twitter_description)
            .or(found.html_description),
        thumbnail: found.og_image.or(found.twitter_image),
        site_name: found.site_name,
        published: found.published,
    })
}

/// The document's encoding, from the response header or a `<meta charset>`
/// near the start. Many Japanese pages still use Shift_JIS or EUC-JP.
fn html_encoding(content_type: &str, html: &[u8]) -> AsciiCompatibleEncoding {
    charset_label(content_type.as_bytes())
        .or_else(|| charset_label(&html[..html.len().min(4096)]))
        .and_then(|label| encoding_rs::Encoding::for_label(label.as_bytes()))
        .and_then(AsciiCompatibleEncoding::new)
        .unwrap_or_else(|| {
            AsciiCompatibleEncoding::new(encoding_rs::UTF_8).expect("UTF-8 is ASCII compatible")
        })
}

fn charset_label(text: &[u8]) -> Option<String> {
    let at = text
        .windows(8)
        .position(|w| w.eq_ignore_ascii_case(b"charset="))?;
    let value: String = text[at + 8..]
        .iter()
        .skip_while(|c| matches!(c, b'"' | b'\'' | b' '))
        .take_while(|c| c.is_ascii_alphanumeric() || matches!(c, b'-' | b'_' | b':' | b'.'))
        .map(|&c| c as char)
        .collect();
    (!value.is_empty()).then_some(value)
}

/// Where the document's head ends, so the body is never downloaded.
/// `from` is where the newest bytes start; a marker split across two chunks
/// is still found.
fn head_end(html: &[u8], from: usize) -> Option<usize> {
    let start = from.saturating_sub(5);
    html[start..]
        .windows(6)
        .position(|w| w.eq_ignore_ascii_case(b"</head") || w[..5].eq_ignore_ascii_case(b"<body"))
        .map(|at| start + at)
}

/// GET a public address with no cookies or credentials, following at most
/// `MAX_REDIRECTS` redirects by hand so that every hop is checked again.
/// Returns the final address with its response.
async fn fetch_public(url: Url, accept: &str) -> worker::Result<Option<(Url, Response)>> {
    let signal = AbortSignal::from(web_sys::AbortSignal::timeout_with_u32(FETCH_TIMEOUT_MS));
    let mut url = url;
    for _ in 0..=MAX_REDIRECTS {
        let headers = Headers::new();
        headers.set("Accept", accept)?;
        let mut init = RequestInit::new();
        init.with_method(Method::Get)
            .with_headers(headers)
            .with_redirect(RequestRedirect::Manual);
        let request = Request::new_with_init(url.as_str(), &init)?;
        let response = Fetch::Request(request).send_with_signal(&signal).await?;
        if !matches!(response.status_code(), 301 | 302 | 303 | 307 | 308) {
            return Ok(Some((url, response)));
        }
        let Some(next) = response
            .headers()
            .get("Location")?
            .and_then(|location| redirect_target(&url, &location))
        else {
            return Ok(None);
        };
        url = next;
    }
    Ok(None)
}

async fn fetch_metadata(url: Url) -> worker::Result<Option<OpenGraph>> {
    let Some((page, mut response)) = fetch_public(url, "text/html").await? else {
        return Ok(None);
    };
    let content_type = response.headers().get("Content-Type")?.unwrap_or_default();
    if response.status_code() != 200
        || !content_type.split(';').next().is_some_and(|kind| {
            kind.trim().eq_ignore_ascii_case("text/html")
                || kind.trim().eq_ignore_ascii_case("application/xhtml+xml")
        })
    {
        return Ok(None);
    }
    let mut body = response.stream()?;
    let mut html = Vec::new();
    while let Some(chunk) = body.next().await {
        let chunk = chunk?;
        let before = html.len();
        let available = HTML_LIMIT - before;
        html.extend_from_slice(&chunk[..available.min(chunk.len())]);
        if let Some(end) = head_end(&html, before) {
            html.truncate(end);
            break;
        }
        if html.len() == HTML_LIMIT {
            break;
        }
    }
    let encoding = html_encoding(&content_type, &html);
    Ok(open_graph(&page, &html, encoding))
}

/// A cache key on this Worker's own origin. The cached values come only from
/// public pages, so sharing them between requests reveals nothing private.
fn cache_key(request: &Request, kind: &str, url: &Url) -> worker::Result<String> {
    let mut key = request.url()?;
    key.set_path(&format!("/__article-preview-cache/{CACHE_VERSION}/{kind}"));
    key.set_query(None);
    key.query_pairs_mut().append_pair("url", url.as_str());
    Ok(key.to_string())
}

async fn cache_put(key: &str, response: &mut Response) -> worker::Result<()> {
    let mut stored = response.cloned()?;
    stored
        .headers_mut()
        .set("Cache-Control", &format!("public, max-age={CACHE_SECONDS}"))?;
    Cache::default().put(key, stored).await
}

async fn cache_get(key: &str, private: &str) -> Option<Response> {
    let mut response = Cache::default().get(key, false).await.ok()??;
    response.headers_mut().set("Cache-Control", private).ok()?;
    Some(response)
}

pub(crate) async fn route(request: &mut Request) -> ApiResult<Response> {
    if request.method() != Method::Post {
        return unsupported("POST");
    }
    let input: Input = read_bounded_json(request, 4096).await?;
    let Some(url) = preview_url(&input.url) else {
        return Ok(json_response(200, &json!({}))?);
    };
    let key = cache_key(request, "page", &url)?;
    if let Some(cached) = cache_get(&key, "private, no-store").await {
        return Ok(cached);
    }
    let Some(metadata) = fetch_metadata(url).await.ok().flatten() else {
        return Ok(json_response(200, &json!({}))?);
    };
    let mut response = json_response(
        200,
        &json!({
            "title": metadata.title,
            "description": metadata.description,
            "thumbnail": metadata.thumbnail,
            "site_name": metadata.site_name,
            "published": metadata.published,
        }),
    )?;
    // A failed cache write only means the next preview asks the site again.
    let _ = cache_put(&key, &mut response).await;
    Ok(response)
}

fn has_image_signature(mime: &str, body: &[u8]) -> bool {
    match mime {
        "image/png" => body.starts_with(b"\x89PNG\r\n\x1a\n"),
        "image/jpeg" => body.starts_with(b"\xff\xd8\xff"),
        "image/webp" => body.starts_with(b"RIFF") && body.get(8..12) == Some(b"WEBP"),
        "image/gif" => body.starts_with(b"GIF87a") || body.starts_with(b"GIF89a"),
        _ => false,
    }
}

fn image_mime(content_type: &str) -> Option<&'static str> {
    let kind = content_type.split(';').next()?.trim().to_ascii_lowercase();
    ["image/jpeg", "image/png", "image/webp", "image/gif"]
        .into_iter()
        .find(|mime| *mime == kind)
}

async fn fetch_thumbnail(url: Url) -> Option<(&'static str, Vec<u8>)> {
    let (_, mut upstream) = fetch_public(url, "image/jpeg, image/png, image/webp, image/gif")
        .await
        .ok()??;
    if upstream.status_code() != 200 {
        return None;
    }
    let mime = image_mime(&upstream.headers().get("Content-Type").ok()??)?;
    let mut stream = upstream.stream().ok()?;
    let mut bytes = Vec::new();
    while let Some(chunk) = stream.next().await {
        let chunk = chunk.ok()?;
        if chunk.len() > THUMBNAIL_LIMIT.saturating_sub(bytes.len()) {
            return None;
        }
        bytes.extend_from_slice(&chunk);
    }
    has_image_signature(mime, &bytes).then_some((mime, bytes))
}

pub(crate) async fn thumbnail(request: &Request) -> ApiResult<Response> {
    const PRIVATE: &str = "private, max-age=86400";
    if request.method() != Method::Get {
        return unsupported("GET");
    }
    let request_url = request.url()?;
    let mut values = request_url.query_pairs();
    let Some((key, raw)) = values.next() else {
        return Err(NOT_FOUND);
    };
    if key != "url" || values.next().is_some() {
        return Err(NOT_FOUND);
    }
    let url = parse_public(&raw).ok_or(NOT_FOUND)?;
    let cache = cache_key(request, "image", &url)?;
    if let Some(cached) = cache_get(&cache, PRIVATE).await {
        return Ok(cached);
    }
    let (mime, bytes) = fetch_thumbnail(url).await.ok_or(NOT_FOUND)?;
    let mut response = Response::from_bytes(bytes)?;
    let headers = response.headers_mut();
    headers.set("Content-Type", mime)?;
    headers.set("X-Content-Type-Options", "nosniff")?;
    headers.set("Cross-Origin-Resource-Policy", "same-origin")?;
    headers.set("Content-Security-Policy", "default-src 'none'; sandbox")?;
    headers.set("Cache-Control", PRIVATE)?;
    let _ = cache_put(&cache, &mut response).await;
    Ok(response)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn utf8() -> AsciiCompatibleEncoding {
        AsciiCompatibleEncoding::new(encoding_rs::UTF_8).unwrap()
    }

    #[test]
    fn previews_any_public_page_without_tracking_parameters() {
        assert_eq!(
            preview_url("https://www.asahi.com/articles/a?utm_source=x&p=7&fbclid=y#id")
                .unwrap()
                .as_str(),
            "https://www.asahi.com/articles/a?p=7"
        );
        assert_eq!(
            preview_url("http://shalica.main.jp/note/archives/7720?utm_medium=social")
                .unwrap()
                .as_str(),
            "http://shalica.main.jp/note/archives/7720"
        );
        assert!(preview_url("https://例え.jp/記事").is_some());
        // The parser drops a scheme's own default port.
        assert!(preview_url("https://news.example:443/default-port").is_some());
    }

    #[test]
    fn refuses_addresses_outside_the_public_web() {
        for refused in [
            "ftp://example.com/a",
            "file:///etc/passwd",
            "javascript:alert(1)",
            "data:text/html,hi",
            "https://example.com:8443/a",
            "http://example.com:8080/a",
            "https://user@example.com/a",
            "https://user:pass@example.com/a",
            "http://127.0.0.1/a",
            "http://2130706433/a",
            "http://0x7f.1/a",
            "http://10.0.0.1/a",
            "http://169.254.169.254/latest/meta-data",
            "http://[::1]/a",
            "http://[fd00::1]/a",
            "http://localhost/a",
            "http://localhost./a",
            "http://api.localhost/a",
            "http://printer.local/a",
            "http://metadata.google.internal/a",
            "http://router.home.arpa/a",
            "http://1.0.0.127.in-addr.arpa/a",
            "http://nas/a",
            "http://nas.lan/a",
            "http://example.123/a",
            "http://bad_host.example.com/a",
            "https://example.com/a b",
        ] {
            assert!(preview_url(refused).is_none(), "{refused}");
        }
    }

    #[test]
    fn checks_every_redirect_hop_again() {
        let from = Url::parse("https://news.example/a").unwrap();
        assert_eq!(
            redirect_target(&from, "/b?x=1#frag").unwrap().as_str(),
            "https://news.example/b?x=1"
        );
        assert_eq!(
            redirect_target(&from, "https://other.example/c")
                .unwrap()
                .as_str(),
            "https://other.example/c"
        );
        for refused in [
            "http://127.0.0.1/",
            "http://localhost/admin",
            "http://169.254.169.254/latest/meta-data",
            "https://news.example:8443/",
            "file:///etc/passwd",
            "//intranet/a",
        ] {
            assert!(redirect_target(&from, refused).is_none(), "{refused}");
        }
    }

    #[test]
    fn takes_public_images_relative_to_the_page() {
        let page = Url::parse("https://news.example/a/b.html").unwrap();
        assert_eq!(
            thumbnail_url(&page, "/img/x.jpg?w=1200").unwrap().as_str(),
            "https://news.example/img/x.jpg?w=1200"
        );
        assert_eq!(
            thumbnail_url(&page, "https://cdn.example/y.png")
                .unwrap()
                .as_str(),
            "https://cdn.example/y.png"
        );
        for refused in [
            "http://127.0.0.1/x.jpg",
            "data:image/png;base64,AAAA",
            "http://printer.local/x.jpg",
            "",
        ] {
            assert!(thumbnail_url(&page, refused).is_none(), "{refused}");
        }
        assert!(has_image_signature("image/jpeg", b"\xff\xd8\xffdata"));
        assert!(has_image_signature("image/gif", b"GIF89a...."));
        assert!(!has_image_signature("image/jpeg", b"<html>"));
        assert!(!has_image_signature("image/svg+xml", b"<svg>"));
        assert_eq!(image_mime("Image/PNG; charset=x"), Some("image/png"));
        assert_eq!(image_mime("image/svg+xml"), None);
    }

    #[test]
    fn reads_only_the_head() {
        assert_eq!(
            head_end(b"<head><title>a</title></HEAD><body>", 0),
            Some(22)
        );
        assert_eq!(head_end(b"<html><BODY>", 0), Some(6));
        assert_eq!(head_end(b"<head></he", 0), None);
        // The marker began in the previous chunk.
        assert_eq!(head_end(b"<head></head>", 8), Some(6));
    }

    #[test]
    fn reads_only_open_graph_text_from_the_html_head() {
        let page = Url::parse("https://news.example/a").unwrap();
        let html = "<head><meta content='日本語 &amp; &quot;文字&quot;' property=og:title>\
                    <meta property=og:title content='second'>\
                    <meta property=og:description content='Short &amp; useful.'>\
                    <meta property='og:image' content='/img/headline.jpg'></head>\
                    <body><meta property=og:description content='ignore'>actual article</body>";
        let metadata = open_graph(&page, html.as_bytes(), utf8()).unwrap();
        assert_eq!(metadata.title.as_deref(), Some("日本語 & \"文字\""));
        assert_eq!(metadata.description.as_deref(), Some("Short & useful."));
        assert_eq!(
            metadata.thumbnail.as_deref(),
            Some("https://news.example/img/headline.jpg")
        );
    }

    #[test]
    fn reads_site_name_date_and_falls_back_to_twitter_and_html() {
        let page = Url::parse("https://shalica.main.jp/note/archives/7720").unwrap();
        let html = "<head><title> SHAlica研究ノート &amp; 記事 </title>\
                    <meta name=description content='plain description'>\
                    <meta name='twitter:title' content='Twitter title'>\
                    <meta name='twitter:image' content='https://cdn.example/t.jpg'>\
                    <meta property=og:site_name content='SHAlica研究ノート'>\
                    <meta property=article:published_time content='2026-12-27T09:00:00+09:00'>\
                    </head>";
        let metadata = open_graph(&page, html.as_bytes(), utf8()).unwrap();
        assert_eq!(metadata.title.as_deref(), Some("Twitter title"));
        assert_eq!(metadata.description.as_deref(), Some("plain description"));
        assert_eq!(
            metadata.thumbnail.as_deref(),
            Some("https://cdn.example/t.jpg")
        );
        assert_eq!(metadata.site_name.as_deref(), Some("SHAlica研究ノート"));
        assert_eq!(
            metadata.published.as_deref(),
            Some("2026-12-27T09:00:00+09:00")
        );

        let only_html = "<head><title>Only &amp; the title</title></head>";
        let metadata = open_graph(&page, only_html.as_bytes(), utf8()).unwrap();
        assert_eq!(metadata.title.as_deref(), Some("Only & the title"));
        assert!(metadata.description.is_none() && metadata.site_name.is_none());

        // Open Graph wins over the fallbacks wherever both are present.
        let both = "<head><title>HTML</title><meta name=twitter:title content=TW>\
                    <meta property=og:title content=OG>\
                    <meta property=og:image content=/og.png>\
                    <meta name=twitter:image content=/tw.png></head>";
        let metadata = open_graph(&page, both.as_bytes(), utf8()).unwrap();
        assert_eq!(metadata.title.as_deref(), Some("OG"));
        assert_eq!(
            metadata.thumbnail.as_deref(),
            Some("https://shalica.main.jp/og.png")
        );
    }

    #[test]
    fn keeps_only_well_formed_dates() {
        assert_eq!(published_date("2026-12-27").as_deref(), Some("2026-12-27"));
        assert_eq!(
            published_date(" 2026-12-27T00:00:00Z ").as_deref(),
            Some("2026-12-27T00:00:00Z")
        );
        for refused in [
            "yesterday",
            "27/12/2026",
            "2026-12-27<script>",
            "2026-1-2",
            "",
        ] {
            assert!(published_date(refused).is_none(), "{refused}");
        }
    }

    #[test]
    fn decodes_pages_in_their_declared_encoding() {
        let page = Url::parse("https://news.example/a").unwrap();
        let (bytes, _, _) = encoding_rs::SHIFT_JIS.encode(
            "<head><meta charset=\"Shift_JIS\"><meta property=og:title content=\"見出し\"></head>",
        );
        let encoding = html_encoding("text/html", &bytes);
        let metadata = open_graph(&page, &bytes, encoding).unwrap();
        assert_eq!(metadata.title.as_deref(), Some("見出し"));
        let (bytes, _, _) = encoding_rs::EUC_JP.encode("<meta property=og:title content=\"記事\">");
        let html = [b"<head>".as_slice(), &bytes, b"</head>"].concat();
        let encoding = html_encoding("text/html; charset=EUC-JP", &html);
        assert_eq!(
            open_graph(&page, &html, encoding).unwrap().title.as_deref(),
            Some("記事")
        );
    }
}
