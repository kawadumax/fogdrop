use base64::{Engine, engine::general_purpose::STANDARD};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use worker::{Bucket, Env, Response};

use crate::{ApiError, ApiResult, NOT_FOUND, TOO_LARGE, fingerprint};

pub const MAX_IMAGES: usize = 4;
const MAX_IMAGE_BYTES: usize = 4 * 1024 * 1024;
const MAX_TOTAL_BYTES: usize = 8 * 1024 * 1024;
pub const UPLOAD_JSON_LIMIT: usize = MAX_TOTAL_BYTES.div_ceil(3) * 4 + crate::JSON_LIMIT + 128;
const INVALID: ApiError = ApiError(
    422,
    "invalid_image",
    "Use JPEG or PNG images up to 4096 × 4096",
);
const LIMIT: ApiError = ApiError(
    413,
    "image_limit",
    "Use at most four images, 4 MiB each and 8 MiB total",
);
const UNAVAILABLE: ApiError = ApiError(503, "images_disabled", "Image storage is unavailable");

#[derive(Deserialize, Serialize)]
pub struct Image {
    pub id: String,
    pub mime: String,
}

pub fn bucket(env: &Env) -> ApiResult<Bucket> {
    env.bucket("IMAGES").map_err(|_| UNAVAILABLE)
}

pub fn parse(input: Vec<String>) -> ApiResult<Vec<(Image, Vec<u8>)>> {
    if input.is_empty() {
        return Err(INVALID);
    }
    if input.len() > MAX_IMAGES {
        return Err(LIMIT);
    }
    let mut total = 0;
    input
        .into_iter()
        .map(|data| {
            if data.len() > MAX_IMAGE_BYTES.div_ceil(3) * 4 {
                return Err(LIMIT);
            }
            let bytes = STANDARD.decode(data).map_err(|_| INVALID)?;
            total += bytes.len();
            if total > MAX_TOTAL_BYTES {
                return Err(LIMIT);
            }
            parse_bytes(bytes)
        })
        .collect()
}

/// One image uploaded as raw bytes: a JPEG or PNG of at most 4 MiB.
pub fn parse_bytes(bytes: Vec<u8>) -> ApiResult<(Image, Vec<u8>)> {
    if bytes.len() > MAX_IMAGE_BYTES {
        return Err(LIMIT);
    }
    let mime = if let Some(size) = png_size(&bytes) {
        dimensions(size)?;
        "image/png"
    } else if let Some(size) = jpeg_size(&bytes) {
        dimensions(size)?;
        "image/jpeg"
    } else {
        return Err(INVALID);
    };
    Ok((
        Image {
            id: format!("{:x}", Sha256::digest(&bytes)),
            mime: mime.to_owned(),
        },
        bytes,
    ))
}

fn dimensions((width, height): (u32, u32)) -> ApiResult<()> {
    if (1..=4096).contains(&width) && (1..=4096).contains(&height) {
        Ok(())
    } else {
        Err(INVALID)
    }
}

pub(crate) fn png_size(bytes: &[u8]) -> Option<(u32, u32)> {
    if bytes.get(..16)? != b"\x89PNG\r\n\x1a\n\0\0\0\x0dIHDR"
        || !bytes.ends_with(b"\0\0\0\0IEND\xae\x42\x60\x82")
    {
        return None;
    }
    Some((
        u32::from_be_bytes(bytes.get(16..20)?.try_into().ok()?),
        u32::from_be_bytes(bytes.get(20..24)?.try_into().ok()?),
    ))
}

pub(crate) fn jpeg_size(bytes: &[u8]) -> Option<(u32, u32)> {
    // Find the dimensions in a Start of Frame marker before compressed scan data.
    if !bytes.starts_with(&[0xff, 0xd8]) || !bytes.ends_with(&[0xff, 0xd9]) {
        return None;
    }
    let mut offset = 2;
    while bytes.get(offset) == Some(&0xff) {
        while bytes.get(offset) == Some(&0xff) {
            offset += 1;
        }
        let marker = *bytes.get(offset)?;
        if matches!(marker, 0xda | 0xd9 | 0x00) {
            return None;
        }
        offset += 1;
        let length = usize::from(u16::from_be_bytes(
            bytes.get(offset..offset + 2)?.try_into().ok()?,
        ));
        if length < 2 || length > bytes.len() - offset {
            return None;
        }
        if matches!(marker, 0xc0..=0xc3 | 0xc5..=0xc7 | 0xc9..=0xcb | 0xcd..=0xcf) {
            if length < 8 {
                return None;
            }
            let height = u16::from_be_bytes(bytes.get(offset + 3..offset + 5)?.try_into().ok()?);
            let width = u16::from_be_bytes(bytes.get(offset + 5..offset + 7)?.try_into().ok()?);
            return Some((width.into(), height.into()));
        }
        offset += length;
    }
    None
}

pub fn key(owner: &str, fog: &str, id: &str) -> String {
    format!("fog/{}/{fog}/{id}", fingerprint(owner))
}

pub async fn fetch(bucket: &Bucket, owner: &str, fog: &str, image: &Image) -> ApiResult<Response> {
    let object = bucket
        .get(key(owner, fog, &image.id))
        .execute()
        .await?
        .ok_or(NOT_FOUND)?;
    if object.size() > MAX_IMAGE_BYTES as u64 {
        return Err(TOO_LARGE);
    }
    let mut response = Response::from_bytes(object.body().ok_or(NOT_FOUND)?.bytes().await?)?;
    let headers = response.headers_mut();
    headers.set("Content-Type", &image.mime)?;
    headers.set("Cache-Control", "private, no-store")?;
    headers.set("X-Content-Type-Options", "nosniff")?;
    headers.set("Cross-Origin-Resource-Policy", "same-origin")?;
    headers.set("Content-Security-Policy", "default-src 'none'; sandbox")?;
    Ok(response)
}
