//! Encrypts small values at rest with a key held as a Worker secret.
//!
//! Sealed text is `v1.<key id>.<base64url(nonce || AES-GCM ciphertext)>`.
//! The version and key id are bound into the authenticated data together
//! with a caller-chosen context, so a value sealed for one purpose (or one
//! owner) cannot be opened as another. New key ids can be added to
//! [`KEYS`] for rotation; values keep naming the key they were sealed with.
//! Fog and Drop body encryption (#116) is meant to reuse this module.
use super::{ApiError, ApiResult, URL_SAFE_NO_PAD};
use base64::Engine;
use worker::Env;
use worker::wasm_bindgen::{JsCast, JsValue};
use worker::wasm_bindgen_futures::JsFuture;
use worker::web_sys::{AesGcmParams, Crypto, CryptoKey, WorkerGlobalScope};

const VERSION: &str = "v1";
/// Key id written into new values, and the Worker secret that holds it.
const CURRENT: (&str, &str) = ("1", "FOGDROP_DATA_KEY");
/// Every key a stored value may name.
const KEYS: &[(&str, &str)] = &[CURRENT];
const NONCE: usize = 12;
const TAG: usize = 16;

const FAILED: ApiError = ApiError(500, "secret_box", "Encrypted data could not be used");

/// The configured data keys. Without `FOGDROP_DATA_KEY` nothing can be sealed.
pub(crate) struct SecretBox {
    keys: Vec<(&'static str, Vec<u8>)>,
}

impl SecretBox {
    pub(crate) fn read(env: &Env) -> Option<Self> {
        let keys: Vec<_> = KEYS
            .iter()
            .filter_map(|(id, name)| {
                let raw = env.secret(name).ok()?.to_string();
                decode_key(&raw).map(|key| (*id, key))
            })
            .collect();
        keys.iter()
            .any(|(id, _)| *id == CURRENT.0)
            .then_some(Self { keys })
    }

    fn key(&self, id: &str) -> Option<&[u8]> {
        self.keys
            .iter()
            .find(|(key_id, _)| *key_id == id)
            .map(|(_, key)| key.as_slice())
    }

    pub(crate) async fn seal(&self, context: &str, plain: &[u8]) -> ApiResult<String> {
        let (id, _) = CURRENT;
        let crypto = crypto()?;
        let key = aes_key(&crypto, self.key(id).ok_or(FAILED)?).await?;
        let mut nonce = [0u8; NONCE];
        crypto
            .get_random_values_with_u8_array(&mut nonce)
            .map_err(|_| FAILED)?;
        let options = params(&nonce, id, context);
        let promise = crypto
            .subtle()
            .encrypt_with_object_and_u8_array(options.as_ref(), &key, plain)
            .map_err(|_| FAILED)?;
        let blob = JsFuture::from(promise).await.map_err(|_| FAILED)?;
        let mut bytes = nonce.to_vec();
        bytes.extend(js_sys::Uint8Array::new(&blob).to_vec());
        Ok(format!("{VERSION}.{id}.{}", URL_SAFE_NO_PAD.encode(bytes)))
    }

    /// `None` when the value is malformed, names an unknown key, or was
    /// sealed for another context or with another key.
    pub(crate) async fn open(&self, context: &str, sealed: &str) -> ApiResult<Option<Vec<u8>>> {
        let Some((id, bytes)) = parse(sealed) else {
            return Ok(None);
        };
        let Some(raw) = self.key(id) else {
            return Ok(None);
        };
        let crypto = crypto()?;
        let key = aes_key(&crypto, raw).await?;
        let options = params(&bytes[..NONCE], id, context);
        let Ok(promise) = crypto.subtle().decrypt_with_object_and_u8_array(
            options.as_ref(),
            &key,
            &bytes[NONCE..],
        ) else {
            return Ok(None);
        };
        Ok(JsFuture::from(promise)
            .await
            .ok()
            .map(|data| js_sys::Uint8Array::new(&data).to_vec()))
    }
}

fn decode_key(raw: &str) -> Option<Vec<u8>> {
    URL_SAFE_NO_PAD
        .decode(raw.trim())
        .ok()
        .filter(|key| key.len() == 32)
}

/// Splits `v1.<id>.<payload>` without touching any key material.
fn parse(sealed: &str) -> Option<(&str, Vec<u8>)> {
    let mut parts = sealed.splitn(3, '.');
    let (version, id, payload) = (parts.next()?, parts.next()?, parts.next()?);
    if version != VERSION
        || id.is_empty()
        || id.len() > 8
        || !id.bytes().all(|b| b.is_ascii_alphanumeric())
        || payload.len() > 64 * 1024
    {
        return None;
    }
    let bytes = URL_SAFE_NO_PAD.decode(payload).ok()?;
    (bytes.len() >= NONCE + TAG).then_some((id, bytes))
}

fn additional_data(id: &str, context: &str) -> String {
    format!("fogdrop-secret-box\n{VERSION}\n{id}\n{context}")
}

fn params(nonce: &[u8], id: &str, context: &str) -> AesGcmParams {
    let options = AesGcmParams::new_with_u8_array("AES-GCM", &js_sys::Uint8Array::from(nonce));
    options.set_additional_data_u8_array(&js_sys::Uint8Array::from(
        additional_data(id, context).as_bytes(),
    ));
    options
}

fn crypto() -> ApiResult<Crypto> {
    let global: WorkerGlobalScope = js_sys::global().unchecked_into();
    global.crypto().map_err(|_| FAILED)
}

async fn aes_key(crypto: &Crypto, raw: &[u8]) -> ApiResult<CryptoKey> {
    let usages = js_sys::Array::new();
    usages.push(&JsValue::from_str("encrypt"));
    usages.push(&JsValue::from_str("decrypt"));
    let promise = crypto
        .subtle()
        .import_key_with_str(
            "raw",
            js_sys::Uint8Array::from(raw).as_ref(),
            "AES-GCM",
            false,
            usages.as_ref(),
        )
        .map_err(|_| FAILED)?;
    JsFuture::from(promise)
        .await
        .map_err(|_| FAILED)?
        .dyn_into()
        .map_err(|_| FAILED)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn format_names_version_and_key() {
        let payload = URL_SAFE_NO_PAD.encode([7u8; NONCE + TAG + 3]);
        let sealed = format!("v1.1.{payload}");
        let (id, bytes) = parse(&sealed).unwrap();
        assert_eq!((id, bytes.len()), ("1", NONCE + TAG + 3));
        for bad in [
            format!("v2.1.{payload}"),
            format!("v1..{payload}"),
            format!("v1.a-b.{payload}"),
            "v1.1.".to_owned(),
            format!("v1.1.{}", URL_SAFE_NO_PAD.encode([0u8; NONCE + TAG - 1])),
            "v1.1.not base64".to_owned(),
            payload.clone(),
        ] {
            assert!(parse(&bad).is_none(), "{bad}");
        }
    }

    #[test]
    fn key_must_be_32_bytes() {
        assert!(decode_key(&URL_SAFE_NO_PAD.encode([1u8; 32])).is_some());
        assert!(decode_key(&URL_SAFE_NO_PAD.encode([1u8; 16])).is_none());
        assert!(decode_key("not a key").is_none());
    }

    #[test]
    fn context_and_key_are_authenticated() {
        assert_ne!(additional_data("1", "a"), additional_data("1", "b"));
        assert_ne!(additional_data("1", "a"), additional_data("2", "a"));
    }
}
