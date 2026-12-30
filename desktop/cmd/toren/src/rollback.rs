//! `toren rollback` — revert the config overlay or restore a Btrfs snapshot.

use std::fs;
use std::path::Path;
use std::process::Command;
use std::sync::Mutex;
use std::time::{SystemTime, UNIX_EPOCH};

use toren_overlay::{revisions, rollback};

use crate::flags::{new_flags, parse_flags};
use crate::helpers::{EXIT_FAIL, EXIT_OK, EXIT_USAGE};
use crate::snapshot::{booted_snapshot, describe_snapshot, list_btrfs_snapshots, snapshot_dir};
use crate::status::overlay_paths;
use crate::sys::run_privileged;

pub const ROLLBACK_USAGE: &str = r#"Usage: toren rollback [flags] [snapshot-name]

Restores configuration overlay (--config) or restores Btrfs root snapshots (--system).

Modes:
  --config             revert ~/.config overlay to previous revision (default)
  --system             list or restore Btrfs root snapshots
  --list               list available config revisions and system snapshots

Flags:
  --root DIR           operate on a tree under this directory
  --force              (--system) restore even when the snapshot has no modules
                       for the kernel it would start with

A system restore renames the current root subvolume (@) aside as
@pre-rollback-<time>, makes a writable copy of @snapshots/<name> the new @,
and takes effect at the next reboot; fstab and GRUB already mount @. The old
root is kept until you delete it. The kernel comes back with it, except on an
encrypted install, where /boot is its own partition and is not rolled back.
"#;

static FORCE: Mutex<bool> = Mutex::new(false);
static PRIV: Mutex<Option<fn(&[&str]) -> Result<(), String>>> = Mutex::new(None);

pub fn set_rollback_privileged(f: Option<fn(&[&str]) -> Result<(), String>>) {
    *PRIV.lock().unwrap_or_else(|e| e.into_inner()) = f;
}

fn privileged(args: &[&str]) -> Result<(), String> {
    if let Some(f) = *PRIV.lock().unwrap_or_else(|e| e.into_inner()) {
        return f(args);
    }
    run_privileged(args)
}

pub fn toren_rollback(args: &[String]) -> i32 {
    let mut set = new_flags();
    set.string("root", "");
    set.bool("config", false);
    set.bool("system", false);
    set.bool("list", false);
    set.bool("force", false);
    let positional = match parse_flags(&mut set, args) {
        Ok(p) => p,
        Err(_) => return EXIT_USAGE,
    };
    let root = set.get_string("root");
    let paths = match overlay_paths(&root) {
        Ok(p) => p,
        Err(err) => {
            eprintln!("toren rollback: {err}");
            return EXIT_FAIL;
        }
    };
    *FORCE.lock().unwrap_or_else(|e| e.into_inner()) = set.get_bool("force");
    if set.get_bool("list") {
        return list_rollback_targets(&paths);
    }
    if set.get_bool("system") {
        let target = positional.first().cloned().unwrap_or_default();
        return rollback_system(&target);
    }
    if set.get_bool("config") || positional.is_empty() {
        return rollback_config(&paths);
    }
    if is_btrfs_snapshot(&positional[0]) {
        return rollback_system(&positional[0]);
    }
    rollback_config(&paths)
}

fn rollback_config(paths: &toren_overlay::Paths) -> i32 {
    match rollback(paths) {
        Err(err) => {
            eprintln!("toren rollback: {err}");
            EXIT_FAIL
        }
        Ok(restored) => {
            println!(
                "rolled back to revision {} (recorded {})",
                restored.id, restored.recorded_at
            );
            EXIT_OK
        }
    }
}

