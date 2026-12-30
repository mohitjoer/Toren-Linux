//! `toren fingerprint` — reader, enrolment, and PAM authentication.

use std::env;
use std::fs;
use std::path::Path;
use std::process::{Command, Stdio};
use std::sync::Mutex;

use regex::Regex;

use crate::helpers::{EXIT_FAIL, EXIT_OK, EXIT_USAGE};
use crate::pamblock::{block_position, read_pam_file, vendor_pam_file};
use crate::sys::{run_privileged, sv_installed, SV_DEFINITIONS, SV_ENABLED};

pub const FINGERPRINT_USAGE: &str = r#"Usage: toren fingerprint [status | enroll | verify | enable | disable]
       toren enable fingerprint | toren disable fingerprint

Manages optional fingerprint authentication.

  status    show reader detection, enrolment status, service, and PAM configuration
  enroll    enroll a fingerprint with fprintd-enroll (activates PAM once enrolled)
  verify    verify an enrolled fingerprint with fprintd-verify
  enable    install fprintd/libfprint and enable the service (activates PAM if enrolled)
  disable   remove fingerprint from PAM (restores byte-for-byte) and stop service
"#;

const FPRINT_BLOCK_BEGIN: &str = "# BEGIN TOREN FINGERPRINT";
const FPRINT_BLOCK_LINE: &str = "auth sufficient pam_fprintd.so";
const FPRINT_BLOCK_END: &str = "# END TOREN FINGERPRINT";
/// The markers written before the project was renamed. A block that has them is
/// still found and removed, so nobody is left with one that Toren cannot undo.
const OLD_BLOCK_BEGIN: &str = "# BEGIN ASURA FINGERPRINT";
const OLD_BLOCK_END: &str = "# END ASURA FINGERPRINT";

static PAM_SUDO: Mutex<String> = Mutex::new(String::new());
static PAM_HYPRLOCK: Mutex<String> = Mutex::new(String::new());
static PAM_POLKIT: Mutex<String> = Mutex::new(String::new());
static PRIV: Mutex<Option<fn(&[&str]) -> Result<(), String>>> = Mutex::new(None);
static EXEC: Mutex<Option<fn(&str, &[&str]) -> Result<Vec<u8>, String>>> = Mutex::new(None);
static INSTALLED: Mutex<Option<fn(&str) -> bool>> = Mutex::new(None);

pub fn set_fprint_pam_paths(sudo: &str, hyprlock: &str, polkit: &str) {
    *PAM_SUDO.lock().unwrap_or_else(|e| e.into_inner()) = sudo.to_string();
    *PAM_HYPRLOCK.lock().unwrap_or_else(|e| e.into_inner()) = hyprlock.to_string();
    *PAM_POLKIT.lock().unwrap_or_else(|e| e.into_inner()) = polkit.to_string();
}

pub fn set_fprint_privileged(f: Option<fn(&[&str]) -> Result<(), String>>) {
    *PRIV.lock().unwrap_or_else(|e| e.into_inner()) = f;
}

pub fn set_fprint_command_exec(f: Option<fn(&str, &[&str]) -> Result<Vec<u8>, String>>) {
    *EXEC.lock().unwrap_or_else(|e| e.into_inner()) = f;
}

pub fn set_fprint_installed(f: Option<fn(&str) -> bool>) {
    *INSTALLED.lock().unwrap_or_else(|e| e.into_inner()) = f;
}

fn pam_sudo() -> String {
    let v = PAM_SUDO.lock().unwrap_or_else(|e| e.into_inner()).clone();
    if v.is_empty() {
        "/etc/pam.d/sudo".into()
    } else {
        v
    }
}
fn pam_hyprlock() -> String {
    let v = PAM_HYPRLOCK.lock().unwrap_or_else(|e| e.into_inner()).clone();
    if v.is_empty() {
        "/etc/pam.d/hyprlock".into()
    } else {
        v
    }
}
fn pam_polkit() -> String {
    let v = PAM_POLKIT.lock().unwrap_or_else(|e| e.into_inner()).clone();
    if v.is_empty() {
        "/etc/pam.d/polkit-1".into()
    } else {
        v
    }
}

fn fprint_privileged(args: &[&str]) -> Result<(), String> {
    if let Some(f) = *PRIV.lock().unwrap_or_else(|e| e.into_inner()) {
        return f(args);
    }
    run_privileged(args)
}

fn fprint_command_exec(name: &str, args: &[&str]) -> Result<Vec<u8>, String> {
    if let Some(f) = *EXEC.lock().unwrap_or_else(|e| e.into_inner()) {
        return f(name, args);
    }
    Command::new(name)
        .args(args)
        .output()
        .map(|o| o.stdout.into_iter().chain(o.stderr).collect())
        .map_err(|e| e.to_string())
}

