//! Which coding tool Toren hands crashes and questions to: OpenCode, until the
//! user picks another installed one in Settings or with `toren-agent agent use`.
//! The choice is `engine.command` in `~/.config/toren/agent/config.json`.

use crate::handoff::look_path;
use serde_json::{json, Value};
use std::fs;
use std::io::Write;
use std::path::{Path, PathBuf};

pub const DEFAULT: &str = "opencode";

/// How a tool takes the question its interactive session opens with.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
enum Prompt {
    Flag(&'static str),
    Argument,
}

struct Known {
    command: &'static str,
    name: &'static str,
    prompt: Prompt,
}

const KNOWN: [Known; 10] = [
    Known { command: "opencode", name: "OpenCode", prompt: Prompt::Flag("--prompt") },
    Known { command: "claude", name: "Claude Code", prompt: Prompt::Argument },
    Known { command: "codex", name: "Codex", prompt: Prompt::Argument },
    Known { command: "agy", name: "Antigravity", prompt: Prompt::Flag("-i") },
    Known { command: "gemini", name: "Gemini CLI", prompt: Prompt::Flag("-i") },
    Known { command: "copilot", name: "GitHub Copilot CLI", prompt: Prompt::Flag("-i") },
    Known { command: "cursor-agent", name: "Cursor CLI", prompt: Prompt::Argument },
    Known { command: "grok", name: "Grok", prompt: Prompt::Argument },
    Known { command: "qwen", name: "Qwen Code", prompt: Prompt::Flag("-i") },
    Known { command: "pi", name: "Pi", prompt: Prompt::Argument },
];

#[derive(Clone, Debug)]
pub struct Assistant {
    pub command: String,
    pub name: String,
    pub path: PathBuf,
    prompt: Prompt,
}

impl Assistant {
    /// The arguments after the program that open a session with `prompt`.
    pub fn args(&self, prompt: &str) -> Vec<String> {
        if prompt.is_empty() { return Vec::new(); }
        match self.prompt {
            Prompt::Flag(flag) => vec![flag.to_string(), prompt.to_string()],
            // A question must never be read as an option.
            Prompt::Argument if prompt.starts_with('-') => vec![format!(" {prompt}")],
            Prompt::Argument => vec![prompt.to_string()],
        }
    }
}

/// The installed tool `command` names. One Toren does not know is taken to
/// accept its first question as an argument, as most do.
pub fn installed(command: &str) -> Option<Assistant> {
    let path = tool_path(command)?;
    let known = KNOWN.iter().find(|known| known.command == command);
    Some(Assistant {
        command: command.to_string(),
        name: known.map_or(command, |known| known.name).to_string(),
        path,
        prompt: known.map_or(Prompt::Argument, |known| known.prompt),
    })
}

fn tool_path(command: &str) -> Option<PathBuf> {
    // Grok installs itself under Cursor CLI's name too.
    look_path(command).filter(|path| command != "cursor-agent" || !fs::canonicalize(path).is_ok_and(|real| is_groks(&real)))
}

/// Whether a program is Grok's, which runs under several names, such as `agent`.
fn is_groks(program: &Path) -> bool {
    program.components().any(|part| part.as_os_str() == ".grok")
}

fn display_name(command: &str) -> &str {
    KNOWN.iter().find(|known| known.command == command).map_or(command, |known| known.name)
}

pub fn chosen(home: &str) -> String {
    read_config(home)["engine"]["command"].as_str().map(|command| command.trim().to_string())
        .filter(|command| !command.is_empty())
        .unwrap_or_else(|| DEFAULT.to_string())
}

/// The tool to open: the chosen one, or OpenCode when that was uninstalled.
pub fn resolve(home: &str) -> Result<Assistant, String> {
    let chosen = chosen(home);
    if let Some(assistant) = installed(&chosen) { return Ok(assistant); }
    if chosen == DEFAULT { return Err("OpenCode is not installed".to_string()); }
    installed(DEFAULT).ok_or_else(|| format!("neither {} nor OpenCode is installed", display_name(&chosen)))
}

pub fn choose(home: &str, command: &str) -> Result<Assistant, String> {
    let valid = !command.is_empty() && !command.starts_with(['-', '.'])
        && command.chars().all(|c| c.is_ascii_alphanumeric() || "-_.".contains(c));
    if !valid { return Err(format!("{command:?} is not a command name")); }
    let assistant = installed(command).ok_or_else(|| format!("{} is not installed", display_name(command)))?;
    update_config(home, |config| {
        if !config["engine"].is_object() { config["engine"] = json!({}); }
        config["engine"]["command"] = json!(command);
    })?;
    Ok(assistant)
}

pub fn read_config(home: &str) -> Value {
    fs::read(crate::vault::acp_config_path(home)).ok().and_then(|body| serde_json::from_slice(&body).ok()).unwrap_or(Value::Null)
}

/// Change the agent config, keeping everything else in it. A file that is not
/// a JSON object is reported, not replaced.
pub fn update_config(home: &str, change: impl FnOnce(&mut Value)) -> Result<(), String> {
    let path = crate::vault::acp_config_path(home);
    let mut config = match fs::read(&path) {
        Ok(body) => serde_json::from_slice(&body).map_err(|err| format!("{} is not valid JSON: {err}", path.display()))?,
        Err(err) if err.kind() == std::io::ErrorKind::NotFound => json!({}),
        Err(err) => return Err(format!("{}: {err}", path.display())),
    };
    if !config.is_object() { return Err(format!("{} is not a JSON object", path.display())); }
    change(&mut config);
    save(&path, &config).map_err(|err| format!("{}: {err}", path.display()))
}

/// Whether a coding tool started this process, directly or through a shell.
pub fn is_running_us() -> bool {
    let mut pid = std::process::id();
    for _ in 0..64 {
        let Ok(stat) = fs::read_to_string(format!("/proc/{pid}/stat")) else { return false };
        // "pid (name) state ppid ...", and the name may hold spaces and brackets.
        let Some((_, rest)) = stat.rsplit_once(") ") else { return false };
        let Some(parent) = rest.split(' ').nth(1).and_then(|ppid| ppid.parse().ok()) else { return false };
        if parent <= 1 { return false; }
        pid = parent;
        let line = fs::read(format!("/proc/{pid}/cmdline")).unwrap_or_default();
        let program = fs::read_link(format!("/proc/{pid}/exe")).unwrap_or_default();
        if is_coding_tool(&program, &line) { return true; }
    }
    false
}

pub fn is_coding_tool(program: &Path, cmdline: &[u8]) -> bool {
    // The program, or the script an interpreter such as node runs.
    is_groks(program) || cmdline.split(|b| *b == 0).take(2).any(|word| {
        let word = String::from_utf8_lossy(word);
        let name = word.rsplit('/').next().unwrap_or("");
        KNOWN.iter().any(|known| known.command == name)
    })
}

fn save(path: &Path, config: &Value) -> std::io::Result<()> {
    fs::create_dir_all(path.parent().unwrap_or(Path::new(".")))?;
    let new = path.with_extension(format!("json.{}", std::process::id()));
    fs::write(&new, serde_json::to_string_pretty(config)? + "\n")?;
    fs::rename(&new, path).inspect_err(|_| { let _ = fs::remove_file(&new); })
}

/// Every tool that can be chosen, and the chosen one even if it is gone.
fn list(home: &str) -> Vec<Value> {
    let chosen = chosen(home);
    let mut commands: Vec<&str> = KNOWN.iter().map(|known| known.command).collect();
    if !commands.contains(&chosen.as_str()) { commands.push(&chosen); }
    commands.into_iter().map(|command| json!({
        "id": command,
        "name": display_name(command),
        "installed": tool_path(command).is_some(),
        "current": command == chosen,
    })).collect()
}

/// `toren-agent agent [--json]` and `toren-agent agent use COMMAND`.
pub fn agent_main(args: &[String], out: &mut dyn Write) -> i32 {
    let home = crate::wire::get_home();
    let words: Vec<&str> = args.iter().map(String::as_str).collect();
    match words.as_slice() {
        ["--json"] => { let _ = writeln!(out, "{}", Value::from(list(&home))); 0 }
        [] => {
            for tool in list(&home) {
                let mark = if tool["current"] == true { "*" } else { " " };
                let missing = if tool["installed"] == true { "" } else { "  (not installed)" };
                let _ = writeln!(out, "{mark} {:13} {}{missing}", tool["id"].as_str().unwrap_or(""), tool["name"].as_str().unwrap_or(""));
            }
            0
        }
        ["use", command] => match choose(&home, command) {
            Ok(assistant) => { let _ = writeln!(out, "Toren's assistant is now {}", assistant.name); 0 }
            Err(err) => { eprintln!("toren-agent agent: {err}"); 1 }
        },
        _ => { eprintln!("usage: toren-agent agent [--json] | agent use COMMAND"); 2 }
    }
}