fn rollback_system(target: &str) -> i32 {
    if target.is_empty() {
        println!("Btrfs System Snapshots:");
        match list_btrfs_snapshots() {
            Err(err) => {
                eprintln!("toren rollback: {err}");
                return EXIT_FAIL;
            }
            Ok(snaps) if snaps.is_empty() => {
                println!("  no system snapshots found in {}", snapshot_dir());
                return EXIT_OK;
            }
            Ok(snaps) => {
                for s in snaps {
                    println!("  {}", describe_snapshot(&snapshot_dir(), &s));
                }
                println!("\nTo restore a system snapshot, run:");
                println!("  sudo toren rollback --system <snapshot-name>");
                return EXIT_OK;
            }
        }
    }
    let snap_path = if Path::new(target).is_absolute() {
        target.to_string()
    } else {
        Path::new(&snapshot_dir())
            .join(target)
            .to_string_lossy()
            .into()
    };
    let info = fs::metadata(&snap_path);
    if info.as_ref().map(|i| !i.is_dir()).unwrap_or(true) {
        eprintln!("toren rollback: snapshot not found: {snap_path}");
        return EXIT_FAIL;
    }
    let name = Path::new(&snap_path)
        .file_name()
        .map(|s| s.to_string_lossy().into_owned())
        .unwrap_or_else(|| target.to_string());
    println!("==> Restoring system snapshot: {name}");
    let force = *FORCE.lock().unwrap_or_else(|e| e.into_inner());
    let kernel = running_kernel();
    if !force && !kernel.is_empty() && !starts(Path::new(&snap_path), &kernel) {
        eprintln!(
            "toren rollback: {name} has no modules for the installed kernel {kernel} and no kernel of its own,\nso the restored system would start without drivers. Install a kernel the snapshot has, or pass --force."
        );
        return EXIT_FAIL;
    }
    let device = match root_device() {
        Ok(d) => d,
        Err(err) => {
            eprintln!("toren rollback: {err}");
            return EXIT_FAIL;
        }
    };
    let top = std::env::temp_dir().join(format!(
        "toren-rollback-{}-{}",
        std::process::id(),
        SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .map(|d| d.as_nanos())
            .unwrap_or(0)
    ));
    let stamp = utc_stamp();
    let (steps, aside) = system_rollback_plan(&device, top.to_str().unwrap_or(""), &name, &stamp);
    let replaced = run_rollback_steps(&steps, top.to_str().unwrap_or(""), &aside, &privileged);
    // fails, as it should, while the disk is still mounted there
    let _ = fs::remove_dir(&top);
    if !replaced {
        return EXIT_FAIL;
    }
    // grub-mkconfig cannot read the temporary root of a started snapshot; the
    // restored system refreshes its own menu (toren-maintenance).
    if fs::read_to_string("/proc/cmdline").is_ok_and(|c| booted_snapshot(&c).is_some()) {
        println!("==> The boot menu is updated after the restart.");
    } else {
        println!("==> Updating GRUB bootloader menu...");
        if let Err(err) = privileged(&["grub-mkconfig", "-o", "/boot/grub/grub.cfg"]) {
            eprintln!("warning: grub-mkconfig failed: {err}");
        }
    }
    println!("\nRollback prepared: @ is now a writable copy of {name}.");
    println!("The current root is kept as {aside}; it stays in use until you reboot.");
    println!("Reboot to start the restored system. Once it works, the old root can be deleted:");
    println!(
        "  sudo mount -o subvolid=5 {device} /mnt && sudo btrfs subvolume delete /mnt/{aside} && sudo umount /mnt"
    );
    EXIT_OK
}

