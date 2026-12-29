//! `toren update` — pull Toren, update packages, refresh the desktop.

use std::env;
use std::fs;
use std::io::{BufRead, BufReader};
use std::path::Path;
use std::process::{Command, Stdio};
use std::cell::RefCell;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::time::Duration;

use regex::Regex;
use toren_overlay::{status_of, update as overlay_update, Paths};
use toren_runner::exec;

use crate::channel::pinned_channel;
use crate::channel_follow::{
    fetch_channel, gated_target, github_repo_of, is_ancestor_in, set_update_wait, sync_to_target,
};
use crate::flags::{new_flags, parse_flags};
use crate::helpers::{
    applied_commit, look_path, or_unknown, run_user_hooks, xbps_channel, EXIT_FAIL, EXIT_NO_MATCH,
    EXIT_OK, EXIT_USAGE,
};
use crate::manage::git_snapshot;
use crate::refresh::{refresh_as_sudo_user, refresh_main};
use crate::snapshot::{
    create_btrfs_snapshot, is_btrfs_root, prune_btrfs_snapshots, KEEP_UPDATE_SNAPSHOTS,
};
use crate::status::overlay_paths;
use crate::sys::{check_applyable, euid, git_out, is_update_cache, only_root_writes, repo_git, self_path, short, SYSTEM_SOURCE};
use crate::updateui::{summarize, tell, UpdateUi, UI_DIM, UI_RESET};
use crate::upkeep::report_reboot_needed;

pub const UPDATE_USAGE: &str = r#"Usage: toren update [flags]
       sudo toren update [flags]

Updates Toren desktop packages and configuration. When run as a normal user,
it updates Toren packages, overlays, and git code. When run as root (or with sudo),
it also updates all base system packages (XBPS) and creates a Btrfs snapshot.

  --root DIR       operate on a tree under this directory
  --dry-run        do the snapshot and preserve steps, fetch nothing
  --no-snapshot    skip the config snapshot
  --unstable       pull latest code changes from the dev-unstable branch
  --branch NAME    specify a git branch to pull code updates from
  --channel NAME   update channel (stable, unstable)
  --system         update all system packages (XBPS) even when unprivileged
  --toren-only     only update Toren packages and components (skip XBPS)
  --check          only report whether a newer Toren is available (exit 3 if so)
  --force          take the tip of the branch without checking CI, and reapply
                   even when it is already the applied commit
  --wait           wait for CI still running on the newest commit instead of
                   taking the last one that passed

Order: system packages (as root), then Toren from its branch (main by
default) and its apps, Flatpaks, and a refresh of the running desktop.

Toren follows the branch safely: the fetch is bounded and never prompts (offline,
the copy fetched before is used); the target is the newest commit whose GitHub
checks all passed, not the tip; a target older than the applied commit is never
applied. The update keeps its own clone in /var/cache/toren/source, which only
root can change, because its scripts run as root. To install a checkout of your
own instead, name it: sudo TOREN_SRC_DIR=DIR toren update. It is only
fast-forwarded and keeps local work. What changed is listed and
the checkout is applied by installation/apply-repo.sh, which records the commit
and the checkout it came from. Nothing new means nothing is rebuilt.
"#;

const DEFAULT_GIT_REPO_URL: &str = "https://github.com/mohitjoer/Toren-Linux.git";
const OFFICIAL_REPO: &str = "mohitjoer/Toren-Linux";
const APPLIED_SOURCE_FILE: &str = "/usr/share/toren/applied-source";

static UPDATE_FORCE: Mutex<bool> = Mutex::new(false);
static APPLY_ARGS: Mutex<Option<fn(&str, &str) -> Vec<String>>> = Mutex::new(None);

pub fn set_apply_repo_args(f: Option<fn(&str, &str) -> Vec<String>>) {
    *APPLY_ARGS.lock().unwrap_or_else(|e| e.into_inner()) = f;
}

fn update_force() -> bool {
    *UPDATE_FORCE.lock().unwrap_or_else(|e| e.into_inner())
}

pub fn resolve_update_branch(
    unstable: bool,
    branch: &str,
    channel: &str,
    root: &str,
) -> String {
    if unstable {
        return "dev-unstable".into();
    }
    if !branch.is_empty() {
        return branch.to_string();
    }
    if channel == "unstable" || channel == "dev-unstable" {
        return "dev-unstable".into();
    }
    if channel == "stable" {
        return "main".into();
    }
    let pinned = pinned_channel(root);
    if pinned == "unstable" {
        return "dev-unstable".into();
    }
    if pinned == "stable" {
        return "main".into();
    }
    if let Ok(ch) = xbps_channel(root) {
        if ch == "unstable" || ch == "dev-unstable" {
            return "dev-unstable".into();
        }
    }
    "main".into()
}

