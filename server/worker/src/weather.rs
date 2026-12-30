use super::{ApiError, ApiResult, json_response, read_json, time, unsupported};
use serde::{Deserialize, Serialize};
use serde_json::json;
use worker::*;

const SOURCE: &str = "weather";
const BASE: &str = "/api/v1/weather";
const HOUR_MS: f64 = 3_600_000.0;
const UPSTREAM: ApiError = ApiError(502, "weather_unavailable", "Weather data unavailable");
const BAD_REGION: ApiError = ApiError(422, "invalid_region", "Select a supported city");
const BAD_MONTH: ApiError = ApiError(400, "invalid_month", "Specify a month as YYYY-MM");

// City centers only, never a user's device location. Keep IDs stable for saved entries.
#[derive(Clone, Copy, Serialize)]
struct Region {
    id: &'static str,
    ja: &'static str,
    en: &'static str,
    #[serde(skip)]
    lat: f64,
    #[serde(skip)]
    lon: f64,
}

const REGIONS: [Region; 10] = [
    Region {
        id: "sapporo",
        ja: "札幌市",
        en: "Sapporo",
        lat: 43.0621,
        lon: 141.3544,
    },
    Region {
        id: "sendai",
        ja: "仙台市",
        en: "Sendai",
        lat: 38.2682,
        lon: 140.8694,
    },
    Region {
        id: "tokyo",
        ja: "東京",
        en: "Tokyo",
        lat: 35.6762,
        lon: 139.6503,
    },
    Region {
        id: "yokohama",
        ja: "横浜市",
        en: "Yokohama",
        lat: 35.4437,
        lon: 139.6380,
    },
    Region {
        id: "nagoya",
        ja: "名古屋市",
        en: "Nagoya",
        lat: 35.1815,
        lon: 136.9066,
    },
    Region {
        id: "kyoto",
        ja: "京都市",
        en: "Kyoto",
        lat: 35.0116,
        lon: 135.7681,
    },
    Region {
        id: "osaka",
        ja: "大阪市",
        en: "Osaka",
        lat: 34.6937,
        lon: 135.5023,
    },
    Region {
        id: "hiroshima",
        ja: "広島市",
        en: "Hiroshima",
        lat: 34.3853,
        lon: 132.4553,
    },
    Region {
        id: "fukuoka",
        ja: "福岡市",
        en: "Fukuoka",
        lat: 33.5902,
        lon: 130.4017,
    },
    Region {
        id: "naha",
        ja: "那覇市",
        en: "Naha",
        lat: 26.2124,
        lon: 127.6809,
    },
];

#[derive(Deserialize)]
struct SettingsRow {
    owner_id: String,
    enabled: u8,
    configuration: String,
    revision: u64,
    updated_at_ms: f64,
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct SettingsWrite {
    enabled: bool,
    region: Option<String>,
}

#[derive(Debug, Default, Deserialize, Serialize)]
struct Configuration {
    region: Option<String>,
    #[serde(default)]
    changes: Vec<RegionChange>,
}

#[derive(Debug, Deserialize, Serialize)]
struct RegionChange {
    day: String,
    region: Option<String>, // None marks an opt-out interval.
}

impl Configuration {
    fn region_for(&self, day: &str) -> Option<Region> {
        self.changes
            .iter()
            .rev()
            .find(|r| r.day.as_str() <= day)
            .and_then(|r| r.region.as_deref())
            .and_then(lookup)
    }

