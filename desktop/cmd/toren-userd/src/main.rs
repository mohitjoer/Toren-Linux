mod quote;

use serde::de::DeserializeOwned;
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::collections::HashMap;
use std::env;
use std::fs;
use std::io::{self, BufRead, BufReader, Write};
use std::ffi::OsString;
use std::os::fd::AsRawFd;
use std::os::raw::{c_int, c_short, c_ulong};
use std::os::unix::ffi::OsStrExt;
use std::os::unix::fs::{OpenOptionsExt, PermissionsExt};
use std::os::unix::net::{UnixListener, UnixStream};
use std::path::{Path, PathBuf};
use std::process::{Command, Stdio, ExitCode};
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::sync::{Arc, Mutex, RwLock};
use std::thread;
use std::time::{Duration, SystemTime};

const SYS_SOCKET_PATH: &str = "/run/toren/sysd.sock";
const USAGE: &str = "Usage: toren-userd\n\nToren's per-user settings daemon, run by the session's runit service\n(~/.config/service/toren-userd). It listens on $XDG_RUNTIME_DIR/toren-user.sock.\nIt takes no arguments.";

static SIGNAL_RECEIVED: AtomicBool = AtomicBool::new(false);
static NEXT_CLIENT_ID: AtomicU64 = AtomicU64::new(1);

// These are provided by libc on the Linux systems where toren-userd runs.
extern "C" {
    fn getuid() -> u32;
    fn signal(signum: c_int, handler: usize) -> usize;
    fn poll(fds: *mut PollFd, count: c_ulong, timeout_ms: c_int) -> c_int;
    fn flock(fd: c_int, operation: c_int) -> c_int;
}

#[repr(C)]
struct PollFd {
    fd: c_int,
    events: c_short,
    revents: c_short,
}

extern "C" fn record_signal(_: c_int) {
    SIGNAL_RECEIVED.store(true, Ordering::Relaxed);
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(default)]
struct ShellConfig {
    #[serde(rename = "theme")]
    theme: String,
    #[serde(rename = "icon_theme")]
    icon_theme: String,
    // The modern font fields are preferred when set by the Settings UI.
    #[serde(rename = "fontFamily")]
    font_family: String,
    #[serde(rename = "fontSize")]
    font_size: i64,
    // Legacy fields remain in shell.json for older clients.
    #[serde(rename = "font_name")]
    font_name: String,
    #[serde(rename = "font_size")]
    font_size_legacy: i64,
    #[serde(rename = "dark_mode")]
    dark_mode: bool,
    #[serde(rename = "border_radius")]
    border_radius: i64,
    #[serde(rename = "gaps_in")]
    gaps_in: i64,
    #[serde(rename = "gaps_out")]
    gaps_out: i64,
    #[serde(rename = "power_mode")]
    power_mode: String,
}

impl ShellConfig {
    /// The settings that apply_all_settings hands to other programs.
    fn look(&self) -> (&str, &str, &str, i64, &str, i64, bool) {
        (
            &self.theme,
            &self.icon_theme,
            &self.font_family,
            self.font_size,
            &self.font_name,
            self.font_size_legacy,
            self.dark_mode,
        )
    }
}

impl Default for ShellConfig {
    fn default() -> Self {
        Self {
            theme: "Adwaita-dark".to_owned(),
            icon_theme: "Papirus-Dark".to_owned(),
            font_family: String::new(),
            font_size: 10,
            font_name: "Inter".to_owned(),
            font_size_legacy: 0,
            dark_mode: true,
            border_radius: 8,
            gaps_in: 4,
            gaps_out: 8,
            power_mode: "balanced".to_owned(),
        }
    }
}

#[derive(Debug, Deserialize)]
struct UserIPCRequest {
    #[serde(default)]
    action: String,
    #[serde(default)]
    payload: RequestPayload,
}

#[derive(Debug)]
enum RequestPayload {
    Missing,
    Null,
    Value(Value),
}

impl Default for RequestPayload {
    fn default() -> Self {
        Self::Missing
    }
}

impl<'de> Deserialize<'de> for RequestPayload {
    fn deserialize<D>(deserializer: D) -> Result<Self, D::Error>
    where
        D: serde::Deserializer<'de>,
    {
        let value = Value::deserialize(deserializer)?;
        if value.is_null() {
            Ok(Self::Null)
        } else {
            Ok(Self::Value(value))
        }
    }
}

#[derive(Debug, Serialize)]
struct UserIPCResponse {
    status: String,
    #[serde(skip_serializing_if = "String::is_empty")]
    message: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    data: Option<Value>,
}