pub fn toren_update(args: &[String]) -> i32 {
    let mut set = new_flags();
    set.string("root", "");
    set.bool("dry-run", false);
    set.bool("no-snapshot", false);
    set.bool("unstable", false);
    set.string("branch", "");
    set.string("channel", "");
    set.bool("system", false);
    set.bool("toren-only", false);
    set.bool("check", false);
    set.bool("force", false);
    set.bool("wait", false);
    if parse_flags(&mut set, args).is_err() {
        eprint!("{UPDATE_USAGE}");
        return EXIT_USAGE;
    }
    let root = set.get_string("root");
    let dry_run = set.get_bool("dry-run");
    let no_snapshot = set.get_bool("no-snapshot");
    let target_branch = resolve_update_branch(
        set.get_bool("unstable"),
        &set.get_string("branch"),
        &set.get_string("channel"),
        &root,
    );
    *UPDATE_FORCE.lock().unwrap_or_else(|e| e.into_inner()) = set.get_bool("force");
    set_update_wait(set.get_bool("wait"));
    if set.get_bool("check") {
        return check_for_update(&target_branch, &root);
    }
    let paths = match overlay_paths(&root) {
        Ok(p) => p,
        Err(err) => {
            eprintln!("toren update: {err}");
            return EXIT_FAIL;
        }
    };
    let is_root = euid() == 0;
    let update_system_pkgs = (is_root || set.get_bool("system")) && !set.get_bool("toren-only");

    let toren_err: RefCell<Option<String>> = RefCell::new(None);
    let packages_err: RefCell<Option<String>> = RefCell::new(None);
    let ui: RefCell<Option<UpdateUi>> = RefCell::new(None);
    let snapshot_step = update_system_pkgs && !no_snapshot && is_btrfs_root();
    let snapshot_fn = |p: &Paths| -> std::io::Result<()> {
        git_snapshot(p).map_err(|e| std::io::Error::new(std::io::ErrorKind::Other, e))?;
        if !dry_run && snapshot_step {
            let mut ui_guard = ui.borrow_mut();
            let ui_ref = ui_guard.as_mut().unwrap();
            ui_ref.begin("System snapshot");
            match create_btrfs_snapshot() {
                Err(err) => ui_ref.end(Some(&format!("btrfs snapshot: {err}")), ""),
                Ok(snap) if !snap.is_empty() => {
                    println!("created system Btrfs snapshot: {snap}");
                    prune_btrfs_snapshots("/.snapshots", KEEP_UPDATE_SNAPSHOTS);
                    ui_ref.end(None, snap.rsplit('/').next().unwrap_or(""));
                }
                Ok(_) => ui_ref.end(None, "not available"),
            }
        }
        Ok(())
    };

    if !dry_run {
        run_user_hooks("pre-update", &[]);
    }
    // Until the update is done: a password prompt would be lost behind the
    // progress line, and a long build outlasts sudo's own timeout.
    let _sudo = (!dry_run).then(|| prime_sudo(is_root));
    if !dry_run {
        let mut steps = 5;
        if snapshot_step {
            steps += 1;
        }
        if update_system_pkgs && is_btrfs_root() {
            steps += 1;
        }
        *ui.borrow_mut() = Some(UpdateUi::new(steps, &target_branch));
    }

    let snapshot_ref: Option<&dyn Fn(&Paths) -> std::io::Result<()>> = if no_snapshot {
        None
    } else {
        Some(&snapshot_fn)
    };

    if !dry_run {
        let fetch = || -> std::io::Result<()> {
            let mut ui_guard = ui.borrow_mut();
            let ui_ref = ui_guard.as_mut().unwrap();
            if update_system_pkgs {
                ui_ref.begin("System packages");
                match void_fetch() {
                    Ok(()) => ui_ref.end(None, ""),
                    Err(err) => {
                        ui_ref.end(Some(&err), "");
                        *packages_err.borrow_mut() = Some(err);
                    }
                }
            } else {
                ui_ref.skip("System packages", "sudo toren update updates them");
            }
            ui_ref.begin(&format!("Toren ({target_branch})"));
            match pull_git_updates(&target_branch, &root) {
                Ok(applied) => {
                    if !applied && root.is_empty() {
                        update_apps();
                    }
                    ui_ref.end(None, "");
                }
                Err(err) => {
                    *toren_err.borrow_mut() = Some(err.clone());
                    ui_ref.end(Some(&format!("Toren was not updated: {err}")), "");
                }
            }
            if root.is_empty() {
                ui_ref.begin("One-time fixes");
                match run_update_migrations() {
                    Ok(()) => ui_ref.end(None, ""),
                    Err(err) => {
                        if toren_err.borrow().is_none() {
                            *toren_err.borrow_mut() = Some(err.clone());
                        }
                        ui_ref.end(Some(&err), "");
                    }
                }
            } else {
                ui_ref.skip("One-time fixes", "not for --root");
            }
            Ok(())
        };
        if let Err(err) = overlay_update(&paths, snapshot_ref, Some(&fetch)) {
            eprintln!("toren update: {err}");
            return EXIT_FAIL;
        }
    } else if let Err(err) = overlay_update(&paths, snapshot_ref, None) {
        eprintln!("toren update: {err}");
        return EXIT_FAIL;
    }

    if !dry_run {
        let mut ui_guard = ui.borrow_mut();
        let ui_ref = ui_guard.as_mut().unwrap();
        if look_path("flatpak").is_some() {
            ui_ref.begin("Flatpak apps");
            match update_flatpaks() {
                Ok(()) => ui_ref.end(None, ""),
                Err(err) => ui_ref.end(Some(&err), ""),
            }
        } else {
            ui_ref.skip("Flatpak apps", "flatpak is not installed");
        }
        if update_system_pkgs && is_btrfs_root() {
            if look_path("grub-mkconfig").is_some() {
                ui_ref.begin("Boot menu");
                let status = Command::new("grub-mkconfig")
                    .args(["-o", "/boot/grub/grub.cfg"])
                    .stdin(Stdio::inherit())
                    .stdout(Stdio::inherit())
                    .stderr(Stdio::inherit())
                    .status();
                match status {
                    Ok(s) if s.success() => ui_ref.end(None, ""),
                    Ok(s) => ui_ref.end(Some(&format!("grub-mkconfig exited {}", s.code().unwrap_or(1))), ""),
                    Err(err) => ui_ref.end(Some(&err.to_string()), ""),
                }
            } else {
                ui_ref.skip("Boot menu", "grub-mkconfig is not installed");
            }
        }
    }

    let status = match status_of(&paths) {
        Ok(s) => s,
        Err(err) => {
            if let Some(ui) = ui.borrow_mut().as_mut() {
                ui.finish(false, "Update failed");
            }
            eprintln!("toren update: {err}");
            return EXIT_FAIL;
        }
    };
    for line in [
        format!("updated to revision {}", status.revision),
        format!(
            "config materialized; {} user edit(s), {} stale, {} missing",
            status.edits, status.stale, status.missing
        ),
    ] {
        match ui.borrow().as_ref() {
            Some(ui) => ui.detail(&line),
            None => println!("{line}"),
        }
    }

    if !dry_run {
        let mut ui_guard = ui.borrow_mut();
        let ui_ref = ui_guard.as_mut().unwrap();
        ui_ref.begin("Desktop refresh");
        let code = if euid() == 0 {
            refresh_as_sudo_user()
        } else {
            refresh_main(
                &mut std::io::stdout(),
                &mut std::io::stderr(),
                &exec(Duration::from_secs(20)),
            )
        };
        if code != EXIT_OK {
            ui_ref.end(
                Some(&format!(
                    "the desktop refresh exited {code}; `toren refresh` tries again"
                )),
                "",
            );
        } else {
            ui_ref.end(None, &format!("revision {}", status.revision));
        }
    }

    if let Some(err) = toren_err.borrow().clone() {
        if let Some(ui) = ui.borrow_mut().as_mut() {
            ui.finish(false, "Toren was not updated");
        }
        if !ui.borrow().as_ref().is_some_and(|ui| ui.fancy) {
            eprintln!("\n==> Toren update FAILED: {err}");
            if let Some(err) = packages_err.borrow().as_ref() {
                eprintln!("==> Not every system package was updated either: {err}");
            }
        }
        eprintln!("==> The desktop was refreshed, but runs the code it had before. `toren doctor` checks the system.");
        return EXIT_FAIL;
    }

    if let Some(err) = packages_err.borrow().clone() {
        if let Some(ui) = ui.borrow_mut().as_mut() {
            ui.finish(false, "Toren is up to date, but not every system package is");
        }
        if !ui.borrow().as_ref().is_some_and(|ui| ui.fancy) {
            eprintln!("\n==> Toren is up to date, but not every system package was updated: {err}");
        }
        report_reboot_needed();
        run_user_hooks("post-update", &[]);
        return EXIT_FAIL;
    }

    if let Some(ui) = ui.borrow_mut().as_mut() {
        if ui.fancy {
            if !update_system_pkgs && !set.get_bool("toren-only") {
                ui.finish(true, "Toren is up to date");
                println!("  {UI_DIM}System packages too: sudo toren update{UI_RESET}");
                println!();
            } else if set.get_bool("toren-only") {
                ui.finish(true, "Toren is up to date");
            } else {
                ui.finish(true, "System and Toren are up to date");
                report_reboot_needed();
            }
        } else if !update_system_pkgs && !set.get_bool("toren-only") {
            println!("\n--------------------------------------------------------------------------------");
            println!("==> Toren packages and desktop components are up to date.");
            println!("==> Recommendation: To update all base system packages (XBPS) and OS, run:");
            println!("    sudo toren update");
            println!("--------------------------------------------------------------------------------");
        } else if set.get_bool("toren-only") {
            println!("\n==> Toren update complete.");
        } else {
            println!("\n==> Full system and Toren update complete.");
            report_reboot_needed();
        }
    } else if dry_run {
        // dry-run prints the overlay summary only
    }

    if !dry_run {
        run_user_hooks("post-update", &[]);
    }
    EXIT_OK
}

