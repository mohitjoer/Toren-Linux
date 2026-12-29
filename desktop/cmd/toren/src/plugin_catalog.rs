//! Plugin catalogue, clone, and update.

use std::collections::{HashMap, HashSet};
use std::fs;
use std::io::Write;
use std::path::Path;
use std::process::Command;

use serde::Serialize;

use crate::flags::FlagSet;
use crate::helpers::{EXIT_FAIL, EXIT_OK, EXIT_USAGE};
use crate::page::plugin_sync_bundled_page;
use crate::plugin::{
    plugin_fail, plugin_find_row, plugin_id_ok, plugin_parse, plugin_read_manifest_map,
    plugin_read_state, plugin_reserved_ids, plugin_turn_on, plugin_validate_manifest, PluginRow,
};
use crate::plugin_audit::{plugin_audit, plugin_print_audit};
use crate::plugin_builtin::{plugin_builtin_by_id, plugin_builtin_root, PLUGIN_BUILTIN_LIST};
use crate::plugin_env::{
    plugin_copy_tree, plugin_data_root, plugin_exists, plugin_git, plugin_git_clone, plugin_has,
    plugin_mkdir_temp, plugin_mkdir_temp_in, plugin_place, plugin_read_source, plugin_tail,
    plugin_write_source, PluginIo, PluginSource,
};
use crate::plugin_new::plugin_author_root;

#[derive(Clone, Debug, Serialize)]
pub struct PluginCatalogEntry {
    pub id: String,
    pub name: String,
    pub version: String,
    pub source: String,
    pub hosts: Vec<String>,
    #[serde(skip_serializing_if = "String::is_empty")]
    pub slot: String,
    #[serde(skip_serializing_if = "String::is_empty")]
    pub kind: String,
    pub enabled: bool,
    #[serde(skip_serializing_if = "String::is_empty")]
    pub path: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub manifest: Option<serde_json::Value>,
    #[serde(skip_serializing_if = "String::is_empty")]
    pub upstream: String,
}

pub fn plugin_catalog_entries() -> Vec<PluginCatalogEntry> {
    let mut by_id: HashMap<String, PluginCatalogEntry> = HashMap::new();
    let mut order = Vec::new();
    let mut add = |e: PluginCatalogEntry| {
        if by_id.contains_key(&e.id) {
            return;
        }
        order.push(e.id.clone());
        by_id.insert(e.id.clone(), e);
    };
    for b in PLUGIN_BUILTIN_LIST {
        let hosts: Vec<String> = b.hosts.iter().map(|h| (*h).to_string()).collect();
        add(PluginCatalogEntry {
            id: b.id.into(),
            name: b.name.into(),
            version: b.version.into(),
            source: "builtin".into(),
            slot: plugin_slot_of_hosts(&hosts),
            hosts,
            kind: String::new(),
            enabled: plugin_state_enabled(b.id),
            path: Path::new(&plugin_builtin_root())
                .join(b.id)
                .to_string_lossy()
                .into(),
            manifest: None,
            upstream: String::new(),
        });
    }
    for row in crate::plugin::plugin_list_rows() {
        let mut e = PluginCatalogEntry {
            id: row.id.clone(),
            name: row.name,
            version: row.version,
            source: row.source,
            slot: plugin_slot_of_hosts(&row.hosts),
            hosts: row.hosts,
            kind: String::new(),
            enabled: row.enabled,
            path: row.dir,
            manifest: None,
            upstream: String::new(),
        };
        if let Some(caps) = row.capabilities {
            e.manifest = Some(caps);
        }
        add(e);
    }
    for e in plugin_store_catalog_entries() {
        add(e);
    }
    order.sort();
    order.into_iter().filter_map(|id| by_id.remove(&id)).collect()
}

fn plugin_slot_of_hosts(hosts: &[String]) -> String {
    hosts
        .iter()
        .find(|h| h.starts_with("slot:"))
        .cloned()
        .unwrap_or_default()
}

fn plugin_state_enabled(id: &str) -> bool {
    plugin_read_state()
        .get(id)
        .map(|s| s.enabled)
        .unwrap_or(false)
}

