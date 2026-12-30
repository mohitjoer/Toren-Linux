//! Weather forecast fetched from Open-Meteo and streamed on the `weather` topic.
//! Tests inject a fake fetch; production uses `crate::http`.

use crate::daemon::Daemon;
use crate::statestream::StateTopic;
use crate::sun::{day_sun, SunState};
use crate::timeutil::{parse_iso_time, LocalTime};
use serde::Serialize;
use serde_json::{json, Value};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

const WX_FORECAST_URL: &str = "https://api.open-meteo.com/v1/forecast";
const WX_GEOCODING_URL: &str = "https://geocoding-api.open-meteo.com/v1/search";
const WX_IP_URL: &str = "https://ipwho.is/";
const WX_AIR_URL: &str = "https://air-quality-api.open-meteo.com/v1/air-quality";

const WX_HOURLY_PARAMS: &str = "temperature_2m,relative_humidity_2m,apparent_temperature,precipitation_probability,precipitation,weather_code,cloud_cover,pressure_msl,visibility,wind_speed_10m,wind_direction_10m,wind_gusts_10m,dew_point_2m,uv_index,is_day";
const WX_DAILY_PARAMS: &str = "weather_code,temperature_2m_max,temperature_2m_min,relative_humidity_2m_mean,sunrise,sunset,uv_index_max,precipitation_sum,precipitation_probability_max,wind_speed_10m_max";
const WX_AIR_PARAMS: &str = "pm10,pm2_5,ozone,european_aqi";

const WX_POLL_INTERVAL: Duration = Duration::from_secs(15 * 60);
const WX_RECOVER_INTERVAL: Duration = Duration::from_secs(30);
const WX_MAX_RETRIES: u32 = 3;
const WX_RETRY_BASE: Duration = Duration::from_secs(5);
const WX_RATE_WAIT: Duration = Duration::from_secs(60);
const WX_HTTP_TIMEOUT: Duration = Duration::from_secs(10);
const WX_DAILY_ROWS: usize = 3;
const WX_BODY_LIMIT: usize = 2_000_000;

const COND_CLEAR: &str = "Clear";
const COND_PARTLY_CLOUDY: &str = "PartlyCloudy";
const COND_CLOUDY: &str = "Cloudy";
const COND_OVERCAST: &str = "Overcast";
const COND_MIST: &str = "Mist";
const COND_FOG: &str = "Fog";
const COND_LIGHT_RAIN: &str = "LightRain";
const COND_RAIN: &str = "Rain";
const COND_HEAVY_RAIN: &str = "HeavyRain";
const COND_DRIZZLE: &str = "Drizzle";
const COND_LIGHT_SNOW: &str = "LightSnow";
const COND_SNOW: &str = "Snow";
const COND_HEAVY_SNOW: &str = "HeavySnow";
const COND_SLEET: &str = "Sleet";
const COND_THUNDERSTORM: &str = "Thunderstorm";
const COND_WINDY: &str = "Windy";
const COND_HAIL: &str = "Hail";
const COND_UNKNOWN: &str = "Unknown";

const WX_STATUS_NO_LOCATION: &str = "noLocation";
const WX_LOCATION_AUTO: &str = "auto";

const WX_ERR_NETWORK: &str = "network";
const WX_ERR_API_KEY_MISSING: &str = "apiKeyMissing";
const WX_ERR_LOCATION_NOT_FOUND: &str = "locationNotFound";
const WX_ERR_RATE_LIMITED: &str = "rateLimited";
const WX_ERR_OTHER: &str = "other";

const MOON_REF_UNIX: i64 = 947_182_440; // 2000-01-06 18:14:00 UTC

pub type WxFetch = Arc<dyn Fn(&str) -> Result<(u16, Vec<u8>), String> + Send + Sync>;

fn weather_error_message(kind: &str) -> &'static str {
    match kind {
        WX_ERR_NETWORK => "Error loading weather. Check network.",
        WX_ERR_API_KEY_MISSING => "Error loading weather. Api key missing.",
        WX_ERR_LOCATION_NOT_FOUND => "Error loading weather. Location not found.",
        WX_ERR_RATE_LIMITED => "Error loading weather. Too many requests.",
        _ => "Error loading weather.",
    }
}

fn wmo_condition(code: i32) -> &'static str {
    match code {
        0 => COND_CLEAR,
        1 | 2 => COND_PARTLY_CLOUDY,
        3 => COND_OVERCAST,
        45 | 48 => COND_FOG,
        51 | 53 | 55 => COND_DRIZZLE,
        56 | 57 => COND_SLEET,
        61 => COND_LIGHT_RAIN,
        63 => COND_RAIN,
        65 => COND_HEAVY_RAIN,
        66 | 67 => COND_SLEET,
        71 => COND_LIGHT_SNOW,
        73 => COND_SNOW,
        75 => COND_HEAVY_SNOW,
        77 => COND_SNOW,
        80 | 81 | 82 => COND_RAIN,
        85 | 86 => COND_SNOW,
        95 | 96 | 99 => COND_THUNDERSTORM,
        _ => COND_UNKNOWN,
    }
}

fn condition_label(code: i32) -> &'static str {
    if code == 0 {
        "Clear"
    } else if code <= 3 {
        "Cloudy"
    } else if code == 45 || code == 48 {
        "Fog"
    } else if code >= 95 {
        "Thunder"
    } else if (71..=77).contains(&code) || code == 85 || code == 86 {
        "Snow"
    } else if (51..=67).contains(&code) || (80..=82).contains(&code) {
        "Rain"
    } else {
        "Cloudy"
    }
}

fn weather_icon(condition: &str, is_day: bool) -> &'static str {
    match condition {
        COND_CLEAR => {
            if is_day {
                "wx-clear-day"
            } else {
                "wx-clear-night"
            }
        }
        COND_PARTLY_CLOUDY => {
            if is_day {
                "wx-partly-cloudy-day"
            } else {
                "wx-partly-cloudy-night"
            }
        }
        COND_CLOUDY => "wx-cloudy",
        COND_OVERCAST => "wx-overcast",
        COND_MIST => "wx-mist",
        COND_FOG => "wx-fog",
        COND_LIGHT_RAIN => "wx-rain-light",
        COND_RAIN => "wx-rain",
        COND_HEAVY_RAIN => "wx-rain-heavy",
        COND_DRIZZLE => "wx-drizzle",
        COND_LIGHT_SNOW => "wx-snow-light",
        COND_SNOW => "wx-snow",
        COND_HEAVY_SNOW => "wx-snow-heavy",
        COND_SLEET => "wx-sleet",
        COND_THUNDERSTORM => "wx-thunderstorm",
        COND_WINDY => "wx-windy",
        COND_HAIL => "wx-hail",
        _ => "wx-unknown",
    }
}

fn is_sep(c: char) -> bool {
    matches!(c, '_' | '.' | '@' | '-')
}

fn imperial_locale(env: &str) -> bool {
    let bytes: Vec<char> = env.chars().collect();
    let n = bytes.len();
    let mut i = 0;
    while i + 1 < n {
        let tag = [bytes[i], bytes[i + 1]];
        let is_tag = tag == ['U', 'S'] || tag == ['L', 'R'] || tag == ['M', 'M'];
        if is_tag {
            let before_ok = i == 0 || is_sep(bytes[i - 1]);
            let after_ok = i + 2 == n || is_sep(bytes[i + 2]);
            if before_ok && after_ok {
                return true;
            }
        }
        i += 1;
    }
    false
}

fn resolve_unit(unit: &str) -> String {
    match unit {
        "celsius" | "fahrenheit" => unit.to_string(),
        _ => {
            let mut env = std::env::var("LC_MEASUREMENT").unwrap_or_default();
            if env.is_empty() {
                env = std::env::var("LANG").unwrap_or_default();
            }
            if imperial_locale(&env) {
                "fahrenheit".into()
            } else {
                "celsius".into()
            }
        }
    }
}

fn wx_short(v: f64) -> String {
    format!("{}", v.round() as i64)
}

fn fmt_temp(celsius: f64, unit: &str) -> String {
    if unit == "fahrenheit" {
        format!("{}\u{00b0}F", wx_short(celsius * 9.0 / 5.0 + 32.0))
    } else {
        format!("{}\u{00b0}C", wx_short(celsius))
    }
}

fn wind_value(kmh: f64, unit: &str) -> String {
    if unit == "fahrenheit" {
        wx_short(kmh * 0.621371)
    } else {
        wx_short(kmh)
    }
}

fn wind_units(unit: &str) -> &'static str {
    if unit == "fahrenheit" {
        " mph winds"
    } else {
        " kmh winds"
    }
}

fn wind_cardinal(deg: f64) -> &'static str {
    const DIRS: [&str; 16] = [
        "N", "NNE", "NE", "ENE", "E", "ESE", "SE", "SSE", "S", "SSW", "SW", "WSW", "W", "WNW",
        "NW", "NNW",
    ];
    let mut i = ((deg / 22.5).round() as i32).rem_euclid(16) as usize;
    if i >= 16 {
        i = 0;
    }
    DIRS[i]
}

fn fmt_visibility(meters: f64, unit: &str) -> String {
    if unit == "fahrenheit" {
        format!("{} mi", (meters / 1609.344).round() as i64)
    } else {
        format!("{} km", (meters / 1000.0).round() as i64)
    }
}

fn fmt_pressure(hpa: f64) -> String {
    format!("{} hPa", hpa.round() as i64)
}

fn trim_float(v: f64) -> String {
    let s = format!("{v}");
    if s.contains('.') {
        s.trim_end_matches('0').trim_end_matches('.').to_string()
    } else {
        s
    }
}

fn fmt_precip(mm: f64, unit: &str) -> String {
    if unit == "fahrenheit" {
        format!("{} in", trim_float((mm / 25.4 * 100.0).round() / 100.0))
    } else {
        format!("{} mm", trim_float((mm * 10.0).round() / 10.0))
    }
}

fn temp_int(celsius: f64, unit: &str) -> i32 {
    if unit == "fahrenheit" {
        (celsius * 9.0 / 5.0 + 32.0).round() as i32
    } else {
        celsius.round() as i32
    }
}

fn fmt_clock(iso: &str, clock24: bool) -> String {
    parse_iso_time(iso)
        .map(|t| fmt_clock_time(t, clock24))
        .unwrap_or_default()
}

fn fmt_clock_time(t: LocalTime, clock24: bool) -> String {
    if clock24 {
        format!("{:02}:{:02}", t.hour, t.min)
    } else {
        let ampm = if t.hour < 12 { "AM" } else { "PM" };
        let mut h = t.hour % 12;
        if h == 0 {
            h = 12;
        }
        format!("{h}:{:02} {ampm}", t.min)
    }
}

fn fmt_hour(iso: &str, clock24: bool) -> String {
    let Some(t) = parse_iso_time(iso) else {
        return String::new();
    };
    if clock24 {
        format!("{:02}", t.hour)
    } else {
        let ampm = if t.hour < 12 { "AM" } else { "PM" };
        let mut h = t.hour % 12;
        if h == 0 {
            h = 12;
        }
        format!("{h:02} {ampm}")
    }
}

const MAX_UTC_OFFSET_SECS: i64 = 18 * 3600;

// Days since 1970-01-01 using pure civil calendar math (no mktime/DST).
fn days_from_civil(year: i32, month: u32, day: u32) -> i64 {
    let y = i64::from(year) - if month <= 2 { 1 } else { 0 };
    let era = if y >= 0 { y } else { y - 399 } / 400;
    let yoe = y - era * 400;
    let m = i64::from(month);
    let d = i64::from(day);
    let doy = (153 * (if m > 2 { m - 3 } else { m + 9 }) + 2) / 5 + d - 1;
    let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    era * 146_097 + doe - 719_468
}

fn civil_from_days(days: i64) -> (i32, u32, u32) {
    let z = days + 719_468;
    let era = if z >= 0 { z } else { z - 146_096 } / 146_097;
    let doe = z - era * 146_097;
    let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146_096) / 365;
    let y = yoe + era * 400;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let d = doy - (153 * mp + 2) / 5 + 1;
    let m = if mp < 10 { mp + 3 } else { mp - 9 };
    let year = y + if m <= 2 { 1 } else { 0 };
    (year as i32, m as u32, d as u32)
}

