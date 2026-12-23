//! `toren storage`, `toren notify-disk` and `toren disk-health`: what fills the
//! disk, freeing some of it, and saying so before it is full or failing.

use std::collections::{HashMap, HashSet};
use std::ffi::CString;
use std::fs;
use std::io;
use std::os::unix::fs::MetadataExt;
use std::path::{Path, PathBuf};
use std::process::Command;
use std::time::{SystemTime, UNIX_EPOCH};

use serde::{Deserialize, Serialize};
use serde_json::Value;
use walkdir::WalkDir;

use crate::helpers::{home_dir, look_path, plugin_xdg, xdg_data_home, EXIT_FAIL, EXIT_OK, EXIT_USAGE};
use crate::snapshot::list_btrfs_snapshots;
use crate::sys::euid;
use crate::upkeep::{notify_alert, notify_clear, notify_seen, toren_clean};

pub const STORAGE_USAGE: &str = r#"Usage: toren storage [--json]
       toren storage clean trash|packages|apps

What fills the disk, and freeing some of it.

  (none)           each disk, and what takes the space
  clean trash      delete what is in the trash, for good
  clean packages   the same as toren clean
  clean apps       remove Flatpak runtimes no app uses; asks first
"#;

/// Written by `toren disk-health` (as root, from toren-maintenance) and read
/// by the user's session, which may not ask a disk about itself.
const HEALTH_FILE: &str = "/var/lib/toren/disk-health.json";

#[derive(Clone, Debug, Serialize)]
pub struct Disk {
    pub mount: String,
    pub device: String,
    pub total: u64,
    pub used: u64,
    pub free: u64,
}

#[derive(Clone, Debug, Serialize)]
pub struct Usage {
    pub key: String,
    pub label: String,
    pub path: String,
    pub bytes: u64,
}

#[derive(Clone, Debug, Default, Serialize, Deserialize, PartialEq)]
pub struct Health {
    pub name: String,
    pub model: String,
    /// ok, warn, fail or unknown
    pub status: String,
    pub detail: String,
}

#[derive(Default, Serialize, Deserialize)]
struct HealthReport {
    checked: u64,
    disks: Vec<Health>,
}

#[derive(Serialize)]
struct Report {
    disks: Vec<Disk>,
    items: Vec<Usage>,
    snapshots: usize,
    health: Vec<Health>,
}

fn unescape_mount(s: &str) -> String {
    s.replace("\\040", " ").replace("\\011", "\t").replace("\\134", "\\")
}

/// The mounts worth showing: real disks, each device once, no boot partition.
pub fn disk_mounts(mounts: &str) -> Vec<(String, String)> {
    let mut out: Vec<(String, String)> = Vec::new();
    for line in mounts.lines() {
        let f: Vec<&str> = line.split_whitespace().collect();
        if f.len() < 3 || !f[0].starts_with("/dev/") || f[0].starts_with("/dev/loop") {
            continue;
        }
        let mount = unescape_mount(f[1]);
        if ["squashfs", "iso9660", "overlay"].contains(&f[2]) || mount == "/efi" || mount.starts_with("/boot") {
            continue;
        }
        match out.iter_mut().find(|(d, _)| d == f[0]) {
            Some(seen) if mount.len() < seen.1.len() => seen.1 = mount,
            Some(_) => {}
            None => out.push((f[0].to_string(), mount)),
        }
    }
    out.sort_by(|a, b| a.1.cmp(&b.1));
    out
}

fn disk_space(mount: &str) -> Option<(u64, u64, u64)> {
    let path = CString::new(mount).ok()?;
    let mut st: libc::statvfs = unsafe { std::mem::zeroed() };
    if unsafe { libc::statvfs(path.as_ptr(), &mut st) } != 0 || st.f_blocks == 0 {
        return None;
    }
    let unit = st.f_frsize as u64;
    let total = st.f_blocks as u64 * unit;
    Some((total, total - st.f_bfree as u64 * unit, st.f_bavail as u64 * unit))
}

fn disks() -> Vec<Disk> {
    let mounts = fs::read_to_string("/proc/mounts").unwrap_or_default();
    disk_mounts(&mounts)
        .into_iter()
        .filter_map(|(device, mount)| {
            let (total, used, free) = disk_space(&mount)?;
            Some(Disk { mount, device, total, used, free })
        })
        .collect()
}