impl UserIPCResponse {
    fn ok_message(message: &str) -> Self {
        Self { status: "ok".to_owned(), message: message.to_owned(), data: None }
    }

    fn ok_data(data: Value) -> Self {
        Self { status: "ok".to_owned(), message: String::new(), data: Some(data) }
    }

    fn error(message: impl Into<String>) -> Self {
        Self { status: "error".to_owned(), message: message.into(), data: None }
    }
}

struct UserDaemon {
    config_dir: PathBuf,
    config_path: PathBuf,
    user_socket: PathBuf,
    sys_socket_path: PathBuf,
    config: RwLock<ShellConfig>,
    clients: Mutex<HashMap<u64, UnixStream>>,
    apply_external_settings: bool,
}

impl UserDaemon {
    fn from_environment(user_socket: PathBuf) -> Self {
        let config_home = env_value("XDG_CONFIG_HOME");
        let config_home = if config_home.is_empty() {
            PathBuf::from(env_value("HOME")).join(".config")
        } else {
            PathBuf::from(config_home)
        };
        Self::with_paths(
            config_home.join("toren"),
            user_socket,
            PathBuf::from(SYS_SOCKET_PATH),
            true,
        )
    }

    fn with_paths(
        config_dir: PathBuf,
        user_socket: PathBuf,
        sys_socket_path: PathBuf,
        apply_external_settings: bool,
    ) -> Self {
        Self {
            config_path: config_dir.join("shell.json"),
            config_dir,
            user_socket,
            sys_socket_path,
            config: RwLock::new(ShellConfig::default()),
            clients: Mutex::new(HashMap::new()),
            apply_external_settings,
        }
    }

    fn init_paths(&self) {
        let _ = fs::create_dir_all(&self.config_dir);
    }

    fn load_config(&self) {
        let mut config = ShellConfig::default();
        match fs::read(&self.config_path) {
            Ok(data) => match serde_json::from_slice::<Value>(&data) {
                Ok(value) => config = config_from_value(value),
                // Not readable as JSON: keep what is in use rather than apply defaults.
                Err(_) => return,
            },
            Err(err) if err.kind() == io::ErrorKind::NotFound => {
                let _lock = lock_config(&self.config_path);
                // toren-shell may have written it by now; the watcher then reads it.
                if self.config_path.exists() {
                    return;
                }
                if let Ok(data) = serde_json::to_vec_pretty(&config) {
                    let _ = write_atomic(&self.config_path, &data);
                }
            }
            Err(_) => return,
        }
        *self.config.write().unwrap() = config;
    }

    fn watch_config_file(self: Arc<Self>) {
        let mut last_modified = SystemTime::UNIX_EPOCH;
        loop {
            thread::sleep(Duration::from_secs(1));
            let Ok(modified) = fs::metadata(&self.config_path).and_then(|metadata| metadata.modified()) else {
                continue;
            };
            if modified > last_modified {
                last_modified = modified;
                let before = self.config.read().unwrap().clone();
                self.load_config();
                if self.config.read().unwrap().look() != before.look() {
                    self.apply_all_settings();
                }
                let config = self.config.read().unwrap().clone();
                self.broadcast_event("config_updated", &config);
            }
        }
    }

    fn apply_all_settings(&self) {
        let config = self.config.read().unwrap().clone();
        if !self.apply_external_settings {
            return;
        }

        // Write the GTK 3 and GTK 4 settings files.
        let mut font_name = config.font_name.clone();
        let mut font_size = config.font_size;
        if !config.font_family.is_empty() {
            font_name = config.font_family.clone();
        }
        if config.font_size > 0 {
            font_size = config.font_size;
        } else if config.font_size_legacy > 0 {
            font_size = config.font_size_legacy;
        }
        let gtk_settings = format!(
            "[Settings]\ngtk-theme-name={}\ngtk-icon-theme-name={}\ngtk-font-name={} {}\ngtk-application-prefer-dark-theme={}\n",
            config.theme,
            config.icon_theme,
            font_name,
            font_size,
            i32::from(config.dark_mode)
        );
        let home = PathBuf::from(env_value("HOME"));
        for directory in [home.join(".config/gtk-3.0"), home.join(".config/gtk-4.0")] {
            let _ = fs::create_dir_all(&directory);
            let _ = fs::write(directory.join("settings.ini"), gtk_settings.as_bytes());
        }

        // Update GSettings when the utility is installed.
        run_quiet(
            "gsettings",
            &["set", "org.gnome.desktop.interface", "gtk-theme", &config.theme],
        );
        run_quiet(
            "gsettings",
            &["set", "org.gnome.desktop.interface", "icon-theme", &config.icon_theme],
        );
        run_quiet(
            "gsettings",
            &[
                "set",
                "org.gnome.desktop.interface",
                "font-name",
                &format!("{font_name} {font_size}"),
            ],
        );
        run_quiet(
            "gsettings",
            &[
                "set",
                "org.gnome.desktop.interface",
                "color-scheme",
                if config.dark_mode { "prefer-dark" } else { "default" },
            ],
        );

        // Gaps and corners are not sent to Hyprland from here: decoration.lua and
        // Settings own them, and this would undo the user's choice on every change.

        // Nor the power profile: toren-shell keeps the user's choice, and sending the
        // one in shell.json here ended Power saver whenever any setting changed.
    }

