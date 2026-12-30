//! `toren power` — CPU governors, energy preference, battery thresholds, and sleep modes.

use std::fs;
use std::io::{BufRead, BufReader, Write};
use std::os::unix::net::UnixStream;
use std::path::Path;
use std::sync::Mutex;
use std::time::Duration;

use glob::glob;
use serde_json::json;

use crate::helpers::{EXIT_FAIL, EXIT_OK, EXIT_USAGE};
use crate::sys::run_privileged;

pub const POWER_USAGE: &str = r#"Usage: toren power <verb> [arguments...]

Verbs:
  status                print current power supply state, governor, and profile
  profile [name]        get or set profile (balanced, performance, battery)
  threshold [pct|reset] get or set the battery charge limit (kept across reboots)
  sleep [mode]          get or set system suspend sleep mode (s2idle | deep)
  ac                    switch power settings to AC (balanced/performance)
  bat                   switch power settings to Battery (power-saving, D3cold)
"#;

const CHARGE_LIMIT_FILE: &str = "/etc/toren/charge-limit";
/// What the last charger event from udev said: `ac` or `bat`.
const CHARGER_FILE: &str = "/run/toren/charger";

static PRIV: Mutex<Option<fn(&[&str]) -> Result<(), String>>> = Mutex::new(None);
static SYSD_SOCK: Mutex<String> = Mutex::new(String::new());

pub fn set_power_privileged(f: Option<fn(&[&str]) -> Result<(), String>>) {
    *PRIV.lock().unwrap_or_else(|e| e.into_inner()) = f;
}

pub fn set_sysd_socket_path(path: &str) {
    *SYSD_SOCK.lock().unwrap_or_else(|e| e.into_inner()) = path.to_string();
}

fn privileged(args: &[&str]) -> Result<(), String> {
    if let Some(f) = *PRIV.lock().unwrap_or_else(|e| e.into_inner()) {
        return f(args);
    }
    run_privileged(args)
}

fn sysd_socket_path() -> String {
    let v = SYSD_SOCK.lock().unwrap_or_else(|e| e.into_inner()).clone();
    if v.is_empty() {
        "/run/toren/sysd.sock".into()
    } else {
        v
    }
}

fn read_trim(path: &str) -> String {
    fs::read_to_string(path)
        .map(|s| s.trim().to_string())
        .unwrap_or_default()
}

pub fn toren_power(args: &[String]) -> i32 {
    if args.is_empty() {
        return run_power_status();
    }
    match args[0].as_str() {
        "status" => run_power_status(),
        "profile" => {
            if args.len() > 1 {
                set_power_profile(&args[1])
            } else {
                get_power_profile()
            }
        }
        "threshold" => {
            if args.len() > 1 && args[1] == "reset" {
                reset_battery_threshold()
            } else if args.len() > 1 {
                set_battery_threshold(&args[1])
            } else {
                get_battery_threshold()
            }
        }
        "sleep" => {
            if args.len() > 1 {
                set_sleep_mode(&args[1])
            } else {
                get_sleep_mode()
            }
        }
        "ac" => charger_event(Path::new(CHARGER_FILE), from_udev(), "ac", || set_power_profile("balanced")),
        "bat" | "battery" => {
            charger_event(Path::new(CHARGER_FILE), from_udev(), "bat", || set_power_profile("battery"))
        }
        "-h" | "--help" | "help" => {
            print!("{POWER_USAGE}");
            EXIT_OK
        }
        other => {
            eprintln!("toren power: unknown verb {other:?}\n\n{POWER_USAGE}");
            EXIT_USAGE
        }
    }
}

/// Whether udev started this command, for a power supply (99-toren-power.rules).
fn from_udev() -> bool {
    std::env::var("SUBSYSTEM").is_ok_and(|s| s == "power_supply")
}

/// Runs `apply` for a charger that is now `ac` or `bat`. udev also sends events when
/// nothing was plugged or unplugged; those must not end a profile someone chose, so
/// from udev only a change counts. A person asking always counts.
fn charger_event(file: &Path, from_udev: bool, now: &str, apply: impl FnOnce() -> i32) -> i32 {
    if from_udev && fs::read_to_string(file).is_ok_and(|last| last.trim() == now) {
        return EXIT_OK;
    }
    let code = apply();
    // not remembered after a failure, so that the next event tries again
    if from_udev && code == EXIT_OK {
        if let Some(dir) = file.parent() {
            let _ = fs::create_dir_all(dir);
        }
        let _ = fs::write(file, format!("{now}\n"));
    }
    code
}