/// The user's folders from user-dirs.dirs, so a translated "Téléchargements"
/// counts as Downloads.
pub fn user_dirs(body: &str, home: &str) -> HashMap<String, PathBuf> {
    let mut out = HashMap::new();
    for line in body.lines() {
        let Some((key, value)) = line.trim().split_once('=') else { continue };
        let Some(name) = key.strip_prefix("XDG_").and_then(|k| k.strip_suffix("_DIR")) else { continue };
        let path = PathBuf::from(value.trim_matches('"').replace("$HOME", home));
        // A folder that is not set points at the home itself.
        if path != Path::new(home) && !path.as_os_str().is_empty() {
            out.insert(name.to_lowercase(), path);
        }
    }
    out
}

/// Add up `root` into the bucket of the deepest folder each file is under.
pub fn measure(root: &Path, buckets: &[(PathBuf, String)], rest: &str) -> HashMap<String, u64> {
    let mut sums: HashMap<String, u64> = HashMap::new();
    let mut links = HashSet::new();
    for entry in WalkDir::new(root).follow_links(false).same_file_system(true).into_iter().flatten() {
        let Ok(meta) = entry.metadata() else { continue };
        if meta.nlink() > 1 && !meta.is_dir() && !links.insert((meta.dev(), meta.ino())) {
            continue;
        }
        let key = buckets
            .iter()
            .filter(|(dir, _)| entry.path().starts_with(dir))
            .max_by_key(|(dir, _)| dir.components().count())
            .map_or(rest, |(_, key)| key.as_str());
        *sums.entry(key.to_string()).or_default() += meta.blocks() * 512;
    }
    sums
}

fn usages() -> Vec<Usage> {
    let home = home_dir();
    let data = xdg_data_home();
    let dirs_file = Path::new(&plugin_xdg("XDG_CONFIG_HOME", ".config")).join("user-dirs.dirs");
    let mut named = user_dirs(&fs::read_to_string(dirs_file).unwrap_or_default(), &home);
    let mut buckets: Vec<(PathBuf, String)> = Vec::new();
    let folders = [
        ("download", "Downloads"),
        ("documents", "Documents"),
        ("pictures", "Pictures"),
        ("videos", "Videos"),
        ("music", "Music"),
    ];
    for (key, name) in folders {
        let path = named.remove(key).unwrap_or_else(|| Path::new(&home).join(name));
        named.insert(key.to_string(), path.clone());
        buckets.push((path, key.to_string()));
    }
    let trash = Path::new(&data).join("Trash");
    let cache = PathBuf::from(plugin_xdg("XDG_CACHE_HOME", ".cache"));
    buckets.push((trash.clone(), "trash".into()));
    buckets.push((cache.clone(), "cache".into()));
    buckets.push((Path::new(&data).join("flatpak"), "apps".into()));
    buckets.push((Path::new(&home).join(".var/app"), "apps".into()));

    let mut sums = HashMap::new();
    let other = |path: &'static str, key: &'static str| std::thread::spawn(move || (key, measure(Path::new(path), &[], key)));
    let walks = [
        other("/usr", "system"),
        other("/var/lib/flatpak", "apps"),
        other("/var/cache/xbps", "packages"),
    ];
    if !home.is_empty() {
        sums = measure(Path::new(&home), &buckets, "home");
    }
    for walk in walks {
        if let Ok((key, got)) = walk.join() {
            *sums.entry(key.to_string()).or_default() += got.values().sum::<u64>();
        }
    }

    let text = |p: &Path| p.to_string_lossy().into_owned();
    let mut rows: Vec<(&str, &str, String)> =
        folders.iter().map(|(key, name)| (*key, *name, text(&named[*key]))).collect();
    rows.extend([
        ("home", "Other files in your home", home.clone()),
        ("cache", "Temporary app files", text(&cache)),
        ("trash", "Trash", text(&trash)),
        ("apps", "Flatpak apps", "/var/lib/flatpak".into()),
        ("packages", "Downloaded packages", "/var/cache/xbps".into()),
        ("system", "Toren and installed programs", "/usr".into()),
    ]);
    let mut items: Vec<Usage> = rows
        .into_iter()
        .map(|(key, label, path)| Usage {
            key: key.into(),
            label: label.into(),
            path,
            bytes: sums.get(key).copied().unwrap_or(0),
        })
        .collect();
    items.sort_by(|a, b| b.bytes.cmp(&a.bytes));
    items
}

pub fn human(bytes: u64) -> String {
    let mut value = bytes as f64;
    for unit in ["B", "kB", "MB", "GB"] {
        if value < 1000.0 {
            return if value >= 10.0 || unit == "B" { format!("{value:.0} {unit}") } else { format!("{value:.1} {unit}") };
        }
        value /= 1000.0;
    }
    format!("{value:.1} TB")
}

