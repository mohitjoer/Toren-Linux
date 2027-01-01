# Toren Agent

Toren Agent (`toren-agent`) connects local coding assistants and resident agents directly to the
Toren Linux desktop and system state. It lives in `desktop/cmd/toren-agent` (a Rust crate) and provides both the
CLI wiring harness for local coding agents and the knowledge skill suite.

---

## The CLI Wiring Harness

The `toren-agent` binary automatically detects, wires, and inspects agent harnesses installed on
the machine.

### Commands

```sh
# Report detection in PATH and skill wiring status for all supported agents
toren-agent status [--json]

# Symlink the Toren skill suite into all or a specific agent
toren-agent wire [agent]

# Wire every supported agent that is installed (toren-session runs this at login)
toren-agent wire --installed

# Remove the Toren skill symlink from all or a specific agent
toren-agent unwire [agent]

# List the tools Toren's assistant can be, and choose one (default: opencode)
toren-agent agent [--json]
toren-agent agent use NAME

# Write the resident agent knowledge vault and engine config (missing files only)
toren-agent vault

# Where AI API keys are set (file and line, never the value)
toren-agent keys [--json]

# First-boot / crash triage: doctor report + recent logs, handed to the default agent
toren-agent diagnose [--app NAME] [--summary TEXT] [--file PATH]

# Hand an app crash dump to the default agent
toren-agent diagnose-crash [--app NAME] [--summary TEXT] [--file PATH]
```

`toren-agent` is installed with the system (`/usr/bin/toren-agent`), and every login wires the
skills into the assistants that are on PATH, so OpenCode (shipped in the ISO) knows Toren out of
the box. Assistants that are not installed get no folders.

`toren-session` also starts `toren-prowl wire --installed` in the background, which registers prowl's MCP search
(`prowl_search`, `prowl_read`, `prowl_files`) in those same installed tools. It is idempotent,
leaves tools that are not installed alone, and never starts a server: a tool starts
`toren-prowl mcp` when it needs it and stops it with itself.

What both said at the last login is in `~/.local/state/toren/ai-tools.log`, which
`toren-agent diagnose` includes.

`toren-agent vault` writes the resident agent knowledge vault under `~/.local/share/toren/agent/`
and the engine config at `~/.config/toren/agent/config.json`.
`toren-agent diagnose` collects the machine evidence a first boot or a crash leaves behind (the
`toren doctor` report and the recent logs) and hands the triage brief to the default agent.

### Asking a question (`ask`)

`toren-agent ask QUESTION` opens the default assistant in a terminal with the question
(`toren-app terminal -- opencode`, unless another is chosen) and prints `@answer {json}`, or
`@error` and the reason. When a prompt is given, it is passed through a private temp file via
`toren-agent _run-prompt <file> <cmd>` (falling back to passing it as an argument if creating the
file or finding the executable fails); for `opencode` the prompt is passed only when
`opencode --help` lists `--prompt`. `ask --recent` prints `[]` and `ask --cancel` exits 0.

### The default assistant

`ask`, `diagnose` and `diagnose-crash` open one tool: `engine.command` in
`~/.config/toren/agent/config.json`, `opencode` unless changed in Settings (AI, AI tools) or
with `toren-agent agent use NAME`. `src/assistant.rs` holds how each known tool takes its
opening prompt; any other installed command can be chosen by name and gets it as an argument.
A chosen tool that is no longer installed falls back to OpenCode. Tools are looked up on PATH
and then in the folders their own installers use, such as `~/.local/bin`. A `cursor-agent` that
links into `~/.grok` is Grok's, and is not counted as Cursor CLI.

### AI control

`toren-agent desktop` (`src/desktop.rs`) is the set of desktop actions an assistant may take:
open an installed app by id, act on a window by address, change workspace, volume, brightness,
look or layout. Everything but `status`, `log`, `enable` and `disable` exits 3 unless
`desktop.enabled` is true in `~/.config/toren/agent/config.json` (including the read-only
`state`, `apps` and `themes` actions), which Settings (AI, AI
control) writes. Each action checks its target against the live desktop, is refused while the
screen is locked, shows a notification, and is logged to
`~/.local/state/toren/agent-actions.jsonl` (the last 200, without window titles). `close` asks
the user in a notification; no answer within a minute is a no. `enable` refuses when a known
coding tool started it.

It guards against mistakes and is not a sandbox: a tool with a shell can run the same commands,
or edit the setting, itself. The limit on that is the tool's own permission prompts.

### Supported Agents

| Agent           | Configured Skill Target Path      |
| --------------- | --------------------------------- |
| **OpenCode**    | `~/.config/opencode/skills/toren` |
| **Pi**          | `~/.pi/agent/skills/toren`        |
| **Claude Code** | `~/.claude/skills/toren`          |
| **Gemini CLI**  | `~/.gemini/skills/toren`          |
| **Antigravity** | `~/.gemini/config/skills/toren`   |