/// Whether a charger is powering the machine. Wireless mice and keyboards also
/// report `online`, as batteries with the `Device` scope, so those do not count.
fn charger_online(base: &Path) -> bool {
    let Ok(supplies) = fs::read_dir(base) else {
        return false;
    };
    supplies.flatten().any(|supply| {
        let read = |name: &str| read_trim(&supply.path().join(name).to_string_lossy());
        read("online") == "1" && read("type") != "Battery" && read("scope") != "Device"
    })
}

fn run_power_status() -> i32 {
    let ac_online = charger_online(Path::new("/sys/class/power_supply"));
    let mut state = serde_json::Map::new();
    state.insert("ac_online".into(), json!(ac_online));
    state.insert(
        "governor".into(),
        json!(read_trim("/sys/devices/system/cpu/cpu0/cpufreq/scaling_governor")),
    );
    let epp = read_trim("/sys/devices/system/cpu/cpu0/cpufreq/energy_performance_preference");
    if !epp.is_empty() {
        state.insert("epp".into(), json!(epp));
    }
    let nv = read_trim("/sys/bus/pci/devices/0000:01:00.0/power/runtime_status");
    if !nv.is_empty() {
        state.insert("gpu_runtime_status".into(), json!(nv));
    }
    if Path::new("/sys/power/mem_sleep").exists() {
        state.insert("mem_sleep".into(), json!(read_trim("/sys/power/mem_sleep")));
    }
    println!(
        "{}",
        serde_json::to_string_pretty(&state).unwrap_or_else(|_| "{}".into())
    );
    EXIT_OK
}

fn get_power_profile() -> i32 {
    if Path::new("/sys/firmware/acpi/platform_profile").exists() {
        match read_trim("/sys/firmware/acpi/platform_profile").as_str() {
            "performance" => {
                println!("performance");
                return EXIT_OK;
            }
            "quiet" | "low-power" => {
                println!("battery");
                return EXIT_OK;
            }
            "balanced" => {
                println!("balanced");
                return EXIT_OK;
            }
            _ => {}
        }
    }
    match read_trim("/sys/devices/system/cpu/cpu0/cpufreq/energy_performance_preference").as_str() {
        "performance" => println!("performance"),
        "power" => println!("battery"),
        _ => println!("balanced"),
    }
    EXIT_OK
}

fn set_power_profile(profile: &str) -> i32 {
    let profile = profile.trim().to_ascii_lowercase();
    let (governor, epp, platform) = match profile.as_str() {
        "performance" => ("performance", "performance", "performance"),
        "battery" | "bat" | "powersave" | "power-saver" | "eco" => ("powersave", "power", "quiet"),
        "balanced" | "balance" => ("powersave", "balance_performance", "balanced"),
        _ => {
            eprintln!(
                "toren power profile: unknown profile {profile:?} (choose: balanced, performance, battery)"
            );
            return EXIT_USAGE;
        }
    };
    if apply_via_sysd(governor, epp, &profile) {
        println!("Power profile set to {profile} (via toren-sysd)");
        return EXIT_OK;
    }
    let mut applied = false;
    if let Ok(paths) = glob("/sys/devices/system/cpu/cpu*/cpufreq/scaling_governor") {
        for p in paths.flatten() {
            // as in toren-sysd: with other drivers "powersave" is the lowest speed
            let offered = fs::read_to_string(p.with_file_name("scaling_available_governors")).unwrap_or_default();
            let adapts = ["schedutil", "ondemand"]
                .into_iter()
                .find(|g| governor == "powersave" && offered.split_whitespace().any(|o| o == *g));
            if fs::write(&p, adapts.unwrap_or(governor)).is_ok() {
                applied = true;
            }
        }
    }
    if let Ok(paths) = glob("/sys/devices/system/cpu/cpu*/cpufreq/energy_performance_preference") {
        for p in paths.flatten() {
            let _ = fs::write(&p, epp);
        }
    }
    if !platform.is_empty() && fs::write("/sys/firmware/acpi/platform_profile", platform).is_ok() {
        applied = true;
    }
    if let Ok(paths) = glob("/sys/bus/pci/devices/*/power/control") {
        for p in paths.flatten() {
            let _ = fs::write(&p, "auto");
        }
    }
    if applied {
        println!("Power profile set to {profile}");
        return EXIT_OK;
    }
    eprintln!(
        "toren power profile: could not apply {profile}: toren-sysd is not running and this needs root"
    );
    EXIT_FAIL
}