fn plugin_store_catalog_entries() -> Vec<PluginCatalogEntry> {
    let mut out = Vec::new();
    for dir in plugin_store_catalog_dirs() {
        let Ok(entries) = fs::read_dir(&dir) else {
            continue;
        };
        for entry in entries.flatten() {
            if entry.path().is_dir()
                || entry.path().extension().and_then(|s| s.to_str()) != Some("json")
            {
                continue;
            }
            let Ok(body) = fs::read(entry.path()) else {
                continue;
            };
            let Ok(raw) = serde_json::from_slice::<serde_json::Value>(&body) else {
                continue;
            };
            let id = raw.get("id").and_then(|v| v.as_str()).unwrap_or("");
            if id.is_empty() {
                continue;
            }
            let mut hosts: Vec<String> = raw
                .get("hosts")
                .and_then(|v| v.as_array())
                .map(|arr| {
                    arr.iter()
                        .filter_map(|h| h.as_str().map(|s| s.to_string()))
                        .collect()
                })
                .unwrap_or_default();
            if hosts.is_empty() {
                if let Some(meta_hosts) = raw.pointer("/metadata/hosts").and_then(|v| v.as_array()) {
                    hosts = meta_hosts
                        .iter()
                        .filter_map(|h| h.as_str().map(|s| s.to_string()))
                        .collect();
                }
            }
            out.push(PluginCatalogEntry {
                id: id.into(),
                name: raw
                    .get("name")
                    .and_then(|v| v.as_str())
                    .unwrap_or("")
                    .into(),
                version: raw
                    .get("version")
                    .and_then(|v| v.as_str())
                    .unwrap_or("")
                    .into(),
                source: "store".into(),
                slot: plugin_slot_of_hosts(&hosts),
                hosts,
                kind: String::new(),
                enabled: false,
                path: String::new(),
                manifest: raw.get("manifest").cloned(),
                upstream: raw
                    .get("upstream")
                    .and_then(|v| v.as_str())
                    .unwrap_or("")
                    .into(),
            });
        }
    }
    out
}

fn plugin_store_catalog_dirs() -> Vec<String> {
    let mut dirs = Vec::new();
    if let Ok(mut dir) = std::env::current_dir() {
        for _ in 0..6 {
            let candidate = dir.join("desktop/catalog/plugins");
            if candidate.is_dir() {
                dirs.push(candidate.to_string_lossy().into());
                break;
            }
            if !dir.pop() {
                break;
            }
        }
    }
    dirs.push("/usr/share/toren/store/catalog/plugins".into());
    dirs
}

pub fn plugin_find_plugin(id: &str) -> Option<(PluginRow, bool)> {
    if let Some(row) = plugin_find_row(id) {
        return Some((row, false));
    }
    if let Some(b) = plugin_builtin_by_id(id) {
        return Some((
            PluginRow {
                id: b.id.into(),
                name: b.name.into(),
                version: b.version.into(),
                hosts: b.hosts.iter().map(|h| (*h).to_string()).collect(),
                dir: Path::new(&plugin_builtin_root())
                    .join(b.id)
                    .to_string_lossy()
                    .into(),
                enabled: false,
                host: String::new(),
                source: "builtin".into(),
                capabilities: None,
            },
            true,
        ));
    }
    None
}

pub fn plugin_swap_slot(id: &str, host: &str) -> Result<(), String> {
    let state = plugin_read_state();
    for (existing, st) in state {
        if existing != id && st.enabled && st.host == host {
            plugin_place(&[&existing, "enabled", "false"])?;
        }
    }
    plugin_turn_on(id, host)
}

const PLUGIN_CATALOG_USAGE: &str = "Usage: toren plugin catalog [--json] [--slot S]\n\nLists the built-in desktop-piece plugins and the installed, dev and store\ncatalogue plugins. --slot S narrows the list to one slot host.\n\n  --json   machine-readable, one JSON array\n";

pub fn plugin_cmd_catalog(args: &[String], pio: &mut PluginIo) -> i32 {
    let mut set = FlagSet::new();
    set.bool("json", false);
    set.string("slot", "");
    let positional = match plugin_parse(&mut set, args) {
        Ok(p) => p,
        Err(code) => {
            if code == EXIT_OK {
                let _ = write!(pio.out, "{PLUGIN_CATALOG_USAGE}");
            }
            return code;
        }
    };
    if !positional.is_empty() {
        let _ = write!(pio.err, "{PLUGIN_CATALOG_USAGE}");
        return EXIT_USAGE;
    }
    let mut entries = plugin_catalog_entries();
    let slot = set.get_string("slot");
    if !slot.is_empty() {
        entries.retain(|e| e.hosts.join(",").contains(&slot));
    }
    if set.get_bool("json") {
        if let Ok(body) = serde_json::to_string_pretty(&entries) {
            let _ = writeln!(pio.out, "{body}");
        }
        return EXIT_OK;
    }
    if entries.is_empty() {
        let _ = writeln!(pio.out, "no plugins");
        return EXIT_OK;
    }
    for e in entries {
        let state = if e.enabled { "on" } else { "off" };
        let _ = writeln!(
            pio.out,
            "{:<24} {:<28} {:<8} {:<14} {state}",
            e.id, e.name, e.source, e.slot
        );
    }
    EXIT_OK
}