When wired, the agent gains direct access to the Toren skill suite (`shell/agent/skills/toren`),
the creation guide (`shell/agent/skills/toren-create`), prowl's code-intelligence skill
(`shell/agent/skills/toren-prowl`), runit system shims (`shell/agent/skills/systemd-bridge`)
and Anthropic's `skill-creator` (`shell/agent/skills/skill-creator`, Apache-2.0, shipped
unchanged; see `NOTICE.md`) for writing and improving skills.

A folder that an earlier install copied in place of a link is moved to
`~/.local/state/toren/skill-backups/` and replaced by the link; a folder holding any file of
the user's own is left alone and reported. New homes get links, not copies.
`src/shipped-skill-files.txt` lists every file a skill has ever shipped, which is how an old copy
is told from the user's folder. Add a new skill file to it (a test asks for it) and never take
one out.

`wire --installed` also refreshes the Toren skills already in `~/.agents/skills`, a folder several
tools share: old copies and broken links become links. It does not create the folder or add
skills to it, `unwire` leaves it alone, and it is not listed as a tool.

---

## The Skill Suite

The skills located in `shell/agent/skills/` (looked up at `/usr/share/toren/shell/agent/skills/`,
falling back to `/usr/share/toren/skills/`) expose deep OS integration to coding agents:

- **`toren`**: the system skill. `SKILL.md` sets the rules (never edit shipped files, user files
  and commands instead) and routes to:
  - `desktop.md`: the default desktop: its settings file, Hyprland files, keybind functions,
    and the overlay rule for changing desktop code.
  - `settings.md`: which page of Settings (`Super+,`) has a setting.
  - `shortcuts.md`: the default keyboard shortcuts and adding one.
  - `phone.md`: connecting an Android phone or iPhone with Toren Connect.
  - `commands.md`: table of `toren` commands.
  - `update.md`: `toren update`, the CI gate, `--check`/`--wait`/`--force`, rollback.
  - `store.md`: installing apps, themes and plugins with `toren-store`.
  - `diagnostics.md`: `toren doctor --json`, logs, runit services, a desktop that will not load.
  - `control.md`: `toren-agent desktop`, the desktop actions the user can allow.
  - `prowl.md`: `toren-prowl` and the masked project search the session wires into coding tools.
  - `create-skills.md`: creating apps, plugins, looks and skills (points to `toren-create` and `skill-creator`).
  - `plugins.md`: shell plugins; the desktop has a plugin host.
- **`toren-create`**: making something new on the machine: a desktop app, a shell plugin, a look
  (theme, colours, wallpaper), a Settings page (`toren page new <id>`) or an agent skill (through `skill-creator`).
- **`skill-creator`**: Anthropic's skill for drafting, testing and improving skills; its
  `TOREN.md` says where a skill goes on Toren.
- **`toren-prowl`**: The `toren-prowl` command and its MCP tools (`prowl_search`,
  `prowl_read`, `prowl_files`), with the rules for using a masked search.
- **`systemd-bridge`**: Bridges traditional `systemctl` and `journalctl` invocations to native
  Void Linux `runit` (`sv`) and `svlogd` logging structures.

`tests/contract/skills.py` fails when a skill names a shortcut, settings page or linked file that
does not exist, or leaves out a settings page.

---

## The Resident Agent

The resident agent is planned; what ships today is the groundwork and the triage:

- **Knowledge vault**: `toren-agent vault` writes markdown documents (front matter with
  `okf: v0.1`, then sections) under `~/.local/share/toren/agent/` (`index.md`, `system.md`,
  `desktop.md`, `packages.md`, `habits.md`). It only writes the documents that are missing, so
  what is added to them (`habits.md` above all) survives running it again. Nothing reads the vault
  yet.
- **Engine config**: the same command writes `~/.config/toren/agent/config.json`
  (`engine.command`, default `opencode`) when there is none, and keeps one the user changed.
  It names the default assistant. Nothing connects to an engine over ACP yet.
- **Crash and first-boot triage**: `toren-agent diagnose [--app NAME] [--summary TEXT] [--file PATH]`
  collects the `toren doctor` report and the recent logs, and hands the brief to the default assistant.
  `toren-agent diagnose-crash` does the same for one app crash dump; the desktop offers it on a
  notification that reports a crash. Everything quoted into the brief (notification text, dumps,
  logs) is fenced as data the assistant must not take instructions from, and the brief tells it to
  ask before running commands. Whether it must is the chosen tool's own permission setting.
- **Key locations**: `toren-agent keys [--json]` reports which AI API key variables are set, and
  the file and line, and never the value.

Terminal command safety tiers remain planned.