fn fprint_installed(pkg: &str) -> bool {
    if let Some(f) = *INSTALLED.lock().unwrap_or_else(|e| e.into_inner()) {
        return f(pkg);
    }
    sv_installed(pkg)
}

pub struct PamBlock {
    pub begin: &'static str,
    pub end: &'static str,
    pub lines: &'static [&'static str],
    pub backup_suffix: &'static str,
}

impl PamBlock {
    fn text(&self) -> String {
        format!("{}\n{}\n{}\n", self.begin, self.lines.join("\n"), self.end)
    }

    pub fn inject(&self, content: &str) -> String {
        if content.contains(self.begin) {
            return content.to_string();
        }
        let at = block_position(content);
        format!("{}{}{}", &content[..at], self.text(), &content[at..])
    }

    pub fn remove(&self, content: &str) -> String {
        if !content.contains(self.begin) {
            return content.to_string();
        }
        let re = Regex::new(&format!(
            r"(?s){}\r?\n.*?{}\r?\n?",
            regex::escape(self.begin),
            regex::escape(self.end)
        ))
        .expect("pam block");
        re.replace_all(content, "").into_owned()
    }

    pub fn apply(&self, path: &str) -> Result<(), String> {
        let Some((data, from_package)) = read_pam_file(path)? else {
            return Ok(());
        };
        let orig = String::from_utf8_lossy(&data).into_owned();
        if orig.contains(self.begin) {
            return Ok(());
        }
        let tmp_dir = env::temp_dir().join(format!("toren-pam-{}", std::process::id()));
        fs::create_dir_all(&tmp_dir).map_err(|e| format!("creating staging dir: {e}"))?;
        let backup = format!("{path}{}", self.backup_suffix);
        if !from_package && !Path::new(&backup).exists() {
            if fs::write(&backup, &data).is_err() {
                let tmp_bak = tmp_dir.join(Path::new(&backup).file_name().unwrap_or_default());
                if fs::write(&tmp_bak, &data).is_ok() {
                    let _ = fprint_privileged(&["cp", tmp_bak.to_str().unwrap_or(""), &backup]);
                }
            }
        }
        let tmp = tmp_dir.join(Path::new(path).file_name().unwrap_or_default());
        fs::write(&tmp, self.inject(&orig)).map_err(|e| format!("writing temp PAM file: {e}"))?;
        let result = fprint_privileged(&["cp", tmp.to_str().unwrap_or(""), path])
            .map_err(|e| format!("updating {path}: {e}"));
        let _ = fs::remove_dir_all(&tmp_dir);
        result
    }

    pub fn revert(&self, path: &str) -> Result<(), String> {
        let data = match fs::read(path) {
            Ok(d) => d,
            Err(err) if err.kind() == std::io::ErrorKind::NotFound => return Ok(()),
            Err(err) => return Err(err.to_string()),
        };
        let orig = String::from_utf8_lossy(&data).into_owned();
        if !orig.contains(self.begin) {
            return Ok(());
        }
        let cleaned = self.remove(&orig);
        let backup = format!("{path}{}", self.backup_suffix);
        if let Ok(backup_data) = fs::read(&backup) {
            if backup_data == cleaned.as_bytes() {
                fprint_privileged(&["cp", &backup, path])
                    .map_err(|e| format!("restoring {path} from backup: {e}"))?;
                let _ = fprint_privileged(&["rm", "-f", &backup]);
                return Ok(());
            }
        }
        // The copy made from the package's file has nothing left to say.
        if vendor_pam_file(path).as_deref() == Some(cleaned.as_bytes()) {
            fprint_privileged(&["rm", "-f", path, &backup]).map_err(|e| format!("removing {path}: {e}"))?;
            return Ok(());
        }
        let tmp_dir = env::temp_dir().join(format!("toren-pam-revert-{}", std::process::id()));
        fs::create_dir_all(&tmp_dir).map_err(|e| format!("creating staging dir: {e}"))?;
        let tmp = tmp_dir.join(Path::new(path).file_name().unwrap_or_default());
        fs::write(&tmp, cleaned.as_bytes()).map_err(|e| e.to_string())?;
        fprint_privileged(&["cp", tmp.to_str().unwrap_or(""), path])
            .map_err(|e| format!("updating {path}: {e}"))?;
        if Path::new(&backup).exists() {
            let _ = fprint_privileged(&["rm", "-f", &backup]);
        }
        let _ = fs::remove_dir_all(&tmp_dir);
        Ok(())
    }
}