const PLUGIN_CLONE_USAGE: &str = "Usage: toren plugin clone <id|git-url> [--to DIR] [--id NEW] [--allow-findings]\n\nCopies a plugin (a built-in included) into the user's toren-plugins folder\nunder a new id. A git URL is cloned first. A built-in is copied from\nshell-desktop/plugins.\n\n  --to DIR       copy into DIR instead of the user plugin root\n  --id NEW      the new id (default: <source>-copy)\n  --allow-findings  allow blocking audit findings\n";

pub fn plugin_cmd_clone(args: &[String], pio: &mut PluginIo) -> i32 {
    let mut set = FlagSet::new();
    set.string("to", "");
    set.string("id", "");
    set.bool("allow-findings", false);
    let positional = match plugin_parse(&mut set, args) {
        Ok(p) => p,
        Err(code) => {
            if code == EXIT_OK {
                let _ = write!(pio.out, "{PLUGIN_CLONE_USAGE}");
            }
            return code;
        }
    };
    if positional.len() != 1 {
        let _ = write!(pio.err, "{PLUGIN_CLONE_USAGE}");
        return EXIT_USAGE;
    }
    match plugin_clone(
        pio,
        &positional[0],
        &set.get_string("to"),
        set.get_string("id"),
        set.get_bool("allow-findings"),
    ) {
        Ok(()) => EXIT_OK,
        Err(err) => plugin_fail(pio, "clone", &err),
    }
}