fn civil_to_unix(t: LocalTime) -> i64 {
    days_from_civil(t.year, t.month, t.day) * 86_400
        + i64::from(t.hour) * 3_600
        + i64::from(t.min) * 60
        + i64::from(t.sec)
}

fn unix_to_civil(secs: i64) -> LocalTime {
    let days = secs.div_euclid(86_400);
    let sod = secs.rem_euclid(86_400);
    let (year, month, day) = civil_from_days(days);
    LocalTime {
        year,
        month,
        day,
        hour: (sod / 3_600) as u32,
        min: ((sod % 3_600) / 60) as u32,
        sec: (sod % 60) as u32,
    }
}

fn local_offset_secs(utc_unix: i64) -> i64 {
    let local = crate::timeutil::unix_to_local(utc_unix);
    if local.year == 0 {
        return 0;
    }
    civil_to_unix(local) - utc_unix
}

fn place_now_at(utc_unix: i64, offset_secs: Option<i64>) -> LocalTime {
    let off = offset_secs.unwrap_or_else(|| local_offset_secs(utc_unix));
    unix_to_civil(utc_unix + off)
}

fn place_iso_to_unix(iso: &str, offset_secs: i64) -> Option<i64> {
    let t = parse_iso_time(iso)?;
    if t.year == 0 {
        return None;
    }
    Some(civil_to_unix(t) - offset_secs)
}

fn parse_utc_offset(v: &Value) -> Option<i64> {
    v.get("utc_offset_seconds")
        .and_then(|x| x.as_i64())
        .filter(|&off| off.abs() <= MAX_UTC_OFFSET_SECS)
}

fn fmt_weekday(iso: &str) -> String {
    let Some(t) = parse_iso_time(&format!("{iso}T12:00")) else {
        return String::new();
    };
    if t.year == 0 {
        return String::new();
    }
    // 1970-01-01 was a Thursday (index 4 with Sun = 0).
    match (days_from_civil(t.year, t.month, t.day) + 4).rem_euclid(7) {
        0 => "Sun",
        1 => "Mon",
        2 => "Tue",
        3 => "Wed",
        4 => "Thu",
        5 => "Fri",
        6 => "Sat",
        _ => "",
    }
    .into()
}

fn percent_encode(s: &str) -> String {
    let mut out = String::new();
    for b in s.bytes() {
        match b {
            b'A'..=b'Z' | b'a'..=b'z' | b'0'..=b'9' | b'-' | b'_' | b'.' | b'~' => {
                out.push(b as char)
            }
            _ => out.push_str(&format!("%{b:02X}")),
        }
    }
    out
}

fn query_url(base: &str, pairs: &[(&str, String)]) -> String {
    let mut url = base.to_string();
    url.push('?');
    for (i, (k, v)) in pairs.iter().enumerate() {
        if i > 0 {
            url.push('&');
        }
        url.push_str(&percent_encode(k));
        url.push('=');
        url.push_str(&percent_encode(v));
    }
    url
}

fn default_fetch(url: &str) -> Result<(u16, Vec<u8>), String> {
    let resp = crate::http::get(url, WX_HTTP_TIMEOUT, WX_BODY_LIMIT)?;
    Ok((resp.status, resp.body))
}

#[derive(Clone, Debug, Default)]
struct WxHourlyData {
    time: Vec<String>,
    temperature_2m: Vec<f64>,
    relative_humidity_2m: Vec<f64>,
    apparent_temperature: Vec<f64>,
    precipitation_probability: Vec<f64>,
    weather_code: Vec<f64>,
    wind_speed_10m: Vec<f64>,
    uv_index: Vec<f64>,
    wind_direction_10m: Vec<f64>,
    precipitation: Vec<f64>,
    pressure_msl: Vec<f64>,
    visibility: Vec<f64>,
    is_day: Vec<f64>,
}

#[derive(Clone, Debug, Default)]
struct WxDailyData {
    time: Vec<String>,
    weather_code: Vec<f64>,
    temperature_2m_max: Vec<f64>,
    temperature_2m_min: Vec<f64>,
    sunrise: Vec<String>,
    sunset: Vec<String>,
}

#[derive(Clone, Debug, Default)]
struct WxForecastResponse {
    utc_offset_seconds: Option<i64>,
    hourly: WxHourlyData,
    daily: WxDailyData,
}

#[derive(Clone, Debug, Default)]
struct WxAirData {
    time: Vec<String>,
    pm10: Vec<f64>,
    pm25: Vec<f64>,
    ozone: Vec<f64>,
    european_aqi: Vec<f64>,
}

#[derive(Clone, Debug, Default)]
struct WxAirResponse {
    utc_offset_seconds: Option<i64>,
    hourly: WxAirData,
}

fn f64s(v: &Value, key: &str) -> Vec<f64> {
    v.get(key)
        .and_then(|x| x.as_array())
        .map(|a| a.iter().map(|n| n.as_f64().unwrap_or(0.0)).collect())
        .unwrap_or_default()
}

fn strs(v: &Value, key: &str) -> Vec<String> {
    v.get(key)
        .and_then(|x| x.as_array())
        .map(|a| {
            a.iter()
                .map(|n| n.as_str().unwrap_or("").to_string())
                .collect()
        })
        .unwrap_or_default()
}

fn parse_forecast(v: &Value) -> WxForecastResponse {
    let h = v.get("hourly").cloned().unwrap_or(Value::Null);
    let d = v.get("daily").cloned().unwrap_or(Value::Null);
    WxForecastResponse {
        utc_offset_seconds: parse_utc_offset(v),
        hourly: WxHourlyData {
            time: strs(&h, "time"),
            temperature_2m: f64s(&h, "temperature_2m"),
            relative_humidity_2m: f64s(&h, "relative_humidity_2m"),
            apparent_temperature: f64s(&h, "apparent_temperature"),
            precipitation_probability: f64s(&h, "precipitation_probability"),
            weather_code: f64s(&h, "weather_code"),
            wind_speed_10m: f64s(&h, "wind_speed_10m"),
            uv_index: f64s(&h, "uv_index"),
            wind_direction_10m: f64s(&h, "wind_direction_10m"),
            precipitation: f64s(&h, "precipitation"),
            pressure_msl: f64s(&h, "pressure_msl"),
            visibility: f64s(&h, "visibility"),
            is_day: f64s(&h, "is_day"),
        },
        daily: WxDailyData {
            time: strs(&d, "time"),
            weather_code: f64s(&d, "weather_code"),
            temperature_2m_max: f64s(&d, "temperature_2m_max"),
            temperature_2m_min: f64s(&d, "temperature_2m_min"),
            sunrise: strs(&d, "sunrise"),
            sunset: strs(&d, "sunset"),
        },
    }
}

fn parse_air(v: &Value) -> WxAirResponse {
    let h = v.get("hourly").cloned().unwrap_or(Value::Null);
    WxAirResponse {
        utc_offset_seconds: parse_utc_offset(v),
        hourly: WxAirData {
            time: strs(&h, "time"),
            pm10: f64s(&h, "pm10"),
            pm25: f64s(&h, "pm2_5"),
            ozone: f64s(&h, "ozone"),
            european_aqi: f64s(&h, "european_aqi"),
        },
    }
}

#[derive(Clone, Debug, Default)]
struct WxLocation {
    city: String,
    region: String,
    country: String,
    lat: f64,
    lon: f64,
}

impl WxLocation {
    fn location_line(&self) -> String {
        if self.city.is_empty() {
            return format!("{}, {}", trim_float(self.lat), trim_float(self.lon));
        }
        let tail = if !self.region.is_empty() {
            self.region.as_str()
        } else {
            self.country.as_str()
        };
        if tail.is_empty() {
            self.city.clone()
        } else {
            format!("{}, {tail}", self.city)
        }
    }
}

#[derive(Clone, Debug, Serialize)]
struct WxCurrent {
    icon: String,
    code: i32,
    condition: String,
    #[serde(rename = "isDay")]
    is_day: bool,
    temperature: String,
    #[serde(rename = "feelsLike")]
    feels_like: String,
    humidity: i32,
    #[serde(rename = "uvIndex")]
    uv_index: i32,
    wind: String,
    #[serde(rename = "windUnits")]
    wind_units: String,
    sunrise: String,
    sunset: String,
    #[serde(rename = "windDir")]
    wind_dir: String,
    #[serde(rename = "windDeg")]
    wind_deg: i32,
    precip: String,
    #[serde(rename = "precipProb")]
    precip_prob: i32,
    visibility: String,
    pressure: String,
    hi: i32,
    lo: i32,
    high: String,
    low: String,
    temp: i32,
    feels: i32,
    #[serde(rename = "windValue")]
    wind_value: i32,
}

#[derive(Clone, Debug, Serialize)]
struct WxHour {
    time: String,
    hour: String,
    icon: String,
    code: i32,
    #[serde(rename = "isDay")]
    is_day: bool,
    temp: i32,
    temperature: String,
    uv: String,
    precip: i32,
}

#[derive(Clone, Debug, Serialize)]
struct WxDay {
    weekday: String,
    day: String,
    icon: String,
    code: i32,
    hi: i32,
    lo: i32,
    high: String,
    low: String,
    #[serde(rename = "loFrac")]
    lo_frac: f64,
    #[serde(rename = "hiFrac")]
    hi_frac: f64,
}

#[derive(Clone, Debug, Serialize)]
struct WxMoon {
    phase: i32,
    name: String,
    illumination: i32,
    fraction: f64,
    waxing: bool,
}

#[derive(Clone, Debug, Serialize)]
struct WxAir {
    available: bool,
    eaqi: i32,
    verdict: String,
    frac: f64,
    pm25: String,
    pm10: String,
    ozone: String,
}

#[derive(Clone, Debug, Serialize)]
struct WxFrame {
    status: String,
    #[serde(rename = "errorKind")]
    error_kind: String,
    error: String,
    location: String,
    city: String,
    #[serde(rename = "hasData")]
    has_data: bool,
    current: Option<WxCurrent>,
    hourly: Vec<WxHour>,
    daily: Vec<WxDay>,
    moon: Option<WxMoon>,
    air: Option<WxAir>,
    #[serde(rename = "updatedAt")]
    updated_at: String,
}

impl Default for WxFrame {
    fn default() -> Self {
        Self {
            status: String::new(),
            error_kind: String::new(),
            error: String::new(),
            location: String::new(),
            city: String::new(),
            has_data: false,
            current: None,
            hourly: Vec::new(),
            daily: Vec::new(),
            moon: None,
            air: None,
            updated_at: String::new(),
        }
    }
}

#[derive(Clone, Debug, PartialEq)]
struct WxConfig {
    query: String,
    lat: f64,
    lon: f64,
    unit: String,
    clock24: bool,
}

impl Default for WxConfig {
    fn default() -> Self {
        Self {
            query: String::new(),
            lat: 0.0,
            lon: 0.0,
            unit: "auto".into(),
            clock24: true,
        }
    }
}

#[derive(Clone, Copy)]
struct WxIntervals {
    poll: Duration,
    recover: Duration,
    retry_base: Duration,
    rate_wait: Duration,
}