fn fprint_pam_block(content: &str) -> PamBlock {
    let old = content.contains(OLD_BLOCK_BEGIN);
    PamBlock {
        begin: if old { OLD_BLOCK_BEGIN } else { FPRINT_BLOCK_BEGIN },
        end: if old { OLD_BLOCK_END } else { FPRINT_BLOCK_END },
        lines: &[FPRINT_BLOCK_LINE],
        backup_suffix: ".toren-fprint-bak",
    }
}

pub fn inject_pam_block(content: &str) -> String {
    fprint_pam_block(content).inject(content)
}

pub fn remove_pam_block(content: &str) -> String {
    fprint_pam_block(content).remove(content)
}

pub fn apply_pam_to_target(path: &str) -> Result<(), String> {
    fprint_pam_block(&fs::read_to_string(path).unwrap_or_default()).apply(path)
}

pub fn revert_pam_from_target(path: &str) -> Result<(), String> {
    fprint_pam_block(&fs::read_to_string(path).unwrap_or_default()).revert(path)
}

pub fn target_pam_files() -> Vec<String> {
    vec![pam_sudo(), pam_hyprlock(), pam_polkit()]
}

pub fn fprint_block_begin() -> &'static str {
    FPRINT_BLOCK_BEGIN
}

pub fn fprint_block_line() -> &'static str {
    FPRINT_BLOCK_LINE
}

pub fn fprint_block_end() -> &'static str {
    FPRINT_BLOCK_END
}

/// The reader in what fprintd-list printed. Only the lines that name one count:
/// its help and its errors (no user, no fprintd, no permission) are not readers.
fn reader_in_fprintd_list(text: &str) -> Option<String> {
    let device = |l: &&str| l.starts_with("Device at ") || l.starts_with("Using device ");
    // "Fingerprints for user NAME on READER (press):", or "... enrolled for READER."
    let name = |l: &str| {
        let rest = l
            .strip_prefix("Fingerprints for user ")
            .and_then(|r| r.split_once(" on "))
            .or_else(|| l.split_once(" fingers enrolled for "))?
            .1;
        Some(rest.trim_end_matches([':', '.']).to_string())
    };
    let first = text.lines().map(str::trim).find(device)?;
    Some(text.lines().map(str::trim).find_map(name).unwrap_or_else(|| first.to_string()))
}

pub fn has_supported_fingerprint_reader() -> (bool, String) {
    // fprintd-list names the readers only when it is asked about a user
    let user = ["SUDO_USER", "USER", "LOGNAME"]
        .iter()
        .find_map(|k| env::var(k).ok().filter(|v| !v.is_empty()))
        .unwrap_or_else(|| "root".into());
    if let Ok(out) = fprint_command_exec("fprintd-list", &[&user]) {
        if let Some(reader) = reader_in_fprintd_list(&String::from_utf8_lossy(&out)) {
            return (true, reader);
        }
    }
    let known = ["06cb", "27c6", "04f3", "138a", "2808", "1c7a", "0bda"];
    if let Ok(out) = fprint_command_exec("lsusb", &[]) {
        for line in String::from_utf8_lossy(&out).lines() {
            let lower = line.to_ascii_lowercase();
            if lower.contains("fingerprint") || lower.contains("biometric") {
                return (true, line.trim().to_string());
            }
            for vendor in known {
                if lower.contains(&format!("id {vendor}:"))
                    && (lower.contains("sensor") || lower.contains("reader") || lower.contains("fingerprint"))
                {
                    return (true, line.trim().to_string());
                }
            }
        }
    }
    if let Ok(entries) = fs::read_dir("/sys/bus/usb/devices") {
        for entry in entries.flatten() {
            let prod = entry.path().join("product");
            if let Ok(bytes) = fs::read(&prod) {
                let prod_str = String::from_utf8_lossy(&bytes).to_ascii_lowercase();
                if prod_str.contains("fingerprint") || prod_str.contains("biometric") {
                    return (true, String::from_utf8_lossy(&bytes).trim().to_string());
                }
            }
        }
    }
    (false, "no supported fingerprint reader found on this machine".into())
}