fn plugin_clone(
    pio: &mut PluginIo,
    source: &str,
    to: &str,
    mut new_id: String,
    allow_findings: bool,
) -> Result<(), String> {
    let mut temp_keep = None;
    let source_path = if plugin_builtin_by_id(source).is_some() {
        Path::new(&plugin_builtin_root())
            .join(source)
            .to_string_lossy()
            .into_owned()
    } else if plugin_exists(&Path::new(source).join("manifest.json").to_string_lossy()) {
        source.to_string()
    } else if plugin_has("git") {
        if fs::metadata(Path::new(source).join("manifest.json")).is_ok() {
            return Err(format!("{source} is not a directory or git URL"));
        }
        let temp = plugin_mkdir_temp("toren-plugin-clone-")?;
        let src = Path::new(&temp).join("src");
        let output = Command::new("git")
            .args(["clone", "--depth", "1", "--", source, &src.to_string_lossy()])
            .env("GIT_TERMINAL_PROMPT", "0")
            .output()
            .map_err(|e| e.to_string())?;
        if !output.status.success() {
            let combined = format!(
                "{}{}",
                String::from_utf8_lossy(&output.stdout),
                String::from_utf8_lossy(&output.stderr)
            );
            let _ = fs::remove_dir_all(&temp);
            return Err(format!(
                "clone failed: {}",
                plugin_tail(&combined, "clone failed")
            ));
        }
        if !plugin_exists(&src.join("manifest.json").to_string_lossy()) {
            let _ = fs::remove_dir_all(&temp);
            return Err("the cloned git URL has no manifest.json".into());
        }
        let path = src.to_string_lossy().into_owned();
        temp_keep = Some(temp);
        path
    } else {
        return Err(format!("{source} is not a plugin id, folder or git URL"));
    };

    let result = (|| {
        let manifest_path = Path::new(&source_path).join("manifest.json");
        if !plugin_exists(&manifest_path.to_string_lossy()) {
            return Err(format!("no manifest.json in {source_path}"));
        }
        if new_id.is_empty() {
            let man = plugin_read_manifest_map(&manifest_path.to_string_lossy());
            if let Some(id) = man.get("id").and_then(|v| v.as_str()) {
                if !id.is_empty() {
                    new_id = format!("{id}-copy");
                } else {
                    new_id = "plugin-copy".into();
                }
            } else {
                new_id = "plugin-copy".into();
            }
        }
        if !plugin_id_ok(&new_id) || plugin_reserved_ids().contains(&new_id) {
            return Err(format!("new id {new_id:?} is invalid or reserved"));
        }
        let mut validate_reserved = plugin_reserved_ids();
        if plugin_builtin_by_id(source).is_some() {
            validate_reserved.clear();
        }
        plugin_validate_manifest(&source_path, &validate_reserved)?;
        let root = if to.is_empty() {
            plugin_author_root()
        } else {
            to.to_string()
        };
        let dest = Path::new(&root).join(&new_id);
        if plugin_exists(&dest.to_string_lossy()) {
            return Err(format!("plugin {new_id:?} already exists"));
        }
        plugin_copy_tree(&source_path, &dest.to_string_lossy())?;
        let mut man = plugin_read_manifest_map(&manifest_path.to_string_lossy());
        man.insert("id".into(), serde_json::json!(new_id));
        let name = man
            .get("name")
            .and_then(|v| v.as_str())
            .unwrap_or("")
            .to_string();
        if !name.is_empty() && name != new_id {
            man.insert("name".into(), serde_json::json!(format!("{name} (copy)")));
        } else {
            man.insert("name".into(), serde_json::json!(new_id));
        }
        man.insert("official".into(), serde_json::json!(false));
        let mut body = serde_json::to_vec_pretty(&man).map_err(|e| e.to_string())?;
        body.push(b'\n');
        fs::write(dest.join("manifest.json"), body).map_err(|e| e.to_string())?;
        if let Err(err) = plugin_validate_manifest(&dest.to_string_lossy(), &plugin_reserved_ids()) {
            let _ = fs::remove_dir_all(&dest);
            return Err(err);
        }
        let audit = plugin_audit(&dest.to_string_lossy(), &std::collections::HashSet::new());
        if !audit.blocking.is_empty() && !allow_findings {
            let _ = fs::remove_dir_all(&dest);
            return Err(format!("{} blocking audit finding(s)", audit.blocking.len()));
        }
        if !audit.blocking.is_empty() {
            plugin_print_audit(&mut pio.out, &audit, false);
        }
        let _ = writeln!(
            pio.out,
            "{} {new_id} -> {}",
            pio.green("cloned"),
            dest.display()
        );
        Ok(())
    })();
    if let Some(temp) = temp_keep {
        let _ = fs::remove_dir_all(temp);
    }
    result
}

const PLUGIN_UPDATE_USAGE: &str = "Usage: toren plugin update [<id>] | --all\n\nUpdates plugins installed from a git address (using the saved address, without\ncredentials) or a git checkout. Each new version is cloned to a temporary\nfolder, checked for the same manifest id, validated, audited, and checked for\nnew permissions before replacing the old files atomically. Plugins installed\nfrom a folder or before sources were recorded are skipped with a message to\nre-install them.\n\n  --all   update every installed plugin that can be updated\n";

enum UpdateOutcome {
    Updated,
    UpToDate,
    UnknownSource,
}

fn plugin_unknown_source_msg(id: &str) -> String {
    format!(
        "plugin {id:?} has no saved source; Toren does not know where it came from — install it again from its git address"
    )
}