impl Default for WxIntervals {
    fn default() -> Self {
        Self {
            poll: WX_POLL_INTERVAL,
            recover: WX_RECOVER_INTERVAL,
            retry_base: WX_RETRY_BASE,
            rate_wait: WX_RATE_WAIT,
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum FetchOutcome {
    Loaded,
    NotFound,
    Retry,
    Stale,
}

fn lock_or_recover<T>(mu: &Mutex<T>) -> std::sync::MutexGuard<'_, T> {
    mu.lock().unwrap_or_else(|e| e.into_inner())
}

fn same_f64(a: f64, b: f64) -> bool {
    a == b || (a.is_nan() && b.is_nan())
}

fn same_place(a: &WxConfig, b: &WxConfig) -> bool {
    a.query == b.query && same_f64(a.lat, b.lat) && same_f64(a.lon, b.lon)
}

fn same_cfg(a: &WxConfig, b: &WxConfig) -> bool {
    same_place(a, b) && a.unit == b.unit && a.clock24 == b.clock24
}

fn error_outcome(kind: &str) -> FetchOutcome {
    if kind == WX_ERR_LOCATION_NOT_FOUND {
        FetchOutcome::NotFound
    } else {
        FetchOutcome::Retry
    }
}

pub struct WxState {
    topic: Arc<StateTopic>,
    fetch: WxFetch,
    sun: &'static SunState,
    quit: Arc<AtomicBool>,
    intervals: WxIntervals,
    mu: Mutex<WxInner>,
    wake: Mutex<bool>,
    wake_cv: std::sync::Condvar,
}

struct WxInner {
    cfg: WxConfig,
    configured: bool,
    loc: Option<WxLocation>,
}

impl WxState {
    fn new(topic: Arc<StateTopic>, fetch: WxFetch, quit: Arc<AtomicBool>) -> Self {
        Self::new_with_intervals(topic, fetch, quit, WxIntervals::default())
    }

    fn new_with_intervals(
        topic: Arc<StateTopic>,
        fetch: WxFetch,
        quit: Arc<AtomicBool>,
        intervals: WxIntervals,
    ) -> Self {
        Self {
            topic,
            fetch,
            // the tests run side by side, so each has a sun of its own
            sun: if cfg!(test) { Box::leak(Box::new(SunState::new())) } else { day_sun() },
            quit,
            intervals,
            mu: Mutex::new(WxInner {
                cfg: WxConfig::default(),
                configured: false,
                loc: None,
            }),
            wake: Mutex::new(false),
            wake_cv: std::sync::Condvar::new(),
        }
    }

    fn configure(&self, next: WxConfig) {
        let mut g = lock_or_recover(&self.mu);
        let changed = !same_cfg(&next, &g.cfg) || !g.configured;
        let loc_changed = !same_place(&next, &g.cfg);
        g.cfg = next;
        g.configured = true;
        if loc_changed {
            g.loc = None;
        }
        // Keep mu held while waking so fetch_step cannot clear a wake before seeing next.
        if changed {
            self.signal_wake();
        }
    }

    fn signal_wake(&self) {
        *lock_or_recover(&self.wake) = true;
        self.wake_cv.notify_all();
    }

    #[cfg(test)]
    fn take_wake(&self) -> bool {
        let mut g = lock_or_recover(&self.wake);
        let woke = *g;
        *g = false;
        woke
    }

    fn wait_wake_or_timeout(&self, timeout: Duration) -> WaitKind {
        let mut g = lock_or_recover(&self.wake);
        let deadline = std::time::Instant::now() + timeout;
        loop {
            if self.quit.load(Ordering::SeqCst) {
                return WaitKind::Quit;
            }
            if *g {
                *g = false;
                return WaitKind::Wake;
            }
            let now = std::time::Instant::now();
            if now >= deadline {
                return WaitKind::Timeout;
            }
            let (gg, _) = self
                .wake_cv
                .wait_timeout(g, deadline - now)
                .unwrap_or_else(|e| e.into_inner());
            g = gg;
        }
    }

    fn run(self: &Arc<Self>) {
        match self.wait_wake_or_timeout(Duration::from_secs(365 * 24 * 3600)) {
            WaitKind::Quit => return,
            WaitKind::Wake | WaitKind::Timeout => {}
        }
        let mut outcome = self.fetch_step();
        let mut last_poll = std::time::Instant::now();
        let mut last_heal = last_poll;
        loop {
            if self.quit.load(Ordering::SeqCst) {
                return;
            }
            if outcome == FetchOutcome::Stale {
                outcome = self.fetch_step();
                last_poll = std::time::Instant::now();
                last_heal = last_poll;
                continue;
            }
            let wait = if outcome == FetchOutcome::Retry {
                self.intervals
                    .recover
                    .checked_sub(last_heal.elapsed())
                    .unwrap_or(Duration::from_millis(50))
            } else {
                self.intervals
                    .poll
                    .checked_sub(last_poll.elapsed())
                    .unwrap_or(Duration::from_millis(50))
            };
            match self.wait_wake_or_timeout(wait.max(Duration::from_millis(20))) {
                WaitKind::Quit => return,
                WaitKind::Wake => {
                    outcome = self.fetch_step();
                    last_poll = std::time::Instant::now();
                    last_heal = last_poll;
                }
                WaitKind::Timeout => match outcome {
                    FetchOutcome::Loaded | FetchOutcome::NotFound => {
                        if last_poll.elapsed() >= self.intervals.poll {
                            if self.topic.has_subscribers() {
                                outcome = self.fetch_step();
                                last_heal = std::time::Instant::now();
                            }
                            last_poll = std::time::Instant::now();
                        }
                    }
                    FetchOutcome::Retry => {
                        if last_heal.elapsed() >= self.intervals.recover {
                            outcome = self.fetch_step();
                            last_heal = std::time::Instant::now();
                            last_poll = last_heal;
                        }
                    }
                    FetchOutcome::Stale => {}
                },
            }
        }
    }

    #[cfg(test)]
    fn fetch_once(&self) -> bool {
        self.fetch_step() == FetchOutcome::Loaded
    }

    fn is_current(&self, cfg: &WxConfig) -> bool {
        let g = lock_or_recover(&self.mu);
        g.configured && same_cfg(&g.cfg, cfg)
    }

    fn fetch_step(&self) -> FetchOutcome {
        let (cfg, loc, configured) = {
            let g = lock_or_recover(&self.mu);
            // Clear the wake covered by this snapshot; later configures set it again.
            *lock_or_recover(&self.wake) = false;
            (g.cfg.clone(), g.loc.clone(), g.configured)
        };
        if !configured {
            return FetchOutcome::Loaded;
        }
        let unit = resolve_unit(&cfg.unit);
        let loc = if let Some(loc) = loc {
            loc
        } else {
            match self.resolve_location(&cfg) {
                Ok(None) => {
                    if !self.publish_if_current(
                        &cfg,
                        WxFrame {
                            status: WX_STATUS_NO_LOCATION.into(),
                            hourly: Vec::new(),
                            daily: Vec::new(),
                            ..WxFrame::default()
                        },
                        None,
                    ) {
                        return FetchOutcome::Stale;
                    }
                    return FetchOutcome::Loaded;
                }
                Ok(Some(resolved)) => {
                    let mut g = lock_or_recover(&self.mu);
                    if !g.configured || !same_place(&g.cfg, &cfg) {
                        return FetchOutcome::Stale;
                    }
                    g.loc = Some(resolved.clone());
                    if !same_cfg(&g.cfg, &cfg) {
                        return FetchOutcome::Stale;
                    }
                    resolved
                }
                Err((kind, _)) => {
                    if !self.publish_error_if_current(&cfg, &kind) {
                        return FetchOutcome::Stale;
                    }
                    return error_outcome(&kind);
                }
            }
        };

        for attempt in 1..=WX_MAX_RETRIES {
            match self.fetch_forecast(loc.lat, loc.lon) {
                Ok(data) => {
                    if !self.is_current(&cfg) {
                        return FetchOutcome::Stale;
                    }
                    let air = self.fetch_air(loc.lat, loc.lon).ok();
                    let utc_now = now_unix_utc();
                    let frame =
                        build_frame_at(&data, air.as_ref(), &loc, &unit, cfg.clock24, utc_now);
                    if !self.publish_if_current(&cfg, frame, Some((&data, utc_now))) {
                        return FetchOutcome::Stale;
                    }
                    return FetchOutcome::Loaded;
                }
                Err((kind, _)) => {
                    if !wx_retryable(&kind) || attempt == WX_MAX_RETRIES {
                        if !self.publish_error_if_current(&cfg, &kind) {
                            return FetchOutcome::Stale;
                        }
                        return error_outcome(&kind);
                    }
                    if !self.is_current(&cfg) {
                        return FetchOutcome::Stale;
                    }
                    let delay = if kind == WX_ERR_RATE_LIMITED {
                        self.intervals.rate_wait
                    } else {
                        self.intervals.retry_base * (1 << (attempt - 1))
                    };
                    match self.wait_wake_or_timeout(delay) {
                        WaitKind::Quit => return FetchOutcome::Retry,
                        WaitKind::Wake => {
                            self.signal_wake();
                            return FetchOutcome::Stale;
                        }
                        WaitKind::Timeout => {}
                    }
                }
            }
        }
        FetchOutcome::Retry
    }

    fn resolve_location(&self, cfg: &WxConfig) -> Result<Option<WxLocation>, (String, String)> {
        if cfg.query.eq_ignore_ascii_case(WX_LOCATION_AUTO) {
            return self.ip_locate().map(Some);
        }
        if !cfg.query.is_empty() {
            return self.geocode(&cfg.query).map(Some);
        }
        if cfg.lat != 0.0 || cfg.lon != 0.0 {
            return Ok(Some(WxLocation {
                lat: cfg.lat,
                lon: cfg.lon,
                ..WxLocation::default()
            }));
        }
        Ok(None)
    }

    fn geocode(&self, name: &str) -> Result<WxLocation, (String, String)> {
        let url = query_url(
            WX_GEOCODING_URL,
            &[("name", name.to_string()), ("count", "1".into())],
        );
        let v = self.get_json(&url)?;
        let results = v
            .get("results")
            .and_then(|x| x.as_array())
            .cloned()
            .unwrap_or_default();
        let Some(r) = results.first() else {
            return Err((
                WX_ERR_LOCATION_NOT_FOUND.into(),
                format!("location not found: {name}"),
            ));
        };
        Ok(WxLocation {
            city: r.get("name").and_then(|x| x.as_str()).unwrap_or("").into(),
            region: r.get("admin1").and_then(|x| x.as_str()).unwrap_or("").into(),
            country: r
                .get("country")
                .and_then(|x| x.as_str())
                .unwrap_or("")
                .into(),
            lat: r.get("latitude").and_then(|x| x.as_f64()).unwrap_or(0.0),
            lon: r.get("longitude").and_then(|x| x.as_f64()).unwrap_or(0.0),
        })
    }

    fn ip_locate(&self) -> Result<WxLocation, (String, String)> {
        let v = self.get_json(WX_IP_URL)?;
        if !v.get("success").and_then(|x| x.as_bool()).unwrap_or(false) {
            return Err((WX_ERR_NETWORK.into(), "ip lookup failed".into()));
        }
        Ok(WxLocation {
            city: v.get("city").and_then(|x| x.as_str()).unwrap_or("").into(),
            region: v.get("region").and_then(|x| x.as_str()).unwrap_or("").into(),
            country: v
                .get("country")
                .and_then(|x| x.as_str())
                .unwrap_or("")
                .into(),
            lat: v.get("latitude").and_then(|x| x.as_f64()).unwrap_or(0.0),
            lon: v.get("longitude").and_then(|x| x.as_f64()).unwrap_or(0.0),
        })
    }

    fn fetch_forecast(&self, lat: f64, lon: f64) -> Result<WxForecastResponse, (String, String)> {
        let url = query_url(
            WX_FORECAST_URL,
            &[
                ("latitude", trim_float(lat)),
                ("longitude", trim_float(lon)),
                ("hourly", WX_HOURLY_PARAMS.into()),
                ("daily", WX_DAILY_PARAMS.into()),
                ("temperature_unit", "celsius".into()),
                ("wind_speed_unit", "kmh".into()),
                ("timezone", "auto".into()),
                ("forecast_days", "7".into()),
            ],
        );
        let v = self.get_json(&url)?;
        Ok(parse_forecast(&v))
    }

    fn fetch_air(&self, lat: f64, lon: f64) -> Result<WxAirResponse, (String, String)> {
        let url = query_url(
            WX_AIR_URL,
            &[
                ("latitude", trim_float(lat)),
                ("longitude", trim_float(lon)),
                ("hourly", WX_AIR_PARAMS.into()),
                ("timezone", "auto".into()),
                ("forecast_days", "1".into()),
            ],
        );
        let v = self.get_json(&url)?;
        Ok(parse_air(&v))
    }

    fn get_json(&self, url: &str) -> Result<Value, (String, String)> {
        let (status, body) = (self.fetch)(url).map_err(|e| (WX_ERR_NETWORK.into(), e))?;
        if status == 429 {
            return Err((WX_ERR_RATE_LIMITED.into(), "rate limited".into()));
        }
        if !(200..300).contains(&status) {
            return Err((WX_ERR_OTHER.into(), format!("provider status {status}")));
        }
        serde_json::from_slice(&body).map_err(|e| (WX_ERR_OTHER.into(), e.to_string()))
    }

    fn publish_frame(&self, mut frame: WxFrame) {
        if frame.hourly.is_empty() {
            frame.hourly = Vec::new();
        }
        if let Ok(b) = serde_json::to_vec(&frame) {
            self.topic.publish(b);
        }
    }

    fn publish_if_current(
        &self,
        cfg: &WxConfig,
        frame: WxFrame,
        sun_data: Option<(&WxForecastResponse, i64)>,
    ) -> bool {
        let bytes = serde_json::to_vec(&frame).ok();
        let g = lock_or_recover(&self.mu);
        if !g.configured || !same_cfg(&g.cfg, cfg) {
            return false;
        }
        // The sun first: whoever gets the frame may ask for it at once.
        if let Some((data, utc_now)) = sun_data {
            observe_forecast_sun(self.sun, data, utc_now);
        }
        if let Some(b) = bytes {
            self.topic.publish(b);
        }
        true
    }

    fn publish_error_if_current(&self, cfg: &WxConfig, kind: &str) -> bool {
        self.publish_if_current(
            cfg,
            WxFrame {
                status: "error".into(),
                error_kind: kind.into(),
                error: weather_error_message(kind).into(),
                hourly: Vec::new(),
                daily: Vec::new(),
                ..WxFrame::default()
            },
            None,
        )
    }
}

enum WaitKind {
    Quit,
    Wake,
    Timeout,
}

fn wx_retryable(kind: &str) -> bool {
    kind == WX_ERR_NETWORK || kind == WX_ERR_RATE_LIMITED
}

fn current_hour_index_at(times: &[String], now: LocalTime) -> usize {
    let now_secs = civil_to_unix(now);
    for (i, t) in times.iter().enumerate() {
        if let Some(parsed) = parse_iso_time(t) {
            if civil_to_unix(parsed) > now_secs {
                return if i == 0 { 0 } else { i - 1 };
            }
        }
    }
    0
}

#[cfg(test)]
fn current_hour_index(times: &[String]) -> usize {
    current_hour_index_at(times, place_now_at(now_unix_utc(), None))
}

fn today_day_index(days: &[String], place_now: LocalTime) -> usize {
    let today = format!(
        "{:04}-{:02}-{:02}",
        place_now.year, place_now.month, place_now.day
    );
    days.iter()
        .position(|d| d.get(..10) == Some(today.as_str()))
        .unwrap_or(0)
}

fn forecast_sun_window(data: &WxForecastResponse, utc_now: i64) -> Option<(i64, i64)> {
    let offset = data.utc_offset_seconds?;
    let place_now = place_now_at(utc_now, Some(offset));
    let day_idx = today_day_index(&data.daily.time, place_now);
    let sr = place_iso_to_unix(data.daily.sunrise.get(day_idx)?, offset)?;
    let ss = place_iso_to_unix(data.daily.sunset.get(day_idx)?, offset)?;
    Some((sr, ss))
}

fn observe_forecast_sun(sun: &SunState, data: &WxForecastResponse, utc_now: i64) {
    if let Some((sr, ss)) = forecast_sun_window(data, utc_now) {
        sun.observe_unix(sr, ss);
        return;
    }
    // Do not reinterpret a remote sunrise/sunset as local wall clock when offset is known.
    if data.utc_offset_seconds.is_some() {
        return;
    }
    let place_now = place_now_at(utc_now, None);
    let day_idx = today_day_index(&data.daily.time, place_now);
    if let (Some(sr), Some(ss)) = (data.daily.sunrise.get(day_idx), data.daily.sunset.get(day_idx))
    {
        sun.observe(sr, ss);
    }
}

fn at(arr: &[f64], i: usize) -> f64 {
    arr.get(i).copied().unwrap_or(0.0)
}

fn clamp_int(v: f64, lo: i32, hi: i32) -> i32 {
    let n = v.round() as i32;
    n.clamp(lo, hi)
}

const WX_MOON_NAMES: [&str; 8] = [
    "New Moon",
    "Waxing Crescent",
    "First Quarter",
    "Waxing Gibbous",
    "Full Moon",
    "Waning Gibbous",
    "Last Quarter",
    "Waning Crescent",
];

fn moon_phase_unix(unix: i64) -> (i32, f64, f64) {
    const SYNODIC: f64 = 29.53058867;
    let days = (unix - MOON_REF_UNIX) as f64 / 86400.0;
    let mut phase = (days % SYNODIC) / SYNODIC;
    if phase < 0.0 {
        phase += 1.0;
    }
    let illum = (1.0 - (2.0 * std::f64::consts::PI * phase).cos()) / 2.0;
    let idx = ((phase * 8.0).round() as i32).rem_euclid(8);
    (idx, phase, illum)
}

fn now_unix_utc() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs() as i64)
        .unwrap_or(0)
}

