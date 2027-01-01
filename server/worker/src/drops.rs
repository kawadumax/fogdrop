use super::{
    ApiError, ApiResult, BAD_ID, BODY_LIMIT, Cursor, MAX_REVISION, TOO_LARGE, fingerprint,
    json_response, no_content, page_parameters, parse_revision, read_json, time, unsupported,
    valid_id,
};
use crate::drop_names::{SYSTEM_NAMES, is_reserved, name_key};
use serde::{Deserialize, Serialize};
use worker::wasm_bindgen::{JsCast, JsValue};
use worker::*;

const COLLECTION: &str = "/api/v1/drops";
const ITEM: &str = "/api/v1/drops/";
const MAX_CREATED_AT_MS: u64 = 253_402_300_799_999;
const NOT_FOUND: ApiError = ApiError(404, "not_found", "Drop not found");
const CONFLICT: ApiError = ApiError(
    412,
    "revision_conflict",
    "The Drop changed; fetch it before retrying",
);
const DUPLICATE_TITLE: ApiError = ApiError(
    409,
    "duplicate_drop_title",
    "A live Drop with this title already exists",
);
const RESERVED_NAME: ApiError = ApiError(
    422,
    "reserved_drop_name",
    "Drop names starting with fogdrop- are kept for Fogdrop",
);
// Match the editor's edge-whitespace trimming without folding case or width.
const TITLE_WS: &str = "char(9,10,11,12,13,32,133,160,5760,8192,8193,8194,8195,8196,8197,8198,8199,8200,8201,8202,8232,8233,8239,8287,12288,65279)";
const COLUMNS: &str = "id, title, body, tags_json, aliases_json, is_bookmarked, created_at_ms, updated_at_ms, revision, (SELECT local_date FROM daily_notes WHERE owner_id = drops.owner_id AND drop_id = drops.id) AS daily_date";

#[derive(Deserialize, PartialEq, Serialize)]
#[serde(deny_unknown_fields)]
struct DropContent {
    title: Option<String>,
    body: String,
    tags: Vec<String>,
    /// Other names of the Drop (#181). Left out of an edit, the stored ones
    /// stay, so an app that does not know aliases never clears them.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    aliases: Option<Vec<String>>,
    #[serde(default)]
    is_bookmarked: bool,
}

const MAX_ALIASES: usize = 16;

