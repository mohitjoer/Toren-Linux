use crate::catalog::Provider;
use crate::catalogdir::catalog_dir_for;
use crate::helpers::{config_home, emit_stage, go_filepath_ext, read_dir_sorted, Context};
use crate::model::{Category, Item, SourceState};
use serde_json::{Map, Value};
use std::fs;
use std::path::{Path, PathBuf};

/// How the desktop's bar or dock looks. A style is a catalogue entry that names
/// the desktop settings it stands for; putting it on writes those and leaves
/// every other setting alone, so any style goes with any theme.
pub struct StyleProvider {
    id: &'static str,
    name: &'static str,
    description: &'static str,
    /// The only group of settings an entry of this kind may change.
    group: &'static str,
}

impl StyleProvider {
    pub fn bar() -> Self {
        StyleProvider {
            id: "barstyles",
            name: "Bar styles",
            description: "The shape and the place of the bar.",
            group: "bar",
        }
    }

    pub fn dock() -> Self {
        StyleProvider {
            id: "dockstyles",
            name: "Dock styles",
            description: "The look of the dock.",
            group: "dock",
        }
    }

    fn styles(&self) -> Vec<Item> {
        let dir = catalog_dir_for(self.id);
        if dir.is_empty() {
            return Vec::new();
        }
        let Ok(entries) = read_dir_sorted(Path::new(&dir)) else {
            return Vec::new();
        };
        entries
            .iter()
            .filter(|entry| go_filepath_ext(&entry.file_name().to_string_lossy()) == ".json")
            .filter_map(|entry| fs::read(entry.path()).ok())
            .filter_map(|data| serde_json::from_slice::<Item>(&data).ok())
            .filter(|item| !settings_of(item, self.group).is_empty())
            .collect()
    }
}

impl Provider for StyleProvider {
    fn category(&self) -> Category {
        Category {
            id: self.id.to_string(),
            name: self.name.to_string(),
            group: "wear".to_string(),
            description: self.description.to_string(),
            ..Category::default()
        }
    }

    fn load(&self, _ctx: &Context, _refresh: bool) -> (Vec<Item>, SourceState, Option<String>) {
        let config = read_config().unwrap_or_default();
        let current = config.get(self.group);
        let mut items = self.styles();
        for item in &mut items {
            // A setting the file does not hold yet has its first value.
            let default = item.metadata.get("default") == Some(&Value::Bool(true));
            item.active = settings_of(item, self.group).iter().all(|(key, want)| {
                match current.and_then(|c| c.get(key)) {
                    Some(have) => have == want,
                    None => default,
                }
            });
            item.category = self.id.to_string();
            item.installed = true;
            item.metadata.insert("core".to_string(), Value::Bool(true));
        }
        items.sort_by(|a, b| a.name.cmp(&b.name));
        (items, SourceState::default(), None)
    }

    fn install(&self, _ctx: &Context, id: &str) -> Result<(), String> {
        let style = self
            .styles()
            .into_iter()
            .find(|item| item.id == id)
            .ok_or_else(|| format!("there is no {id:?} in {}", self.name))?;
        let mut config = read_config()?;
        let group = config
            .entry(self.group)
            .or_insert_with(|| Value::Object(Map::new()))
            .as_object_mut()
            .ok_or_else(|| format!("{:?} in the desktop's settings is not a group", self.group))?;
        for (key, value) in settings_of(&style, self.group) {
            group.insert(key, value);
        }
        write_config(&config)?;
        emit_stage("APPLYING", 100);
        Ok(())
    }

    fn remove(&self, _ctx: &Context, _id: &str) -> Result<(), String> {
        Err("this style is part of the desktop and cannot be removed".to_string())
    }
}

/// The settings an entry names, as {"bar": {"cornerStyle": 1}} in its metadata.
fn settings_of(item: &Item, group: &str) -> Map<String, Value> {
    item.metadata
        .get("settings")
        .and_then(|settings| settings.get(group))
        .and_then(Value::as_object)
        .cloned()
        .unwrap_or_default()
}

fn config_path() -> PathBuf {
    config_home()
        .join("toren")
        .join("desktop")
        .join("config.json")
}

/// The desktop's own settings file. One that cannot be read is an error, never
/// an empty start: writing that back would lose every other setting.
fn read_config() -> Result<Map<String, Value>, String> {
    let path = config_path();
    let data = fs::read(&path).map_err(|err| format!("{}: {err}", path.display()))?;
    serde_json::from_slice(&data).map_err(|err| format!("{}: {err}", path.display()))
}

/// The desktop follows the file as it changes, so it must never see half of it.
fn write_config(config: &Map<String, Value>) -> Result<(), String> {
    let path = config_path();
    let path = fs::canonicalize(&path).unwrap_or(path);
    let next = path.with_extension("json.store");
    let mut text = serde_json::to_string_pretty(config).map_err(|err| err.to_string())?;
    text.push('\n');
    fs::write(&next, text)
        .and_then(|()| fs::set_permissions(&next, fs::metadata(&path)?.permissions()))
        .and_then(|()| fs::rename(&next, &path))
        .map_err(|err| {
            let _ = fs::remove_file(&next);
            format!("{}: {err}", path.display())
        })
}
