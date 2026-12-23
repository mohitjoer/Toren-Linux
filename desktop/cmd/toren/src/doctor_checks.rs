//! The doctor's checks of what is in effect, not only of what is installed.
//! Each reads from the paths it is given, so a test can hand it a made-up machine.

use std::fs;
use std::os::unix::fs::MetadataExt;
use std::path::Path;

use toren_hardware::quirks::AppliedState;
use toren_overlay::{Drift, Paths, DRIFT_STALE};

/// Stale files the user's copy of which is newer than the base's: edits made in
/// place, which `toren materialize` would replace.
pub fn changed_here(paths: &Paths, findings: &[Drift]) -> Vec<String> {
    let modified = |dir: &str, file: &str| {
        fs::metadata(Path::new(dir).join(file)).and_then(|m| m.modified()).ok()
    };
    findings
        .iter()
        .filter(|f| f.reason == DRIFT_STALE)
        .filter(|f| match (modified(&paths.config, &f.path), modified(&paths.base, &f.path)) {
            (Some(mine), Some(base)) => mine > base,
            _ => false,
        })
        .map(|f| f.path.clone())
        .collect()
}

/// The app colour files that do not carry the desktop palette's accent. None when
/// there is no palette, or a fixed theme owns the colours.
pub fn app_colours(palette: &Path, config: &Path) -> Option<Vec<String>> {
    let read = |p: &Path| -> Option<serde_json::Value> { serde_json::from_slice(&fs::read(p).ok()?).ok() };
    let follows = read(&config.join("toren/theme.json"))
        .and_then(|v| v.get("followWallpaper")?.as_bool())
        .unwrap_or(true);
    if !follows {
        return None;
    }
    let accent = read(palette)?
        .get("primary")?
        .as_str()?
        .trim_start_matches('#')
        .to_ascii_lowercase();
    if accent.is_empty() {
        return None;
    }
    let files = [
        "ghostty/colors",
        "toren/apps/ghostty/colors",
        "btop/themes/toren.theme",
        "qt6ct/colors/toren.conf",
        "kdeglobals",
    ];
    Some(
        files
            .iter()
            .filter(|f| {
                fs::read_to_string(config.join(f))
                    .map(|body| !body.to_ascii_lowercase().contains(&accent))
                    .unwrap_or(false)
            })
            .map(|f| f.to_string())
            .collect(),
    )
}

/// Ghostty lets the last file win, so the shipped config must come before the user's.
pub fn ghostty_palette_overridden(config: &str) -> bool {
    let line = |needle: &str| {
        config
            .lines()
            .map(str::trim)
            .position(|l| l.starts_with("config-file") && l.contains(needle))
    };
    match (line(".config/toren/apps/ghostty/config"), line("/usr/share/toren/apps/ghostty/config")) {
        (Some(user), Some(shipped)) => shipped > user,
        _ => false,
    }
}

/// Every display controller and the kernel driver bound to it ("" for none).
pub fn gpu_drivers(devices: &Path) -> Vec<(String, String)> {
    let mut out = Vec::new();
    let Ok(entries) = fs::read_dir(devices) else {
        return out;
    };
    for dev in entries.flatten().map(|e| e.path()) {
        let class = fs::read_to_string(dev.join("class")).unwrap_or_default();
        if !class.trim().starts_with("0x03") {
            continue;
        }
        let name = |p: &Path| p.file_name().map(|n| n.to_string_lossy().into_owned()).unwrap_or_default();
        let driver = fs::read_link(dev.join("driver")).map(|p| name(&p)).unwrap_or_default();
        out.push((name(&dev), driver));
    }
    out.sort();
    out
}

/// Packages and files the applied hardware fixes recorded that are not there now.
pub fn missing_quirk_parts(state: &AppliedState, installed: &dyn Fn(&str) -> bool) -> (Vec<String>, Vec<String>) {
    (
        state.packages.iter().filter(|p| !installed(p)).cloned().collect(),
        state
            .files
            .iter()
            .map(|f| f.target.clone())
            .filter(|t| fs::metadata(t).is_err())
            .collect(),
    )
}

/// What disagrees with the platform profile, if anything. The firmware's profile and
/// the CPU's energy preference are set together; one without the other means that
/// something else changed half of it.
pub fn power_mismatch(sys: &Path) -> Option<String> {
    let read = |p: &str| fs::read_to_string(sys.join(p)).map(|s| s.trim().to_string()).unwrap_or_default();
    let profile = read("firmware/acpi/platform_profile");
    let epp = read("devices/system/cpu/cpu0/cpufreq/energy_performance_preference");
    let agree = match profile.as_str() {
        "performance" => epp == "performance",
        "quiet" | "low-power" => epp == "power" || epp == "balance_power",
        "balanced" => epp.starts_with("balance") || epp == "default",
        _ => true,
    };
    (!agree && !epp.is_empty()).then(|| format!("the firmware is on {profile} but the CPU preference is {epp}"))
}