pub fn plugin_cmd_update(args: &[String], pio: &mut PluginIo) -> i32 {
    let mut set = FlagSet::new();
    set.bool("all", false);
    let positional = match plugin_parse(&mut set, args) {
        Ok(p) => p,
        Err(code) => {
            if code == EXIT_OK {
                let _ = write!(pio.out, "{PLUGIN_UPDATE_USAGE}");
            }
            return code;
        }
    };
    if positional.len() > 1 || (set.get_bool("all") && !positional.is_empty()) {
        let _ = write!(pio.err, "{PLUGIN_UPDATE_USAGE}");
        return EXIT_USAGE;
    }
    if set.get_bool("all") || positional.is_empty() {
        let ids = plugin_installed_plugin_ids();
        if ids.is_empty() {
            let _ = writeln!(pio.out, "nothing to update");
            return EXIT_OK;
        }
        let mut updated = 0usize;
        let mut up_to_date = 0usize;
        let mut failed = 0usize;
        for id in ids {
            match plugin_update_one(pio, &id) {
                Ok(UpdateOutcome::Updated) => updated += 1,
                Ok(UpdateOutcome::UpToDate) => up_to_date += 1,
                Ok(UpdateOutcome::UnknownSource) => {
                    let _ = writeln!(
                        pio.out,
                        "skipped {id}: Toren does not know where it came from; install it again from its git address"
                    );
                }
                Err(err) => {
                    failed += 1;
                    let _ = writeln!(pio.err, "toren plugin update: {id}: {err}");
                }
            }
        }
        if updated == 0 && up_to_date == 0 && failed == 0 {
            let _ = writeln!(pio.out, "nothing to update");
        }
        return if failed > 0 { EXIT_FAIL } else { EXIT_OK };
    }
    let id = match plugin_find_row(&positional[0]) {
        Some(row) => row.id,
        None if plugin_id_ok(&positional[0])
            && plugin_exists(
                &Path::new(&plugin_data_root())
                    .join(&positional[0])
                    .to_string_lossy(),
            ) =>
        {
            positional[0].clone()
        }
        None => {
            if plugin_builtin_by_id(&positional[0]).is_some() {
                return plugin_fail(
                    pio,
                    "update",
                    &format!("plugin {:?} is built in and updates with Toren", positional[0]),
                );
            }
            return plugin_fail(
                pio,
                "update",
                &format!("plugin {:?} is not installed", positional[0]),
            );
        }
    };
    match plugin_update_plugin(pio, &id) {
        Ok(()) => EXIT_OK,
        Err(err) => plugin_fail(pio, "update", &err),
    }
}

pub fn plugin_installed_plugin_ids() -> Vec<String> {
    let mut ids = Vec::new();
    let Ok(entries) = fs::read_dir(plugin_data_root()) else {
        return ids;
    };
    for entry in entries.flatten() {
        let name = entry.file_name().to_string_lossy().into_owned();
        if name.starts_with('.') {
            continue;
        }
        if entry.path().is_dir() {
            ids.push(name);
        }
    }
    ids.sort();
    ids
}

pub fn plugin_update_plugin(pio: &mut PluginIo, id: &str) -> Result<(), String> {
    match plugin_update_one(pio, id)? {
        UpdateOutcome::Updated | UpdateOutcome::UpToDate => Ok(()),
        UpdateOutcome::UnknownSource => Err(plugin_unknown_source_msg(id)),
    }
}

fn plugin_update_one(pio: &mut PluginIo, id: &str) -> Result<UpdateOutcome, String> {
    let data_root = plugin_data_root();
    let dir = Path::new(&data_root).join(id);
    let meta = fs::symlink_metadata(&dir)
        .map_err(|_| format!("plugin {id:?} is not installed under {data_root}"))?;
    if meta.file_type().is_symlink() {
        return Err(format!("plugin {id:?} is a symlink; cannot update it in place"));
    }
    if !meta.is_dir() {
        return Err(format!("plugin {id:?} is not a directory"));
    }
    if fs::symlink_metadata(dir.join(".git"))
        .map(|m| m.is_dir() || m.is_file())
        .unwrap_or(false)
    {
        return plugin_update_git_checkout(pio, id, &dir);
    }
    let Some(source) = plugin_read_source(id)? else {
        return Ok(UpdateOutcome::UnknownSource);
    };
    plugin_update_from_source(pio, id, &dir, &source)
}