/// Packages Brave for this machine; no repository carries it.
const BRAVE_SCRIPT: &str = "/usr/share/toren/packaging/build-brave.sh";

fn void_fetch() -> Result<(), String> {
    // Here and nowhere else: two XBPS at once write into the same package list and break it
    let packages = run_tpm_update().and_then(|done| if done { Ok(()) } else { run_local_xbps_update() });
    // Brave gets its security fixes even while a repository is behind
    let brave = update_brave();
    packages.and(brave)
}

/// A browser cannot wait for the next Toren commit to get its security fixes.
/// Does nothing when Brave was removed.
fn update_brave() -> Result<(), String> {
    if !Path::new(BRAVE_SCRIPT).is_file() {
        return Ok(());
    }
    let (_, status) = run_echoed(&mut elevate("sh", &[BRAVE_SCRIPT, "--update"]))?;
    if status.success() {
        Ok(())
    } else {
        Err("Brave was not updated; the next update tries again".into())
    }
}

/// Updates Toren Files, Viewer, Connect, Assistant and tpm.
const APPS_SCRIPT: &str = "/usr/share/toren/packaging/update-apps.sh";

/// Toren's apps have repositories of their own, so a new version of one does
/// not wait for the next Toren commit. A failure is only noted: Toren itself is
/// as it should be, and the next update tries again.
fn update_apps() {
    if !Path::new(APPS_SCRIPT).is_file() {
        return;
    }
    if euid() != 0 && unsafe { libc::isatty(libc::STDIN_FILENO) } != 1 {
        // nobody is there to give sudo a password
        return;
    }
    let mut cmd = elevate("sh", &[APPS_SCRIPT]);
    cmd.stdout(Stdio::piped()).stderr(Stdio::piped());
    match run_echoed(&mut cmd) {
        Ok((out, status)) => {
            for app in updated_apps(&out) {
                tell(&format!("    {app} was updated"));
            }
            if !status.success() {
                tell("    not every Toren app could be updated; the next update tries again");
            }
        }
        Err(err) => tell(&format!("    Toren's apps were not updated: {err}")),
    }
}

