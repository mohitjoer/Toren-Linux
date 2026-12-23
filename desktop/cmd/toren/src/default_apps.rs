//! `toren default-apps` — which application opens what, for Settings and scripts.
//!
//! The answer is the freedesktop one: the user's mimeapps.list wins over the
//! list Toren ships. Only the user's own list is ever written.

use std::collections::HashMap;
use std::env;
use std::fs;
use std::io;
use std::path::{Path, PathBuf};

use serde::Serialize;

use crate::apps::{classify_applications, current_app_env, desktop_list, Application};
use crate::helpers::{
    plugin_xdg, scan_desktop_files, xdg_data_dirs, DesktopFile, EXIT_FAIL, EXIT_OK, EXIT_USAGE,
};

pub const DEFAULT_APPS_USAGE: &str = r#"Usage: toren default-apps [--json]
       toren default-apps set KIND APP
       toren default-apps reset KIND

Which application opens each kind of file or link.

  (none)           every kind, its application, and the ones it could be
  set KIND APP     open KIND with APP (an application id, as listed)
  reset KIND       go back to the application Toren ships for KIND

Kinds: browser, mail, files, images, video, music, pdf, office, text
"#;

pub struct Kind {
    pub key: &'static str,
    pub label: &'static str,
    /// The first type decides: an application that opens it is a candidate.
    pub types: &'static [&'static str],
}

pub const KINDS: &[Kind] = &[
    Kind {
        key: "browser",
        label: "Web browser",
        types: &["x-scheme-handler/https", "x-scheme-handler/http", "text/html", "application/xhtml+xml"],
    },
    Kind { key: "mail", label: "Email", types: &["x-scheme-handler/mailto"] },
    Kind { key: "files", label: "Files and folders", types: &["inode/directory"] },
    Kind {
        key: "images",
        label: "Pictures",
        types: &[
            "image/png", "image/jpeg", "image/webp", "image/gif", "image/apng", "image/bmp", "image/tiff",
            "image/svg+xml", "image/avif", "image/heif", "image/jxl", "image/vnd.microsoft.icon",
        ],
    },
    Kind {
        key: "video",
        label: "Videos",
        types: &[
            "video/mp4", "video/x-matroska", "video/webm", "video/quicktime", "video/x-msvideo", "video/vnd.avi",
            "video/x-m4v", "video/mpeg", "video/ogg", "video/x-flv", "video/x-ms-wmv", "video/3gpp", "video/mp2t",
        ],
    },
    Kind {
        key: "music",
        label: "Music",
        types: &[
            "audio/mpeg", "audio/flac", "audio/x-wav", "audio/vnd.wave", "audio/ogg", "audio/x-vorbis+ogg",
            "audio/x-opus+ogg", "audio/mp4", "audio/aac", "audio/x-ms-wma", "audio/x-aiff", "audio/x-matroska",
        ],
    },
    Kind { key: "pdf", label: "PDF documents", types: &["application/pdf"] },
    Kind {
        key: "office",
        label: "Office documents",
        types: &[
            "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
            "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
            "application/vnd.openxmlformats-officedocument.presentationml.presentation",
            "application/vnd.oasis.opendocument.text",
            "application/vnd.oasis.opendocument.spreadsheet",
            "application/vnd.oasis.opendocument.presentation",
            "application/vnd.ms-excel",
            "application/rtf",
        ],
    },
    Kind {
        key: "text",
        label: "Text files",
        types: &[
            "text/plain", "text/markdown", "application/json", "application/xml", "text/xml", "application/toml",
            "application/x-yaml", "text/yaml", "text/x-shellscript", "application/x-shellscript", "text/x-python",
            "text/x-lua", "text/css", "text/x-csrc", "text/x-chdr", "text/x-c++src", "text/x-go", "text/x-rust",
            "text/x-toml",
        ],
    },
];

#[derive(Serialize)]
pub struct Choice {
    pub id: String,
    pub name: String,
    pub icon: String,
}