    fn send_power_mode(&self, power_mode: String) {
        let socket_path = self.sys_socket_path.clone();
        thread::spawn(move || {
            let _ = forward_to_sysd(
                &json!({ "action": "set_power_profile", "profile": power_mode }),
                &socket_path,
            );
        });
    }

    /// Writes the given settings and leaves the rest of shell.json as it is: most
    /// of its keys belong to toren-shell and are unknown here.
    fn save_settings(&self, changes: &[(&str, Value)]) -> io::Result<()> {
        if changes.is_empty() {
            return Ok(());
        }
        let _lock = lock_config(&self.config_path)?;
        let mut object = match fs::read(&self.config_path) {
            Ok(data) => serde_json::from_slice::<serde_json::Map<String, Value>>(&data)?,
            Err(err) if err.kind() == io::ErrorKind::NotFound => serde_json::Map::new(),
            Err(err) => return Err(err),
        };
        for (name, value) in changes {
            let key = object
                .keys()
                .find(|key| key.eq_ignore_ascii_case(name))
                .cloned()
                .unwrap_or_else(|| name.to_string());
            object.insert(key, value.clone());
        }
        write_atomic(&self.config_path, &serde_json::to_vec_pretty(&object)?)
    }

    fn process_request_line(&self, line: &[u8]) -> UserIPCResponse {
        match serde_json::from_slice::<UserIPCRequest>(line) {
            Ok(request) => self.handle_request(request),
            Err(_) => UserIPCResponse::error("invalid JSON"),
        }
    }

    fn handle_request(&self, request: UserIPCRequest) -> UserIPCResponse {
        match request.action.as_str() {
            "get_config" => {
                let config = self.config.read().unwrap().clone();
                UserIPCResponse::ok_data(serde_json::to_value(config).unwrap_or(Value::Null))
            }
            "set_theme" => {
                let update = match request.payload {
                    RequestPayload::Null => Ok(ThemeUpdate::default()),
                    RequestPayload::Value(payload) => serde_json::from_value::<ThemeUpdate>(payload),
                    RequestPayload::Missing => return UserIPCResponse::error("bad payload"),
                };
                let Ok(update) = update else {
                    return UserIPCResponse::error("bad payload");
                };
                {
                    let mut config = self.config.write().unwrap();
                    let mut changes = Vec::new();
                    if !update.theme.is_empty() {
                        changes.push(("theme", json!(update.theme)));
                    }
                    if let Some(dark_mode) = update.dark_mode {
                        changes.push(("dark_mode", json!(dark_mode)));
                    }
                    if !update.power_mode.is_empty() {
                        changes.push(("power_mode", json!(update.power_mode)));
                    }
                    if let Err(err) = self.save_settings(&changes) {
                        return UserIPCResponse::error(format!("could not save the settings: {err}"));
                    }
                    if !update.theme.is_empty() {
                        config.theme = update.theme;
                    }
                    if let Some(dark_mode) = update.dark_mode {
                        config.dark_mode = dark_mode;
                    }
                    if !update.power_mode.is_empty() {
                        config.power_mode = update.power_mode.clone();
                        self.send_power_mode(update.power_mode);
                    }
                }
                self.apply_all_settings();
                UserIPCResponse::ok_message("theme updated")
            }
            "sys_hardware" => match forward_to_sysd(&json!({ "action": "hardware_scan" }), &self.sys_socket_path) {
                Ok(response) => UserIPCResponse::ok_data(response),
                Err(error) => UserIPCResponse::error(error),
            },
            "sys_power" => {
                let update = match request.payload {
                    RequestPayload::Value(payload) => {
                        serde_json::from_value::<PowerUpdate>(payload).unwrap_or_default()
                    }
                    RequestPayload::Missing | RequestPayload::Null => PowerUpdate::default(),
                };
                match forward_to_sysd(
                    &json!({
                        "action": "set_power_profile",
                        "profile": update.profile
                    }),
                    &self.sys_socket_path,
                ) {
                    Ok(response) => UserIPCResponse::ok_data(response),
                    Err(error) => UserIPCResponse::error(error),
                }
            }
            _ => UserIPCResponse::error(format!("unknown action: {}", request.action)),
        }
    }