/// The apps update-apps.sh says it replaced.
pub fn updated_apps(out: &str) -> Vec<&str> {
    out.lines()
        .filter_map(|l| l.strip_prefix("update-apps: updated "))
        .map(str::trim)
        .collect()
}

fn elevate(prog: &str, args: &[&str]) -> Command {
    if euid() != 0 {
        let mut cmd = Command::new("sudo");
        cmd.arg(prog).args(args);
        cmd
    } else {
        let mut cmd = Command::new(prog);
        cmd.args(args);
        cmd
    }
}

/// Run a command with piped output, passing each line on as it arrives and
/// returning all of it.
fn run_echoed(cmd: &mut Command) -> Result<(String, std::process::ExitStatus), String> {
    fn echo(from: impl std::io::Read) -> String {
        let mut from = BufReader::new(from);
        let mut all = String::new();
        let mut line = Vec::new();
        while matches!(from.read_until(b'\n', &mut line), Ok(n) if n > 0) {
            let text = String::from_utf8_lossy(&line).into_owned();
            print!("{text}");
            all.push_str(&text);
            line.clear();
        }
        all
    }
    let mut child = cmd.spawn().map_err(|e| e.to_string())?;
    let (out, err) = (child.stdout.take(), child.stderr.take());
    let stderr = std::thread::spawn(move || err.map(echo).unwrap_or_default());
    let mut text = out.map(echo).unwrap_or_default();
    text.push_str(&stderr.join().unwrap_or_default());
    let status = child.wait().map_err(|e| e.to_string())?;
    Ok((text, status))
}

/// "2 updated, 1 installed" from xbps-install's closing line, which it prints
/// only when there was something to do.
pub fn xbps_summary(out: &str) -> String {
    let re = Regex::new(r"(?m)^\d+ downloaded, (\d+) installed, (\d+) updated, .*?(\d+) removed")
        .expect("xbps summary");
    let Some(c) = re.captures(out) else {
        return "up to date".to_string();
    };
    let parts: Vec<String> = [(2, "updated"), (1, "installed"), (3, "removed")]
        .into_iter()
        .filter(|(i, _)| &c[*i] != "0")
        .map(|(i, what)| format!("{} {what}", &c[i]))
        .collect();
    if parts.is_empty() {
        "up to date".to_string()
    } else {
        parts.join(", ")
    }
}

/// tpm repairs a damaged package list, downloads several packages at once and holds
/// back what waits for a library. False when it is missing or older than these options
/// (it answers 2): then XBPS does it, as before.
fn run_tpm_update() -> Result<bool, String> {
    // Toren had an older program of that name, which does not know its own version
    let known = Command::new("tpm").arg("version").stderr(Stdio::null()).output();
    if !known.is_ok_and(|o| o.status.success() && o.stdout.starts_with(b"tpm ")) {
        return Ok(false);
    }
    // the snapshot of this update is taken already, and Flatpak has a step of its own
    tpm_update(elevate("tpm", &["update", "-y", "--from", "void", "--no-snapshot"]))
}

pub fn tpm_update(mut cmd: Command) -> Result<bool, String> {
    cmd.stdin(Stdio::inherit())
        .stdout(Stdio::piped())
        .stderr(Stdio::piped());
    let (text, status) = run_echoed(&mut cmd)?;
    match status.code() {
        Some(0) => {
            let (summary, waiting) = tpm_summary(&text);
            summarize(&summary);
            if !waiting.is_empty() {
                tell(&format!(
                    "==> Held back until their repository rebuilds: {}",
                    waiting.join(" ")
                ));
            }
            Ok(true)
        }
        Some(2) => Ok(false),
        code => Err(format!("tpm update: exit {}", code.unwrap_or(1))),
    }
}

/// What tpm did, in a few words, and the packages it left for later.
pub fn tpm_summary(out: &str) -> (String, Vec<String>) {
    let done = out
        .lines()
        .rev()
        .find_map(|l| l.strip_prefix("Done: "))
        .filter(|l| !l.starts_with("Everything"))
        .map(|l| l.rsplit_once(" in ").map_or(l, |(what, _)| what))
        .unwrap_or("up to date");
    let waiting = out
        .lines()
        .skip_while(|l| !l.starts_with("Wait until their source has caught up"))
        .skip(1)
        .take_while(|l| l.starts_with("  "))
        .flat_map(str::split_whitespace)
        .map(str::to_string)
        .collect();
    (done.to_string(), waiting)
}