/// Runs the steps of `system_rollback_plan`. True when @ is the restored system.
fn run_rollback_steps(
    steps: &[Vec<String>],
    top: &str,
    aside: &str,
    run: &dyn Fn(&[&str]) -> Result<(), String>,
) -> bool {
    for (i, step) in steps.iter().enumerate() {
        let refs: Vec<&str> = step.iter().map(String::as_str).collect();
        let Err(err) = run(&refs) else { continue };
        eprintln!("toren rollback: {}: {err}", step.join(" "));
        if i + 1 == steps.len() {
            eprintln!("warning: the restored system is in place, but the disk is still mounted at {top}; a reboot clears that");
            return true;
        }
        if i == 4 {
            eprintln!("toren rollback: putting the current root back as @");
            let (from, to) = (format!("{top}/{aside}"), format!("{top}/@"));
            if let Err(err) = run(&["mv", &from, &to]) {
                eprintln!("toren rollback: that failed too: {err}");
                eprintln!("The computer cannot start without @. Before you restart, run: sudo mv {from} {to}");
                return false;
            }
        }
        if (2..5).contains(&i) {
            let _ = run(&["umount", top]);
        }
        eprintln!("toren rollback: nothing was changed");
        return false;
    }
    true
}

pub fn system_rollback_plan(device: &str, top: &str, name: &str, stamp: &str) -> (Vec<Vec<String>>, String) {
    let aside = format!("@pre-rollback-{stamp}");
    (
        vec![
            vec!["mkdir".into(), "-p".into(), top.into()],
            vec![
                "mount".into(),
                "-o".into(),
                "subvolid=5".into(),
                device.into(),
                top.into(),
            ],
            vec![
                "test".into(),
                "-d".into(),
                format!("{top}/@snapshots/{name}"),
            ],
            vec!["mv".into(), format!("{top}/@"), format!("{top}/{aside}")],
            vec![
                "btrfs".into(),
                "subvolume".into(),
                "snapshot".into(),
                format!("{top}/@snapshots/{name}"),
                format!("{top}/@"),
            ],
            vec!["umount".into(), top.into()],
        ],
        aside,
    )
}

/// Whether the system in `snap` has the drivers for the kernel it would start with.
/// Without encryption /boot is part of the system, so the snapshot has its own
/// kernel; else it starts with the `installed` one.
pub fn starts(snap: &Path, installed: &str) -> bool {
    let fits = |kernel: &str| snap.join("usr/lib/modules").join(kernel).is_dir();
    let own: Vec<String> = fs::read_dir(snap.join("boot"))
        .map(|d| {
            d.flatten()
                .filter_map(|e| e.file_name().to_string_lossy().strip_prefix("vmlinuz-").map(String::from))
                .collect()
        })
        .unwrap_or_default();
    if own.is_empty() {
        fits(installed)
    } else {
        own.iter().any(|k| fits(k))
    }
}

fn mount_source(path: &str) -> Result<String, String> {
    let out = Command::new("findmnt")
        .args(["-no", "SOURCE", path])
        .output()
        .map_err(|e| format!("findmnt {path}: {e}"))?;
    if !out.status.success() {
        return Err(format!("findmnt {path} failed"));
    }
    let source = String::from_utf8_lossy(&out.stdout).trim().to_string();
    // Btrfs names the subvolume too: /dev/sda2[/@]
    Ok(source.split('[').next().unwrap_or_default().to_string())
}

fn root_device() -> Result<String, String> {
    let root = mount_source("/")?;
    if root.starts_with("/dev/") {
        return Ok(root);
    }
    // Started from a snapshot, / is a temporary layer over it; the snapshots
    // are still mounted from the disk itself.
    match mount_source(&snapshot_dir()) {
        Ok(dev) if dev.starts_with("/dev/") => Ok(dev),
        _ => Err(format!("/ is mounted from {root:?}, not a block device")),
    }
}

fn running_kernel() -> String {
    Command::new("uname")
        .arg("-r")
        .output()
        .ok()
        .map(|o| String::from_utf8_lossy(&o.stdout).trim().to_string())
        .unwrap_or_default()
}

fn list_rollback_targets(paths: &toren_overlay::Paths) -> i32 {
    println!("Configuration Overlay Revisions:");
    match revisions(paths) {
        Ok(history) if !history.is_empty() => {
            for rev in history {
                println!("  • {}  ({})", rev.id, rev.recorded_at);
            }
        }
        _ => println!("  no configuration revisions recorded"),
    }
    println!("\nBtrfs System Snapshots:");
    match list_btrfs_snapshots() {
        Ok(snaps) if !snaps.is_empty() => {
            for s in snaps {
                println!("  {}", describe_snapshot(&snapshot_dir(), &s));
            }
        }
        _ => println!("  no system snapshots found"),
    }
    EXIT_OK
}