/// Empty the trash. Only what is inside its own folders goes, and a folder
/// that is really a link to somewhere else is refused.
pub fn empty_trash(trash: &Path) -> io::Result<usize> {
    let mut removed = 0;
    let mut failed = None;
    for part in ["files", "info", "expunged"] {
        let dir = trash.join(part);
        for step in [trash, dir.as_path()] {
            if fs::symlink_metadata(step).is_ok_and(|m| m.file_type().is_symlink()) {
                return Err(io::Error::other(format!("{} is a link; leaving it alone", step.display())));
            }
        }
        let entries = match fs::read_dir(&dir) {
            Ok(e) => e,
            Err(e) if e.kind() == io::ErrorKind::NotFound => continue,
            Err(e) => return Err(e),
        };
        for entry in entries.flatten() {
            let is_dir = entry.file_type().is_ok_and(|t| t.is_dir());
            let done = if is_dir { fs::remove_dir_all(entry.path()) } else { fs::remove_file(entry.path()) };
            match done {
                Ok(()) if part == "files" => removed += 1,
                Ok(()) => {}
                Err(e) => failed = Some(io::Error::new(e.kind(), format!("{}: {e}", entry.path().display()))),
            }
        }
    }
    failed.map_or(Ok(removed), Err)
}

pub fn toren_storage(args: &[String]) -> i32 {
    let words: Vec<&str> = args.iter().map(String::as_str).collect();
    match words.as_slice() {
        ["-h" | "--help" | "help"] => {
            print!("{STORAGE_USAGE}");
            EXIT_OK
        }
        [] | ["--json"] => {
            let report = Report {
                disks: disks(),
                items: usages(),
                snapshots: list_btrfs_snapshots().map(|s| s.len()).unwrap_or(0),
                health: read_health().disks,
            };
            if !words.is_empty() {
                println!("{}", serde_json::to_string(&report).unwrap_or_default());
                return EXIT_OK;
            }
            for d in &report.disks {
                println!("{:<24} {} free of {}", d.mount, human(d.free), human(d.total));
            }
            println!();
            for i in &report.items {
                println!("  {:>8}  {}", human(i.bytes), i.label);
            }
            for h in report.health.iter().filter(|h| h.status == "warn" || h.status == "fail") {
                println!("\n{} ({}): {}", h.model, h.name, h.detail);
            }
            EXIT_OK
        }
        ["clean", "trash"] => match empty_trash(&Path::new(&xdg_data_home()).join("Trash")) {
            Ok(n) => {
                println!("trash emptied ({n} deleted)");
                EXIT_OK
            }
            Err(err) => {
                eprintln!("toren storage: {err}");
                EXIT_FAIL
            }
        },
        ["clean", "packages"] => toren_clean(&[]),
        ["clean", "apps"] => {
            if look_path("flatpak").is_none() {
                eprintln!("toren storage: flatpak is not installed");
                return EXIT_FAIL;
            }
            match Command::new("flatpak").args(["uninstall", "--unused"]).status() {
                Ok(s) if s.success() => EXIT_OK,
                _ => EXIT_FAIL,
            }
        }
        _ => {
            eprint!("{STORAGE_USAGE}");
            EXIT_USAGE
        }
    }
}

const GB: u64 = 1_000_000_000;

/// How full is too full: a share of the disk, capped so that a big disk is not
/// called full with plenty left.
pub fn space_level(total: u64, free: u64) -> &'static str {
    if free < (total / 33).min(3 * GB) {
        "critical"
    } else if free < (total / 10).min(15 * GB) {
        "low"
    } else {
        ""
    }
}

pub fn toren_notify_disk(_args: &[String]) -> i32 {
    for d in disks() {
        // The disks Toren itself runs from; a full USB stick is no emergency.
        if d.mount != "/" && d.mount != "/home" {
            continue;
        }
        let kind = if d.mount == "/" { "disk-space" } else { "disk-space-home" };
        match space_level(d.total, d.free) {
            "" => notify_clear(kind),
            level if notify_seen(kind, level) => {}
            level => notify_alert(
                kind,
                level,
                if level == "critical" { "The disk is almost full" } else { "The disk is getting full" },
                &format!("{} left. Settings > Storage shows what takes the space.", human(d.free)),
                level == "critical",
            ),
        }
    }
    for h in read_health().disks {
        let kind = format!("disk-health-{}", h.name);
        match h.status.as_str() {
            "warn" | "fail" => {
                let key = format!("{}:{}", h.status, h.detail);
                if !notify_seen(&kind, &key) {
                    notify_alert(
                        &kind,
                        &key,
                        if h.status == "fail" { "A disk is failing" } else { "A disk may be wearing out" },
                        &format!("{} ({}): {} Copy your important files to another disk.", h.model, h.name, h.detail),
                        h.status == "fail",
                    );
                }
            }
            "ok" => notify_clear(&kind),
            _ => {}
        }
    }
    EXIT_OK
}