fn build_moon_unix(unix: i64) -> WxMoon {
    let (idx, phase, illum) = moon_phase_unix(unix);
    WxMoon {
        phase: idx,
        name: WX_MOON_NAMES[idx as usize].into(),
        illumination: (illum * 100.0).round() as i32,
        fraction: illum,
        waxing: phase < 0.5,
    }
}

fn aqi_verdict(eaqi: f64) -> (&'static str, f64) {
    let frac = clamp_frac(eaqi / 100.0);
    if eaqi < 20.0 {
        ("Good", frac)
    } else if eaqi < 40.0 {
        ("Fair", frac)
    } else if eaqi < 60.0 {
        ("Moderate", frac)
    } else if eaqi < 80.0 {
        ("Poor", frac)
    } else if eaqi < 100.0 {
        ("Very Poor", frac)
    } else {
        ("Extremely Poor", frac)
    }
}

fn aqi_val(v: f64) -> String {
    format!("{}", v.round() as i64)
}

fn clamp_frac(v: f64) -> f64 {
    v.clamp(0.0, 1.0)
}

fn daily_range(d: &WxDailyData, start: usize, end: usize, unit: &str) -> (i32, i32, bool) {
    let rows = end.min(start + WX_DAILY_ROWS);
    if rows <= start {
        return (0, 0, false);
    }
    let mut lo = temp_int(at(&d.temperature_2m_min, start), unit);
    let mut hi = temp_int(at(&d.temperature_2m_max, start), unit);
    for i in (start + 1)..rows {
        let v = temp_int(at(&d.temperature_2m_min, i), unit);
        if v < lo {
            lo = v;
        }
        let v = temp_int(at(&d.temperature_2m_max, i), unit);
        if v > hi {
            hi = v;
        }
    }
    (lo, hi, true)
}

fn wind_kmh_in_unit(kmh: f64, unit: &str) -> f64 {
    if unit == "fahrenheit" {
        kmh * 0.621371
    } else {
        kmh
    }
}

fn hour_field(iso: &str) -> String {
    if iso.len() >= 13 {
        iso[11..13].to_string()
    } else {
        String::new()
    }
}

fn build_air(air: Option<&WxAirResponse>, utc_now: i64, fallback_offset: Option<i64>) -> WxAir {
    let Some(air) = air else {
        return WxAir {
            available: false,
            eaqi: 0,
            verdict: String::new(),
            frac: 0.0,
            pm25: String::new(),
            pm10: String::new(),
            ozone: String::new(),
        };
    };
    if air.hourly.time.is_empty() {
        return WxAir {
            available: false,
            eaqi: 0,
            verdict: String::new(),
            frac: 0.0,
            pm25: String::new(),
            pm10: String::new(),
            ozone: String::new(),
        };
    }
    let place_now = place_now_at(utc_now, air.utc_offset_seconds.or(fallback_offset));
    let idx = current_hour_index_at(&air.hourly.time, place_now);
    let eaqi = at(&air.hourly.european_aqi, idx);
    let (verdict, frac) = aqi_verdict(eaqi);
    WxAir {
        available: true,
        eaqi: eaqi.round() as i32,
        verdict: verdict.into(),
        frac,
        pm25: aqi_val(at(&air.hourly.pm25, idx)),
        pm10: aqi_val(at(&air.hourly.pm10, idx)),
        ozone: aqi_val(at(&air.hourly.ozone, idx)),
    }
}

#[cfg(test)]
fn build_frame(
    data: &WxForecastResponse,
    air: Option<&WxAirResponse>,
    loc: &WxLocation,
    unit: &str,
    clock24: bool,
) -> WxFrame {
    build_frame_at(data, air, loc, unit, clock24, now_unix_utc())
}

fn build_frame_at(
    data: &WxForecastResponse,
    air: Option<&WxAirResponse>,
    loc: &WxLocation,
    unit: &str,
    clock24: bool,
    utc_now: i64,
) -> WxFrame {
    let h = &data.hourly;
    let place_now = place_now_at(utc_now, data.utc_offset_seconds);
    let idx = current_hour_index_at(&h.time, place_now);
    let local_now = crate::timeutil::unix_to_local(utc_now);
    let mut frame = WxFrame {
        status: "loaded".into(),
        location: loc.location_line(),
        city: loc.city.clone(),
        has_data: true,
        hourly: Vec::new(),
        daily: Vec::new(),
        updated_at: fmt_clock_time(local_now, clock24),
        moon: Some(build_moon_unix(utc_now)),
        air: Some(build_air(air, utc_now, data.utc_offset_seconds)),
        ..WxFrame::default()
    };

    let d = &data.daily;
    let day_idx = today_day_index(&d.time, place_now);

    let sunrise = d
        .sunrise
        .get(day_idx)
        .map(|s| fmt_clock(s, clock24))
        .unwrap_or_default();
    let sunset = d
        .sunset
        .get(day_idx)
        .map(|s| fmt_clock(s, clock24))
        .unwrap_or_default();

    let mut today_hi = 0;
    let mut today_lo = 0;
    let mut today_high = String::new();
    let mut today_low = String::new();
    if let Some(&v) = d.temperature_2m_max.get(day_idx) {
        today_hi = temp_int(v, unit);
        today_high = fmt_temp(v, unit);
    }
    if let Some(&v) = d.temperature_2m_min.get(day_idx) {
        today_lo = temp_int(v, unit);
        today_low = fmt_temp(v, unit);
    }

    if idx < h.time.len() && !h.time.is_empty() {
        let code = at(&h.weather_code, idx) as i32;
        let is_day = at(&h.is_day, idx) > 0.5;
        let cond = wmo_condition(code);
        let celsius = at(&h.temperature_2m, idx);
        let feels = at(&h.apparent_temperature, idx);
        let wind_kmh = at(&h.wind_speed_10m, idx);
        let wind_deg = at(&h.wind_direction_10m, idx);
        frame.current = Some(WxCurrent {
            icon: weather_icon(cond, is_day).into(),
            condition: condition_label(code).into(),
            code,
            is_day,
            temperature: fmt_temp(celsius, unit),
            feels_like: fmt_temp(feels, unit),
            humidity: clamp_int(at(&h.relative_humidity_2m, idx), 0, 100),
            uv_index: clamp_int(at(&h.uv_index, idx), 0, 15),
            wind: wind_value(wind_kmh, unit),
            wind_units: wind_units(unit).into(),
            wind_dir: wind_cardinal(wind_deg).into(),
            wind_deg: clamp_int(wind_deg, 0, 360),
            precip: fmt_precip(at(&h.precipitation, idx), unit),
            precip_prob: clamp_int(at(&h.precipitation_probability, idx), 0, 100),
            visibility: fmt_visibility(at(&h.visibility, idx), unit),
            pressure: fmt_pressure(at(&h.pressure_msl, idx)),
            sunrise,
            sunset,
            hi: today_hi,
            lo: today_lo,
            high: today_high,
            low: today_low,
            temp: temp_int(celsius, unit),
            feels: temp_int(feels, unit),
            wind_value: wind_kmh_in_unit(wind_kmh, unit).round() as i32,
        });
    }

    let end = (idx + 24).min(h.time.len());
    for i in idx..end {
        let code = at(&h.weather_code, i) as i32;
        let is_day = at(&h.is_day, i) > 0.5;
        let cond = wmo_condition(code);
        let celsius = at(&h.temperature_2m, i);
        frame.hourly.push(WxHour {
            time: fmt_hour(&h.time[i], clock24),
            hour: hour_field(&h.time[i]),
            icon: weather_icon(cond, is_day).into(),
            code,
            is_day,
            temp: temp_int(celsius, unit),
            temperature: fmt_temp(celsius, unit),
            uv: format!("{} UV", clamp_int(at(&h.uv_index, i), 0, 15)),
            precip: clamp_int(at(&h.precipitation_probability, i), 0, 100),
        });
    }

    let dend = (day_idx + 7).min(d.time.len());
    let (range_lo, range_hi, have_range) = daily_range(d, day_idx, dend, unit);
    for i in day_idx..dend {
        let code = at(&d.weather_code, i) as i32;
        let cond = wmo_condition(code);
        let hi = at(&d.temperature_2m_max, i);
        let lo = at(&d.temperature_2m_min, i);
        let hi_i = temp_int(hi, unit);
        let lo_i = temp_int(lo, unit);
        let weekday = fmt_weekday(&d.time[i]);
        let mut lo_frac = 0.0;
        let mut hi_frac = 1.0;
        if have_range && range_hi > range_lo {
            let span = (range_hi - range_lo) as f64;
            lo_frac = clamp_frac((lo_i - range_lo) as f64 / span);
            hi_frac = clamp_frac((hi_i - range_lo) as f64 / span);
        }
        frame.daily.push(WxDay {
            weekday: weekday.clone(),
            day: weekday,
            icon: weather_icon(cond, true).into(),
            code,
            hi: hi_i,
            lo: lo_i,
            high: fmt_temp(hi, unit),
            low: fmt_temp(lo, unit),
            lo_frac,
            hi_frac,
        });
    }
    frame
}