#[derive(Serialize)]
pub struct KindState {
    pub kind: String,
    pub label: String,
    /// The application id that opens it now; empty when there is none.
    pub current: String,
    /// The user chose it (their own list names it), rather than Toren.
    pub chosen: bool,
    pub apps: Vec<Choice>,
}

/// The `[Default Applications]` section: type to application ids, in order.
pub fn parse_defaults(body: &str) -> HashMap<String, Vec<String>> {
    let mut out = HashMap::new();
    let mut inside = false;
    for line in body.lines() {
        let line = line.trim();
        if line.starts_with('[') {
            inside = line == "[Default Applications]";
        } else if inside && !line.starts_with('#') {
            if let Some((mime, ids)) = line.split_once('=') {
                let ids = ids
                    .split(';')
                    .map(|id| id.trim().trim_end_matches(".desktop").to_string())
                    .filter(|id| !id.is_empty())
                    .collect();
                out.entry(mime.trim().to_string()).or_insert(ids);
            }
        }
    }
    out
}

/// `body` with `types` opened by `app`, or without a line for them when `app`
/// is `None`. Everything else in the file is kept as it is.
pub fn edit_defaults(body: &str, types: &[&str], app: Option<&str>) -> String {
    let mut out: Vec<String> = Vec::new();
    let mut inside = false;
    let mut header = None;
    for line in body.lines() {
        let trimmed = line.trim();
        if trimmed.starts_with('[') {
            inside = trimmed == "[Default Applications]";
            if inside && header.is_none() {
                header = Some(out.len());
            }
        } else if inside {
            if let Some((mime, _)) = trimmed.split_once('=') {
                if types.contains(&mime.trim()) {
                    continue;
                }
            }
        }
        out.push(line.to_string());
    }
    if let Some(app) = app {
        let at = match header {
            Some(at) => at + 1,
            None => {
                out.insert(0, "[Default Applications]".into());
                if out.len() > 1 {
                    out.insert(1, String::new());
                }
                1
            }
        };
        for (i, mime) in types.iter().enumerate() {
            out.insert(at + i, format!("{mime}={app}.desktop"));
        }
    }
    let mut text = out.join("\n");
    if !text.is_empty() {
        text.push('\n');
    }
    text
}

fn config_home() -> String {
    plugin_xdg("XDG_CONFIG_HOME", ".config")
}

/// `toren-mimeapps.list` then `mimeapps.list`: a desktop's own list goes first.
fn list_names() -> Vec<String> {
    let desktop = env::var("XDG_CURRENT_DESKTOP").unwrap_or_default();
    let mut names: Vec<String> = desktop
        .split(':')
        .filter(|d| !d.is_empty())
        .map(|d| format!("{}-mimeapps.list", d.to_lowercase()))
        .collect();
    if !names.iter().any(|n| n == "toren-mimeapps.list") {
        names.push("toren-mimeapps.list".into());
    }
    names.push("mimeapps.list".into());
    names
}

fn user_lists() -> Vec<PathBuf> {
    list_names().iter().map(|n| Path::new(&config_home()).join(n)).collect()
}

fn system_lists() -> Vec<PathBuf> {
    let xdg = env::var("XDG_CONFIG_DIRS").ok().filter(|v| !v.is_empty()).unwrap_or_else(|| "/etc/xdg".into());
    let mut out = Vec::new();
    for dir in xdg.split(':') {
        out.extend(list_names().iter().map(|n| Path::new(dir).join(n)));
    }
    for dir in xdg_data_dirs() {
        out.extend(list_names().iter().map(|n| Path::new(&dir).join("applications").join(n)));
    }
    out
}

fn read_lists(paths: &[PathBuf]) -> Vec<HashMap<String, Vec<String>>> {
    paths
        .iter()
        .filter_map(|p| fs::read_to_string(p).ok())
        .map(|b| parse_defaults(&b))
        .collect()
}

fn mime_types(file: &DesktopFile) -> Vec<String> {
    let mut inside = false;
    for line in file.body.lines() {
        let line = line.trim();
        if line.starts_with('[') {
            inside = line == "[Desktop Entry]";
        } else if inside {
            if let Some((key, value)) = line.split_once('=') {
                if key.trim() == "MimeType" {
                    return desktop_list(value.trim());
                }
            }
        }
    }
    Vec::new()
}