fn read_health() -> HealthReport {
    fs::read_to_string(HEALTH_FILE).ok().and_then(|b| serde_json::from_str(&b).ok()).unwrap_or_default()
}

/// What `smartctl --json -H -A -i` says about a disk, in one line.
pub fn judge_disk(name: &str, smart: &Value) -> Health {
    let mut h = Health {
        name: name.into(),
        model: smart["model_name"].as_str().unwrap_or("Disk").trim().into(),
        status: "unknown".into(),
        detail: String::new(),
    };
    let Some(passed) = smart["smart_status"]["passed"].as_bool() else { return h };
    let nvme = &smart["nvme_smart_health_information_log"];
    let raw = |id: u64| {
        smart["ata_smart_attributes"]["table"]
            .as_array()
            .and_then(|t| t.iter().find(|a| a["id"].as_u64() == Some(id)))
            .and_then(|a| a["raw"]["value"].as_u64())
            .unwrap_or(0)
    };
    let worn = nvme["percentage_used"].as_u64().unwrap_or(0);
    let spare = nvme["available_spare"].as_u64();
    let spare_min = nvme["available_spare_threshold"].as_u64().unwrap_or(0);
    let (status, detail) = if !passed || nvme["critical_warning"].as_u64().unwrap_or(0) != 0 {
        ("fail", "the disk reports that it is failing.".to_string())
    } else if spare.is_some_and(|s| s <= spare_min) {
        ("fail", "the disk has no spare space left to repair itself.".to_string())
    } else if raw(197) > 0 || raw(198) > 0 {
        ("warn", format!("{} spots on the disk cannot be read.", raw(197).max(raw(198))))
    } else if worn >= 90 {
        ("warn", format!("{worn}% of its expected life is used."))
    } else {
        ("ok", String::new())
    };
    h.status = status.into();
    h.detail = detail;
    h
}

fn fixed_disks() -> Vec<String> {
    let mut out: Vec<String> = fs::read_dir("/sys/block")
        .into_iter()
        .flatten()
        .flatten()
        .map(|e| e.file_name().to_string_lossy().into_owned())
        .filter(|n| n.starts_with("nvme") || n.starts_with("sd"))
        .filter(|n| fs::read_to_string(format!("/sys/block/{n}/removable")).is_ok_and(|v| v.trim() == "0"))
        .collect();
    out.sort();
    out
}

