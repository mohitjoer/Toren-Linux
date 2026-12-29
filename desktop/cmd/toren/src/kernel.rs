//! `toren kernel` — manage Void Linux kernel series.

use std::fs;
use std::path::Path;
use std::process::{Command, Stdio};
use std::sync::Mutex;

use crate::helpers::{EXIT_FAIL, EXIT_OK, EXIT_USAGE};
use crate::sys::run_privileged;

pub const KERNEL_USAGE: &str = r#"Usage: toren kernel [list [--json] | set NAME | remove NAME]

Manages Void Linux kernel series on Toren OS.

Commands:
  list              list installed, running, and available Void kernel series
  set NAME          install kernel NAME if needed, start it by default from now on,
                    and keep the others in the boot menu
  remove NAME       remove an installed kernel (refuses running or last installed)

Supported Void kernel series:
  linux             current stable Void kernel
  linux-lts         long-term support kernel
  linux-mainline    mainline development kernel
"#;

static BOOT_DIR: Mutex<String> = Mutex::new(String::new());
static UNAME: Mutex<Option<fn() -> Result<String, String>>> = Mutex::new(None);
static XBPS: Mutex<Option<fn(&str) -> bool>> = Mutex::new(None);
static PRIV: Mutex<Option<fn(&[&str]) -> Result<(), String>>> = Mutex::new(None);

pub fn set_kernel_boot_dir(path: &str) {
    *BOOT_DIR.lock().unwrap_or_else(|e| e.into_inner()) = path.to_string();
}

pub fn set_kernel_uname(f: Option<fn() -> Result<String, String>>) {
    *UNAME.lock().unwrap_or_else(|e| e.into_inner()) = f;
}

fn boot_dir() -> String {
    let d = BOOT_DIR.lock().unwrap_or_else(|e| e.into_inner()).clone();
    if d.is_empty() {
        "/boot".into()
    } else {
        d
    }
}

fn kernel_uname_r() -> Result<String, String> {
    if let Some(f) = *UNAME.lock().unwrap_or_else(|e| e.into_inner()) {
        return f();
    }
    let out = Command::new("uname").arg("-r").output().map_err(|e| e.to_string())?;
    Ok(String::from_utf8_lossy(&out.stdout).trim().to_string())
}

fn kernel_xbps_query(pkg: &str) -> bool {
    if let Some(f) = *XBPS.lock().unwrap_or_else(|e| e.into_inner()) {
        return f(pkg);
    }
    Command::new("xbps-query")
        .arg(pkg)
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status()
        .map(|s| s.success())
        .unwrap_or(false)
}

fn kernel_privileged(args: &[&str]) -> Result<(), String> {
    if let Some(f) = *PRIV.lock().unwrap_or_else(|e| e.into_inner()) {
        return f(args);
    }
    run_privileged(args)
}

pub fn toren_kernel(args: &[String]) -> i32 {
    if args.is_empty() || args[0] == "list" {
        if args.iter().any(|a| a == "--json") {
            return kernel_list_json();
        }
        return kernel_list();
    }
    match args[0].as_str() {
        // For /etc/default/grub: the file of the kernel to start by default.
        // Prints nothing when there is none, and GRUB then starts the newest.
        "image" if args.len() > 1 => {
            let series = kernel_series(&args[1], &kernel_run_depends(&args[1], false));
            let dir = boot_dir();
            if let Some(k) = series.and_then(|s| newest_of(&s, &get_installed_kernels(&dir))) {
                println!("{dir}/vmlinuz-{k}");
            }
            EXIT_OK
        }
        "set" => {
            if args.len() < 2 {
                eprintln!("toren kernel set: missing kernel name");
                eprint!("{KERNEL_USAGE}");
                return EXIT_USAGE;
            }
            kernel_set(&args[1])
        }
        "remove" | "rm" => {
            if args.len() < 2 {
                eprintln!("toren kernel remove: missing kernel name");
                eprint!("{KERNEL_USAGE}");
                return EXIT_USAGE;
            }
            kernel_remove(&args[1])
        }
        other => {
            eprintln!("toren kernel: unknown subcommand {other:?}\n");
            eprint!("{KERNEL_USAGE}");
            EXIT_USAGE
        }
    }
}