struct Installed {
    app: Application,
    types: Vec<String>,
}

fn installed() -> Vec<Installed> {
    let files = scan_desktop_files(&xdg_data_dirs());
    let types: HashMap<String, Vec<String>> = files.iter().map(|f| (f.id.clone(), mime_types(f))).collect();
    classify_applications(&files, &current_app_env(), true)
        .into_iter()
        .map(|app| Installed { types: types.get(&app.id).cloned().unwrap_or_default(), app })
        .collect()
}

fn first_installed(lists: &[HashMap<String, Vec<String>>], mime: &str, apps: &[Installed]) -> String {
    for list in lists {
        for id in list.get(mime).into_iter().flatten() {
            if apps.iter().any(|a| &a.app.id == id) {
                return id.clone();
            }
        }
    }
    String::new()
}

pub fn kind_states() -> Vec<KindState> {
    let apps = installed();
    let user = read_lists(&user_lists());
    let system = read_lists(&system_lists());
    KINDS
        .iter()
        .map(|kind| {
            let main = kind.types[0];
            let own = first_installed(&user, main, &apps);
            let choices: Vec<&Installed> =
                apps.iter().filter(|a| a.types.iter().any(|t| t == main) || a.app.id == own).collect();
            let mut current = own.clone();
            if current.is_empty() {
                current = first_installed(&system, main, &apps);
            }
            if current.is_empty() {
                current = choices.first().map(|a| a.app.id.clone()).unwrap_or_default();
            }
            KindState {
                kind: kind.key.into(),
                label: kind.label.into(),
                chosen: !own.is_empty(),
                current,
                apps: choices
                    .iter()
                    .map(|a| Choice { id: a.app.id.clone(), name: a.app.name.clone(), icon: a.app.icon.clone() })
                    .collect(),
            }
        })
        .collect()
}

/// Replace a file in one step, through a link if the user keeps it elsewhere.
fn replace_file(path: &Path, body: &str) -> io::Result<()> {
    let target = fs::canonicalize(path).unwrap_or_else(|_| path.to_path_buf());
    if let Some(dir) = target.parent() {
        fs::create_dir_all(dir)?;
    }
    let tmp = target.with_extension(format!("toren-{}", std::process::id()));
    fs::write(&tmp, body)?;
    fs::rename(&tmp, &target).inspect_err(|_| {
        let _ = fs::remove_file(&tmp);
    })
}

fn write_choice(types: &[&str], app: Option<&str>) -> io::Result<()> {
    let main = Path::new(&config_home()).join("mimeapps.list");
    for path in user_lists() {
        // Only mimeapps.list gets the choice; a line in a list that is read
        // before it would win over it, so it goes.
        let app = if path == main { app } else { None };
        let body = match fs::read_to_string(&path) {
            Ok(b) => b,
            Err(e) if e.kind() == io::ErrorKind::NotFound => String::new(),
            Err(e) => return Err(e),
        };
        let next = edit_defaults(&body, types, app);
        if next != body && !(body.is_empty() && app.is_none()) {
            replace_file(&path, &next)?;
        }
    }
    Ok(())
}

fn find_kind(key: &str) -> Option<&'static Kind> {
    KINDS.iter().find(|k| k.key == key)
}

