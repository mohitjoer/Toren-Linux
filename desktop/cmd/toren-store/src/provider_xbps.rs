use crate::catalog::Provider;
use crate::helpers::{emit_stage, have, run_command, scan_lines, trimmed_output, Context};
use crate::model::{Category, Item, Metadata, SourceState};
use crate::provider_flatpak::{
    flatpak_install, flatpak_installed, flatpak_remove, flatpak_search, is_flatpak_id,
    SEED_APPS_FLATPAK,
};
use regex::Regex;
use std::collections::HashMap;
use std::sync::LazyLock;

pub struct XbpsSeed {
    pub pkg: &'static str,
    pub title: &'static str,
    /// One line for the card; the package's own is often written for packagers.
    pub summary: &'static str,
    /// Which of the window's topics it is listed under (see APP_TOPICS).
    pub topic: &'static str,
    /// The same app on Flathub, for its icon, text and pictures; "" for none.
    pub flathub: &'static str,
    /// Its place on Flathub's popularity list, 0 when it is not on it.
    pub rank: u16,
}

/// The topics apps are sorted into; the window names and orders them.
pub const APP_TOPICS: &[&str] = &[
    "browsers",
    "social",
    "games",
    "media",
    "design",
    "work",
    "development",
    "tools",
];

const fn package(
    pkg: &'static str,
    title: &'static str,
    summary: &'static str,
    topic: &'static str,
    flathub: &'static str,
    rank: u16,
) -> XbpsSeed {
    XbpsSeed {
        pkg,
        title,
        summary,
        topic,
        flathub,
        rank,
    }
}

/// seedAppsXbps is the native half of the curated shelf for Toren OS.
#[rustfmt::skip]
pub const SEED_APPS_XBPS: &[XbpsSeed] = &[
    package("vlc", "VLC", "Plays almost any video or music file", "media", "org.videolan.VLC", 9),
    package("mpv", "mpv", "Light, fast video player", "media", "io.mpv.Mpv", 146),
    package("gimp", "GIMP", "Edit photos and draw", "design", "org.gimp.GIMP", 26),
    package("inkscape", "Inkscape", "Draw logos, icons and other vector graphics", "design", "org.inkscape.Inkscape", 89),
    package("krita", "Krita", "Digital painting and illustration", "design", "org.kde.krita", 51),
    package("blender", "Blender", "3D modelling, animation and rendering", "design", "org.blender.Blender", 62),
    package("darktable", "darktable", "Develop and organise raw photos", "design", "org.darktable.Darktable", 221),
    package("obs", "OBS Studio", "Record your screen and stream live", "media", "com.obsproject.Studio", 13),
    package("kdenlive", "Kdenlive", "Video editor with many tracks and effects", "media", "org.kde.kdenlive", 43),
    package("audacity", "Audacity", "Record and edit sound", "media", "org.audacityteam.Audacity", 84),
    package("handbrake", "HandBrake", "Convert videos to other formats", "media", "fr.handbrake.ghb", 73),
    package("easyeffects", "EasyEffects", "Equaliser and effects for all your sound", "media", "com.github.wwmm.easyeffects", 59),
    package("pavucontrol", "Volume Control", "Volume and devices for every app", "media", "org.pulseaudio.pavucontrol", 0),
    package("libreoffice", "LibreOffice", "Documents, spreadsheets and presentations", "work", "org.libreoffice.LibreOffice", 20),
    package("keepassxc", "KeePassXC", "Keeps your passwords in one locked file", "tools", "org.keepassxc.KeePassXC", 58),
    package("syncthing", "Syncthing", "Keeps folders the same on all your devices", "tools", "", 0),
    package("transmission-gtk", "Transmission", "Simple torrent downloads", "tools", "com.transmissionbt.Transmission", 225),
    package("qutebrowser", "qutebrowser", "Web browser driven from the keyboard", "browsers", "", 0),
    package("git", "Git", "Keeps the history of your projects", "development", "", 0),
    package("lazygit", "lazygit", "Git with panels, right in the terminal", "development", "", 0),
    package("tmux", "tmux", "Several terminals in one, that keep running", "development", "", 0),
    package("btop", "btop", "Live graphs of processor, memory and network", "tools", "", 0),
    package("htop", "htop", "See and stop running programs", "tools", "", 0),
    package("ripgrep", "ripgrep", "Searches the text of whole folders in a blink", "development", "", 0),
    package("fzf", "fzf", "Find files and commands by typing a few letters", "development", "", 0),
    package("gparted", "GParted", "Create, resize and format disk partitions", "tools", "", 0),
    package("steam", "Steam", "Valve's game store and library", "games", "com.valvesoftware.Steam", 11),
    package("lutris", "Lutris", "All your games from every store in one place", "games", "net.lutris.Lutris", 30),
    package("ghostty", "Ghostty Terminal", "Fast terminal with tabs and split panes", "development", "", 0),
    package("fastfetch", "Fastfetch", "Shows your system at a glance", "tools", "", 0),
];