fn get_battery_threshold() -> i32 {
    let nodes = [
        "/sys/class/power_supply/BAT0/charge_control_end_threshold",
        "/sys/class/power_supply/BAT1/charge_control_end_threshold",
        "/sys/class/power_supply/BAT0/charge_stop_threshold",
        "/sys/class/power_supply/BAT1/charge_stop_threshold",
        "/sys/devices/platform/lg-laptop/battery_care_limit",
        "/sys/bus/platform/drivers/ideapad_acpi/*/conservation_mode",
    ];
    for n in nodes {
        let matches: Vec<_> = if n.contains('*') {
            glob(n).ok().into_iter().flatten().flatten().collect()
        } else if Path::new(n).exists() {
            vec![Path::new(n).to_path_buf()]
        } else {
            Vec::new()
        };
        for m in matches {
            if let Ok(data) = fs::read_to_string(&m) {
                let val = data.trim();
                if m.to_string_lossy().contains("conservation_mode") {
                    if val == "1" {
                        println!("Battery charge threshold: 60-80% (Lenovo conservation mode enabled)");
                    } else {
                        println!("Battery charge threshold: 100% (Lenovo conservation mode disabled)");
                    }
                    return EXIT_OK;
                }
                println!("Battery charge threshold: {val}%");
                return EXIT_OK;
            }
        }
    }
    println!("Battery charge threshold: not exposed or standard profile active");
    EXIT_OK
}

fn set_battery_threshold(arg: &str) -> i32 {
    let pct: i32 = match arg.trim().trim_end_matches('%').parse() {
        Ok(n) if (20..=100).contains(&n) => n,
        _ => {
            eprintln!("toren power threshold: invalid percentage {arg:?} (must be 20-100)");
            return EXIT_USAGE;
        }
    };
    let val = pct.to_string();
    let mut writes: Vec<(String, &str)> = [
        "/sys/class/power_supply/BAT0/charge_control_end_threshold",
        "/sys/class/power_supply/BAT1/charge_control_end_threshold",
        "/sys/class/power_supply/BAT0/charge_stop_threshold",
        "/sys/class/power_supply/BAT1/charge_stop_threshold",
        "/sys/devices/platform/lg-laptop/battery_care_limit",
    ]
    .iter()
    .filter(|n| Path::new(n).exists())
    .map(|n| (n.to_string(), val.as_str()))
    .collect();
    if let Ok(paths) = glob("/sys/bus/platform/drivers/ideapad_acpi/*/conservation_mode") {
        for p in paths.flatten() {
            writes.push((p.to_string_lossy().into_owned(), if pct > 90 { "0" } else { "1" }));
        }
    }
    if writes.is_empty() {
        println!("This machine has no battery charge limit to set; nothing was changed.");
        return EXIT_OK;
    }
    // Some machines list a node and refuse it, so one that took the limit is enough.
    let mut set = 0;
    let mut last_err = String::new();
    for (node, v) in &writes {
        match privileged(&["sh", "-c", &format!("echo {v} > {node}")]) {
            Ok(()) => set += 1,
            Err(err) => last_err = format!("{node}: {err}"),
        }
    }
    if set == 0 {
        eprintln!("toren power threshold: the limit was not set: {last_err}");
        return EXIT_FAIL;
    }
    if let Err(err) = privileged(&[
        "sh",
        "-c",
        &format!("mkdir -p /etc/toren && echo {val} > {CHARGE_LIMIT_FILE}"),
    ]) {
        eprintln!("toren power threshold: set to {pct}% until the next boot; saving it failed: {err}");
        return EXIT_FAIL;
    }
    println!("Battery charge limit set to {pct}%");
    EXIT_OK
}

fn reset_battery_threshold() -> i32 {
    if let Err(err) = privileged(&["rm", "-f", CHARGE_LIMIT_FILE]) {
        eprintln!("toren power threshold reset: {err}");
        return EXIT_FAIL;
    }
    println!("Battery charge limit: back to the default from the next boot");
    EXIT_OK
}

fn get_sleep_mode() -> i32 {
    match fs::read_to_string("/sys/power/mem_sleep") {
        Ok(data) => {
            println!("Suspend sleep modes: {}", data.trim());
            EXIT_OK
        }
        Err(_) => {
            println!("Sleep modes: not available or ACPI sleep not supported");
            EXIT_OK
        }
    }
}