pub fn get_installed_kernels(boot_dir: &str) -> Vec<String> {
    let mut installed = Vec::new();
    let Ok(entries) = fs::read_dir(boot_dir) else {
        return installed;
    };
    for e in entries.flatten() {
        let name = e.file_name().to_string_lossy().into_owned();
        if let Some(rest) = name.strip_prefix("vmlinuz-") {
            installed.push(rest.to_string());
        }
    }
    installed
}

fn kernel_list() -> i32 {
    let running = kernel_uname_r().unwrap_or_else(|_| "unknown".into());
    let installed = get_installed_kernels(&boot_dir());
    println!("Void Linux Kernel Series:");
    for series in ["linux", "linux-lts", "linux-mainline"] {
        let status = if kernel_xbps_query(series) {
            "installed"
        } else {
            "available"
        };
        println!("  {series:<16} [{status}]");
    }
    println!("\nInstalled Kernels (/boot):");
    if installed.is_empty() {
        println!("  (none found in /boot)");
    } else {
        for k in installed {
            let extra = if k == running { " (running)" } else { "" };
            println!("  {k:<24}{extra}");
        }
    }
    EXIT_OK
}

/// 7.10.2_1 is newer than 7.9.30_2.
fn version_key(v: &str) -> Vec<u64> {
    v.split(['.', '_']).map(|n| n.parse().unwrap_or(0)).collect()
}

fn newest_of(series: &str, installed: &[String]) -> Option<String> {
    installed
        .iter()
        .filter(|k| in_series(k, series))
        .max_by_key(|k| version_key(k))
        .cloned()
}

/// The kernel that `set` chose, read back from /etc/default/grub.
fn chosen_kernel(grub: &str) -> Option<&str> {
    grub.lines()
        .filter_map(|l| l.strip_prefix("GRUB_TOP_LEVEL=$(toren kernel image "))
        .filter_map(|l| l.strip_suffix(')'))
        .next_back()
}

/// What Settings shows: the standard and the newest kernel, and which one starts.
fn kernel_list_json() -> i32 {
    let grub = fs::read_to_string(GRUB_DEFAULTS).unwrap_or_default();
    let mainline = kernel_xbps_query("linux-mainline");
    let default = chosen_kernel(&grub)
        .filter(|name| kernel_xbps_query(name))
        .unwrap_or(if mainline { "linux-mainline" } else { "linux" });
    let choices: Vec<_> = ["linux", "linux-mainline"]
        .iter()
        .map(|name| {
            let installed = kernel_xbps_query(name);
            serde_json::json!({
                "name": name,
                "series": kernel_series(name, &kernel_run_depends(name, !installed)),
                "installed": installed,
                "default": *name == default,
            })
        })
        .collect();
    let running = kernel_uname_r().unwrap_or_default();
    println!("{}", serde_json::json!({ "running": running, "choices": choices }));
    EXIT_OK
}

fn has_nvidia_driver() -> bool {
    ["nvidia", "nvidia-dkms", "nvidia-open", "nvidia580-dkms"]
        .iter()
        .any(|p| kernel_xbps_query(p))
}