fn run_local_xbps_update() -> Result<(), String> {
    let run = || -> Result<(String, Option<i32>), String> {
        let mut cmd = elevate("xbps-install", &["-Su", "-y"]);
        cmd.stdin(Stdio::inherit())
            .stdout(Stdio::piped())
            .stderr(Stdio::piped());
        let (text, status) = run_echoed(&mut cmd)?;
        if status.success() {
            summarize(&xbps_summary(&text));
            Ok((text, None))
        } else {
            Ok((text, status.code()))
        }
    };
    let (out, code) = run()?;
    if code.is_none() {
        return Ok(());
    }
    if code != Some(8) {
        return Err(format!("xbps-install: exit {}", code.unwrap_or(1)));
    }
    let (broken, shlibs) = parse_broken_shlibs(&out);
    let mut hold = broken;
    for lib in shlibs {
        let owner = shlib_owner(&lib);
        if !owner.is_empty() {
            hold.push(owner);
        }
    }
    // What the person holds stays held: only our own holds are taken back below.
    let held = Command::new("xbps-query")
        .arg("-H")
        .output()
        .map(|o| String::from_utf8_lossy(&o.stdout).into_owned())
        .unwrap_or_default();
    hold = not_held(unique_strings(hold), &held);
    if hold.is_empty() {
        return Err("xbps-install: unresolved shared libraries".into());
    }
    tell(&format!(
        "==> A repository has not caught up with a library update; holding back for now: {}",
        hold.join(" ")
    ));
    let mut hold_args = vec!["-m", "hold"];
    let hold_refs: Vec<&str> = hold.iter().map(String::as_str).collect();
    hold_args.extend(hold_refs.iter().copied());
    if !elevate("xbps-pkgdb", &hold_args)
        .status()
        .map(|s| s.success())
        .unwrap_or(false)
    {
        return Err("xbps-pkgdb hold failed".into());
    }
    let retry = run()?;
    let mut unhold_args = vec!["-m", "unhold"];
    unhold_args.extend(hold_refs.iter().copied());
    let _ = elevate("xbps-pkgdb", &unhold_args).status();
    if retry.1.is_some() {
        tell("==> The system packages could not be updated yet; the desktop update continues.");
        return Err("a repository has not caught up with a library update; try again later".into());
    }
    tell(&format!(
        "==> System packages updated; held back until their repository rebuilds: {}",
        hold.join(" ")
    ));
    Ok(())
}

/// The `names` that are not in `held`, the output of `xbps-query -H`: a line such as
/// `linux-firmware-20260101_1` for each package on hold.
pub fn not_held(names: Vec<String>, held: &str) -> Vec<String> {
    let held: Vec<&str> = held
        .lines()
        .filter_map(|l| l.trim().rsplit_once('-').map(|(name, _)| name))
        .collect();
    names.into_iter().filter(|n| !held.contains(&n.as_str())).collect()
}

pub fn parse_broken_shlibs(out: &str) -> (Vec<String>, Vec<String>) {
    let re = Regex::new(r"^\s*(\S+)-[^\-\s]+_[0-9]+: broken, unresolvable shlib [`'](\S+?)'")
        .expect("broken shlib");
    let mut pkgs = Vec::new();
    let mut libs = Vec::new();
    for line in out.lines() {
        if let Some(c) = re.captures(line) {
            pkgs.push(c[1].to_string());
            libs.push(c[2].to_string());
        }
    }
    (unique_strings(pkgs), unique_strings(libs))
}

fn shlib_owner(lib: &str) -> String {
    for dir in ["/usr/lib", "/usr/lib64"] {
        let path = Path::new(dir).join(lib);
        let Ok(out) = Command::new("xbps-query")
            .args(["-o", path.to_str().unwrap_or("")])
            .output()
        else {
            continue;
        };
        if !out.status.success() {
            continue;
        }
        let text = String::from_utf8_lossy(&out.stdout);
        if let Some((pkgver, _)) = text.trim().split_once(':') {
            if let Ok(name) = Command::new("xbps-uhelper")
                .args(["getpkgname", pkgver.trim()])
                .output()
            {
                return String::from_utf8_lossy(&name.stdout).trim().to_string();
            }
        }
    }
    String::new()
}

fn unique_strings(in_: Vec<String>) -> Vec<String> {
    let mut seen = std::collections::HashSet::new();
    let mut out = Vec::new();
    for s in in_ {
        if seen.insert(s.clone()) {
            out.push(s);
        }
    }
    out
}

fn update_flatpaks() -> Result<(), String> {
    if look_path("flatpak").is_none() {
        return Ok(());
    }
    let status = Command::new("flatpak")
        .args(["update", "-y", "--noninteractive"])
        .stdin(Stdio::inherit())
        .stdout(Stdio::inherit())
        .stderr(Stdio::inherit())
        .status()
        .map_err(|e| e.to_string())?;
    if status.success() {
        Ok(())
    } else {
        Err(format!("flatpak update exited {}", status.code().unwrap_or(1)))
    }
}

/// Asks for the sudo password up front and keeps it valid until dropped.
struct SudoSession(Option<Arc<AtomicBool>>);

impl Drop for SudoSession {
    fn drop(&mut self) {
        if let Some(stop) = &self.0 {
            stop.store(true, Ordering::Relaxed);
        }
    }
}

fn prime_sudo(is_root: bool) -> SudoSession {
    if is_root || unsafe { libc::isatty(libc::STDOUT_FILENO) != 1 } || look_path("sudo").is_none() {
        return SudoSession(None);
    }
    let renew = || {
        Command::new("sudo")
            .args(["-n", "-v"])
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .status()
            .is_ok_and(|s| s.success())
    };
    if !renew() {
        println!("Toren needs your password to install the update.");
        let ok = Command::new("sudo").arg("-v").status().is_ok_and(|s| s.success());
        if !ok {
            return SudoSession(None);
        }
    }
    let stop = Arc::new(AtomicBool::new(false));
    let flag = stop.clone();
    std::thread::spawn(move || {
        let mut waited = 0;
        while !flag.load(Ordering::Relaxed) {
            std::thread::sleep(Duration::from_secs(1));
            waited += 1;
            if waited % 60 == 0 && !flag.load(Ordering::Relaxed) && !renew() {
                return;
            }
        }
    });
    SudoSession(Some(stop))
}