impl DropContent {
    fn validate(&self) -> ApiResult<()> {
        if self.body.len() > BODY_LIMIT {
            return Err(TOO_LARGE);
        }
        if self.body.contains('\0') {
            return Err(ApiError(
                422,
                "invalid_body",
                "Drop text cannot contain NUL",
            ));
        }
        if self.title.as_ref().is_some_and(|title| {
            title.len() > 512 || title.trim().is_empty() || title.contains('\0')
        }) {
            return Err(ApiError(
                422,
                "invalid_title",
                "Use a non-blank Drop title of up to 512 UTF-8 bytes",
            ));
        }
        if self.tags.len() > 64
            || self
                .tags
                .iter()
                .any(|tag| tag.len() > 128 || tag.trim().is_empty() || tag.contains('\0'))
        {
            return Err(ApiError(422, "invalid_tags", "Use at most 64 valid tags"));
        }
        if let Some(aliases) = &self.aliases {
            let mut keys: Vec<String> = self.title.iter().map(|t| name_key(t)).collect();
            let invalid = aliases.len() > MAX_ALIASES
                || aliases.iter().any(|alias| {
                    let key = name_key(alias);
                    let bad = alias.len() > 512
                        || alias.contains('\0')
                        || key.is_empty()
                        || keys.contains(&key);
                    keys.push(key);
                    bad
                });
            if invalid {
                return Err(ApiError(
                    422,
                    "invalid_aliases",
                    "Use at most 16 aliases, each a non-blank name the Drop does not already have",
                ));
            }
        }
        Ok(())
    }
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct CreateDrop {
    id: String,
    content: DropContent,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct OpenDailyNote {
    local_date: String,
}

pub(crate) fn valid_local_date(date: &str) -> bool {
    let bytes = date.as_bytes();
    if bytes.len() != 10
        || bytes[4] != b'-'
        || bytes[7] != b'-'
        || !bytes
            .iter()
            .enumerate()
            .all(|(i, b)| i == 4 || i == 7 || b.is_ascii_digit())
    {
        return false;
    }
    let number = |s: &str| s.parse::<u32>().unwrap_or_default();
    let year = number(&date[..4]);
    let month = number(&date[5..7]);
    let day = number(&date[8..]);
    let days = match month {
        1 | 3 | 5 | 7 | 8 | 10 | 12 => 31,
        4 | 6 | 9 | 11 => 30,
        2 if year.is_multiple_of(4) && (!year.is_multiple_of(100) || year.is_multiple_of(400)) => {
            29
        }
        2 => 28,
        _ => 0,
    };
    year > 0 && day > 0 && day <= days
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct EditDrop {
    content: DropContent,
    created_at_ms: Option<u64>,
}

#[derive(Deserialize)]
struct DropRow {
    daily_date: Option<String>,
    id: String,
    title: Option<String>,
    body: String,
    tags_json: String,
    aliases_json: String,
    is_bookmarked: u8,
    created_at_ms: u64,
    updated_at_ms: u64,
    revision: u64,
}

#[derive(Deserialize)]
struct StoredDrop {
    #[serde(flatten)]
    row: DropRow,
    create_hash: String,
    deleted_at_ms: Option<u64>,
}

#[derive(Serialize)]
struct DropView {
    #[serde(skip_serializing_if = "Option::is_none")]
    daily_date: Option<String>,
    id: String,
    #[serde(flatten)]
    content: DropContent,
    /// The title in the form names are compared in (#181). Derived on each
    /// response, not stored.
    #[serde(skip_serializing_if = "Option::is_none")]
    name_key: Option<String>,
    /// The aliases in the same form, in the same order.
    #[serde(skip_serializing_if = "Vec::is_empty")]
    alias_keys: Vec<String>,
    created_at_ms: u64,
    updated_at_ms: u64,
    revision: u64,
}

fn internal() -> ApiError {
    ApiError(500, "internal_error", "The request could not be completed")
}

impl DropRow {
    fn view(self) -> ApiResult<DropView> {
        let aliases: Vec<String> =
            serde_json::from_str(&self.aliases_json).map_err(|_| internal())?;
        Ok(DropView {
            daily_date: self.daily_date,
            id: self.id,
            name_key: self.title.as_deref().map(name_key),
            alias_keys: aliases.iter().map(|alias| name_key(alias)).collect(),
            content: DropContent {
                title: self.title,
                body: self.body,
                tags: serde_json::from_str(&self.tags_json).map_err(|_| internal())?,
                aliases: (!aliases.is_empty()).then_some(aliases),
                is_bookmarked: self.is_bookmarked == 1,
            },
            created_at_ms: self.created_at_ms,
            updated_at_ms: self.updated_at_ms,
            revision: self.revision,
        })
    }
}

fn response(row: DropRow, status: u16) -> ApiResult<Response> {
    let drop = row.view()?;
    let response = json_response(status, &drop)?;
    response
        .headers()
        .set("ETag", &format!("\"{}\"", drop.revision))?;
    Ok(response)
}

async fn stored(db: &D1Database, owner: &str, id: &str) -> ApiResult<Option<StoredDrop>> {
    Ok(db
        .prepare(format!(
            "SELECT {COLUMNS}, create_hash, deleted_at_ms FROM drops WHERE owner_id = ?1 AND id = ?2"
        ))
        .bind(&[owner.into(), id.into()])?
        .first(None)
        .await?)
}

#[derive(Deserialize)]
struct NamedDrop {
    id: String,
    title: Option<String>,
    aliases_json: String,
}

impl NamedDrop {
    fn keys(&self) -> Vec<String> {
        let aliases: Vec<String> = serde_json::from_str(&self.aliases_json).unwrap_or_default();
        self.title
            .iter()
            .chain(aliases.iter())
            .map(|name| name_key(name))
            .collect()
    }
}

/// Whether another live Drop already has one of [names] as its title or an
/// alias, by the shared rule (#181): case and a leading `#` do not make a
/// different name. A name the Drop already has is never refused, so a pair
/// stored before this rule can still be edited. The insert and update still
/// refuse an exact title match on their own, atomically.
///
/// A name new to the Drop is also refused when it is reserved for Fogdrop
/// itself (see [is_reserved]).
async fn check_names(db: &D1Database, owner: &str, id: &str, names: &[&str]) -> ApiResult<()> {
    if names.is_empty() {
        return Ok(());
    }
    let rows = db
        .prepare(
            "SELECT id, title, aliases_json FROM drops
             WHERE owner_id = ?1 AND deleted_at_ms IS NULL",
        )
        .bind(&[owner.into()])?
        .all()
        .await?
        .results::<NamedDrop>()?;
    let own = rows
        .iter()
        .find(|row| row.id == id)
        .map(NamedDrop::keys)
        .unwrap_or_default();
    let others: Vec<String> = rows
        .iter()
        .filter(|row| row.id != id)
        .flat_map(NamedDrop::keys)
        .collect();
    let new_keys: Vec<String> = names
        .iter()
        .map(|name| name_key(name))
        .filter(|key| !own.contains(key))
        .collect();
    if new_keys.iter().any(|key| others.contains(key)) {
        return Err(DUPLICATE_TITLE);
    }
    if new_keys.iter().any(|key| is_reserved(key)) {
        return Err(RESERVED_NAME);
    }
    Ok(())
}

/// The names of every live Drop, as name keys by Drop ID.
pub(crate) async fn live_names(
    db: &D1Database,
    owner: &str,
) -> ApiResult<Vec<(String, Vec<String>)>> {
    Ok(db
        .prepare(
            "SELECT id, title, aliases_json FROM drops
             WHERE owner_id = ?1 AND deleted_at_ms IS NULL",
        )
        .bind(&[owner.into()])?
        .all()
        .await?
        .results::<NamedDrop>()?
        .into_iter()
        .map(|row| {
            let keys = row.keys();
            (row.id, keys)
        })
        .collect())
}

/// A Drop from a backup, checked like a write from the app and ready to store.
pub(crate) struct ImportRow {
    pub title: String,
    pub body: String,
    pub tags_json: String,
    pub aliases_json: String,
    pub is_bookmarked: bool,
    pub create_hash: String,
    /// The Drop's names as name keys: its title, then its aliases.
    pub keys: Vec<String>,
}

/// Checks a Drop from a backup import by the same rules as the app's
/// writes. A reserved name is allowed only as one of the Drops Fogdrop
/// makes itself ([SYSTEM_NAMES]), which the import creates.
pub(crate) fn import_row(
    title: &str,
    body: &str,
    tags: &[String],
    aliases: &[String],
    is_bookmarked: bool,
) -> ApiResult<ImportRow> {
    let content = DropContent {
        title: Some(title.to_owned()),
        body: body.to_owned(),
        tags: tags.to_vec(),
        aliases: (!aliases.is_empty()).then(|| aliases.to_vec()),
        is_bookmarked,
    };
    content.validate()?;
    let keys: Vec<String> = written_names(&content)
        .iter()
        .map(|name| name_key(name))
        .collect();
    let system = |key: &String| SYSTEM_NAMES.iter().any(|name| name_key(name) == *key);
    if keys
        .iter()
        .enumerate()
        .any(|(index, key)| is_reserved(key) && !(index == 0 && aliases.is_empty() && system(key)))
    {
        return Err(RESERVED_NAME);
    }
    Ok(ImportRow {
        title: content.title.clone().unwrap_or_default(),
        body: content.body.clone(),
        tags_json: serde_json::to_string(&content.tags).map_err(|_| internal())?,
        aliases_json: aliases_json(&content)?.unwrap_or_else(|| "[]".to_owned()),
        is_bookmarked,
        create_hash: fingerprint(&serde_json::to_string(&content).map_err(|_| internal())?),
        keys,
    })
}

/// The names a write gives the Drop: its title and the aliases it sends.
fn written_names(content: &DropContent) -> Vec<&str> {
    content
        .title
        .as_deref()
        .into_iter()
        .chain(content.aliases.iter().flatten().map(String::as_str))
        .collect()
}

fn aliases_json(content: &DropContent) -> ApiResult<Option<String>> {
    content
        .aliases
        .as_ref()
        .map(|aliases| {
            let trimmed: Vec<&str> = aliases.iter().map(|alias| alias.trim()).collect();
            serde_json::to_string(&trimmed).map_err(|_| internal())
        })
        .transpose()
}

async fn create(db: &D1Database, owner: &str, req: &mut Request) -> ApiResult<Response> {
    let data: CreateDrop = read_json(req).await?;
    if !valid_id(&data.id) {
        return Err(BAD_ID);
    }
    data.content.validate()?;
    if data.content.title.is_none() {
        return Err(ApiError(422, "invalid_title", "A new Drop needs a title"));
    }
    check_names(db, owner, &data.id, &written_names(&data.content)).await?;
    let aliases = aliases_json(&data.content)?.unwrap_or_else(|| "[]".to_owned());
    let digest = fingerprint(&serde_json::to_string(&data.content).map_err(|_| internal())?);
    let tags = serde_json::to_string(&data.content.tags).map_err(|_| internal())?;
    let row = db
        .prepare(format!(
            "INSERT INTO drops
             (owner_id, id, title, body, tags_json, is_bookmarked, create_hash,
              created_at_ms, updated_at_ms, revision, aliases_json)
             SELECT ?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?8, 1, ?9
             WHERE NOT EXISTS (
                 SELECT 1 FROM drops d WHERE d.owner_id = ?1 AND d.deleted_at_ms IS NULL
                   AND trim(d.title, {TITLE_WS}) = trim(?3, {TITLE_WS})
             )
             ON CONFLICT(owner_id, id) DO NOTHING RETURNING {COLUMNS}"
        ))
        .bind(&[
            owner.into(),
            data.id.as_str().into(),
            data.content.title.as_deref().unwrap_or("").into(),
            data.content.body.as_str().into(),
            tags.into(),
            (if data.content.is_bookmarked { 1.0 } else { 0.0 }).into(),
            digest.as_str().into(),
            time().into(),
            aliases.into(),
        ])?
        .first::<DropRow>(None)
        .await?;
    if let Some(row) = row {
        return response(row, 201);
    }
    let existing = stored(db, owner, &data.id).await?.ok_or(DUPLICATE_TITLE)?;
    if existing.create_hash != digest {
        return Err(ApiError(
            409,
            "id_in_use",
            "This Drop ID belongs to a different create request",
        ));
    }
    if existing.deleted_at_ms.is_some() {
        return Err(ApiError(410, "drop_deleted", "This Drop has been deleted"));
    }
    response(existing.row, 200)
}

// Treat the calendar date as immutable metadata separate from a Drop's title
// and creation timestamp. D1 runs the batch as a single transaction: another
// device cannot create a second live Drop for the same date. A deliberate
// deletion permits a new blank note, not resurrection of the deleted one.
async fn open_daily(db: &D1Database, owner: &str, req: &mut Request) -> ApiResult<Response> {
    let data: OpenDailyNote = read_json(req).await?;
    if !valid_local_date(&data.local_date) {
        return Err(ApiError(
            422,
            "invalid_date",
            "Use a valid YYYY-MM-DD local date",
        ));
    }

    let global: web_sys::WorkerGlobalScope = js_sys::global().unchecked_into();
    let id = global.crypto().map_err(|_| internal())?.random_uuid();
    let date = data.local_date.as_str();
    let digest = fingerprint(
        &serde_json::to_string(&DropContent {
            title: Some(date.to_owned()),
            body: String::new(),
            tags: Vec::new(),
            aliases: None,
            is_bookmarked: false,
        })
        .map_err(|_| internal())?,
    );
    let create = db
        .prepare(format!(
            "INSERT INTO drops
            (owner_id, id, title, body, tags_json, is_bookmarked, create_hash,
             created_at_ms, updated_at_ms, revision)
         SELECT ?1, ?3, ?2, '', '[]', 0, ?4, ?5, ?5, 1
         WHERE NOT EXISTS (
             SELECT 1 FROM daily_notes n
             JOIN drops d ON (d.owner_id, d.id) = (n.owner_id, n.drop_id)
             WHERE n.owner_id = ?1 AND n.local_date = ?2 AND d.deleted_at_ms IS NULL
         ) AND NOT EXISTS (
             SELECT 1 FROM drops d WHERE d.owner_id = ?1 AND d.deleted_at_ms IS NULL
               AND trim(d.title, {TITLE_WS}) = ?2
         )
         RETURNING id"
        ))
        .bind(&[
            owner.into(),
            date.into(),
            id.as_str().into(),
            digest.into(),
            time().into(),
        ])?;
    let record = db
        .prepare(
            "INSERT INTO daily_notes (owner_id, local_date, drop_id)
         SELECT owner_id, ?2, id FROM drops WHERE owner_id = ?1 AND id = ?3
         ON CONFLICT(owner_id, local_date) DO UPDATE SET drop_id = excluded.drop_id",
        )
        .bind(&[owner.into(), date.into(), id.as_str().into()])?;
    let read = db
        .prepare(format!(
            "SELECT {COLUMNS} FROM drops
         WHERE owner_id = ?1 AND id = (
             SELECT drop_id FROM daily_notes WHERE owner_id = ?1 AND local_date = ?2
         ) AND deleted_at_ms IS NULL"
        ))
        .bind(&[owner.into(), date.into()])?;
    let results = db.batch(vec![create, record, read]).await?;
    let created = !results[0].results::<serde_json::Value>()?.is_empty();
    let row = results[2]
        .results::<DropRow>()?
        .into_iter()
        .next()
        .ok_or(DUPLICATE_TITLE)?;
    response(row, if created { 201 } else { 200 })
}

async fn edit(db: &D1Database, owner: &str, id: &str, req: &mut Request) -> ApiResult<Response> {
    let revision = parse_revision(req.headers().get("If-Match")?.as_deref())?;
    let data: EditDrop = read_json(req).await?;
    data.content.validate()?;
    if data
        .created_at_ms
        .is_some_and(|value| value > MAX_CREATED_AT_MS)
    {
        return Err(ApiError(422, "invalid_date", "Invalid creation timestamp"));
    }
    check_names(db, owner, id, &written_names(&data.content)).await?;
    let aliases = aliases_json(&data.content)?;
    let tags = serde_json::to_string(&data.content.tags).map_err(|_| internal())?;
    let row = db
        .prepare(format!(
            "UPDATE drops SET title = ?4, body = ?5, tags_json = ?6, is_bookmarked = ?7,
             created_at_ms = COALESCE(?8, created_at_ms),
             aliases_json = COALESCE(?10, aliases_json),
             updated_at_ms = MAX(updated_at_ms, ?9), revision = revision + 1
             WHERE owner_id = ?1 AND id = ?2 AND revision = ?3
               AND deleted_at_ms IS NULL AND revision < {MAX_REVISION}
               AND (
                 ?4 IS NULL OR trim(title, {TITLE_WS}) IS trim(?4, {TITLE_WS})
                 OR NOT EXISTS (
                     SELECT 1 FROM drops d
                     WHERE d.owner_id = ?1 AND d.id <> ?2 AND d.deleted_at_ms IS NULL
                       AND trim(d.title, {TITLE_WS}) = trim(?4, {TITLE_WS})
                 )
               )
             RETURNING {COLUMNS}"
        ))
        .bind(&[
            owner.into(),
            id.into(),
            (revision as f64).into(),
            data.content
                .title
                .as_deref()
                .map(JsValue::from)
                .unwrap_or(JsValue::NULL),
            data.content.body.as_str().into(),
            tags.into(),
            (if data.content.is_bookmarked { 1.0 } else { 0.0 }).into(),
            data.created_at_ms
                .map(|value| JsValue::from(value as f64))
                .unwrap_or(JsValue::NULL),
            time().into(),
            aliases.map(JsValue::from).unwrap_or(JsValue::NULL),
        ])?
        .first::<DropRow>(None)
        .await?;
    if let Some(row) = row {
        return response(row, 200);
    }
    let current = stored(db, owner, id)
        .await?
        .filter(|row| row.deleted_at_ms.is_none())
        .ok_or(NOT_FOUND)?;
    if current.row.revision == revision && revision < MAX_REVISION {
        return Err(DUPLICATE_TITLE);
    }
    // A stale edit never applies, even when its content happens to agree.
    // The client keeps the draft and can explicitly fetch the current version.
    Err(CONFLICT)
}

async fn delete(db: &D1Database, owner: &str, id: &str, req: &Request) -> ApiResult<Response> {
    let revision = parse_revision(req.headers().get("If-Match")?.as_deref())?;
    let row = db
        .prepare(format!(
            "UPDATE drops SET title = NULL, body = '', tags_json = '[]', aliases_json = '[]', is_bookmarked = 0,
             deleted_at_ms = MAX(updated_at_ms, ?4), updated_at_ms = MAX(updated_at_ms, ?4),
             revision = revision + 1
             WHERE owner_id = ?1 AND id = ?2 AND revision = ?3
               AND deleted_at_ms IS NULL AND revision < {MAX_REVISION}
             RETURNING id"
        ))
        .bind(&[
            owner.into(),
            id.into(),
            (revision as f64).into(),
            time().into(),
        ])?
        .first::<String>(Some("id"))
        .await?;
    if row.is_some() {
        return no_content();
    }
    let existing = stored(db, owner, id).await?.ok_or(NOT_FOUND)?;
    if existing.deleted_at_ms.is_some() {
        return if existing.row.revision == revision + 1 {
            no_content()
        } else {
            Err(NOT_FOUND)
        };
    }
    Err(CONFLICT)
}

async fn list(db: &D1Database, owner: &str, req: &Request) -> ApiResult<Response> {
    let (limit, cursor) = page_parameters(req)?;
    let fetch = (limit + 1) as f64;
    let query =
        format!("SELECT {COLUMNS} FROM drops WHERE owner_id = ?1 AND deleted_at_ms IS NULL");
    let order = "ORDER BY created_at_ms DESC, id DESC";
    let stmt = match cursor {
        Some(Cursor(_, stamp, id)) => db
            .prepare(format!(
                "{query} AND (created_at_ms, id) < (?2, ?3) {order} LIMIT ?4"
            ))
            .bind(&[owner.into(), (stamp as f64).into(), id.into(), fetch.into()])?,
        None => db
            .prepare(format!("{query} {order} LIMIT ?2"))
            .bind(&[owner.into(), fetch.into()])?,
    };
    let mut rows = stmt.all().await?.results::<DropRow>()?;
    let more = rows.len() > limit;
    rows.truncate(limit);
    let next_cursor = more.then(|| {
        let row = rows.last().expect("page is nonempty");
        Cursor::encode_key(row.created_at_ms, &row.id)
    });
    let items = rows
        .into_iter()
        .map(DropRow::view)
        .collect::<ApiResult<Vec<_>>>()?;
    Ok(json_response(
        200,
        &serde_json::json!({ "items": items, "next_cursor": next_cursor }),
    )?)
}

pub(super) fn handles(path: &str) -> bool {
    path == COLLECTION || path.starts_with(ITEM)
}

pub(super) async fn route(
    db: &D1Database,
    owner: &str,
    path: &str,
    req: &mut Request,
) -> ApiResult<Response> {
    if path == COLLECTION {
        return match req.method() {
            Method::Get => list(db, owner, req).await,
            Method::Post => create(db, owner, req).await,
            _ => unsupported("GET, POST"),
        };
    }
    if path == "/api/v1/drops/daily" {
        return match req.method() {
            Method::Post => open_daily(db, owner, req).await,
            _ => unsupported("POST"),
        };
    }
    let id = path
        .strip_prefix(ITEM)
        .filter(|id| !id.contains('/'))
        .ok_or(NOT_FOUND)?;
    if !valid_id(id) {
        return Err(BAD_ID);
    }
    match req.method() {
        Method::Get => response(
            stored(db, owner, id)
                .await?
                .filter(|row| row.deleted_at_ms.is_none())
                .ok_or(NOT_FOUND)?
                .row,
            200,
        ),
        Method::Patch => edit(db, owner, id, req).await,
        Method::Delete => delete(db, owner, id, req).await,
        _ => unsupported("GET, PATCH, DELETE"),
    }
}