/// Root only, once a day from toren-maintenance.
pub fn toren_disk_health(_args: &[String]) -> i32 {
    if euid() != 0 {
        eprintln!("toren disk-health: needs root (toren-maintenance runs it every day)");
        return EXIT_FAIL;
    }
    if look_path("smartctl").is_none() {
        eprintln!("toren disk-health: smartmontools is not installed");
        return EXIT_FAIL;
    }
    let disks = fixed_disks()
        .iter()
        .map(|name| {
            // smartctl's exit code is a bit field that is not zero for a disk
            // with problems, which is when its answer matters most.
            let out = Command::new("smartctl").args(["--json", "-H", "-A", "-i", &format!("/dev/{name}")]).output();
            let smart = out.ok().and_then(|o| serde_json::from_slice(&o.stdout).ok()).unwrap_or(Value::Null);
            judge_disk(name, &smart)
        })
        .collect();
    let checked = SystemTime::now().duration_since(UNIX_EPOCH).map(|d| d.as_secs()).unwrap_or(0);
    let body = serde_json::to_string(&HealthReport { checked, disks }).unwrap_or_default();
    match crate::helpers::write_file(Path::new(HEALTH_FILE), body.as_bytes(), 0o644) {
        Ok(()) => EXIT_OK,
        Err(err) => {
            eprintln!("toren disk-health: {err}");
            EXIT_FAIL
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    fn tmp(name: &str) -> PathBuf {
        let dir = std::env::temp_dir().join(format!("toren-storage-{name}-{}", std::process::id()));
        let _ = fs::remove_dir_all(&dir);
        fs::create_dir_all(&dir).unwrap();
        dir
    }

    #[test]
    fn each_disk_is_listed_once_without_the_boot_partition() {
        let got = disk_mounts(
            "/dev/nvme0n1p3 / btrfs rw,subvol=/@ 0 0\n/dev/nvme0n1p3 /home btrfs rw 0 0\n/dev/nvme0n1p1 /boot/efi vfat rw 0 0\nproc /proc proc rw 0 0\n/dev/loop0 /snap squashfs ro 0 0\n/dev/sda1 /run/media/me/My\\040Stick vfat rw 0 0\n",
        );
        let want = [("/dev/nvme0n1p3", "/"), ("/dev/sda1", "/run/media/me/My Stick")];
        assert_eq!(got, want.map(|(a, b)| (a.to_string(), b.to_string())));
    }

    #[test]
    fn folders_follow_the_users_own_names() {
        let got = user_dirs("# c\nXDG_DOWNLOAD_DIR=\"$HOME/Descargas\"\nXDG_MUSIC_DIR=\"$HOME/\"\n", "/home/me");
        assert_eq!(got["download"], Path::new("/home/me/Descargas"));
        assert!(!got.contains_key("music"));
    }

    #[test]
    fn a_file_counts_once_in_its_deepest_folder() {
        let root = tmp("measure");
        fs::create_dir_all(root.join("a/b")).unwrap();
        fs::write(root.join("a/b/big"), vec![1u8; 300_000]).unwrap();
        fs::hard_link(root.join("a/b/big"), root.join("a/b/same")).unwrap();
        fs::write(root.join("a/small"), vec![1u8; 100_000]).unwrap();
        let got = measure(&root, &[(root.join("a"), "a".into()), (root.join("a/b"), "b".into())], "rest");
        assert!((300_000..400_000).contains(&got["b"]), "{got:?}");
        assert!((100_000..200_000).contains(&got["a"]), "{got:?}");
        fs::remove_dir_all(root).unwrap();
    }

    #[test]
    fn emptying_the_trash_touches_nothing_else() {
        let root = tmp("trash");
        let trash = root.join("Trash");
        fs::create_dir_all(trash.join("files/dir/deep")).unwrap();
        fs::create_dir_all(trash.join("info")).unwrap();
        fs::write(trash.join("files/dir/deep/x"), "x").unwrap();
        fs::write(trash.join("info/dir.trashinfo"), "x").unwrap();
        let keep = root.join("keep");
        fs::create_dir(&keep).unwrap();
        fs::write(keep.join("precious"), "x").unwrap();
        // A link in the trash goes; what it points at stays.
        std::os::unix::fs::symlink(&keep, trash.join("files/link")).unwrap();
        assert_eq!(empty_trash(&trash).unwrap(), 2);
        assert_eq!(fs::read_dir(trash.join("files")).unwrap().count(), 0);
        assert_eq!(fs::read_dir(trash.join("info")).unwrap().count(), 0);
        assert!(keep.join("precious").exists());
        // A trash that is itself a link is refused.
        let linked = root.join("linked");
        fs::create_dir(&linked).unwrap();
        std::os::unix::fs::symlink(&keep, linked.join("files")).unwrap();
        assert!(empty_trash(&linked).is_err());
        assert!(keep.join("precious").exists());
        assert_eq!(empty_trash(&root.join("none")).unwrap(), 0);
        fs::remove_dir_all(root).unwrap();
    }

    #[test]
    fn a_disk_is_full_by_share_and_by_size() {
        assert_eq!(space_level(200 * GB, 100 * GB), "");
        assert_eq!(space_level(200 * GB, 14 * GB), "low");
        assert_eq!(space_level(4000 * GB, 100 * GB), "");
        assert_eq!(space_level(200 * GB, 2 * GB), "critical");
        assert_eq!(space_level(20 * GB, 3 * GB), "");
        assert_eq!(space_level(20 * GB, GB), "low");
    }

    #[test]
    fn disk_health_is_read_from_smartctl() {
        let nvme = |used: u64, warning: u64| {
            json!({"model_name": "SSD", "smart_status": {"passed": true}, "nvme_smart_health_information_log":
                {"critical_warning": warning, "percentage_used": used, "available_spare": 100, "available_spare_threshold": 10}})
        };
        assert_eq!(judge_disk("nvme0n1", &nvme(3, 0)).status, "ok");
        assert_eq!(judge_disk("nvme0n1", &nvme(95, 0)).status, "warn");
        assert_eq!(judge_disk("nvme0n1", &nvme(3, 4)).status, "fail");
        let ata = json!({"smart_status": {"passed": true}, "ata_smart_attributes": {"table": [{"id": 197, "raw": {"value": 8}}]}});
        assert_eq!(judge_disk("sda", &ata).detail, "8 spots on the disk cannot be read.");
        assert_eq!(judge_disk("sda", &json!({"smart_status": {"passed": false}})).status, "fail");
        assert_eq!(judge_disk("sda", &Value::Null).status, "unknown");
    }
}