    fn telemetry_loop(self: Arc<Self>) {
        loop {
            thread::sleep(Duration::from_secs(3));
            if self.clients.lock().unwrap().is_empty() {
                continue;
            }
            self.broadcast_event(
                "telemetry",
                &json!({ "time": local_time_hhmm(), "battery": read_battery() }),
            );
        }
    }

    fn broadcast_event<T: Serialize>(&self, event: &str, payload: &T) {
        let Ok(mut data) = serde_json::to_vec(&json!({ "event": event, "payload": payload })) else {
            return;
        };
        data.push(b'\n');
        let mut clients = self.clients.lock().unwrap();
        clients.retain(|_, client| client.write_all(&data).is_ok());
    }

    fn handle_client(self: Arc<Self>, id: u64, mut connection: UnixStream) {
        let Ok(reader_connection) = connection.try_clone() else {
            self.clients.lock().unwrap().remove(&id);
            return;
        };
        let mut reader = BufReader::new(reader_connection);
        loop {
            let mut line = Vec::new();
            let Ok(count) = reader.read_until(b'\n', &mut line) else {
                break;
            };
            // Go's ReadBytes returns an error with a partial final line, which its
            // caller discards. Process only complete newline-terminated requests.
            if count == 0 || line.last() != Some(&b'\n') {
                break;
            }
            let response = self.process_request_line(&line);
            let Ok(mut data) = serde_json::to_vec(&response) else {
                continue;
            };
            data.push(b'\n');
            if connection.write_all(&data).is_err() {
                break;
            }
        }
        self.clients.lock().unwrap().remove(&id);
    }

    fn run_server(self: &Arc<Self>) -> io::Result<()> {
        let _ = fs::remove_file(&self.user_socket);
        let listener = UnixListener::bind(&self.user_socket)?;
        let _ = fs::set_permissions(&self.user_socket, fs::Permissions::from_mode(0o600));
        listener.set_nonblocking(true)?;

        SIGNAL_RECEIVED.store(false, Ordering::Relaxed);
        unsafe {
            let handler = record_signal as *const () as usize;
            let _ = signal(2, handler); // SIGINT
            let _ = signal(15, handler); // SIGTERM
        }

        println!("toren-userd: listening on {}", self.user_socket.display());
        loop {
            if SIGNAL_RECEIVED.load(Ordering::Relaxed) {
                break;
            }
            match listener.accept() {
                Ok((connection, _)) => {
                    let id = NEXT_CLIENT_ID.fetch_add(1, Ordering::Relaxed);
                    if let Ok(client_copy) = connection.try_clone() {
                        self.clients.lock().unwrap().insert(id, client_copy);
                    }
                    let daemon = Arc::clone(self);
                    thread::spawn(move || daemon.handle_client(id, connection));
                }
                Err(error) if error.kind() == io::ErrorKind::WouldBlock => {
                    // Until a client connects. A signal ends the wait early; the second
                    // covers one that arrives just before the wait starts.
                    let mut fd = PollFd { fd: listener.as_raw_fd(), events: 1, revents: 0 };
                    unsafe {
                        poll(&mut fd, 1, 1000);
                    }
                }
                Err(_) => break,
            }
        }
        drop(listener);
        let _ = fs::remove_file(&self.user_socket);
        Ok(())
    }
}

#[derive(Default, Deserialize)]
#[serde(default)]
struct ThemeUpdate {
    theme: String,
    dark_mode: Option<bool>,
    power_mode: String,
}

#[derive(Default, Deserialize)]
#[serde(default)]
struct PowerUpdate {
    profile: String,
}

enum CliAction {
    Run,
    Help,
    Error { message: String, exit_code: u8 },
}

fn parse_cli(args: &[OsString]) -> CliAction {
    match args.first().map(|argument| argument.as_os_str().as_bytes()) {
        None => CliAction::Run,
        Some(b"-h" | b"--help" | b"help") => CliAction::Help,
        Some(argument) => {
            let quoted = quote::go_quote_bytes(argument);
            CliAction::Error {
                message: format!(
                    "toren-userd: takes no arguments (got {quoted}); --help explains"
                ),
                exit_code: 2,
            }
        }
    }
}