pub fn start(d: &Arc<Daemon>) {
    start_with_fetch(d, Arc::new(|url| default_fetch(url)));
}

pub fn start_with_fetch(d: &Arc<Daemon>, fetch: WxFetch) {
    let topic = d.register_topic("weather");
    let s = Arc::new(WxState::new(topic, fetch, d.quit.clone()));
    s.publish_frame(WxFrame {
        status: "loading".into(),
        hourly: Vec::new(),
        daily: Vec::new(),
        ..WxFrame::default()
    });
    let sc = s.clone();
    d.register_call(
        "weather.configure",
        Arc::new(move |raw| {
            let location = raw
                .get("location")
                .and_then(|v| v.as_str())
                .unwrap_or("")
                .trim()
                .to_string();
            let mut next = WxConfig {
                query: location,
                unit: raw
                    .get("unit")
                    .and_then(|v| v.as_str())
                    .unwrap_or("")
                    .to_string(),
                clock24: true,
                ..WxConfig::default()
            };
            if let Some(lat) = raw.get("lat").and_then(|v| v.as_f64()) {
                next.lat = lat;
            }
            if let Some(lon) = raw.get("lon").and_then(|v| v.as_f64()) {
                next.lon = lon;
            }
            if next.unit.is_empty() {
                next.unit = "auto".into();
            }
            if let Some(c) = raw.get("clock24").and_then(|v| v.as_bool()) {
                next.clock24 = c;
            }
            sc.configure(next);
            Ok(json!({"ok": true}))
        }),
    );
    let sr = s.clone();
    d.register_call(
        "weather.retry",
        Arc::new(move |_| {
            sr.signal_wake();
            Ok(json!({"ok": true}))
        }),
    );
    thread::spawn(move || s.run());
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::statestream::StateTopic;
    use crate::testutil::test_lock;
    use std::collections::HashMap;
    use std::sync::Mutex as StdMutex;

    fn url_host(url: &str) -> String {
        let rest = url
            .strip_prefix("https://")
            .or_else(|| url.strip_prefix("http://"))
            .unwrap_or(url);
        rest.split('/').next().unwrap_or(rest).to_string()
    }

    #[test]
    fn wmo_condition_cases() {
        let cases = [
            (0, COND_CLEAR),
            (1, COND_PARTLY_CLOUDY),
            (2, COND_PARTLY_CLOUDY),
            (3, COND_OVERCAST),
            (45, COND_FOG),
            (48, COND_FOG),
            (51, COND_DRIZZLE),
            (53, COND_DRIZZLE),
            (55, COND_DRIZZLE),
            (56, COND_SLEET),
            (57, COND_SLEET),
            (61, COND_LIGHT_RAIN),
            (63, COND_RAIN),
            (65, COND_HEAVY_RAIN),
            (66, COND_SLEET),
            (67, COND_SLEET),
            (71, COND_LIGHT_SNOW),
            (73, COND_SNOW),
            (75, COND_HEAVY_SNOW),
            (77, COND_SNOW),
            (80, COND_RAIN),
            (81, COND_RAIN),
            (82, COND_RAIN),
            (85, COND_SNOW),
            (86, COND_SNOW),
            (95, COND_THUNDERSTORM),
            (96, COND_THUNDERSTORM),
            (99, COND_THUNDERSTORM),
            (4, COND_UNKNOWN),
            (78, COND_UNKNOWN),
            (100, COND_UNKNOWN),
            (-1, COND_UNKNOWN),
        ];
        for (code, want) in cases {
            assert_eq!(wmo_condition(code), want, "wmoCondition({code})");
        }
    }

    #[test]
    fn weather_icon_table() {
        let table = [
            (COND_CLEAR, "wx-clear-day", "wx-clear-night"),
            (COND_PARTLY_CLOUDY, "wx-partly-cloudy-day", "wx-partly-cloudy-night"),
            (COND_CLOUDY, "wx-cloudy", "wx-cloudy"),
            (COND_OVERCAST, "wx-overcast", "wx-overcast"),
            (COND_MIST, "wx-mist", "wx-mist"),
            (COND_FOG, "wx-fog", "wx-fog"),
            (COND_LIGHT_RAIN, "wx-rain-light", "wx-rain-light"),
            (COND_RAIN, "wx-rain", "wx-rain"),
            (COND_HEAVY_RAIN, "wx-rain-heavy", "wx-rain-heavy"),
            (COND_DRIZZLE, "wx-drizzle", "wx-drizzle"),
            (COND_LIGHT_SNOW, "wx-snow-light", "wx-snow-light"),
            (COND_SNOW, "wx-snow", "wx-snow"),
            (COND_HEAVY_SNOW, "wx-snow-heavy", "wx-snow-heavy"),
            (COND_SLEET, "wx-sleet", "wx-sleet"),
            (COND_THUNDERSTORM, "wx-thunderstorm", "wx-thunderstorm"),
            (COND_WINDY, "wx-windy", "wx-windy"),
            (COND_HAIL, "wx-hail", "wx-hail"),
            (COND_UNKNOWN, "wx-unknown", "wx-unknown"),
        ];
        assert_eq!(table.len(), 18);
        for (cond, day, night) in table {
            assert_eq!(weather_icon(cond, true), day);
            assert_eq!(weather_icon(cond, false), night);
        }
    }

    #[test]
    fn unit_conversions() {
        assert_eq!(fmt_temp(0.0, "celsius"), "0\u{00b0}C");
        assert_eq!(fmt_temp(0.0, "fahrenheit"), "32\u{00b0}F");
        assert_eq!(fmt_temp(100.0, "fahrenheit"), "212\u{00b0}F");
        assert_eq!(fmt_temp(20.0, "celsius"), "20\u{00b0}C");
        assert_eq!(wind_value(100.0, "fahrenheit"), "62");
        assert_eq!(wind_value(10.0, "celsius"), "10");
        assert_eq!(wind_units("celsius"), " kmh winds");
        assert_eq!(wind_units("fahrenheit"), " mph winds");
        assert_eq!(temp_int(23.4, "celsius"), 23);
        assert_eq!(temp_int(23.4, "fahrenheit"), 74);
    }

    #[test]
    fn error_messages() {
        assert_eq!(
            weather_error_message(WX_ERR_NETWORK),
            "Error loading weather. Check network."
        );
        assert_eq!(
            weather_error_message(WX_ERR_API_KEY_MISSING),
            "Error loading weather. Api key missing."
        );
        assert_eq!(
            weather_error_message(WX_ERR_LOCATION_NOT_FOUND),
            "Error loading weather. Location not found."
        );
        assert_eq!(
            weather_error_message(WX_ERR_RATE_LIMITED),
            "Error loading weather. Too many requests."
        );
        assert_eq!(weather_error_message(WX_ERR_OTHER), "Error loading weather.");
    }

    #[test]
    fn retryable_kinds() {
        assert!(wx_retryable(WX_ERR_NETWORK));
        assert!(wx_retryable(WX_ERR_RATE_LIMITED));
        assert!(!wx_retryable(WX_ERR_LOCATION_NOT_FOUND));
        assert!(!wx_retryable(WX_ERR_API_KEY_MISSING));
        assert!(!wx_retryable(WX_ERR_OTHER));
    }

    #[test]
    fn location_line_cases() {
        assert_eq!(
            WxLocation {
                city: "Berlin".into(),
                region: "Berlin".into(),
                country: "Germany".into(),
                ..WxLocation::default()
            }
            .location_line(),
            "Berlin, Berlin"
        );
        assert_eq!(
            WxLocation {
                city: "Berlin".into(),
                country: "Germany".into(),
                ..WxLocation::default()
            }
            .location_line(),
            "Berlin, Germany"
        );
        assert_eq!(
            WxLocation {
                lat: 52.5,
                lon: 13.4,
                ..WxLocation::default()
            }
            .location_line(),
            "52.5, 13.4"
        );
    }

    fn hour_offset(h: i32) -> String {
        let now = LocalTime::now();
        let unix = now.unix_secs() + i64::from(h) * 3600;
        let t = crate::timeutil::unix_to_local(unix);
        format!(
            "{:04}-{:02}-{:02}T{:02}:{:02}",
            t.year, t.month, t.day, t.hour, t.min
        )
    }

    #[test]
    fn current_hour_index_cases() {
        let times = vec![
            hour_offset(-2),
            hour_offset(-1),
            hour_offset(1),
            hour_offset(2),
        ];
        assert_eq!(current_hour_index(&times), 1);
        assert_eq!(current_hour_index(&[hour_offset(-3), hour_offset(-2)]), 0);
    }

    fn hour_time_trunc(h: i32) -> String {
        let now = LocalTime::now();
        let unix = now.unix_secs() - i64::from(now.min) * 60 - i64::from(now.sec) + i64::from(h) * 3600;
        let t = crate::timeutil::unix_to_local(unix);
        format!(
            "{:04}-{:02}-{:02}T{:02}:00",
            t.year, t.month, t.day, t.hour
        )
    }

    #[test]
    fn build_frame_synthetic() {
        let mut htime = Vec::new();
        let mut temp = Vec::new();
        let mut code = Vec::new();
        let mut isday = Vec::new();
        let mut uv = Vec::new();
        let mut hum = Vec::new();
        let mut feels = Vec::new();
        let mut wind = Vec::new();
        let mut precip = Vec::new();
        let mut winddir = Vec::new();
        let mut vis = Vec::new();
        let mut pres = Vec::new();
        let mut pmm = Vec::new();
        let mut eaqi = Vec::new();
        let mut pm25 = Vec::new();
        let mut pm10 = Vec::new();
        let mut ozone = Vec::new();
        for i in 0..30 {
            htime.push(hour_time_trunc(i - 5));
            temp.push(20.0);
            code.push(0.0);
            let hour = ((i - 5) % 24 + 24) % 24;
            isday.push(if hour >= 6 && hour < 18 { 1.0 } else { 0.0 });
            uv.push(3.0);
            hum.push(55.0);
            feels.push(19.0);
            wind.push(10.0);
            precip.push(40.0);
            winddir.push(270.0);
            vis.push(24000.0);
            pres.push(1013.0);
            pmm.push(0.2);
            eaqi.push(42.0);
            pm25.push(8.0);
            pm10.push(15.0);
            ozone.push(60.0);
        }
        let mut dtime = Vec::new();
        let mut sunrise = Vec::new();
        let mut sunset = Vec::new();
        let mut dcode = Vec::new();
        let mut dmax = Vec::new();
        let mut dmin = Vec::new();
        for i in 0..10 {
            let now = LocalTime::now();
            let unix = now.unix_secs() + i64::from(i) * 86400;
            let t = crate::timeutil::unix_to_local(unix);
            let day = format!("{:04}-{:02}-{:02}", t.year, t.month, t.day);
            sunrise.push(format!("{day}T05:30"));
            sunset.push(format!("{day}T21:15"));
            dtime.push(day);
            dcode.push(0.0);
            dmax.push(25.0);
            dmin.push(12.0);
        }
        let data = WxForecastResponse {
            utc_offset_seconds: None,
            hourly: WxHourlyData {
                time: htime.clone(),
                temperature_2m: temp,
                weather_code: code,
                is_day: isday,
                uv_index: uv,
                relative_humidity_2m: hum,
                apparent_temperature: feels,
                wind_speed_10m: wind,
                precipitation_probability: precip,
                wind_direction_10m: winddir,
                visibility: vis,
                pressure_msl: pres,
                precipitation: pmm,
            },
            daily: WxDailyData {
                time: dtime,
                weather_code: dcode,
                temperature_2m_max: dmax,
                temperature_2m_min: dmin,
                sunrise,
                sunset,
            },
        };
        let loc = WxLocation {
            city: "Testville".into(),
            region: "Testshire".into(),
            lat: 1.0,
            lon: 2.0,
            ..WxLocation::default()
        };
        let air = WxAirResponse {
            utc_offset_seconds: None,
            hourly: WxAirData {
                time: htime,
                european_aqi: eaqi,
                pm25,
                pm10,
                ozone,
            },
        };
        let frame = build_frame(&data, Some(&air), &loc, "celsius", true);
        assert_eq!(frame.status, "loaded");
        assert!(frame.has_data);
        assert_eq!(frame.location, "Testville, Testshire");
        let current = frame.current.as_ref().expect("current");
        assert_eq!(current.temperature, "20\u{00b0}C");
        assert_eq!(current.humidity, 55);
        assert_eq!(current.uv_index, 3);
        assert_eq!(current.wind, "10");
        assert_eq!(current.wind_units, " kmh winds");
        assert_eq!(current.sunrise, "05:30");
        assert_eq!(current.sunset, "21:15");
        assert_eq!(frame.hourly.len(), 24);
        assert_eq!(frame.daily.len(), 7);
        assert_eq!(frame.daily[0].icon, "wx-clear-day");
        assert_eq!(frame.daily[0].high, "25\u{00b0}C");
        assert_eq!(frame.daily[0].low, "12\u{00b0}C");
        assert_eq!(frame.hourly[0].uv, "3 UV");
        assert_eq!(current.condition, "Clear");
        assert_eq!(current.wind_dir, "W");
        assert_eq!(current.wind_deg, 270);
        assert_eq!(current.visibility, "24 km");
        assert_eq!(current.pressure, "1013 hPa");
        assert_eq!(current.precip, "0.2 mm");
        assert_eq!(current.precip_prob, 40);
        assert_eq!(current.hi, 25);
        assert_eq!(current.lo, 12);
        assert_eq!(current.high, "25\u{00b0}C");
        assert_eq!(current.low, "12\u{00b0}C");
        assert_eq!(frame.daily[0].lo_frac, 0.0);
        assert_eq!(frame.daily[0].hi_frac, 1.0);
        let moon = frame.moon.as_ref().expect("moon");
        assert!(!moon.name.is_empty());
        assert!(moon.illumination >= 0 && moon.illumination <= 100);
        let airf = frame.air.as_ref().expect("air");
        assert!(airf.available);
        assert_eq!(airf.eaqi, 42);
        assert_eq!(airf.verdict, "Moderate");
        assert_eq!(airf.pm25, "8");
        assert_eq!(airf.pm10, "15");
        assert_eq!(airf.ozone, "60");
        assert!(!frame.updated_at.is_empty());
        let b = serde_json::to_vec(&frame).unwrap();
        let _: Value = serde_json::from_slice(&b).unwrap();
    }

    #[test]
    fn condition_label_cases() {
        let cases = [
            (0, "Clear"),
            (2, "Cloudy"),
            (3, "Cloudy"),
            (45, "Fog"),
            (48, "Fog"),
            (61, "Rain"),
            (80, "Rain"),
            (71, "Snow"),
            (86, "Snow"),
            (95, "Thunder"),
            (99, "Thunder"),
        ];
        for (code, want) in cases {
            assert_eq!(condition_label(code), want);
        }
    }

    #[test]
    fn wind_cardinal_cases() {
        let cases = [
            (0.0, "N"),
            (45.0, "NE"),
            (90.0, "E"),
            (135.0, "SE"),
            (180.0, "S"),
            (225.0, "SW"),
            (270.0, "W"),
            (315.0, "NW"),
            (359.0, "N"),
        ];
        for (deg, want) in cases {
            assert_eq!(wind_cardinal(deg), want, "{deg}");
        }
    }

    #[test]
    fn aqi_verdict_cases() {
        assert_eq!(aqi_verdict(10.0).0, "Good");
        assert_eq!(aqi_verdict(30.0).0, "Fair");
        assert_eq!(aqi_verdict(50.0).0, "Moderate");
        assert_eq!(aqi_verdict(70.0).0, "Poor");
        assert_eq!(aqi_verdict(90.0).0, "Very Poor");
        assert_eq!(aqi_verdict(120.0).0, "Extremely Poor");
        assert_eq!(aqi_verdict(50.0).1, 0.5);
        assert_eq!(aqi_verdict(150.0).1, 1.0);
        assert_eq!(aqi_verdict(-5.0).1, 0.0);
    }

    #[test]
    fn moon_phase_cases() {
        const SYNODIC: f64 = 29.53058867;
        let quarter = (SYNODIC / 4.0 * 86400.0) as i64;
        let rows = [
            (MOON_REF_UNIX, 0, 0.0, 0.02),
            (MOON_REF_UNIX + quarter, 2, 0.45, 0.55),
            (MOON_REF_UNIX + 2 * quarter, 4, 0.98, 1.0),
            (MOON_REF_UNIX + 3 * quarter, 6, 0.45, 0.55),
        ];
        for (at, idx, lo, hi) in rows {
            let (got, _, illum) = moon_phase_unix(at);
            assert_eq!(got, idx, "moon idx at {at}");
            assert!(illum >= lo && illum <= hi, "illum {illum} at {at}");
        }
        let first = build_moon_unix(MOON_REF_UNIX + quarter);
        assert!(first.waxing);
        assert_eq!(first.name, "First Quarter");
        let last = build_moon_unix(MOON_REF_UNIX + 3 * quarter);
        assert!(!last.waxing);
        assert_eq!(last.name, "Last Quarter");
    }

    #[test]
    fn resolve_unit_cases() {
        let _g = test_lock();
        let old_m = std::env::var_os("LC_MEASUREMENT");
        let old_l = std::env::var_os("LANG");
        std::env::set_var("LC_MEASUREMENT", "");
        std::env::set_var("LANG", "en_US.UTF-8");
        assert_eq!(resolve_unit("auto"), "fahrenheit");
        std::env::set_var("LANG", "de_DE.UTF-8");
        assert_eq!(resolve_unit("auto"), "celsius");
        assert_eq!(resolve_unit("fahrenheit"), "fahrenheit");
        match old_m {
            Some(v) => std::env::set_var("LC_MEASUREMENT", v),
            None => std::env::remove_var("LC_MEASUREMENT"),
        }
        match old_l {
            Some(v) => std::env::set_var("LANG", v),
            None => std::env::remove_var("LANG"),
        }
    }

    struct FakeNet {
        bodies: HashMap<String, String>,
        seen: StdMutex<Vec<String>>,
    }

    impl FakeNet {
        fn fetch(self: &Arc<Self>) -> WxFetch {
            let me = self.clone();
            Arc::new(move |url: &str| {
                let host = url_host(url);
                me.seen.lock().unwrap().push(host.clone());
                match me.bodies.get(&host) {
                    Some(body) => Ok((200, body.as_bytes().to_vec())),
                    None => Err(format!("no network in this test: {url}")),
                }
            })
        }
    }

    fn new_test_weather(bodies: HashMap<String, String>) -> (Arc<WxState>, Arc<FakeNet>) {
        let net = Arc::new(FakeNet {
            bodies,
            seen: StdMutex::new(Vec::new()),
        });
        let s = Arc::new(WxState::new(
            StateTopic::new_state(),
            net.fetch(),
            Arc::new(AtomicBool::new(false)),
        ));
        (s, net)
    }

    #[test]
    fn resolve_location_makes_no_request_unless_asked() {
        let mut bodies = HashMap::new();
        bodies.insert(
            "ipwho.is".into(),
            r#"{"success":true,"city":"Pune","region":"MH","country":"India","latitude":18.5,"longitude":73.8}"#.into(),
        );
        bodies.insert(
            "geocoding-api.open-meteo.com".into(),
            r#"{"results":[{"name":"Berlin","admin1":"Berlin","country":"Germany","latitude":52.5,"longitude":13.4}]}"#.into(),
        );
        let (s, net) = new_test_weather(bodies);
        for unset in [
            WxConfig::default(),
            WxConfig {
                query: String::new(),
                ..WxConfig::default()
            },
            WxConfig {
                unit: "celsius".into(),
                clock24: true,
                ..WxConfig::default()
            },
        ] {
            let got = s.resolve_location(&unset).unwrap();
            assert!(got.is_none(), "unset location should stay empty");
        }
        let coords = s
            .resolve_location(&WxConfig {
                lat: 48.1,
                lon: 11.6,
                ..WxConfig::default()
            })
            .unwrap()
            .unwrap();
        assert_eq!(coords.lat, 48.1);
        assert!(net.seen.lock().unwrap().is_empty());

        let auto = s
            .resolve_location(&WxConfig {
                query: "auto".into(),
                ..WxConfig::default()
            })
            .unwrap()
            .unwrap();
        assert_eq!(auto.city, "Pune");
        let auto_up = s
            .resolve_location(&WxConfig {
                query: "AUTO".into(),
                ..WxConfig::default()
            })
            .unwrap()
            .unwrap();
        assert_eq!(auto_up.city, "Pune");
        let berlin = s
            .resolve_location(&WxConfig {
                query: "Berlin".into(),
                ..WxConfig::default()
            })
            .unwrap()
            .unwrap();
        assert_eq!(berlin.city, "Berlin");
        assert_eq!(
            *net.seen.lock().unwrap(),
            vec![
                "ipwho.is".to_string(),
                "ipwho.is".to_string(),
                "geocoding-api.open-meteo.com".to_string()
            ]
        );
    }

    #[test]
    fn fetch_once_with_no_location_publishes_the_quiet_state() {
        let (s, net) = new_test_weather(HashMap::new());
        let sub = s.topic.subscribe();
        assert!(s.fetch_once());
        assert!(sub.try_recv().is_none());

        s.configure(WxConfig {
            unit: "auto".into(),
            clock24: true,
            ..WxConfig::default()
        });
        assert!(s.take_wake(), "first configure must wake the poller");
        assert!(s.fetch_once());
        let frame: Value = serde_json::from_slice(&sub.try_recv().expect("frame")).unwrap();
        assert_eq!(frame["status"], "noLocation");
        assert_eq!(frame["error"], "");
        assert_eq!(frame["errorKind"], "");
        assert_eq!(frame["hasData"], false);
        assert!(net.seen.lock().unwrap().is_empty());
        s.topic.unsubscribe(&sub);
    }

    fn tz_fixture(offset: Option<i64>) -> (WxForecastResponse, WxAirResponse) {
        let days = [
            "2026-12-29",
            "2026-12-30",
            "2026-12-31",
            "2027-01-01",
            "2027-01-02",
            "2027-01-03",
            "2027-01-04",
            "2027-01-05",
        ];
        let mut htime = Vec::new();
        let mut temp = Vec::new();
        let mut is_day = Vec::new();
        let mut wcode = Vec::new();
        let mut eaqi = Vec::new();
        for (d_idx, day) in days.iter().take(3).enumerate() {
            for h in 0..24usize {
                htime.push(format!("{day}T{h:02}:00"));
                temp.push(h as f64);
                is_day.push(if (6..18).contains(&h) { 1.0 } else { 0.0 });
                wcode.push(0.0);
                eaqi.push((d_idx * 24 + h) as f64);
            }
        }
        let mut dtime = Vec::new();
        let mut dmax = Vec::new();
        let mut dmin = Vec::new();
        let mut sunrise = Vec::new();
        let mut sunset = Vec::new();
        let mut dcode = Vec::new();
        for (i, day) in days.iter().enumerate() {
            dtime.push((*day).to_string());
            dmax.push(20.0 + i as f64);
            dmin.push(10.0 + i as f64);
            sunrise.push(format!("{day}T06:{:02}", 10 + i));
            sunset.push(format!("{day}T17:{:02}", 20 + i));
            dcode.push(0.0);
        }
        let forecast = WxForecastResponse {
            utc_offset_seconds: offset,
            hourly: WxHourlyData {
                time: htime.clone(),
                temperature_2m: temp,
                weather_code: wcode,
                is_day,
                ..WxHourlyData::default()
            },
            daily: WxDailyData {
                time: dtime,
                weather_code: dcode,
                temperature_2m_max: dmax,
                temperature_2m_min: dmin,
                sunrise,
                sunset,
            },
        };
        let air = WxAirResponse {
            utc_offset_seconds: offset,
            hourly: WxAirData {
                time: htime,
                european_aqi: eaqi,
                ..WxAirData::default()
            },
        };
        (forecast, air)
    }

    fn utc(year: i32, month: u32, day: u32, hour: u32, min: u32) -> i64 {
        civil_to_unix(LocalTime {
            year,
            month,
            day,
            hour,
            min,
            sec: 0,
        })
    }

    #[test]
    fn civil_and_utc_offset_parsing() {
        for (y, m, d, h, mi, s) in [
            (1969, 12, 31, 23, 59, 59),
            (1970, 1, 1, 0, 0, 0),
            (2000, 2, 29, 12, 34, 56),
            (2000, 3, 1, 0, 0, 0),
            (2026, 12, 29, 18, 30, 0),
            (2027, 1, 1, 0, 0, 0),
        ] {
            let t = LocalTime {
                year: y,
                month: m,
                day: d,
                hour: h,
                min: mi,
                sec: s,
            };
            assert_eq!(unix_to_civil(civil_to_unix(t)), t);
        }
        assert_eq!(fmt_weekday("1970-01-01"), "Thu");
        assert_eq!(fmt_weekday("2026-12-29"), "Tue");
        assert_eq!(fmt_weekday("2026-12-30"), "Wed");
        assert_eq!(parse_forecast(&json!({})).utc_offset_seconds, None);
        assert_eq!(
            parse_forecast(&json!({"utc_offset_seconds": 32400})).utc_offset_seconds,
            Some(32400)
        );
        assert_eq!(
            parse_forecast(&json!({"utc_offset_seconds": -28800})).utc_offset_seconds,
            Some(-28800)
        );
        assert_eq!(
            parse_forecast(&json!({"utc_offset_seconds": 0})).utc_offset_seconds,
            Some(0)
        );
        assert_eq!(
            parse_forecast(&json!({"utc_offset_seconds": 999999})).utc_offset_seconds,
            None
        );
        assert_eq!(
            parse_air(&json!({"utc_offset_seconds": -28800})).utc_offset_seconds,
            Some(-28800)
        );
        assert_eq!(parse_air(&json!({})).utc_offset_seconds, None);
    }

    #[test]
    fn remote_timezones_across_midnight() {
        let loc = WxLocation {
            city: "Place".into(),
            ..WxLocation::default()
        };

        // 2026-12-29 18:30Z -> +9h is 2026-12-30 03:30 (Wed), -8h is 2026-12-29 10:30 (Tue).
        let now_a = utc(2026, 12, 29, 18, 30);
        let local_updated_a = fmt_clock_time(crate::timeutil::unix_to_local(now_a), true);

        let (east, east_air) = tz_fixture(Some(9 * 3600));
        let ef = build_frame_at(&east, Some(&east_air), &loc, "celsius", true, now_a);
        let ec = ef.current.as_ref().unwrap();
        assert_eq!(ec.temp, 3);
        assert!(!ec.is_day);
        assert_eq!(ef.hourly[0].hour, "03");
        assert_eq!(ef.hourly[0].time, "03");
        assert_eq!(ef.daily[0].weekday, "Wed");
        assert_eq!(ef.daily[0].day, "Wed");
        assert_eq!(ec.hi, 21);
        assert_eq!(ec.lo, 11);
        assert_eq!(ec.sunrise, "06:11");
        assert_eq!(ec.sunset, "17:21");
        assert_eq!(ef.updated_at, local_updated_a);
        assert_eq!(ef.air.as_ref().unwrap().eaqi, 27);
        assert_eq!(
            forecast_sun_window(&east, now_a),
            Some((utc(2026, 12, 29, 21, 11), utc(2026, 12, 30, 8, 21)))
        );

        let (west, west_air) = tz_fixture(Some(-8 * 3600));
        let wf = build_frame_at(&west, Some(&west_air), &loc, "celsius", true, now_a);
        let wc = wf.current.as_ref().unwrap();
        assert_eq!(wc.temp, 10);
        assert!(wc.is_day);
        assert_eq!(wf.hourly[0].hour, "10");
        assert_eq!(wf.hourly[0].time, "10");
        assert_eq!(wf.daily[0].weekday, "Tue");
        assert_eq!(wf.daily[0].day, "Tue");
        assert_eq!(wc.hi, 20);
        assert_eq!(wc.lo, 10);
        assert_eq!(wc.sunrise, "06:10");
        assert_eq!(wc.sunset, "17:20");
        assert_eq!(wf.updated_at, local_updated_a);
        assert_eq!(wf.air.as_ref().unwrap().eaqi, 10);
        assert_eq!(
            forecast_sun_window(&west, now_a),
            Some((utc(2026, 12, 29, 14, 10), utc(2026, 12, 30, 1, 20)))
        );

        // 2026-12-30 03:30Z -> +9h is 2026-12-30 12:30 (Wed), -8h is 2026-12-29 19:30 (Tue).
        let now_b = utc(2026, 12, 30, 3, 30);
        let ef2 = build_frame_at(&east, Some(&east_air), &loc, "celsius", true, now_b);
        let ec2 = ef2.current.as_ref().unwrap();
        assert_eq!(ec2.temp, 12);
        assert!(ec2.is_day);
        assert_eq!(ef2.hourly[0].hour, "12");
        assert_eq!(ef2.daily[0].weekday, "Wed");
        assert_eq!(ec2.hi, 21);
        assert_eq!(ec2.sunrise, "06:11");
        assert_eq!(ef2.air.as_ref().unwrap().eaqi, 36);

        let wf2 = build_frame_at(&west, Some(&west_air), &loc, "celsius", true, now_b);
        let wc2 = wf2.current.as_ref().unwrap();
        assert_eq!(wc2.temp, 19);
        assert!(!wc2.is_day);
        assert_eq!(wf2.hourly[0].hour, "19");
        assert_eq!(wf2.daily[0].weekday, "Tue");
        assert_eq!(wc2.hi, 20);
        assert_eq!(wc2.sunrise, "06:10");
        assert_eq!(wf2.air.as_ref().unwrap().eaqi, 19);

        // Missing sunrise for the matched day must not fall back to another day.
        let mut short = east.clone();
        short.daily.sunrise.truncate(1);
        assert_eq!(forecast_sun_window(&short, now_a), None);
    }

    #[test]
    fn same_zone_and_missing_offset_match_old_result() {
        let loc = WxLocation {
            city: "Here".into(),
            ..WxLocation::default()
        };
        let now = utc(2026, 12, 29, 18, 30);
        let local_now = crate::timeutil::unix_to_local(now);
        let local_off = local_offset_secs(now);
        let expected_day_idx = (local_now.day - 29) as usize;
        let expected_weekday = if expected_day_idx == 0 { "Tue" } else { "Wed" };
        let expected_updated = fmt_clock_time(local_now, true);

        let (same, same_air) = tz_fixture(Some(local_off));
        let (miss, miss_air) = tz_fixture(None);
        let sf = build_frame_at(&same, Some(&same_air), &loc, "celsius", true, now);
        let mf = build_frame_at(&miss, Some(&miss_air), &loc, "celsius", true, now);

        for f in [&sf, &mf] {
            let c = f.current.as_ref().unwrap();
            assert_eq!(c.temp, local_now.hour as i32);
            assert_eq!(c.is_day, (6..18).contains(&local_now.hour));
            assert_eq!(f.hourly[0].hour, format!("{:02}", local_now.hour));
            assert_eq!(f.daily[0].weekday, expected_weekday);
            assert_eq!(c.hi, 20 + expected_day_idx as i32);
            assert_eq!(c.lo, 10 + expected_day_idx as i32);
            assert_eq!(f.updated_at, expected_updated);
            assert_eq!(
                f.air.as_ref().unwrap().eaqi,
                (expected_day_idx * 24 + local_now.hour as usize) as i32
            );
        }
        assert_eq!(
            forecast_sun_window(&same, now),
            Some((
                parse_iso_time(&same.daily.sunrise[expected_day_idx])
                    .unwrap()
                    .unix_secs(),
                parse_iso_time(&same.daily.sunset[expected_day_idx])
                    .unwrap()
                    .unix_secs(),
            ))
        );
        assert_eq!(forecast_sun_window(&miss, now), None);
    }

    fn forecast_json_at(temp_c: f64, sunrise_hm: &str, sunset_hm: &str) -> String {
        let now = LocalTime::now();
        let day = format!("{:04}-{:02}-{:02}", now.year, now.month, now.day);
        let hour = format!("{day}T{:02}:00", now.hour);
        json!({
            "hourly": {
                "time": [hour],
                "temperature_2m": [temp_c],
                "weather_code": [0],
                "is_day": [1]
            },
            "daily": {
                "time": [day],
                "weather_code": [0],
                "temperature_2m_max": [temp_c + 2.0],
                "temperature_2m_min": [temp_c - 2.0],
                "sunrise": [format!("{day}T{sunrise_hm}")],
                "sunset": [format!("{day}T{sunset_hm}")]
            }
        })
        .to_string()
    }

    fn spawn_weather(
        fetch: WxFetch,
        intervals: WxIntervals,
    ) -> (
        Arc<WxState>,
        Arc<crate::statestream::TopicSubscriber>,
        thread::JoinHandle<()>,
    ) {
        let quit = Arc::new(AtomicBool::new(false));
        let s = Arc::new(WxState::new_with_intervals(
            StateTopic::new_state(),
            fetch,
            quit,
            intervals,
        ));
        let sub = s.topic.subscribe();
        let sr = s.clone();
        let h = thread::spawn(move || sr.run());
        (s, sub, h)
    }

    fn stop_weather(
        s: &WxState,
        sub: &Arc<crate::statestream::TopicSubscriber>,
        h: thread::JoinHandle<()>,
    ) {
        s.quit.store(true, Ordering::SeqCst);
        s.signal_wake();
        h.join().unwrap();
        s.topic.unsubscribe(sub);
    }

    #[test]
    fn place_changed_during_lookup_keeps_new_place() {
        let (entered_tx, entered_rx) = std::sync::mpsc::channel();
        let (release_tx, release_rx) = std::sync::mpsc::channel();
        let entered_tx = StdMutex::new(Some(entered_tx));
        let release_rx = StdMutex::new(release_rx);
        let seen = Arc::new(StdMutex::new(Vec::<String>::new()));
        let seen_f = seen.clone();
        let new_forecast = forecast_json_at(19.0, "06:00", "18:00");
        let fetch: WxFetch = Arc::new(move |url: &str| {
            seen_f.lock().unwrap().push(url.to_string());
            if url.contains("name=OldCity") {
                if let Some(tx) = entered_tx.lock().unwrap().take() {
                    let _ = tx.send(());
                }
                let _ = release_rx.lock().unwrap().recv_timeout(Duration::from_secs(1));
                Ok((
                    200,
                    br#"{"results":[{"name":"OldCity","admin1":"","country":"X","latitude":10.0,"longitude":20.0}]}"#
                        .to_vec(),
                ))
            } else if url.contains("name=NewCity") {
                Ok((
                    200,
                    br#"{"results":[{"name":"NewCity","admin1":"","country":"Y","latitude":52.5,"longitude":13.4}]}"#
                        .to_vec(),
                ))
            } else if url.contains("api.open-meteo.com/v1/forecast") && url.contains("latitude=52.5")
            {
                Ok((200, new_forecast.as_bytes().to_vec()))
            } else {
                Err(format!("unexpected url: {url}"))
            }
        });
        let (s, sub, h) = spawn_weather(fetch, WxIntervals::default());
        s.configure(WxConfig {
            query: "OldCity".into(),
            unit: "celsius".into(),
            ..WxConfig::default()
        });
        entered_rx.recv_timeout(Duration::from_secs(1)).unwrap();
        s.configure(WxConfig {
            query: "NewCity".into(),
            unit: "celsius".into(),
            ..WxConfig::default()
        });
        release_tx.send(()).unwrap();

        let frame: Value =
            serde_json::from_slice(&sub.recv_timeout(Duration::from_secs(1)).expect("new frame"))
                .unwrap();
        assert_eq!(frame["status"], "loaded");
        assert_eq!(frame["city"], "NewCity");
        assert_eq!(
            lock_or_recover(&s.mu).loc.as_ref().map(|l| l.city.as_str()),
            Some("NewCity")
        );
        thread::sleep(Duration::from_millis(50));
        assert!(sub.try_recv().is_none(), "old place must not publish later");
        assert!(
            !seen.lock().unwrap().iter().any(|u| u.contains("latitude=10")),
            "old place forecast must not be fetched"
        );
        stop_weather(&s, &sub, h);
    }

    #[test]
    fn place_changed_inside_fetch_drops_old_frame_and_sun() {
        let _g = test_lock();
        let (new_entered_tx, new_entered_rx) = std::sync::mpsc::channel();
        let (new_release_tx, new_release_rx) = std::sync::mpsc::channel();
        let new_entered_tx = StdMutex::new(Some(new_entered_tx));
        let new_release_rx = StdMutex::new(new_release_rx);
        let s_slot: Arc<StdMutex<Option<Arc<WxState>>>> = Arc::new(StdMutex::new(None));
        let s_f = s_slot.clone();
        let old_forecast = forecast_json_at(10.0, "03:11", "19:22");
        let new_forecast = forecast_json_at(20.0, "06:15", "18:45");
        let fetch: WxFetch = Arc::new(move |url: &str| {
            if url.contains("api.open-meteo.com/v1/forecast") && url.contains("latitude=10") {
                let st = s_f.lock().unwrap().clone();
                if let Some(st) = st {
                    st.configure(WxConfig {
                        lat: 52.5,
                        lon: 13.4,
                        unit: "fahrenheit".into(),
                        clock24: true,
                        ..WxConfig::default()
                    });
                }
                Ok((200, old_forecast.as_bytes().to_vec()))
            } else if url.contains("api.open-meteo.com/v1/forecast") && url.contains("latitude=52.5")
            {
                if let Some(tx) = new_entered_tx.lock().unwrap().take() {
                    let _ = tx.send(());
                }
                let _ = new_release_rx
                    .lock()
                    .unwrap()
                    .recv_timeout(Duration::from_secs(1));
                Ok((200, new_forecast.as_bytes().to_vec()))
            } else {
                Err(format!("skip: {url}"))
            }
        });
        let (s, sub, h) = spawn_weather(fetch, WxIntervals::default());
        *s_slot.lock().unwrap() = Some(s.clone());
        s.configure(WxConfig {
            lat: 10.0,
            lon: 20.0,
            unit: "celsius".into(),
            clock24: true,
            ..WxConfig::default()
        });
        new_entered_rx.recv_timeout(Duration::from_secs(1)).unwrap();
        assert!(sub.try_recv().is_none(), "old frame must not be published");
        assert!(!s.sun.window_observed(), "old sun must not be observed");
        new_release_tx.send(()).unwrap();

        let frame: Value =
            serde_json::from_slice(&sub.recv_timeout(Duration::from_secs(1)).expect("new frame"))
                .unwrap();
        assert_eq!(frame["status"], "loaded");
        assert_eq!(frame["location"], "52.5, 13.4");
        assert_eq!(frame["current"]["temperature"], "68\u{00b0}F");
        let (sr, ss, observed) = s.sun.window();
        assert_eq!((sr.hour, sr.min, ss.hour, ss.min, observed), (6, 15, 18, 45, true));
        thread::sleep(Duration::from_millis(50));
        assert!(sub.try_recv().is_none());
        stop_weather(&s, &sub, h);
        *s_slot.lock().unwrap() = None;
    }

    #[test]
    fn unit_changed_during_air_drops_old_frame_and_sun() {
        let _g = test_lock();
        let (new_entered_tx, new_entered_rx) = std::sync::mpsc::channel();
        let (new_release_tx, new_release_rx) = std::sync::mpsc::channel();
        let new_entered_tx = StdMutex::new(Some(new_entered_tx));
        let new_release_rx = StdMutex::new(new_release_rx);
        let s_slot: Arc<StdMutex<Option<Arc<WxState>>>> = Arc::new(StdMutex::new(None));
        let s_f = s_slot.clone();
        let forecast_calls = Arc::new(std::sync::atomic::AtomicUsize::new(0));
        let fc_f = forecast_calls.clone();
        let old_forecast = forecast_json_at(20.0, "03:11", "19:22");
        let new_forecast = forecast_json_at(20.0, "06:15", "18:45");
        let fetch: WxFetch = Arc::new(move |url: &str| {
            if url.contains("api.open-meteo.com/v1/forecast") {
                let n = fc_f.fetch_add(1, Ordering::SeqCst) + 1;
                if n == 1 {
                    Ok((200, old_forecast.as_bytes().to_vec()))
                } else {
                    if let Some(tx) = new_entered_tx.lock().unwrap().take() {
                        let _ = tx.send(());
                    }
                    let _ = new_release_rx
                        .lock()
                        .unwrap()
                        .recv_timeout(Duration::from_secs(1));
                    Ok((200, new_forecast.as_bytes().to_vec()))
                }
            } else if url.contains("air-quality-api.open-meteo.com") {
                let st = s_f.lock().unwrap().clone();
                if let Some(st) = st {
                    st.configure(WxConfig {
                        lat: 52.5,
                        lon: 13.4,
                        unit: "fahrenheit".into(),
                        clock24: true,
                        ..WxConfig::default()
                    });
                }
                Err("skip air".into())
            } else {
                Err(format!("unexpected url: {url}"))
            }
        });
        let (s, sub, h) = spawn_weather(fetch, WxIntervals::default());
        *s_slot.lock().unwrap() = Some(s.clone());
        s.configure(WxConfig {
            lat: 52.5,
            lon: 13.4,
            unit: "celsius".into(),
            clock24: true,
            ..WxConfig::default()
        });
        new_entered_rx.recv_timeout(Duration::from_secs(1)).unwrap();
        assert!(sub.try_recv().is_none(), "stale unit frame must not publish");
        assert!(!s.sun.window_observed(), "stale sun must not be observed");
        new_release_tx.send(()).unwrap();

        let frame: Value =
            serde_json::from_slice(&sub.recv_timeout(Duration::from_secs(1)).expect("new frame"))
                .unwrap();
        assert_eq!(frame["status"], "loaded");
        assert_eq!(frame["current"]["temperature"], "68\u{00b0}F");
        let (sr, ss, observed) = s.sun.window();
        assert_eq!((sr.hour, sr.min, ss.hour, ss.min, observed), (6, 15, 18, 45, true));
        stop_weather(&s, &sub, h);
        *s_slot.lock().unwrap() = None;
    }

    #[test]
    fn not_found_waits_for_configure_or_wake() {
        let unknown_calls = Arc::new(std::sync::atomic::AtomicUsize::new(0));
        let uc_f = unknown_calls.clone();
        let (lookup_tx, lookup_rx) = std::sync::mpsc::channel();
        let lookup_tx = StdMutex::new(lookup_tx);
        let berlin_forecast = forecast_json_at(15.0, "06:00", "18:00");
        let fetch: WxFetch = Arc::new(move |url: &str| {
            if url.contains("name=NoSuchPlace") {
                let n = uc_f.fetch_add(1, Ordering::SeqCst) + 1;
                let _ = lookup_tx.lock().unwrap().send(n);
                Ok((200, br#"{"results":[]}"#.to_vec()))
            } else if url.contains("name=Berlin") {
                Ok((
                    200,
                    br#"{"results":[{"name":"Berlin","admin1":"Berlin","country":"Germany","latitude":52.5,"longitude":13.4}]}"#
                        .to_vec(),
                ))
            } else if url.contains("api.open-meteo.com/v1/forecast") {
                Ok((200, berlin_forecast.as_bytes().to_vec()))
            } else {
                Err(format!("skip: {url}"))
            }
        });
        let intervals = WxIntervals {
            poll: WX_POLL_INTERVAL,
            recover: Duration::from_millis(20),
            retry_base: Duration::from_millis(5),
            rate_wait: Duration::from_millis(20),
        };
        let (s, sub, h) = spawn_weather(fetch, intervals);
        s.configure(WxConfig {
            query: "NoSuchPlace".into(),
            unit: "celsius".into(),
            ..WxConfig::default()
        });
        let err: Value =
            serde_json::from_slice(&sub.recv_timeout(Duration::from_secs(1)).expect("error frame"))
                .unwrap();
        assert_eq!(err["status"], "error");
        assert_eq!(err["errorKind"], WX_ERR_LOCATION_NOT_FOUND);
        assert_eq!(lookup_rx.recv_timeout(Duration::from_secs(1)).unwrap(), 1);
        thread::sleep(Duration::from_millis(150));
        assert_eq!(unknown_calls.load(Ordering::SeqCst), 1);

        // Waking explicitly (e.g. weather.retry after resume) must still re-run the lookup.
        s.signal_wake();
        assert_eq!(lookup_rx.recv_timeout(Duration::from_secs(1)).unwrap(), 2);
        thread::sleep(Duration::from_millis(100));
        assert_eq!(unknown_calls.load(Ordering::SeqCst), 2);

        s.configure(WxConfig {
            query: "Berlin".into(),
            unit: "celsius".into(),
            ..WxConfig::default()
        });
        let frame: Value =
            serde_json::from_slice(&sub.recv_timeout(Duration::from_secs(1)).expect("berlin frame"))
                .unwrap();
        assert_eq!(frame["status"], "loaded");
        assert_eq!(frame["city"], "Berlin");
        stop_weather(&s, &sub, h);
    }

    #[test]
    fn network_error_is_retried() {
        let forecast_calls = Arc::new(std::sync::atomic::AtomicUsize::new(0));
        let fc_f = forecast_calls.clone();
        let forecast = forecast_json_at(18.0, "06:00", "18:00");
        let fetch: WxFetch = Arc::new(move |url: &str| {
            if url.contains("api.open-meteo.com/v1/forecast") {
                let n = fc_f.fetch_add(1, Ordering::SeqCst) + 1;
                if n <= 3 {
                    Err("down".into())
                } else {
                    Ok((200, forecast.as_bytes().to_vec()))
                }
            } else {
                Err(format!("skip: {url}"))
            }
        });
        let intervals = WxIntervals {
            poll: WX_POLL_INTERVAL,
            recover: Duration::from_millis(150),
            retry_base: Duration::from_millis(10),
            rate_wait: Duration::from_millis(20),
        };
        let (s, sub, h) = spawn_weather(fetch, intervals);
        s.configure(WxConfig {
            lat: 52.5,
            lon: 13.4,
            unit: "celsius".into(),
            ..WxConfig::default()
        });
        let err: Value =
            serde_json::from_slice(&sub.recv_timeout(Duration::from_secs(1)).expect("error frame"))
                .unwrap();
        assert_eq!(err["status"], "error");
        assert_eq!(err["errorKind"], WX_ERR_NETWORK);

        let frame: Value =
            serde_json::from_slice(&sub.recv_timeout(Duration::from_secs(1)).expect("healed frame"))
                .unwrap();
        assert_eq!(frame["status"], "loaded");
        assert_eq!(frame["location"], "52.5, 13.4");
        assert_eq!(forecast_calls.load(Ordering::SeqCst), 4);
        stop_weather(&s, &sub, h);
    }
}