fn run_update_migrations() -> Result<(), String> {
    let mut bin = "/usr/bin/toren".to_string();
    if !Path::new(&bin).exists() {
        bin = self_path();
    }
    let status = Command::new(&bin)
        .arg("migrate")
        .stdin(Stdio::inherit())
        .stdout(Stdio::inherit())
        .stderr(Stdio::inherit())
        .status()
        .map_err(|e| e.to_string())?;
    if status.success() {
        Ok(())
    } else {
        Err("a migration failed (toren migrate --list shows which); it runs again on the next update".into())
    }
}

fn follow_branch(repo_dir: &str, branch: &str) -> Result<String, String> {
    let r#ref = fetch_channel(repo_dir, branch)?;
    if update_force() {
        tell(&format!("    --force: taking the tip of {branch} without checking CI"));
        return Ok(git_out(repo_dir, &["rev-parse", &r#ref]));
    }
    let Some(repo) = github_repo_of(repo_dir) else {
        tell("    origin is not on GitHub, so its CI cannot be read; keeping the installed Toren");
        tell(&format!("    `toren update --force` takes the tip of {branch} unchecked"));
        return Ok(String::new());
    };
    if !repo.eq_ignore_ascii_case(OFFICIAL_REPO) {
        tell(&format!("    origin is {repo}, not {OFFICIAL_REPO}; keeping the installed Toren"));
        tell("    `toren update --force` applies it anyway");
        return Ok(String::new());
    }
    match gated_target(repo_dir, &repo, &r#ref) {
        Err(err) => {
            tell(&format!("    could not read CI results from GitHub ({err})"));
            tell("    keeping the installed Toren; `toren update --force` takes the tip unchecked");
            Ok(String::new())
        }
        Ok((target, note)) => {
            if !note.is_empty() {
                tell(&format!("    {note}"));
            }
            if target.is_empty() {
                tell("    keeping the installed Toren");
            }
            Ok(target)
        }
    }
}

/// Whether installing TARGET would take changes away: the installed commit is not part
/// of it, since a test version is installed and the other branch got a fix of its own.
/// A checkout of the person's own keeps their work by itself (sync_to_target).
///
/// The updater's copy holds only the newest commits, where an older installed one looks
/// like a stranger. So "no" is believed only once TARGET's whole history is there.
pub fn takes_changes_away(repo_dir: &str, branch: &str, applied: &str, target: &str) -> Result<bool, String> {
    let known = || git_out(repo_dir, &["cat-file", "-t", applied]) == "commit";
    if !is_update_cache(repo_dir)
        || applied.len() != 40
        || !applied.bytes().all(|b| b.is_ascii_hexdigit())
        || is_ancestor_in(repo_dir, applied, target)
    {
        return Ok(false);
    }
    let shallow = || git_out(repo_dir, &["rev-parse", "--is-shallow-repository"]) == "true";
    if shallow() {
        println!("    reading the whole history, to compare it with the installed Toren (once)");
        let r#ref = format!("+refs/heads/{branch}:refs/remotes/origin/{branch}");
        let read = repo_git(repo_dir, &["fetch", "--quiet", "--no-tags", "--unshallow", "origin", &r#ref])
            .env("GIT_TERMINAL_PROMPT", "0")
            .env("GIT_ASKPASS", "true")
            .env("GIT_HTTP_LOW_SPEED_LIMIT", "1000")
            .env("GIT_HTTP_LOW_SPEED_TIME", "20")
            .status()
            .is_ok_and(|s| s.success());
        if !read {
            return Err("could not read Toren's history to compare it with the installed one; try again later".into());
        }
        if is_ancestor_in(repo_dir, applied, target) {
            return Ok(false);
        }
    }
    // A commit that is nowhere any more: the history was written anew, so go on.
    Ok(known())
}

/// Whether a new Toren was applied, which also updates its apps.
fn pull_git_updates(branch: &str, root: &str) -> Result<bool, String> {
    let repo_dir = install_source(branch).map_err(|e| format!("locating Toren repository: {e}"))?;
    println!("    source: {repo_dir} ({branch})");
    let target = follow_branch(&repo_dir, branch)?;
    if target.is_empty() {
        return Ok(false);
    }
    let applied = applied_commit(root);
    if !applied.is_empty()
        && !update_force()
        && git_out(&repo_dir, &["cat-file", "-t", &applied]) == "commit"
    {
        if git_out(&repo_dir, &["rev-parse", &target]) == git_out(&repo_dir, &["rev-parse", &applied])
        {
            println!(
                "    Toren is already at the latest checked commit {}",
                short(&applied)
            );
            summarize(&format!("up to date ({})", short(&applied)));
            return Ok(false);
        }
        if is_ancestor_in(&repo_dir, &target, &applied) {
            tell(&format!(
                "    the installed Toren ({}) is newer than {}; nothing was applied",
                short(&applied),
                short(&target)
            ));
            return Ok(false);
        }
    }
    if !applied.is_empty()
        && !update_force()
        && takes_changes_away(&repo_dir, branch, &applied, &target)?
    {
        tell(&format!(
            "    the installed Toren ({}) has changes that {branch} does not have yet; nothing was applied",
            short(&applied)
        ));
        if branch == "main" {
            tell("    to follow the test version: sudo toren channel set unstable");
        }
        tell("    to go back to this one all the same: add --force");
        summarize("the installed one is newer");
        return Ok(false);
    }
    let (head, note) = sync_to_target(&repo_dir, branch, &target)?;
    if !note.is_empty() {
        tell(&format!("    {note}"));
    }
    if head == applied && !update_force() {
        println!("    Toren is already at {}", short(&head));
        summarize(&format!("up to date ({})", short(&head)));
        return Ok(false);
    }
    if !applied.is_empty() && applied != head {
        let log = git_out(
            &repo_dir,
            &[
                "log",
                "--oneline",
                "--no-decorate",
                "-n",
                "25",
                &format!("{applied}..{head}"),
            ],
        );
        if !log.is_empty() {
            println!("    new since {}:", short(&applied));
            for l in log.lines() {
                tell(&format!("      {l}"));
            }
        }
    }
    if !update_force() {
        check_applyable(&repo_dir, &head, &target)?;
    }
    println!("    applying {}", short(&head));
    summarize(&if applied.is_empty() || applied == head {
        format!("{} applied", short(&head))
    } else {
        format!("{} → {}", short(&applied), short(&head))
    });
    apply_repo(&repo_dir, root).map(|()| true)
}

fn check_for_update(branch: &str, root: &str) -> i32 {
    let repo_dir = match find_or_clone_repo(branch) {
        Ok(p) => p,
        Err(err) => {
            eprintln!("toren update --check: {err}");
            return EXIT_FAIL;
        }
    };
    let target = match follow_branch(&repo_dir, branch) {
        Ok(t) => t,
        Err(err) => {
            eprintln!("toren update --check: {err}");
            return EXIT_FAIL;
        }
    };
    if target.is_empty() {
        return EXIT_FAIL;
    }
    let applied = applied_commit(root);
    if applied == target {
        println!("up to date: {} ({branch})", short(&target));
        return EXIT_OK;
    }
    if !applied.is_empty()
        && git_out(&repo_dir, &["cat-file", "-t", &applied]) == "commit"
        && is_ancestor_in(&repo_dir, &target, &applied)
    {
        println!(
            "up to date: {} is newer than the last checked commit {} ({branch})",
            short(&applied),
            short(&target)
        );
        return EXIT_OK;
    }
    if !applied.is_empty() {
        match takes_changes_away(&repo_dir, branch, &applied, &target) {
            Ok(false) => {}
            Ok(true) => {
                println!("up to date: {} has changes that {branch} does not have yet", short(&applied));
                return EXIT_OK;
            }
            Err(err) => {
                eprintln!("toren update --check: {err}");
                return EXIT_FAIL;
            }
        }
    }
    println!(
        "update available: {} -> {} ({branch})",
        or_unknown(&short(&applied)),
        short(&target)
    );
    if !applied.is_empty() {
        let log = git_out(
            &repo_dir,
            &[
                "log",
                "--oneline",
                "--no-decorate",
                "-n",
                "25",
                &format!("{applied}..{target}"),
            ],
        );
        if !log.is_empty() {
            println!("{log}");
        }
    }
    EXIT_NO_MATCH
}

pub fn apply_repo_args(repo_dir: &str, root: &str) -> Vec<String> {
    if let Some(f) = *APPLY_ARGS.lock().unwrap_or_else(|e| e.into_inner()) {
        return f(repo_dir, root);
    }
    let mut args = vec![
        "sh".into(),
        Path::new(repo_dir)
            .join("installation/apply-repo.sh")
            .to_string_lossy()
            .into(),
        repo_dir.to_string(),
    ];
    if !root.is_empty() && root != "/" {
        args.push(root.to_string());
    }
    if euid() != 0 {
        args.insert(0, "sudo".into());
    }
    args
}

pub fn apply_repo(repo_dir: &str, root: &str) -> Result<(), String> {
    let script = Path::new(repo_dir).join("installation/apply-repo.sh");
    if !script.exists() {
        return Err(format!(
            "{} is missing; the checkout is older than this toren",
            script.display()
        ));
    }
    let args = apply_repo_args(repo_dir, root);
    println!("==> Applying the updated repository to this system...");
    let mut cmd = Command::new(&args[0]);
    cmd.args(&args[1..])
        .stdin(Stdio::inherit())
        .stdout(Stdio::inherit())
        .stderr(Stdio::inherit());
    match cmd.status() {
        Ok(s) if s.success() => Ok(()),
        Ok(s) => Err(format!("apply-repo: exit {}", s.code().unwrap_or(1))),
        Err(err) => Err(format!("apply-repo: {err}")),
    }
}

/// The checkout an update or a reinstall runs as root: the one TOREN_SRC_DIR
/// names, else the system's own clone of the official repository. Nothing in a
/// home directory is picked up by itself.
pub fn install_source(branch: &str) -> Result<String, String> {
    if let Ok(dir) = env::var("TOREN_SRC_DIR") {
        if !dir.is_empty() {
            return is_toren_repo(&dir)
                .then(|| dir.clone())
                .ok_or_else(|| format!("TOREN_SRC_DIR ({dir}) is not a Toren checkout"));
        }
    }
    let parent = Path::new(SYSTEM_SOURCE).parent().unwrap_or(Path::new("/")).to_string_lossy().into_owned();
    let run = |prog: &str, args: &[&str]| -> Result<(), String> {
        match elevate(prog, args).status() {
            Ok(s) if s.success() => Ok(()),
            Ok(s) => Err(format!("{prog}: exit {}", s.code().unwrap_or(1))),
            Err(err) => Err(format!("{prog}: {err}")),
        }
    };
    if !Path::new(&parent).exists() {
        run("install", &["-d", "-m", "0755", &parent])?;
    }
    if !only_root_writes(&parent) {
        return Err(format!("{parent} can be changed by others than root, so nothing in it is installed"));
    }
    if fs::symlink_metadata(SYSTEM_SOURCE).is_ok() {
        let git = format!("{SYSTEM_SOURCE}/.git");
        if is_toren_repo(SYSTEM_SOURCE) && only_root_writes(SYSTEM_SOURCE) && only_root_writes(&git) {
            return Ok(SYSTEM_SOURCE.into());
        }
        // a clone that was cut off, or one that is not root's: take a new one
        run("rm", &["-rf", "--", SYSTEM_SOURCE])?;
    }
    println!("==> Cloning Toren Linux repository ({branch}) into {SYSTEM_SOURCE}...");
    // everybody may read it, whatever the umask, so that looking needs no root
    run(
        "sh",
        &[
            "-c", "umask 022; exec git \"$@\"", "sh", "-c", "credential.helper=", "-c", "core.askPass=true", "clone", "--depth", "50",
            "--branch", branch, DEFAULT_GIT_REPO_URL, SYSTEM_SOURCE,
        ],
    )?;
    Ok(SYSTEM_SOURCE.into())
}

/// The checkout to look in for news (`toren update --check`): nothing in it is
/// run, so it needs no root and may be the user's own.
pub fn find_or_clone_repo(branch: &str) -> Result<String, String> {
    if let Ok(env) = env::var("TOREN_SRC_DIR") {
        if !env.is_empty() && is_toren_repo(&env) {
            return Ok(env);
        }
    }
    if let Ok(b) = fs::read_to_string(APPLIED_SOURCE_FILE) {
        let p = b.trim();
        if !p.is_empty() && is_toren_repo(p) && can_write_repo(p) {
            return Ok(p.to_string());
        }
    }
    if let Ok(out) = Command::new("git")
        .args(["rev-parse", "--show-toplevel"])
        .output()
    {
        if out.status.success() {
            let top = String::from_utf8_lossy(&out.stdout).trim().to_string();
            if is_toren_repo(&top) {
                return Ok(top);
            }
        }
    }
    let home = env::var("HOME").unwrap_or_default();
    let mut candidates = vec![
        Path::new(&home).join("code/Toren-Linux"),
        Path::new(&home).join("code/toren/Toren-Linux"),
        Path::new(&home).join("Toren-Linux"),
        Path::new(&home).join(".cache/toren/source"),
        PathBuf::from("/usr/src/toren"),
        PathBuf::from("/usr/share/toren"),
        PathBuf::from("/var/cache/toren/source"),
    ];
    if let Ok(sudo_user) = env::var("SUDO_USER") {
        if !sudo_user.is_empty() && sudo_user != "root" {
            let user_home = format!("/home/{sudo_user}");
            candidates.splice(
                0..0,
                [
                    Path::new(&user_home).join("code/Toren-Linux"),
                    Path::new(&user_home).join("code/toren/Toren-Linux"),
                    Path::new(&user_home).join("Toren-Linux"),
                ],
            );
        }
    }
    for c in candidates {
        let p = c.to_string_lossy();
        if is_toren_repo(&p) && can_write_repo(&p) {
            return Ok(p.into());
        }
    }
    let mut cache_dir = Path::new(&home)
        .join(".cache/toren/source")
        .to_string_lossy()
        .into_owned();
    let mut clone_as = String::new();
    if euid() == 0 {
        cache_dir = "/var/cache/toren/source".into();
        if let Ok(u) = env::var("SUDO_USER") {
            if !u.is_empty() && u != "root" {
                cache_dir = format!("/home/{u}/.cache/toren/source");
                clone_as = u;
            }
        }
    }
    if !Path::new(&cache_dir).join(".git").exists() {
        println!("==> Cloning Toren Linux repository ({branch}) into {cache_dir}...");
        let script = r#"mkdir -p "$(dirname "$1")" && git clone --depth 1 --branch "$2" "$3" "$1""#;
        let mut args = vec![
            "sh".to_string(),
            "-c".to_string(),
            script.to_string(),
            "sh".to_string(),
            cache_dir.clone(),
            branch.to_string(),
            DEFAULT_GIT_REPO_URL.to_string(),
        ];
        if !clone_as.is_empty() {
            args.splice(0..0, ["sudo".into(), "-u".into(), clone_as]);
        }
        let mut cmd = Command::new(&args[0]);
        cmd.args(&args[1..])
            .stdout(Stdio::inherit())
            .stderr(Stdio::inherit());
        if !cmd.status().map(|s| s.success()).unwrap_or(false) {
            return Err("git clone failed".into());
        }
        return Ok(cache_dir);
    }
    Ok(cache_dir)
}

fn can_write_repo(path: &str) -> bool {
    let git = Path::new(path).join(".git");
    let Ok(c) = std::ffi::CString::new(git.to_string_lossy().as_bytes()) else {
        return false;
    };
    unsafe { libc::access(c.as_ptr(), libc::W_OK) == 0 }
}

pub fn is_toren_repo(path: &str) -> bool {
    if path.is_empty() {
        return false;
    }
    Path::new(path).join(".git").exists() && Path::new(path).join("shell/hub").exists()
}

use std::path::PathBuf;
