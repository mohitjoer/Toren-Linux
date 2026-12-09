# The AI assistant

Toren installs **OpenCode**, a coding and system assistant that runs in the
terminal, and gives it Toren's own knowledge: how this desktop works, how to
update, install, theme and fix it. Open **OpenCode** from the launcher
(**Super + Space**) or run `opencode` in a terminal and ask, for example,
"make the dock always visible" or "why is my Wi-Fi slow".

It needs an AI provider account (OpenCode asks on first start). It asks before
it runs commands; read them before you agree, especially anything with sudo.

`toren-agent status` shows which assistants on this machine have Toren's
knowledge; the installed ones are set up at every login. The same switches are
in **Settings** (**Super + comma**), under **AI & agents**: connect Toren's
skills to each coding tool, see where your API keys come from (`toren-agent
keys` names the file and line, never the value), and write the map of this
machine that agents read (`toren map`).

`toren-agent diagnose` triages a first boot or a crash: it collects the
`toren doctor` report and the recent logs, then hands the brief to OpenCode in
a terminal to explain the root cause and suggest a fix. `toren-agent vault`
writes the resident agent knowledge vault under `~/.local/share/toren/agent/`
and its engine config at `~/.config/toren/agent/config.json`.