fn is_fingerprint_enrolled(user: &str) -> bool {
    let mut user = user.to_string();
    if user.is_empty() {
        user = env::var("USER").unwrap_or_else(|_| env::var("LOGNAME").unwrap_or_default());
    }
    if user.is_empty() {
        return false;
    }
    for dir in ["/var/lib/fprint", "/var/lib/fprintd"] {
        if let Ok(entries) = fs::read_dir(Path::new(dir).join(&user)) {
            if entries.flatten().next().is_some() {
                return true;
            }
        }
    }
    let Ok(out) = fprint_command_exec("fprintd-list", &[&user]) else {
        return false;
    };
    let out_str = String::from_utf8_lossy(&out);
    for kw in [
        "right-thumb",
        "right-index-finger",
        "right-middle-finger",
        "right-ring-finger",
        "right-little-finger",
        "left-thumb",
        "left-index-finger",
        "left-middle-finger",
        "left-ring-finger",
        "left-little-finger",
    ] {
        if out_str.contains(kw) {
            return true;
        }
    }
    out_str.to_ascii_lowercase().contains("enrolled: yes")
}

fn is_pam_configured() -> bool {
    target_pam_files().iter().any(|target| {
        fs::read_to_string(target)
            .map(|d| d.contains(FPRINT_BLOCK_BEGIN) || d.contains(OLD_BLOCK_BEGIN))
            .unwrap_or(false)
    })
}

fn run_fingerprint_status() -> i32 {
    println!("Fingerprint Status:");
    println!();
    let (has_reader, desc) = has_supported_fingerprint_reader();
    if has_reader {
        println!("  Reader:      OK ({desc})");
    } else {
        println!("  Reader:      None ({desc})");
    }
    println!(
        "  Packages:    fprintd={}, libfprint={}",
        fprint_installed("fprintd"),
        fprint_installed("libfprint")
    );
    let service_linked = Path::new(SV_ENABLED).join("fprintd").symlink_metadata().is_ok();
    println!("  Service:     fprintd running={service_linked}");
    let current_user = env::var("USER").unwrap_or_default();
    let enrolled = is_fingerprint_enrolled(&current_user);
    println!("  Enrolled:    {enrolled} (user: {current_user})");
    let pam_active = is_pam_configured();
    println!("  PAM Auth:    configured={pam_active} (sudo, hyprlock, polkit)");
    println!();
    if pam_active && !fprint_installed("fprintd") {
        println!("  WARNING: PAM has fingerprint authentication configured but fprintd is missing!");
        println!("           Run 'toren disable fingerprint' to restore PAM safely.");
    } else if has_reader && !enrolled {
        println!("  Ready to enroll. Run 'toren fingerprint enroll' to record a finger.");
    } else if enrolled && !pam_active {
        println!("  Enrolled but PAM is off. Run 'toren enable fingerprint' to activate.");
    }
    EXIT_OK
}

pub fn run_fingerprint_enable() -> i32 {
    let (has_reader, desc) = has_supported_fingerprint_reader();
    if !has_reader {
        eprintln!("toren enable fingerprint: refused — {desc}");
        return EXIT_FAIL;
    }
    for pkg in ["fprintd", "libfprint"] {
        if !fprint_installed(pkg) {
            println!("installing {pkg}...");
            if let Err(err) = fprint_privileged(&["xbps-install", "-Sy", pkg]) {
                eprintln!("toren enable fingerprint: installing {pkg}: {err}");
                return EXIT_FAIL;
            }
        }
    }
    let def = Path::new(SV_DEFINITIONS).join("fprintd");
    let link = Path::new(SV_ENABLED).join("fprintd");
    if def.exists() && link.symlink_metadata().is_err() {
        if let Err(err) = fprint_privileged(&["ln", "-s", def.to_str().unwrap_or(""), link.to_str().unwrap_or("")]) {
            eprintln!("toren enable fingerprint: linking service: {err}");
        }
    }
    let current_user = env::var("USER").unwrap_or_default();
    if !is_fingerprint_enrolled(&current_user) {
        println!("Fingerprint daemon enabled successfully.");
        println!("Note: PAM has NOT been modified because no fingerprint is enrolled yet.");
        println!("Run 'toren fingerprint enroll' to record your fingerprint and activate PAM login.");
        return EXIT_OK;
    }
    for target in target_pam_files() {
        if let Err(err) = apply_pam_to_target(&target) {
            eprintln!("toren enable fingerprint: configuring {target}: {err}");
            return EXIT_FAIL;
        }
    }
    println!("Fingerprint authentication enabled successfully for sudo, hyprlock, and polkit.");
    EXIT_OK
}

pub fn run_fingerprint_disable() -> i32 {
    for target in target_pam_files() {
        if let Err(err) = revert_pam_from_target(&target) {
            eprintln!("toren disable fingerprint: reverting {target}: {err}");
            return EXIT_FAIL;
        }
    }
    let link = Path::new(SV_ENABLED).join("fprintd");
    if link.symlink_metadata().is_ok() {
        let _ = fprint_privileged(&["rm", "-f", link.to_str().unwrap_or("")]);
    }
    println!("Fingerprint authentication disabled and PAM restored byte-for-byte.");
    EXIT_OK
}