/// What the window needs to place an app: its topic, its popularity, and the
/// Flathub id whose icon it wears.
fn shelf_metadata(topic: &str, rank: u16, flathub: &str) -> Metadata {
    let mut out = Metadata::new();
    out.insert("topic".to_string(), topic.into());
    if rank > 0 {
        out.insert("rank".to_string(), rank.into());
    }
    if !flathub.is_empty() {
        out.insert("flathub".to_string(), flathub.into());
    }
    out
}

static XBPS_PKG_NAME_RE: LazyLock<Regex> =
    LazyLock::new(|| Regex::new(r"^[a-zA-Z0-9][a-zA-Z0-9+._-]+$").unwrap());

pub fn xbps_pkg_name() -> &'static Regex {
    &XBPS_PKG_NAME_RE
}

pub struct XbpsProvider;

impl XbpsProvider {
    pub fn new() -> Self {
        XbpsProvider
    }

    pub fn search(&self, ctx: &Context, query: &str) -> Result<Vec<Item>, String> {
        let query = query.trim();
        if query.is_empty() {
            return Ok(Vec::new());
        }
        let Ok(out) = run_command(ctx, "xbps-query", &["-Rs", query], true) else {
            return Ok(Vec::new());
        };
        let installed = xbps_installed(ctx).unwrap_or_default();

        let mut items = Vec::new();
        for line in scan_lines(&out.stdout) {
            let Some((pkg_name, ver, summary)) = parse_search_line(&line) else {
                continue;
            };
            let inst_ver = installed.get(&pkg_name).cloned().unwrap_or_default();
            items.push(Item {
                id: pkg_name.clone(),
                category: "apps".to_string(),
                name: pkg_name,
                summary,
                version: ver,
                installed: !inst_ver.is_empty(),
                installed_version: inst_ver,
                ..Item::default()
            });
        }
        items.extend(flatpak_search(ctx, query, &flatpak_installed(ctx)));
        let mut items = rank_xbps_search(items, &query.to_lowercase());
        if items.len() > 60 {
            items.truncate(60);
        }
        Ok(items)
    }
}

impl Default for XbpsProvider {
    fn default() -> Self {
        XbpsProvider::new()
    }
}

impl Provider for XbpsProvider {
    fn category(&self) -> Category {
        Category {
            id: "apps".to_string(),
            name: "Apps".to_string(),
            group: "find".to_string(),
            description: "Native packages from Toren Linux repositories, managed with XBPS."
                .to_string(),
            ..Category::default()
        }
    }