    fn change(&mut self, day: String, region: Option<String>) {
        if self.changes.last().is_some_and(|r| r.day == day) {
            self.changes.pop();
        }
        if self.changes.last().and_then(|r| r.region.as_ref()) != region.as_ref() {
            self.changes.push(RegionChange { day, region });
        }
    }
}

#[derive(Deserialize)]
#[serde(deny_unknown_fields)]
struct FetchDay {
    day: String,
}

#[derive(Deserialize, Serialize)]
struct WeatherPayload {
    region: String,
    weather_code: u8,
    high_c: f64,
    low_c: f64,
    estimate: bool,
}

#[derive(Deserialize)]
struct Entry {
    day: String,
    payload_version: u32,
    payload: String,
}

#[derive(Deserialize)]
struct ForecastResponse {
    daily: Daily,
}

#[derive(Deserialize)]
struct Daily {
    time: Vec<String>,
    weather_code: Vec<Option<u8>>,
    temperature_2m_max: Vec<Option<f64>>,
    temperature_2m_min: Vec<Option<f64>>,
}

fn lookup(id: &str) -> Option<Region> {
    REGIONS.iter().copied().find(|r| r.id == id)
}

fn date_jst(ms: f64) -> String {
    let date = js_sys::Date::new(&((ms + HOUR_MS * 9.0).into()));
    format!(
        "{:04}-{:02}-{:02}",
        date.get_utc_full_year(),
        date.get_utc_month() + 1,
        date.get_utc_date()
    )
}

fn valid_month(month: &str) -> bool {
    let bytes = month.as_bytes();
    bytes.len() == 7
        && bytes[4] == b'-'
        && bytes[..4].iter().all(u8::is_ascii_digit)
        && matches!(
            &bytes[5..],
            b"01"
                | b"02"
                | b"03"
                | b"04"
                | b"05"
                | b"06"
                | b"07"
                | b"08"
                | b"09"
                | b"10"
                | b"11"
                | b"12"
        )
}

fn valid_day(day: &str) -> bool {
    let Some(month) = day.get(..7) else {
        return false;
    };
    let Some(digits) = day.get(8..) else {
        return false;
    };
    if day.len() != 10
        || day.as_bytes()[7] != b'-'
        || !valid_month(month)
        || !digits.as_bytes().iter().all(u8::is_ascii_digit)
    {
        return false;
    }
    let y = day[..4].parse::<u16>().unwrap_or(0);
    let m = day[5..7].parse::<u8>().unwrap_or(0);
    let max = match m {
        2 if y.is_multiple_of(4) && (!y.is_multiple_of(100) || y.is_multiple_of(400)) => 29,
        2 => 28,
        4 | 6 | 9 | 11 => 30,
        _ => 31,
    };
    y >= 1940 && digits.parse::<u8>().is_ok_and(|d| (1..=max).contains(&d))
}

fn parse(data: Daily, region: Region, day: &str, estimate: bool) -> Option<WeatherPayload> {
    let i = data.time.iter().position(|d| d == day)?;
    let code = (*data.weather_code.get(i)?)?;
    let high = (*data.temperature_2m_max.get(i)?)?;
    let low = (*data.temperature_2m_min.get(i)?)?;
    if !(-100.0..=70.0).contains(&low) || !(low..=70.0).contains(&high) {
        return None;
    }
    Some(WeatherPayload {
        region: region.id.into(),
        weather_code: code,
        high_c: high,
        low_c: low,
        estimate,
    })
}

fn url_for(region: Region, day: &str, estimate: bool) -> worker::Result<Url> {
    let endpoint = if estimate {
        "https://archive-api.open-meteo.com/v1/archive"
    } else {
        "https://api.open-meteo.com/v1/forecast"
    };
    let mut url = Url::parse(endpoint)?;
    url.query_pairs_mut()
        .append_pair("latitude", &region.lat.to_string())
        .append_pair("longitude", &region.lon.to_string())
        .append_pair("timezone", "Asia/Tokyo")
        .append_pair("temperature_unit", "celsius")
        .append_pair(
            "daily",
            "weather_code,temperature_2m_max,temperature_2m_min",
        )
        .append_pair("start_date", day)
        .append_pair("end_date", day);
    if estimate {
        url.query_pairs_mut().append_pair("models", "ecmwf_ifs");
    }
    Ok(url)
}

async fn fetch_weather(region: Region, day: &str, estimate: bool) -> ApiResult<WeatherPayload> {
    let url = url_for(region, day, estimate)?;
    let signal = AbortSignal::from(web_sys::AbortSignal::timeout_with_u32(5_000));
    let mut response = Fetch::Url(url)
        .send_with_signal(&signal)
        .await
        .map_err(|_| UPSTREAM)?;
    if response.status_code() != 200 {
        return Err(UPSTREAM);
    }
    let weather: ForecastResponse = response.json().await.map_err(|_| UPSTREAM)?;
    parse(weather.daily, region, day, estimate).ok_or(UPSTREAM)
}

async fn setting(db: &D1Database, owner: &str) -> ApiResult<Option<SettingsRow>> {
    Ok(db.prepare(
        "SELECT owner_id, enabled, configuration, revision, updated_at_ms FROM source_settings WHERE owner_id=?1 AND source_id=?2",
    ).bind(&[owner.into(), SOURCE.into()])?.first(None).await?)
}

fn configuration(row: &SettingsRow) -> ApiResult<Configuration> {
    let mut config: Configuration =
        serde_json::from_str(&row.configuration).map_err(|_| UPSTREAM)?;
    // Accept an earlier preview settings record without a change history.
    if config.changes.is_empty() && row.enabled == 1 && config.region.is_some() {
        config.change(date_jst(row.updated_at_ms), config.region.clone());
    }
    Ok(config)
}

async fn configure(db: &D1Database, owner: &str, input: SettingsWrite) -> ApiResult<()> {
    if input.region.as_deref().is_some_and(|r| lookup(r).is_none())
        || input.enabled && input.region.is_none()
    {
        return Err(BAD_REGION);
    }
    let now = time();
    let today = date_jst(now);
    let enabled = if input.enabled { 1.0 } else { 0.0 };
    for _ in 0..3 {
        let old = setting(db, owner).await?;
        let revision = old.as_ref().map_or(0, |row| row.revision);
        let mut config = old
            .as_ref()
            .map(configuration)
            .transpose()?
            .unwrap_or_default();
        config.region = input.region.clone();
        config.change(
            today.clone(),
            if input.enabled {
                input.region.clone()
            } else {
                None
            },
        );
        let serialized = serde_json::to_string(&config).map_err(|_| UPSTREAM)?;
        if let Some(row) = &old
            && row.configuration == serialized
            && f64::from(row.enabled) == enabled
        {
            return Ok(());
        }
        let write = if revision == 0 {
            db.prepare("INSERT INTO source_settings(owner_id,source_id,enabled,configuration,revision,updated_at_ms)
                 VALUES(?1,?2,?3,?4,1,?5) ON CONFLICT DO NOTHING RETURNING revision")
                .bind(&[owner.into(), SOURCE.into(), enabled.into(), serialized.into(), now.into()])?
        } else {
            db.prepare("UPDATE source_settings SET enabled=?3,configuration=?4,revision=revision+1,updated_at_ms=?5
                 WHERE owner_id=?1 AND source_id=?2 AND revision=?6 RETURNING revision")
                .bind(&[owner.into(), SOURCE.into(), enabled.into(), serialized.into(), now.into(), (revision as f64).into()])?
        };
        if write.first::<serde_json::Value>(None).await?.is_some() {
            return Ok(());
        }
    }
    Err(ApiError(
        409,
        "weather_settings_conflict",
        "Weather settings changed; retry",
    ))
}

async fn entry(db: &D1Database, owner: &str, day: &str) -> ApiResult<Option<Entry>> {
    Ok(db.prepare(
        "SELECT day, payload_version, payload FROM source_entries WHERE owner_id=?1 AND source_id=?2 AND external_id=?3",
    ).bind(&[owner.into(), SOURCE.into(), day.into()])?.first(None).await?)
}

fn entry_json(row: Entry) -> Option<serde_json::Value> {
    if row.payload_version != 1 {
        return None;
    }
    let payload = serde_json::from_str::<WeatherPayload>(&row.payload).ok()?;
    let region = lookup(&payload.region)?;
    Some(json!({"day":row.day,"payload_version":1,"payload":payload,"region":region}))
}

async fn fetch_if_missing(
    db: &D1Database,
    owner: &str,
    day: &str,
) -> ApiResult<Option<serde_json::Value>> {
    let now = time();
    let today = date_jst(now);
    if !valid_day(day) || day > today.as_str() {
        return Err(ApiError(
            400,
            "invalid_day",
            "Specify a valid day no later than today",
        ));
    }
    let Some(row) = setting(db, owner).await?.filter(|r| r.enabled == 1) else {
        return Ok(None);
    };
    if let Some(saved) = entry(db, owner, day).await? {
        return Ok(entry_json(saved));
    }
    let Some(region) = configuration(&row)?.region_for(day) else {
        return Ok(None);
    };
    let weather = fetch_weather(region, day, day < today.as_str()).await?;
    let payload = serde_json::to_string(&weather).map_err(|_| UPSTREAM)?;
    // No later visit overwrites a saved day; slow fetches cannot write after opt-out.
    db.prepare(
        "INSERT INTO source_entries(owner_id,source_id,external_id,day,payload_version,payload,updated_at_ms)
         SELECT owner_id,source_id,?3,?3,1,?4,?5 FROM source_settings
         WHERE owner_id=?1 AND source_id=?2 AND enabled=1 AND revision=?6
         ON CONFLICT(owner_id,source_id,external_id) DO NOTHING",
    ).bind(&[row.owner_id.into(),SOURCE.into(),day.into(),payload.into(),now.into(),(row.revision as f64).into()])?.run().await?;
    if setting(db, owner).await?.is_none_or(|r| r.enabled != 1) {
        return Ok(None);
    }
    Ok(entry(db, owner, day).await?.and_then(entry_json))
}

pub fn handles(path: &str) -> bool {
    path == BASE || path.starts_with("/api/v1/weather/")
}

pub async fn route(
    db: &D1Database,
    owner: &str,
    path: &str,
    req: &mut Request,
) -> ApiResult<Response> {
    match (path, req.method()) {
        ("/api/v1/weather/settings", Method::Get) => {
            let row = setting(db, owner).await?;
            let enabled = row.as_ref().is_some_and(|r| r.enabled == 1);
            let region = row
                .as_ref()
                .map(configuration)
                .transpose()?
                .and_then(|p| p.region);
            Ok(json_response(
                200,
                &json!({"enabled":enabled,"region":region,"regions":REGIONS}),
            )?)
        }
        ("/api/v1/weather/settings", Method::Put) => {
            let input: SettingsWrite = read_json(req).await?;
            configure(db, owner, input).await?;
            super::no_content()
        }
        ("/api/v1/weather/settings", _) => unsupported("GET, PUT"),
        ("/api/v1/weather/refresh", Method::Post) => {
            let input: FetchDay = read_json(req).await?;
            let item = fetch_if_missing(db, owner, &input.day).await?;
            Ok(json_response(200, &json!({"item":item}))?)
        }
        ("/api/v1/weather/refresh", _) => unsupported("POST"),
        ("/api/v1/weather/entries", Method::Get) => {
            let url = req.url()?;
            let mut params = url.query_pairs();
            let (k, month) = params.next().ok_or(BAD_MONTH)?;
            if k != "month" || !valid_month(&month) || params.next().is_some() {
                return Err(BAD_MONTH);
            }
            let today = date_jst(time());
            let enabled = setting(db, owner)
                .await?
                .is_some_and(|row| row.enabled == 1);
            let mut items = Vec::new();
            if enabled {
                let rows = db.prepare(
                    "SELECT day, payload_version, payload FROM source_entries
                     WHERE owner_id=?1 AND source_id=?2 AND day BETWEEN ?3 AND ?4 ORDER BY day DESC LIMIT 31",
                ).bind(&[owner.into(),SOURCE.into(),format!("{month}-01").into(),format!("{month}-31").into()])?.all().await?.results::<Entry>()?;
                items.extend(rows.into_iter().filter_map(entry_json));
            }
            Ok(json_response(200, &json!({"today":today,"items":items}))?)
        }
        ("/api/v1/weather/entries", _) => unsupported("GET"),
        _ => Err(ApiError(404, "not_found", "Weather resource not found")),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn accept_only_numeric_months() {
        assert!(valid_month("2026-12"));
        for bad in [
            "2026-13",
            "2026-00",
            "a026-12",
            "2026-8",
            "2026-12&z",
            "日12",
        ] {
            assert!(!valid_month(bad));
        }
    }

    #[test]
    fn fixed_city_and_date_only() {
        let region = lookup("fukuoka").unwrap();
        assert!(lookup("https://some.other.host").is_none());
        let url = url_for(region, "2026-12-06", false).unwrap();
        assert_eq!(url.host_str(), Some("api.open-meteo.com"));
        assert!(
            url.query_pairs()
                .any(|(k, v)| k == "timezone" && v == "Asia/Tokyo")
        );
        assert_eq!(
            url_for(region, "2026-12-06", true).unwrap().host_str(),
            Some("archive-api.open-meteo.com")
        );
    }

    #[test]
    fn skip_missing_or_invalid_upstream_rows() {
        let daily = |hi| Daily {
            time: vec!["2026-12-06".into()],
            weather_code: vec![Some(2)],
            temperature_2m_max: vec![hi],
            temperature_2m_min: vec![Some(6.0)],
        };
        let city = lookup("fukuoka").unwrap();
        assert!(parse(daily(Some(15.0)), city, "2026-12-06", false).is_some());
        assert!(parse(daily(Some(15.0)), city, "2026-12-05", false).is_none());
        assert!(parse(daily(None), city, "2026-12-06", true).is_none());
        assert!(parse(daily(Some(2.0)), city, "2026-12-06", true).is_none());
    }
}