/// Whether a system service has a process besides its logger, read from /proc: `sv
/// status` needs root. A daemon that left its supervisor (elogind does) counts by its
/// name. None when the supervisor cannot be found.
pub fn service_process(proc_dir: &Path, svc: &str) -> Option<bool> {
    let mut supervisor = None;
    let mut detached = false;
    let mut children: Vec<(u32, String)> = Vec::new();
    for dir in fs::read_dir(proc_dir).ok()?.flatten().map(|e| e.path()) {
        let Some(pid) = dir.file_name().and_then(|n| n.to_str()).and_then(|n| n.parse::<u32>().ok()) else {
            continue;
        };
        let cmdline = fs::read(dir.join("cmdline")).unwrap_or_default();
        let args: Vec<String> = cmdline
            .split(|b| *b == 0)
            .filter(|a| !a.is_empty())
            .map(|a| String::from_utf8_lossy(a).into_owned())
            .collect();
        // A user's own services have supervisors with the same names.
        if args.len() == 2 && args[0] == "runsv" && args[1] == svc && fs::metadata(&dir).is_ok_and(|m| m.uid() == 0) {
            supervisor = Some(pid);
            continue;
        }
        // stat: pid (comm) state ppid ...; comm may hold spaces and brackets.
        let stat = fs::read_to_string(dir.join("stat")).unwrap_or_default();
        let Some((head, rest)) = stat.rsplit_once(')') else { continue };
        let Some(ppid) = rest.split_whitespace().nth(1).and_then(|p| p.parse().ok()) else { continue };
        let comm = head.split_once('(').map(|(_, c)| c).unwrap_or("");
        let own_name = comm == svc || comm.strip_prefix(svc).is_some_and(|rest| rest.starts_with('-'));
        if ppid == 1 && own_name && fs::metadata(&dir).is_ok_and(|m| m.uid() == 0) {
            detached = true;
        }
        children.push((ppid, comm.to_string()));
    }
    let supervisor = supervisor?;
    Some(
        detached
            || children
            .iter()
            .any(|(ppid, comm)| *ppid == supervisor && !matches!(comm.as_str(), "vlogger" | "svlogd" | "logger")),
    )
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::os::unix::fs::symlink;
    use std::path::PathBuf;

    struct Tmp(PathBuf);
    impl Tmp {
        fn new(name: &str) -> Self {
            let dir = std::env::temp_dir().join(format!("toren-doctor-{name}-{}", std::process::id()));
            let _ = fs::remove_dir_all(&dir);
            fs::create_dir_all(&dir).unwrap();
            Tmp(dir)
        }
        fn write(&self, path: &str, body: &str) {
            let p = self.0.join(path);
            fs::create_dir_all(p.parent().unwrap()).unwrap();
            fs::write(p, body).unwrap();
        }
    }
    impl Drop for Tmp {
        fn drop(&mut self) {
            let _ = fs::remove_dir_all(&self.0);
        }
    }

    #[test]
    fn colours_that_miss_the_accent_are_named() {
        let t = Tmp::new("colours");
        t.write("colors.json", r##"{"primary":"#8ED88B"}"##);
        t.write("cfg/ghostty/colors", "cursor-color = #8ed88b");
        t.write("cfg/kdeglobals", "BackgroundNormal=#c6c6c6");
        let (palette, cfg) = (t.0.join("colors.json"), t.0.join("cfg"));
        assert_eq!(app_colours(&palette, &cfg), Some(vec!["kdeglobals".to_string()]));
        t.write("cfg/toren/theme.json", r#"{"followWallpaper":false}"#);
        assert_eq!(app_colours(&palette, &cfg), None);
        assert_eq!(app_colours(&t.0.join("none.json"), &cfg), None);
    }

    #[test]
    fn ghostty_order_decides_the_palette() {
        let user = "config-file = ?~/.config/toren/apps/ghostty/config\n";
        let shipped = "config-file = ?/usr/share/toren/apps/ghostty/config\n";
        assert!(ghostty_palette_overridden(&format!("{user}{shipped}")));
        assert!(!ghostty_palette_overridden(&format!("{shipped}{user}")));
        assert!(!ghostty_palette_overridden(user));
        assert!(!ghostty_palette_overridden(&format!("{user}# {shipped}")));
    }

    #[test]
    fn gpus_are_listed_with_their_driver() {
        let t = Tmp::new("gpu");
        t.write("pci/0000:01:00.0/class", "0x030000\n");
        t.write("pci/0000:01:00.1/class", "0x040300\n");
        t.write("pci/0000:02:00.0/class", "0x030200\n");
        symlink("../../drivers/nouveau", t.0.join("pci/0000:01:00.0/driver")).unwrap();
        assert_eq!(
            gpu_drivers(&t.0.join("pci")),
            vec![("0000:01:00.0".into(), "nouveau".into()), ("0000:02:00.0".into(), String::new())]
        );
    }

    #[test]
    fn a_half_changed_profile_is_found() {
        let t = Tmp::new("power");
        let epp = "devices/system/cpu/cpu0/cpufreq/energy_performance_preference";
        t.write("firmware/acpi/platform_profile", "performance\n");
        t.write(epp, "power\n");
        assert!(power_mismatch(&t.0).unwrap().contains("performance"));
        t.write(epp, "performance\n");
        assert_eq!(power_mismatch(&t.0), None);
        t.write("firmware/acpi/platform_profile", "quiet\n");
        t.write(epp, "power\n");
        assert_eq!(power_mismatch(&t.0), None);
    }

    #[test]
    fn a_record_with_null_and_absent_lists_still_reads() {
        let state: AppliedState = serde_json::from_str(
            r#"{"applied_at":"x","layers":[],"files":[{"target":"/nonexistent/a.rules","kind":"udev","from_quirk":"q","reason":"r"}],"packages":["here","gone"],"services":null}"#,
        )
        .unwrap();
        let (packages, files) = missing_quirk_parts(&state, &|p| p == "here");
        assert_eq!(packages, ["gone"]);
        assert_eq!(files, ["/nonexistent/a.rules"]);
        let round: AppliedState = serde_json::from_str(&serde_json::to_string(&state).unwrap()).unwrap();
        assert_eq!(round, state);
    }
}