fn run_fingerprint_enroll(args: &[String]) -> i32 {
    let (has_reader, desc) = has_supported_fingerprint_reader();
    if !has_reader {
        eprintln!("toren fingerprint enroll: refused — {desc}");
        return EXIT_FAIL;
    }
    if !fprint_installed("fprintd") {
        println!("installing fprintd and libfprint...");
        if let Err(err) = fprint_privileged(&["xbps-install", "-Sy", "fprintd", "libfprint"]) {
            eprintln!("toren fingerprint enroll: {err}");
            return EXIT_FAIL;
        }
    }
    let def = Path::new(SV_DEFINITIONS).join("fprintd");
    let link = Path::new(SV_ENABLED).join("fprintd");
    if def.exists() && link.symlink_metadata().is_err() {
        let _ = fprint_privileged(&["ln", "-s", def.to_str().unwrap_or(""), link.to_str().unwrap_or("")]);
    }
    println!("Place your finger on the fingerprint reader when prompted...");
    let mut cmd = Command::new("fprintd-enroll");
    cmd.args(args)
        .stdin(Stdio::inherit())
        .stdout(Stdio::inherit())
        .stderr(Stdio::inherit());
    if let Err(err) = cmd.status() {
        eprintln!("toren fingerprint enroll: enrolment failed: {err}");
        return EXIT_FAIL;
    }
    let current_user = env::var("USER").unwrap_or_default();
    if is_fingerprint_enrolled(&current_user) {
        println!("\nEnrolment successful! Activating PAM for sudo, lock screen, and polkit...");
        for target in target_pam_files() {
            if let Err(err) = apply_pam_to_target(&target) {
                eprintln!("toren fingerprint: warning: configuring {target}: {err}");
            }
        }
        println!("Fingerprint login is now active.");
    }
    EXIT_OK
}

fn run_fingerprint_verify(args: &[String]) -> i32 {
    println!("Swipe or touch the fingerprint reader to verify...");
    let mut cmd = Command::new("fprintd-verify");
    cmd.args(args)
        .stdin(Stdio::inherit())
        .stdout(Stdio::inherit())
        .stderr(Stdio::inherit());
    match cmd.status() {
        Ok(s) if s.success() => {
            println!("Fingerprint verified successfully!");
            EXIT_OK
        }
        Ok(s) => {
            eprintln!("verification failed: exit {}", s.code().unwrap_or(1));
            EXIT_FAIL
        }
        Err(err) => {
            eprintln!("verification failed: {err}");
            EXIT_FAIL
        }
    }
}

pub fn toren_fingerprint(args: &[String]) -> i32 {
    if args.is_empty() || args[0] == "status" {
        return run_fingerprint_status();
    }
    match args[0].as_str() {
        "enroll" => run_fingerprint_enroll(&args[1..]),
        "verify" => run_fingerprint_verify(&args[1..]),
        "enable" => run_fingerprint_enable(),
        "disable" => run_fingerprint_disable(),
        "-h" | "--help" | "help" => {
            print!("{FINGERPRINT_USAGE}");
            EXIT_OK
        }
        other => {
            eprint!("toren fingerprint: unknown verb {other:?}\n\n{FINGERPRINT_USAGE}");
            EXIT_USAGE
        }
    }
}

#[cfg(test)]
mod tests {
    use super::reader_in_fprintd_list;

    #[test]
    fn only_a_named_reader_counts() {
        for none in [
            "",
            "Usage: fprintd-list <username> [usernames...]\n",
            "No devices available\n",
            "Impossible to get devices: The name net.reactivated.Fprint was not provided by any .service files\n",
        ] {
            assert_eq!(reader_in_fprintd_list(none), None, "{none}");
        }
        let at = "found 1 devices\nDevice at /net/reactivated/Fprint/Device/0\nUsing device /net/reactivated/Fprint/Device/0\n";
        for (rest, want) in [
            ("User me has no fingers enrolled for Goodix MOC Fingerprint Sensor.\n", "Goodix MOC Fingerprint Sensor"),
            ("Fingerprints for user me on Synaptics Sensors (press):\n - #0: right-index-finger\n", "Synaptics Sensors (press)"),
            ("", "Device at /net/reactivated/Fprint/Device/0"),
        ] {
            assert_eq!(reader_in_fprintd_list(&format!("{at}{rest}")).as_deref(), Some(want));
        }
    }
}