fn set_sleep_mode(mode: &str) -> i32 {
    let mode = mode.trim().to_ascii_lowercase();
    if mode != "s2idle" && mode != "deep" {
        eprintln!("toren power sleep: invalid mode {mode:?} (must be 's2idle' or 'deep')");
        return EXIT_USAGE;
    }
    if let Err(err) = privileged(&["sh", "-c", &format!("echo {mode} > /sys/power/mem_sleep")]) {
        eprintln!("toren power sleep: {mode} was not set: {err}");
        return EXIT_FAIL;
    }
    println!("Sleep mode set to {mode}");
    EXIT_OK
}

pub fn apply_via_sysd(_gov: &str, _epp: &str, profile: &str) -> bool {
    let path = sysd_socket_path();
    let Ok(mut conn) = UnixStream::connect(&path) else {
        return false;
    };
    let _ = conn.set_read_timeout(Some(Duration::from_secs(2)));
    let _ = conn.set_write_timeout(Some(Duration::from_secs(2)));
    let req = json!({"action": "set_power_profile", "profile": profile});
    let mut line = req.to_string();
    line.push('\n');
    if conn.write_all(line.as_bytes()).is_err() {
        return false;
    }
    let mut reader = BufReader::new(conn);
    let mut resp = String::new();
    if reader.read_line(&mut resp).is_err() {
        return false;
    }
    serde_json::from_str::<serde_json::Value>(&resp)
        .ok()
        .and_then(|v| v.get("status").and_then(|s| s.as_str()).map(|s| s == "ok"))
        .unwrap_or(false)
}

/// Whether toren-sysd, which applies the profiles, answers on its socket.
pub fn sysd_answers() -> bool {
    let Ok(mut conn) = UnixStream::connect(sysd_socket_path()) else {
        return false;
    };
    let _ = conn.set_read_timeout(Some(Duration::from_secs(2)));
    let _ = conn.set_write_timeout(Some(Duration::from_secs(2)));
    if conn.write_all(b"{\"action\":\"ping\"}\n").is_err() {
        return false;
    }
    let mut resp = String::new();
    BufReader::new(conn).read_line(&mut resp).is_ok() && resp.contains("\"status\"")
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_repeated_charger_event_changes_nothing() {
        let base = std::env::temp_dir().join(format!("toren-charger-{}", std::process::id()));
        let file = base.join("run/charger");
        let acts = |from_udev: bool, now: &str, code: i32| {
            let mut acted = false;
            charger_event(&file, from_udev, now, || {
                acted = true;
                code
            });
            acted
        };
        let got = [
            acts(true, "ac", EXIT_FAIL), // nothing known yet
            acts(true, "ac", EXIT_OK),   // the last try failed
            acts(true, "ac", EXIT_OK),   // a repeat
            acts(false, "ac", EXIT_OK),  // a person
            acts(false, "bat", EXIT_OK), // a person; the charger is still in
            acts(true, "ac", EXIT_OK),   // a repeat
            acts(true, "bat", EXIT_OK),  // unplugged
            acts(true, "ac", EXIT_OK),   // plugged in again
        ];
        let _ = fs::remove_dir_all(&base);
        assert_eq!(got, [true, true, false, true, true, false, true, true]);
    }

    #[test]
    fn only_a_charger_counts_as_online() {
        let base = std::env::temp_dir().join(format!("toren-power-{}", std::process::id()));
        let supply = |name: &str, attrs: &[(&str, &str)]| {
            let dir = base.join(name);
            fs::create_dir_all(&dir).unwrap();
            for (attr, value) in attrs {
                fs::write(dir.join(attr), format!("{value}\n")).unwrap();
            }
        };

        supply("ACAD", &[("type", "Mains"), ("online", "0")]);
        supply("BAT1", &[("type", "Battery")]);
        supply(
            "hidpp_battery_0",
            &[("type", "Battery"), ("scope", "Device"), ("online", "1")],
        );
        let with_mouse_only = charger_online(&base);

        supply(
            "ucsi-source-psy-USBC000:001",
            &[("type", "USB"), ("scope", "System"), ("online", "1")],
        );
        let with_usb_c = charger_online(&base);

        fs::remove_dir_all(&base).unwrap();
        assert!(!with_mouse_only);
        assert!(with_usb_c);
    }
}