pub fn toren_default_apps(args: &[String]) -> i32 {
    let words: Vec<&str> = args.iter().map(String::as_str).collect();
    match words.as_slice() {
        ["-h" | "--help" | "help"] => {
            print!("{DEFAULT_APPS_USAGE}");
            EXIT_OK
        }
        [] => {
            for k in kind_states() {
                let others: Vec<&str> =
                    k.apps.iter().map(|a| a.id.as_str()).filter(|id| *id != k.current).collect();
                let current = if k.current.is_empty() { "nothing installed" } else { &k.current };
                print!("{:<8} {current}", k.kind);
                if !others.is_empty() {
                    print!("  (or: {})", others.join(", "));
                }
                println!();
            }
            EXIT_OK
        }
        ["--json"] => match serde_json::to_string(&kind_states()) {
            Ok(text) => {
                println!("{text}");
                EXIT_OK
            }
            Err(err) => {
                eprintln!("toren default-apps: {err}");
                EXIT_FAIL
            }
        },
        ["set", key, app] => {
            let Some(kind) = find_kind(key) else {
                eprintln!("toren default-apps: unknown kind {key:?}");
                return EXIT_USAGE;
            };
            let app = app.trim_end_matches(".desktop");
            let apps = installed();
            let Some(found) = apps.iter().find(|a| a.app.id == app) else {
                eprintln!("toren default-apps: {app} is not an installed application");
                return EXIT_FAIL;
            };
            if !found.types.iter().any(|t| t == kind.types[0]) {
                eprintln!("toren default-apps: {} does not open {}", found.app.name, kind.label.to_lowercase());
                return EXIT_FAIL;
            }
            // A picture viewer that knows no JXL must not be handed one.
            let (opens, not): (Vec<&str>, Vec<&str>) =
                kind.types.iter().copied().partition(|t| found.types.iter().any(|have| have == t));
            if let Err(err) = write_choice(&not, None).and_then(|()| write_choice(&opens, Some(app))) {
                eprintln!("toren default-apps: {err}");
                return EXIT_FAIL;
            }
            println!("{}: {}", kind.label, found.app.name);
            EXIT_OK
        }
        ["reset", key] => {
            let Some(kind) = find_kind(key) else {
                eprintln!("toren default-apps: unknown kind {key:?}");
                return EXIT_USAGE;
            };
            if let Err(err) = write_choice(kind.types, None) {
                eprintln!("toren default-apps: {err}");
                return EXIT_FAIL;
            }
            println!("{}: back to Toren's choice", kind.label);
            EXIT_OK
        }
        _ => {
            eprint!("{DEFAULT_APPS_USAGE}");
            EXIT_USAGE
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const LIST: &str = "# mine\n[Added Associations]\nimage/png=gimp.desktop;\n\n[Default Applications]\nimage/png=imv.desktop;x.desktop\ntext/plain=nvim.desktop\n";

    #[test]
    fn reads_only_the_defaults_section() {
        let got = parse_defaults(LIST);
        assert_eq!(got["image/png"], ["imv", "x"]);
        assert_eq!(got["text/plain"], ["nvim"]);
        assert_eq!(got.len(), 2);
    }

    #[test]
    fn a_choice_replaces_its_lines_and_keeps_the_rest() {
        let got = edit_defaults(LIST, &["image/png", "image/jpeg"], Some("org.toren.viewer"));
        assert_eq!(
            got,
            "# mine\n[Added Associations]\nimage/png=gimp.desktop;\n\n[Default Applications]\nimage/png=org.toren.viewer.desktop\nimage/jpeg=org.toren.viewer.desktop\ntext/plain=nvim.desktop\n"
        );
        assert_eq!(edit_defaults(&got, &["image/png", "image/jpeg"], Some("org.toren.viewer")), got);
    }

    #[test]
    fn a_choice_makes_the_section_when_there_is_none() {
        assert_eq!(
            edit_defaults("", &["application/pdf"], Some("a")),
            "[Default Applications]\napplication/pdf=a.desktop\n"
        );
        assert_eq!(
            edit_defaults("[Added Associations]\na/b=c.desktop\n", &["application/pdf"], Some("a")),
            "[Default Applications]\napplication/pdf=a.desktop\n\n[Added Associations]\na/b=c.desktop\n"
        );
    }

    #[test]
    fn reset_drops_only_the_kind() {
        let got = edit_defaults(LIST, &["image/png"], None);
        assert!(got.contains("[Added Associations]\nimage/png=gimp.desktop;"));
        assert!(!got.contains("imv"));
        assert!(got.contains("text/plain=nvim.desktop"));
    }
}