pub fn kernel_set(name: &str) -> i32 {
    let name = name.trim();
    let supported = matches!(name, "linux" | "linux-lts" | "linux-mainline");
    if !supported && !name.starts_with("linux") {
        eprintln!(
            "toren kernel set: unsupported kernel series {name:?} (expected linux, linux-lts, or linux-mainline)"
        );
        return EXIT_FAIL;
    }
    let mut pkgs = vec![name.to_string()];
    if has_nvidia_driver() {
        let headers = format!("{name}-headers");
        println!("toren kernel set: NVIDIA driver detected, verifying matching headers package {headers}...");
        if !kernel_xbps_query(&headers) && Command::new("xbps-query")
            .args(["-R", &headers])
            .stdout(Stdio::null())
            .status()
            .map(|s| !s.success())
            .unwrap_or(true)
        {
            eprintln!(
                "toren kernel set: matching kernel headers {headers} not found in repositories. Refusing to switch kernel to prevent NVIDIA build failure."
            );
            return EXIT_FAIL;
        }
        pkgs.push(headers);
    }
    // Going back to a kernel that is still there needs no internet.
    pkgs.retain(|p| !kernel_xbps_query(p));
    if !pkgs.is_empty() {
        println!("toren kernel set: installing {}...", pkgs.join(", "));
        let mut args = vec!["xbps-install", "-Sy"];
        args.extend(pkgs.iter().map(String::as_str));
        if let Err(err) = kernel_privileged(&args) {
            eprintln!("toren kernel set: xbps-install failed: {err}");
            return EXIT_FAIL;
        }
    }
    if let Err(err) = set_grub_default_kernel(name) {
        eprintln!("toren kernel set: {name} is installed, but could not be made the default: {err}");
        return EXIT_FAIL;
    }
    println!("toren kernel set: regenerating GRUB configuration...");
    if let Err(err) = kernel_privileged(&["grub-mkconfig", "-o", "/boot/grub/grub.cfg"]) {
        eprintln!("toren kernel set: grub-mkconfig failed: {err}");
        return EXIT_FAIL;
    }
    println!("\n✓ {name} starts from now on. Restart the computer to use it.");
    println!("  The other kernels stay in the boot menu, under Advanced options.");
    EXIT_OK
}

const GRUB_DEFAULTS: &str = "/etc/default/grub";

/// GRUB starts the newest kernel unless it is told which one goes on top. The
/// file is read by a shell at every grub-mkconfig, so it asks for the newest
/// kernel of the chosen series each time and an update never leaves it behind.
fn set_grub_default_kernel(name: &str) -> Result<(), String> {
    if !name.chars().all(|c| c.is_ascii_alphanumeric() || "-._".contains(c)) {
        return Err(format!("{name:?} is not a kernel name"));
    }
    kernel_privileged(&[
        "sh",
        "-c",
        r#"sed -i '/^GRUB_TOP_LEVEL=/d; /^GRUB_DEFAULT=/d' "$1" &&
printf 'GRUB_DEFAULT=0\nGRUB_TOP_LEVEL=$(toren kernel image %s)\n' "$2" >>"$1""#,
        "sh",
        GRUB_DEFAULTS,
        name,
    ])
}

/// The version series a kernel name stands for ("7.3" for linux-mainline, whose
/// package only depends on linux7.3), or the name itself when it is a version.
fn kernel_series(name: &str, run_depends: &str) -> Option<String> {
    let version = |s: &str| {
        let v = s.strip_prefix("linux").unwrap_or(s);
        let v: String = v.chars().take_while(|c| !">=<".contains(*c)).collect();
        (v.contains('.') && v.starts_with(|c: char| c.is_ascii_digit())).then_some(v)
    };
    version(name).or_else(|| run_depends.split_whitespace().find_map(version))
}

/// 7.3.11_1 is in the series 7.3, and 7.30.1_1 is not.
fn in_series(kernel: &str, series: &str) -> bool {
    kernel == series || kernel.strip_prefix(series).is_some_and(|rest| rest.starts_with('.'))
}

/// Why this series has to stay, if it does.
fn keep_reason(series: &str, running: &str, installed: &[String]) -> Option<String> {
    if in_series(running, series) {
        return Some(format!(
            "it is the running kernel ({running}). Reboot into another kernel first."
        ));
    }
    if installed.iter().all(|k| in_series(k, series)) {
        return Some("it is the only installed kernel on this machine.".into());
    }
    None
}

fn kernel_run_depends(name: &str, from_repo: bool) -> String {
    Command::new("xbps-query")
        .args(from_repo.then_some("-R"))
        .args(["-p", "run_depends", name])
        .output()
        .map(|o| String::from_utf8_lossy(&o.stdout).into_owned())
        .unwrap_or_default()
}