fn get_user_socket_path() -> PathBuf {
    let runtime_dir = env_value("XDG_RUNTIME_DIR");
    if runtime_dir.is_empty() {
        let uid = unsafe { getuid() };
        PathBuf::from(format!("/run/user/{uid}")).join("toren-user.sock")
    } else {
        PathBuf::from(runtime_dir).join("toren-user.sock")
    }
}

fn env_value(name: &str) -> String {
    env::var(name).unwrap_or_default()
}

/// Replaces a file in one step, so a reader never sees half of it. A symlink
/// keeps pointing at the same file.
/// Takes the lock toren-shell takes around its changes to shell.json. It is held
/// until the file is dropped.
fn lock_config(path: &Path) -> io::Result<fs::File> {
    const LOCK_EX: c_int = 2;
    let mut name = path.as_os_str().to_owned();
    name.push(".lock");
    let file = fs::OpenOptions::new()
        .create(true)
        .truncate(false)
        .write(true)
        .mode(0o600)
        .open(name)?;
    while unsafe { flock(file.as_raw_fd(), LOCK_EX) } != 0 {
        let err = io::Error::last_os_error();
        if err.kind() != io::ErrorKind::Interrupted {
            return Err(err);
        }
    }
    Ok(file)
}

fn write_atomic(path: &Path, data: &[u8]) -> io::Result<()> {
    static SEQ: AtomicU64 = AtomicU64::new(0);
    let path = fs::canonicalize(path).unwrap_or_else(|_| path.to_owned());
    let mode = fs::metadata(&path).map_or(0o644, |m| m.permissions().mode() & 0o777);
    let tmp = path.with_file_name(format!(
        ".shell.json.{}-{}",
        std::process::id(),
        SEQ.fetch_add(1, Ordering::Relaxed)
    ));
    let result = (|| {
        let mut file = fs::File::create(&tmp)?;
        file.write_all(data)?;
        file.set_permissions(fs::Permissions::from_mode(mode))?;
        file.sync_all()?;
        fs::rename(&tmp, &path)
    })();
    if result.is_err() {
        let _ = fs::remove_file(&tmp);
    }
    result
}

fn config_from_value(value: Value) -> ShellConfig {
    let mut config = ShellConfig::default();
    let Value::Object(object) = value else {
        return config;
    };
    update_config_field(&object, "theme", &mut config.theme);
    update_config_field(&object, "icon_theme", &mut config.icon_theme);
    update_config_field(&object, "fontFamily", &mut config.font_family);
    update_config_field(&object, "fontSize", &mut config.font_size);
    update_config_field(&object, "font_name", &mut config.font_name);
    update_config_field(&object, "font_size", &mut config.font_size_legacy);
    update_config_field(&object, "dark_mode", &mut config.dark_mode);
    update_config_field(&object, "border_radius", &mut config.border_radius);
    update_config_field(&object, "gaps_in", &mut config.gaps_in);
    update_config_field(&object, "gaps_out", &mut config.gaps_out);
    update_config_field(&object, "power_mode", &mut config.power_mode);
    config
}

fn update_config_field<T: DeserializeOwned>(
    object: &serde_json::Map<String, Value>,
    name: &str,
    destination: &mut T,
) {
    let Some(value) = object
        .iter()
        .find(|(key, _)| key.eq_ignore_ascii_case(name))
        .map(|(_, value)| value)
    else {
        return;
    };
    // Go's encoding/json leaves non-pointer fields untouched for JSON null and
    // continues decoding other fields after a type mismatch.
    if !value.is_null() {
        if let Ok(parsed) = serde_json::from_value(value.clone()) {
            *destination = parsed;
        }
    }
}

fn run_quiet(program: &str, args: &[&str]) {
    let _ = Command::new(program)
        .args(args)
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status();
}

fn forward_to_sysd(request: &Value, socket_path: &Path) -> Result<Value, String> {
    let mut connection = UnixStream::connect(socket_path)
        .map_err(|error| format!("cannot connect to toren-sysd: {error}"))?;
    let mut data = serde_json::to_vec(request).map_err(|error| error.to_string())?;
    data.push(b'\n');
    connection.write_all(&data).map_err(|error| error.to_string())?;

    let mut line = Vec::new();
    BufReader::new(connection)
        .read_until(b'\n', &mut line)
        .map_err(|error| error.to_string())?;
    let response: Value = serde_json::from_slice(&line).map_err(|error| error.to_string())?;
    if response.is_object() || response.is_null() {
        Ok(response)
    } else {
        Err("sysd response must be a JSON object".to_owned())
    }
}