    fn load(&self, ctx: &Context, _refresh: bool) -> (Vec<Item>, SourceState, Option<String>) {
        if !have("xbps-query") {
            return (
                Vec::new(),
                SourceState::default(),
                Some("xbps is not available on this machine".to_string()),
            );
        }
        let installed = match xbps_installed(ctx) {
            Ok(installed) => installed,
            Err(err) => return (Vec::new(), SourceState::default(), Some(err)),
        };

        let mut items = Vec::with_capacity(SEED_APPS_XBPS.len());
        // -S answers for installed packages only; the rest of the shelf comes
        // from the repositories, read in one go.
        let offered = xbps_repository(ctx);
        for seed in SEED_APPS_XBPS {
            let (mut info, mut ok) = xbps_package_show(ctx, seed.pkg);
            if !ok {
                if let Some(version) = offered.get(seed.pkg) {
                    info.version = version.clone();
                    ok = true;
                }
            }
            let inst_ver = installed.get(seed.pkg).cloned().unwrap_or_default();
            let is_inst = !inst_ver.is_empty();
            if !ok && !is_inst {
                continue;
            }
            let name = seed.title.to_string();
            items.push(Item {
                id: seed.pkg.to_string(),
                category: "apps".to_string(),
                name,
                summary: seed.summary.to_string(),
                description: info.desc.clone(),
                version: info.version.clone(),
                installed_version: inst_ver,
                upstream: info.homepage.clone(),
                installed: is_inst,
                metadata: shelf_metadata(seed.topic, seed.rank, seed.flathub),
                ..Item::default()
            });
        }
        if have("flatpak") {
            let fp_installed = flatpak_installed(ctx);
            for fp in SEED_APPS_FLATPAK {
                let inst_ver = fp_installed.get(fp.id).cloned().unwrap_or_default();
                items.push(Item {
                    id: fp.id.to_string(),
                    category: "apps".to_string(),
                    name: format!("{} (Flatpak)", fp.title),
                    summary: fp.summary.to_string(),
                    installed: !inst_ver.is_empty(),
                    installed_version: inst_ver.clone(),
                    metadata: shelf_metadata(fp.topic, fp.rank, ""),
                    ..Item::default()
                });
            }
        }
        items.sort_by(|a, b| a.name.cmp(&b.name));
        (items, SourceState::default(), None)
    }

    fn install(&self, ctx: &Context, id: &str) -> Result<(), String> {
        if is_flatpak_id(id) {
            return flatpak_install(ctx, id);
        }
        if !xbps_pkg_name().is_match(id) {
            return Err(format!("invalid package name {:?}", id));
        }
        run_xbps_transaction(ctx, "INSTALLING", "install", id)
    }

    fn remove(&self, ctx: &Context, id: &str) -> Result<(), String> {
        if is_flatpak_id(id) {
            return flatpak_remove(ctx, id);
        }
        if !xbps_pkg_name().is_match(id) {
            return Err(format!("invalid package name {:?}", id));
        }
        run_xbps_transaction(ctx, "REMOVING", "remove", id)
    }
}

/// rankXbpsSearch ranks package search hits: an exact name first, then a
/// prefix match, then a substring match, breaking ties by shorter name.
pub fn rank_xbps_search(items: Vec<Item>, joined: &str) -> Vec<Item> {
    fn score(name: &str, joined: &str) -> i32 {
        let n = name.to_lowercase();
        if n == joined {
            3
        } else if n.starts_with(joined) {
            2
        } else if n.contains(joined) {
            1
        } else {
            0
        }
    }
    let mut items = items;
    items.sort_by(|a, b| {
        let a_score = score(&a.id, joined);
        let b_score = score(&b.id, joined);
        if a_score != b_score {
            b_score.cmp(&a_score)
        } else {
            a.id.len().cmp(&b.id.len())
        }
    });
    items
}

/// Toren's package manager. By its full path: this runs as root, and other programs
/// are called tpm too.
const TPM: &str = "/usr/bin/tpm";

/// Toren had an older program of that name, which does not know these options, nor
/// its own version.
pub fn is_tpm(ctx: &Context, program: &str) -> bool {
    run_command(ctx, program, &["version"], true).is_ok_and(|out| out.stdout.starts_with(b"tpm "))
}

/// What pkexec runs. tpm repairs a damaged package list, keeps what the system cannot
/// do without and says in plain words what went wrong; a Void without it has XBPS.
pub fn package_command<'a>(verb: &'a str, id: &'a str, tpm: bool) -> Vec<&'a str> {
    match (tpm, verb) {
        (true, _) => vec![TPM, verb, "-y", "--from", "void", id],
        (false, "remove") => vec!["xbps-remove", "-y", id],
        (false, _) => vec!["xbps-install", "-y", id],
    }
}