fn plugin_update_from_source(
    pio: &mut PluginIo,
    id: &str,
    dir: &Path,
    source: &PluginSource,
) -> Result<UpdateOutcome, String> {
    if !plugin_has("git") {
        return Err("git is required to update plugins".into());
    }
    let parent = dir
        .parent()
        .ok_or_else(|| format!("no parent directory for {}", dir.display()))?;
    // Stage next to the plugin so renames stay on the same filesystem, and dot-prefix
    // so discovery skips it if the process exits unexpectedly.
    let staging = plugin_mkdir_temp_in(parent, &format!(".update-{id}-"))?;
    let clone_dir = staging.join("clone");
    let new_dir = staging.join("new");
    let mut keep_staging = false;
    let result = (|| {
        plugin_git_clone(&source.url, &source.r#ref, &clone_dir)?;
        let commit = plugin_git(&clone_dir.to_string_lossy(), &["rev-parse", "HEAD"])
            .map_err(|e| format!("could not read cloned commit: {e}"))?;
        if !source.commit.is_empty() && commit == source.commit {
            let _ = writeln!(pio.out, "up to date {id}");
            return Ok(UpdateOutcome::UpToDate);
        }
        let new_str = new_dir.to_string_lossy().into_owned();
        // Copies without .git and rejects symlinks and non-regular files.
        plugin_copy_tree(&clone_dir.to_string_lossy(), &new_str)?;
        let manifest = plugin_validate_manifest(&new_str, &plugin_reserved_ids())?;
        if manifest.id != id {
            return Err(format!(
                "manifest id {:?} does not match installed plugin {id:?}",
                manifest.id
            ));
        }
        let audit = plugin_audit(&new_str, &HashSet::new());
        if !audit.blocking.is_empty() || !audit.warnings.is_empty() {
            plugin_print_audit(&mut pio.out, &audit, false);
        }
        if !audit.blocking.is_empty() {
            return Err(format!(
                "{} blocking audit finding(s); update refused",
                audit.blocking.len()
            ));
        }
        let dir_str = dir.to_string_lossy().into_owned();
        let added = plugin_new_permissions(&dir_str, &new_str);
        if !added.is_empty() {
            return Err(format!(
                "new permissions or capabilities requested ({}); update refused (re-install to review and accept)",
                added.join(", ")
            ));
        }
        let old_dir = staging.join("old");
        fs::rename(dir, &old_dir)
            .map_err(|e| format!("could not move existing plugin aside: {e}"))?;
        if let Err(err) = fs::rename(&new_dir, dir) {
            if let Err(restore) = fs::rename(&old_dir, dir) {
                keep_staging = true;
                return Err(format!(
                    "could not install new version: {err}; could not restore previous version (kept at {}): {restore}",
                    old_dir.display()
                ));
            }
            return Err(format!("could not install new version: {err}"));
        }
        let updated_source = PluginSource {
            url: source.url.clone(),
            r#ref: source.r#ref.clone(),
            commit,
        };
        if let Err(err) = plugin_write_source(id, &updated_source) {
            if let Err(swap_back) = fs::rename(dir, &new_dir) {
                keep_staging = true;
                return Err(format!(
                    "could not save updated source: {err}; could not roll back (previous version kept at {}): {swap_back}",
                    old_dir.display()
                ));
            }
            if let Err(restore) = fs::rename(&old_dir, dir) {
                keep_staging = true;
                return Err(format!(
                    "could not save updated source: {err}; could not restore previous version (kept at {}): {restore}",
                    old_dir.display()
                ));
            }
            return Err(format!("could not save updated source: {err}"));
        }
        if let Err(err) = plugin_sync_bundled_page(&dir_str, id, false) {
            let _ = writeln!(
                pio.err,
                "toren plugin update: bundled Settings page skipped: {err}"
            );
        }
        let _ = writeln!(pio.out, "{} {id}", pio.green("updated"));
        Ok(UpdateOutcome::Updated)
    })();
    if !keep_staging {
        let _ = fs::remove_dir_all(&staging);
    }
    result
}

fn plugin_update_git_checkout(
    pio: &mut PluginIo,
    id: &str,
    dir: &Path,
) -> Result<UpdateOutcome, String> {
    let dir_str = dir.to_string_lossy().into_owned();
    let backup = plugin_mkdir_temp("toren-plugin-update-")?;
    let snapshot = Path::new(&backup).join("snapshot");
    let snap_str = snapshot.to_string_lossy().into_owned();
    let result = (|| {
        plugin_copy_tree(&dir_str, &snap_str)?;
        if let Err(err) = plugin_git(&dir_str, &["pull", "--ff-only"]) {
            if let Err(restore) = restore_plugin_tree(&snap_str, &dir_str) {
                return Err(format!("pull failed: {err}; rollback failed: {restore}"));
            }
            return Err(format!("git pull failed: {err}"));
        }
        let manifest = match plugin_validate_manifest(&dir_str, &plugin_reserved_ids()) {
            Ok(m) => m,
            Err(err) => {
                let _ = restore_plugin_tree(&snap_str, &dir_str);
                return Err(err);
            }
        };
        if manifest.id != id {
            let _ = restore_plugin_tree(&snap_str, &dir_str);
            return Err(format!(
                "manifest id {:?} does not match installed plugin {id:?}; rolled back",
                manifest.id
            ));
        }
        let audit = plugin_audit(&dir_str, &HashSet::new());
        if !audit.blocking.is_empty() {
            plugin_print_audit(&mut pio.out, &audit, false);
            let _ = restore_plugin_tree(&snap_str, &dir_str);
            return Err(format!(
                "{} blocking audit finding(s); rolled back",
                audit.blocking.len()
            ));
        }
        let added = plugin_new_permissions(&snap_str, &dir_str);
        if !added.is_empty() {
            let _ = restore_plugin_tree(&snap_str, &dir_str);
            return Err(format!(
                "new permissions or capabilities requested ({}); rolled back",
                added.join(", ")
            ));
        }
        let _ = writeln!(pio.out, "{} {id}", pio.green("updated"));
        Ok(UpdateOutcome::Updated)
    })();
    let _ = fs::remove_dir_all(&backup);
    result
}

fn plugin_new_permissions(old_dir: &str, new_dir: &str) -> Vec<String> {
    let read_json = |dir: &str| -> serde_json::Value {
        fs::read(Path::new(dir).join("manifest.json"))
            .ok()
            .and_then(|b| serde_json::from_slice(&b).ok())
            .unwrap_or(serde_json::Value::Null)
    };
    let old_raw = read_json(old_dir);
    let new_raw = read_json(new_dir);
    let mut added = Vec::new();
    for (ptr, label, fold_case) in [
        ("/capabilities/privileged", "capabilities.privileged", false),
        ("/capabilities/network", "capabilities.network", true),
        ("/dependencies/commands", "dependencies.commands", false),
    ] {
        collect_added_strings(
            old_raw.pointer(ptr),
            new_raw.pointer(ptr),
            label,
            fold_case,
            &mut added,
        );
    }
    if let Some(new_caps) = new_raw.get("capabilities").and_then(|v| v.as_object()) {
        let old_caps = old_raw.get("capabilities").and_then(|v| v.as_object());
        for (key, new_val) in new_caps {
            if matches!(key.as_str(), "densities" | "privileged" | "network") {
                continue;
            }
            let old_val = old_caps.and_then(|m| m.get(key));
            collect_added_value(old_val, new_val, &format!("capabilities.{key}"), &mut added);
        }
    }
    if let Some(new_perm) = new_raw.get("permissions") {
        collect_added_value(
            old_raw.get("permissions"),
            new_perm,
            "permissions",
            &mut added,
        );
    }
    added.sort();
    added.dedup();
    added
}

fn collect_added_strings(
    old: Option<&serde_json::Value>,
    new: Option<&serde_json::Value>,
    label: &str,
    fold_case: bool,
    out: &mut Vec<String>,
) {
    let norm = |s: &str| {
        if fold_case {
            s.trim().to_ascii_lowercase()
        } else {
            s.trim().to_string()
        }
    };
    let old_set: HashSet<String> = old
        .and_then(|v| v.as_array())
        .map(|arr| {
            arr.iter()
                .filter_map(|i| i.as_str())
                .map(norm)
                .filter(|s| !s.is_empty())
                .collect()
        })
        .unwrap_or_default();
    if let Some(arr) = new.and_then(|v| v.as_array()) {
        for item in arr {
            if let Some(s) = item.as_str() {
                let trimmed = s.trim();
                if !trimmed.is_empty() && !old_set.contains(&norm(trimmed)) {
                    out.push(format!("{label}: {trimmed}"));
                }
            }
        }
    }
}

fn collect_added_value(
    old: Option<&serde_json::Value>,
    new: &serde_json::Value,
    label: &str,
    out: &mut Vec<String>,
) {
    match new {
        serde_json::Value::Array(arr) => {
            collect_added_strings(old, Some(new), label, false, out);
            if arr.iter().any(|item| !item.is_string()) && old != Some(new) {
                out.push(label.to_string());
            }
        }
        serde_json::Value::Object(map) => {
            for (k, v) in map {
                let old_v = old.and_then(|o| o.get(k));
                collect_added_value(old_v, v, &format!("{label}.{k}"), out);
            }
        }
        serde_json::Value::Bool(false) | serde_json::Value::Null => {}
        serde_json::Value::Bool(true) => {
            if old != Some(new) {
                out.push(label.to_string());
            }
        }
        other => {
            if old != Some(other) {
                out.push(format!("{label}: {other}"));
            }
        }
    }
}

fn restore_plugin_tree(snapshot: &str, dir: &str) -> Result<(), String> {
    fs::remove_dir_all(dir).map_err(|e| e.to_string())?;
    plugin_copy_tree(snapshot, dir)
}