pub fn kernel_remove(name: &str) -> i32 {
    let name = name.trim();
    let Some(series) = kernel_series(name, &kernel_run_depends(name, false)) else {
        eprintln!("toren kernel remove: {name:?} is not an installed kernel.");
        return EXIT_FAIL;
    };
    let running = match kernel_uname_r() {
        Ok(r) if !r.is_empty() => r,
        _ => {
            eprintln!("toren kernel remove: cannot tell which kernel is running, so nothing was removed.");
            return EXIT_FAIL;
        }
    };
    if let Some(why) = keep_reason(&series, &running, &get_installed_kernels(&boot_dir())) {
        eprintln!("toren kernel remove: cannot remove {name:?}: {why}");
        return EXIT_FAIL;
    }
    let mut pkgs = vec![name.to_string()];
    if kernel_xbps_query(&format!("{name}-headers")) {
        pkgs.push(format!("{name}-headers"));
    }
    println!("toren kernel remove: removing {}...", pkgs.join(", "));
    let mut args = vec!["xbps-remove", "-Ry"];
    let owned: Vec<&str> = pkgs.iter().map(String::as_str).collect();
    args.extend(owned);
    if let Err(err) = kernel_privileged(&args) {
        eprintln!("toren kernel remove: xbps-remove failed: {err}");
        return EXIT_FAIL;
    }
    // Void keeps a removed kernel's files in /boot, but not its initramfs. Left
    // there, it stays first in the boot menu and cannot start.
    if let Err(err) = kernel_privileged(&["vkpurge", "rm", &format!("{series}.*")]) {
        eprintln!("toren kernel remove: clearing the old kernel's files failed: {err}");
        return EXIT_FAIL;
    }
    println!("toren kernel remove: regenerating GRUB configuration...");
    if let Err(err) = kernel_privileged(&["grub-mkconfig", "-o", "/boot/grub/grub.cfg"]) {
        eprintln!("toren kernel remove: grub-mkconfig failed: {err}");
        return EXIT_FAIL;
    }
    println!("✓ Kernel {name} removed.");
    EXIT_OK
}

#[allow(dead_code)]
fn _unused_path() {
    let _ = Path::new("/");
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_name_stands_for_its_series() {
        let deps = "linux7.3>=0\nlinux-base>=0\n";
        assert_eq!(kernel_series("linux-mainline", deps).as_deref(), Some("7.3"));
        assert_eq!(kernel_series("linux", "linux-base>=0 linux6.18>=0").as_deref(), Some("6.18"));
        assert_eq!(kernel_series("linux7.3", "").as_deref(), Some("7.3"));
        assert_eq!(kernel_series("7.3.11_1", "").as_deref(), Some("7.3.11_1"));
        assert_eq!(kernel_series("linux-lts", ""), None);
    }

    #[test]
    fn the_chosen_kernel_is_the_newest_of_its_series() {
        let all: Vec<String> =
            ["7.3.11_1", "6.18.9_1", "6.18.71_1", "6.18.71_2"].map(String::from).into();
        assert_eq!(newest_of("6.18", &all).as_deref(), Some("6.18.71_2"));
        assert_eq!(newest_of("6.12", &all), None);
        let grub = "GRUB_DEFAULT=0\nGRUB_TOP_LEVEL=$(toren kernel image linux)\n";
        assert_eq!(chosen_kernel(grub), Some("linux"));
        assert_eq!(chosen_kernel("GRUB_DEFAULT=0\n"), None);
    }

    #[test]
    fn the_running_and_the_last_kernel_stay() {
        let both = ["7.3.11_1".to_string(), "6.18.71_1".to_string()];
        assert!(keep_reason("7.3", "7.3.11_1", &both).unwrap().contains("running"));
        assert!(keep_reason("7.3.11_1", "7.3.11_1", &both).unwrap().contains("running"));
        assert_eq!(keep_reason("7.3", "6.18.71_1", &both), None);
        assert_eq!(keep_reason("7.3", "7.30.1_1", &["7.3.11_1".into(), "7.30.1_1".into()]), None);
        let two_of_one = ["7.3.10_1".to_string(), "7.3.11_1".to_string()];
        assert!(keep_reason("7.3", "6.18.71_1", &two_of_one).unwrap().contains("only"));
    }
}