fn local_time_hhmm() -> String {
    if let Ok(output) = Command::new("date")
        .arg("+%H:%M")
        .stdin(Stdio::null())
        .stderr(Stdio::null())
        .output()
    {
        if output.status.success() {
            return String::from_utf8_lossy(&output.stdout).trim().to_owned();
        }
    }
    "00:00".to_owned()
}

fn read_battery() -> String {
    fs::read_to_string("/sys/class/power_supply/BAT0/capacity")
        .map(|capacity| format!("{}%", capacity.trim()))
        .unwrap_or_else(|_| "AC".to_owned())
}

fn main() -> ExitCode {
    let args: Vec<OsString> = env::args_os().skip(1).collect();
    match parse_cli(&args) {
        CliAction::Help => {
            println!("{USAGE}");
            return ExitCode::SUCCESS;
        }
        CliAction::Error { message, exit_code } => {
            eprintln!("{message}");
            return ExitCode::from(exit_code);
        }
        CliAction::Run => {}
    }

    let daemon = Arc::new(UserDaemon::from_environment(get_user_socket_path()));
    daemon.init_paths();
    daemon.load_config();
    // Only for an account that has no look yet. The Dark Mode button and other programs
    // change it in gsettings, and applying shell.json at each login undid that.
    if !PathBuf::from(env_value("HOME")).join(".config/gtk-3.0/settings.ini").exists() {
        daemon.apply_all_settings();
    }

    let watcher = Arc::clone(&daemon);
    thread::spawn(move || watcher.watch_config_file());
    let telemetry = Arc::clone(&daemon);
    thread::spawn(move || telemetry.telemetry_loop());

    if let Err(error) = daemon.run_server() {
        eprintln!(
            "toren-userd: failed to listen on {}: {error}",
            daemon.user_socket.display()
        );
        return ExitCode::FAILURE;
    }
    ExitCode::SUCCESS
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::atomic::{AtomicU64, Ordering};

    static TEMP_ID: AtomicU64 = AtomicU64::new(1);

    struct TestDirectory(PathBuf);

    impl TestDirectory {
        fn new() -> Self {
            let id = TEMP_ID.fetch_add(1, Ordering::Relaxed);
            let path = env::temp_dir().join(format!("toren-userd-test-{}-{id}", std::process::id()));
            let _ = fs::remove_dir_all(&path);
            fs::create_dir_all(&path).unwrap();
            Self(path)
        }
    }

    impl Drop for TestDirectory {
        fn drop(&mut self) {
            let _ = fs::remove_dir_all(&self.0);
        }
    }

    fn test_daemon(root: &Path, sys_socket: &Path) -> UserDaemon {
        UserDaemon::with_paths(
            root.join("config/toren"),
            root.join("runtime/toren-user.sock"),
            sys_socket.to_owned(),
            false,
        )
    }

    #[test]
    fn get_user_socket_path_uses_runtime_dir() {
        let directory = TestDirectory::new();
        let original = env::var_os("XDG_RUNTIME_DIR");
        env::set_var("XDG_RUNTIME_DIR", &directory.0);
        let expected = directory.0.join("toren-user.sock");
        assert_eq!(get_user_socket_path(), expected);
        env::set_var("XDG_RUNTIME_DIR", "");
        let uid = unsafe { getuid() };
        assert_eq!(
            get_user_socket_path(),
            PathBuf::from(format!("/run/user/{uid}/toren-user.sock"))
        );
        match original {
            Some(value) => env::set_var("XDG_RUNTIME_DIR", value),
            None => env::remove_var("XDG_RUNTIME_DIR"),
        }
    }

    #[test]
    fn handle_request_get_config_and_unknown() {
        let directory = TestDirectory::new();
        let daemon = test_daemon(&directory.0, &directory.0.join("sysd.sock"));

        let result = daemon.process_request_line(br#"{"action":"get_config"}"#);
        let encoded = serde_json::to_value(&result).unwrap();
        assert_eq!(encoded["status"], "ok");
        assert_eq!(encoded["data"]["theme"], "Adwaita-dark");

        let unknown = daemon.process_request_line(br#"{"action":"nope"}"#);
        assert_eq!(unknown.status, "error");
        assert_eq!(unknown.message, "unknown action: nope");
    }

    #[test]
    fn cli_parsing_matches_go_output_and_exit_codes() {
        assert!(matches!(parse_cli(&[]), CliAction::Run));
        for arg in ["-h", "--help", "help"] {
            assert!(matches!(parse_cli(&[OsString::from(arg)]), CliAction::Help));
        }
        assert!(matches!(parse_cli(&["help".into(), "ignored".into()]), CliAction::Help));
        match parse_cli(&["--bad".into()]) {
            CliAction::Error { message, exit_code } => {
                assert_eq!(
                    message,
                    "toren-userd: takes no arguments (got \"--bad\"); --help explains"
                );
                assert_eq!(exit_code, 2);
            }
            _ => panic!("unknown argument should be rejected with exit code 2"),
        }
        use std::os::unix::ffi::OsStringExt;
        match parse_cli(&[OsString::from_vec(vec![b'x', 0xff])]) {
            CliAction::Error { message, .. } => assert_eq!(
                message,
                "toren-userd: takes no arguments (got \"x\\xff\"); --help explains"
            ),
            _ => panic!("non-UTF-8 arguments should be rejected"),
        }
    }

    #[test]
    fn shell_config_serializes_modern_and_legacy_font_names() {
        let config = ShellConfig {
            font_family: "Inter Display".to_owned(),
            font_size: 12,
            font_name: "Inter".to_owned(),
            font_size_legacy: 11,
            ..ShellConfig::default()
        };
        let json = serde_json::to_value(&config).unwrap();
        assert_eq!(json["fontFamily"], "Inter Display");
        assert_eq!(json["fontSize"], 12);
        assert_eq!(json["font_name"], "Inter");
        assert_eq!(json["font_size"], 11);
        assert!(json.get("font_family").is_none());
        assert!(json.get("font_size_legacy").is_none());

        let modern: ShellConfig = serde_json::from_str(
            r#"{"fontFamily":"UI Sans","fontSize":14,"theme":"Light"}"#,
        )
        .unwrap();
        assert_eq!(modern.font_family, "UI Sans");
        assert_eq!(modern.font_size, 14);
        assert_eq!(modern.theme, "Light");

        let legacy: ShellConfig = serde_json::from_str(
            r#"{"font_name":"Old Sans","font_size":13}"#,
        )
        .unwrap();
        assert_eq!(legacy.font_name, "Old Sans");
        assert_eq!(legacy.font_size_legacy, 13);
        assert_eq!(legacy.font_size, ShellConfig::default().font_size);

        let merged = config_from_value(json!({
            "THEME": "Light",
            "icon_theme": "Papirus",
            "gaps_in": "invalid"
        }));
        assert_eq!(merged.theme, "Light");
        assert_eq!(merged.icon_theme, "Papirus");
        assert_eq!(merged.gaps_in, ShellConfig::default().gaps_in);
    }

    #[test]
    fn ipc_theme_updates_persist_and_bad_payloads_are_reported() {
        let directory = TestDirectory::new();
        let daemon = test_daemon(&directory.0, &directory.0.join("sysd.sock"));
        daemon.init_paths();
        daemon.load_config();

        let updated = daemon.process_request_line(
            br#"{"action":"set_theme","payload":{"theme":"Adwaita","dark_mode":false,"power_mode":"performance"}}"#,
        );
        assert_eq!(updated.status, "ok");
        assert_eq!(updated.message, "theme updated");
        let saved: ShellConfig = serde_json::from_slice(&fs::read(&daemon.config_path).unwrap()).unwrap();
        assert_eq!(saved.theme, "Adwaita");
        assert!(!saved.dark_mode);
        assert_eq!(saved.power_mode, "performance");

        let bad = daemon.process_request_line(br#"{"action":"set_theme","payload":{"theme":7}}"#);
        assert_eq!(bad.status, "error");
        assert_eq!(bad.message, "bad payload");
        let missing_payload = daemon.process_request_line(br#"{"action":"set_theme"}"#);
        assert_eq!(missing_payload.message, "bad payload");
        let null_payload = daemon.process_request_line(br#"{"action":"set_theme","payload":null}"#);
        assert_eq!(null_payload.status, "ok");
        let invalid_json = daemon.process_request_line(b"{oops}\n");
        assert_eq!(invalid_json.message, "invalid JSON");
    }

    #[test]
    fn only_a_request_for_a_power_mode_changes_it() {
        let directory = TestDirectory::new();
        let socket_path = directory.0.join("mock-sysd.sock");
        let listener = UnixListener::bind(&socket_path).unwrap();
        listener.set_nonblocking(true).unwrap();
        let daemon = test_daemon(&directory.0, &socket_path);
        daemon.init_paths();
        daemon.load_config();
        daemon.apply_all_settings();
        daemon.process_request_line(br#"{"action":"set_theme","payload":{"theme":"Adwaita"}}"#);
        thread::sleep(Duration::from_millis(150));
        assert!(listener.accept().is_err(), "a theme change reached the power profile");

        daemon.process_request_line(br#"{"action":"set_theme","payload":{"power_mode":"performance"}}"#);
        listener.set_nonblocking(false).unwrap();
        let (connection, _) = listener.accept().unwrap();
        let mut line = String::new();
        BufReader::new(connection).read_line(&mut line).unwrap();
        assert_eq!(serde_json::from_str::<Value>(&line).unwrap()["profile"], "performance");
    }

    #[test]
    fn saving_waits_for_the_lock_of_the_shell() {
        let directory = TestDirectory::new();
        let daemon = Arc::new(test_daemon(&directory.0, &directory.0.join("sysd.sock")));
        daemon.init_paths();
        fs::write(&daemon.config_path, b"{}").unwrap();
        let lock = lock_config(&daemon.config_path).unwrap();
        let saver = {
            let daemon = daemon.clone();
            thread::spawn(move || daemon.save_settings(&[("theme", json!("New"))]).unwrap())
        };
        thread::sleep(Duration::from_millis(150));
        assert!(!saver.is_finished());
        // What the shell writes while it holds the lock must survive.
        fs::write(&daemon.config_path, br#"{"barStyle":"dock"}"#).unwrap();
        drop(lock);
        saver.join().unwrap();
        let saved: Value = serde_json::from_slice(&fs::read(&daemon.config_path).unwrap()).unwrap();
        assert_eq!(saved, json!({"barStyle":"dock","theme":"New"}));
    }

    #[test]
    fn set_theme_keeps_the_settings_it_does_not_know() {
        let directory = TestDirectory::new();
        let daemon = test_daemon(&directory.0, &directory.0.join("sysd.sock"));
        daemon.init_paths();
        fs::write(&daemon.config_path, br#"{"THEME":"Old","qsbar":{"layout":[1,2]},"border_radius":3}"#).unwrap();
        daemon.load_config();
        let line = br#"{"action":"set_theme","payload":{"theme":"New"}}"#;
        assert_eq!(daemon.process_request_line(line).status, "ok");
        let saved: Value = serde_json::from_slice(&fs::read(&daemon.config_path).unwrap()).unwrap();
        assert_eq!(saved, json!({"THEME":"New","qsbar":{"layout":[1,2]},"border_radius":3}));
        // shell.json and its lock
        assert_eq!(fs::read_dir(&daemon.config_dir).unwrap().count(), 2);

        // A file that is not JSON is neither overwritten nor taken as defaults.
        fs::write(&daemon.config_path, b"{\"theme\":").unwrap();
        daemon.load_config();
        assert_eq!(daemon.config.read().unwrap().theme, "New");
        assert_eq!(daemon.process_request_line(line).status, "error");
        assert_eq!(fs::read(&daemon.config_path).unwrap(), b"{\"theme\":");
    }

    #[test]
    fn sysd_ipc_actions_use_the_injected_mock_socket() {
        let directory = TestDirectory::new();
        let socket_path = directory.0.join("mock-sysd.sock");
        let listener = UnixListener::bind(&socket_path).unwrap();
        let server = thread::spawn(move || {
            let mut requests = Vec::new();
            for _ in 0..2 {
                let (mut connection, _) = listener.accept().unwrap();
                let mut line = Vec::new();
                BufReader::new(&connection).read_until(b'\n', &mut line).unwrap();
                requests.push(serde_json::from_slice::<Value>(&line).unwrap());
                connection.write_all(br#"{"status":"ok","data":{"mock":true}}"#).unwrap();
                connection.write_all(b"\n").unwrap();
            }
            requests
        });
        let daemon = test_daemon(&directory.0, &socket_path);

        let hardware = daemon.process_request_line(br#"{"action":"sys_hardware"}"#);
        assert_eq!(hardware.status, "ok");
        assert_eq!(hardware.data.unwrap()["data"]["mock"], true);

        let power = daemon.process_request_line(
            br#"{"action":"sys_power","payload":{"profile":"quiet"}}"#,
        );
        assert_eq!(power.status, "ok");
        assert_eq!(power.data.unwrap()["status"], "ok");

        let requests = server.join().unwrap();
        assert_eq!(requests[0], json!({ "action": "hardware_scan" }));
        assert_eq!(requests[1], json!({ "action": "set_power_profile", "profile": "quiet" }));
    }
}