pub fn is_btrfs_snapshot(name: &str) -> bool {
    let snap_path = if Path::new(name).is_absolute() {
        name.to_string()
    } else {
        Path::new(&snapshot_dir())
            .join(name)
            .to_string_lossy()
            .into()
    };
    fs::metadata(snap_path).map(|i| i.is_dir()).unwrap_or(false)
}

fn utc_stamp() -> String {
    let secs = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0) as libc::time_t;
    let mut tm: libc::tm = unsafe { std::mem::zeroed() };
    unsafe { libc::gmtime_r(&secs, &mut tm) };
    format!(
        "{:04}{:02}{:02}T{:02}{:02}{:02}Z",
        tm.tm_year + 1900,
        tm.tm_mon + 1,
        tm.tm_mday,
        tm.tm_hour,
        tm.tm_min,
        tm.tm_sec
    )
}

#[cfg(test)]
mod tests {
    use super::{run_rollback_steps, starts, system_rollback_plan};
    use std::cell::RefCell;
    use std::fs;

    /// Runs the plan with the steps named in `broken` failing: whether @ was
    /// replaced, and what ran.
    fn restore(broken: &[&str]) -> (bool, Vec<String>) {
        let (steps, aside) = system_rollback_plan("/dev/sda2", "/top", "snap", "T");
        let ran = RefCell::new(Vec::new());
        let ok = run_rollback_steps(&steps, "/top", &aside, &|args: &[&str]| {
            let line = args.join(" ");
            let fails = broken.iter().any(|b| line.starts_with(b));
            ran.borrow_mut().push(line);
            if fails {
                Err("no".into())
            } else {
                Ok(())
            }
        });
        (ok, ran.into_inner())
    }

    #[test]
    fn a_failed_umount_does_not_undo_the_restore() {
        assert!(restore(&[]).0);
        let (ok, ran) = restore(&["umount"]);
        assert!(ok);
        assert_eq!(ran.len(), 6);
    }

    #[test]
    fn a_failed_copy_puts_the_old_root_back() {
        let (ok, ran) = restore(&["btrfs"]);
        assert!(!ok);
        assert_eq!(ran[5..], ["mv /top/@pre-rollback-T /top/@", "umount /top"]);
        // with no @ at all the disk stays mounted, so that it can be put back by hand
        let (ok, ran) = restore(&["btrfs", "mv /top/@pre-rollback-T"]);
        assert!(!ok);
        assert_eq!(ran.last().unwrap(), "mv /top/@pre-rollback-T /top/@");
    }

    #[test]
    fn a_snapshot_starts_with_its_own_kernel() {
        let snap = std::env::temp_dir().join(format!("toren-starts-{}", std::process::id()));
        let _ = fs::remove_dir_all(&snap);
        fs::create_dir_all(snap.join("usr/lib/modules/6.18.68_1")).unwrap();
        // /boot is elsewhere: it starts with the installed kernel
        fs::create_dir_all(snap.join("boot")).unwrap();
        assert!(starts(&snap, "6.18.68_1"));
        assert!(!starts(&snap, "6.18.71_1"));
        // /boot is part of it
        fs::write(snap.join("boot/vmlinuz-6.18.68_1"), "").unwrap();
        assert!(starts(&snap, "6.18.71_1"));
        // a kernel without its drivers is no help
        fs::rename(snap.join("boot/vmlinuz-6.18.68_1"), snap.join("boot/vmlinuz-6.18.60_1")).unwrap();
        assert!(!starts(&snap, "6.18.71_1"));
        let _ = fs::remove_dir_all(&snap);
    }
}