/// runXbpsTransaction honours the store's progress contract -- one
/// {"stage","percent"} JSON line on stdout per step -- and the polkit outcome
/// the window reports. pkexec runs the package manager directly and the store brackets the
/// transaction with AUTHORIZING/INSTALLING lines. A declined prompt ends
/// pkexec with 126 or 127.
pub fn run_xbps_transaction(
    ctx: &Context,
    working: &str,
    verb: &str,
    id: &str,
) -> Result<(), String> {
    emit_stage("AUTHORIZING", -1);
    let command = package_command(verb, id, is_tpm(ctx, TPM));
    let failure = match run_command(ctx, "pkexec", &command, true) {
        Ok(_) => {
            emit_stage(working, 100);
            return Ok(());
        }
        Err(failure) => failure,
    };
    if failure.exit_code == Some(126) || failure.exit_code == Some(127) {
        return Err(
            "authorization was declined, or no authentication agent is running to ask for it"
                .to_string(),
        );
    }
    // tpm shows its plan first; the window needs the reason only
    let mut msg = trimmed_output(&failure.errors);
    if msg.is_empty() {
        msg = trimmed_output(&failure.output);
    }
    if !msg.is_empty() {
        Err(format!("{} failed: {}", verb, msg))
    } else {
        Err(format!("{} failed: {}", verb, failure.message))
    }
}

#[derive(Debug, Clone, Default)]
pub struct XbpsPkgInfo {
    pub version: String,
    pub summary: String,
    pub desc: String,
    pub homepage: String,
}

pub fn xbps_installed(ctx: &Context) -> Result<HashMap<String, String>, String> {
    let out = run_command(ctx, "xbps-query", &["-l"], true).map_err(|err| err.message)?;
    let mut res = HashMap::new();
    for line in scan_lines(&out.stdout) {
        let fields: Vec<&str> = line.split_whitespace().collect();
        if fields.len() >= 2 && fields[0].starts_with("ii") {
            let pkg_and_ver = fields[1];
            if let Some(idx) = pkg_and_ver.rfind('-') {
                if idx > 0 {
                    res.insert(
                        pkg_and_ver[..idx].to_string(),
                        pkg_and_ver[idx + 1..].to_string(),
                    );
                }
            }
        }
    }
    Ok(res)
}

/// A line of `xbps-query -Rs`: "[-] name-version_revision  summary".
fn parse_search_line(line: &str) -> Option<(String, String, String)> {
    let mut fields = line.split_whitespace();
    let (_mark, pkg_and_ver) = (fields.next()?, fields.next()?);
    let (name, version) = pkg_and_ver.rsplit_once('-')?;
    if name.is_empty() {
        return None;
    }
    Some((
        name.to_string(),
        version.to_string(),
        fields.collect::<Vec<_>>().join(" "),
    ))
}

/// xbps_repository maps every package on offer to its version. The
/// first repository that has a package wins, as it does for xbps itself.
fn xbps_repository(ctx: &Context) -> HashMap<String, String> {
    let mut res = HashMap::new();
    let Ok(out) = run_command(ctx, "xbps-query", &["-Rs", ""], true) else {
        return res;
    };
    for line in scan_lines(&out.stdout) {
        if let Some((name, version, _)) = parse_search_line(&line) {
            res.entry(name).or_insert(version);
        }
    }
    res
}

pub fn xbps_package_show(ctx: &Context, pkg: &str) -> (XbpsPkgInfo, bool) {
    let Ok(out) = run_command(ctx, "xbps-query", &["-S", pkg], true) else {
        return (XbpsPkgInfo::default(), false);
    };
    let mut info = XbpsPkgInfo::default();
    for line in scan_lines(&out.stdout) {
        if let Some(colon) = line.find(':') {
            if colon == 0 {
                continue;
            }
            let key = line[..colon].trim();
            let val = line[colon + 1..].trim();
            match key {
                "pkgver" => {
                    if let Some(idx) = val.rfind('-') {
                        if idx > 0 {
                            info.version = val[idx + 1..].to_string();
                        } else {
                            info.version = val.to_string();
                        }
                    } else {
                        info.version = val.to_string();
                    }
                }
                "short_desc" => info.summary = val.to_string(),
                "homepage" => info.homepage = val.to_string(),
                _ => {}
            }
        }
    }
    (info, true)
}
