# The AI assistant

**Super + Z** opens **Toren Assistant**, a small chat panel. It uses the AI tools
on this computer with your own account in them: OpenCode (installed with Toren),
and Claude Code, Antigravity, Grok, Codex, Gemini CLI, Copilot or Ollama if you
install them, plus **Add an AI** for other APIs or local servers (such as LM
Studio or llama.cpp). Pick the AI at the bottom of the panel. It knows how Toren
works and can read the state of the hardware (heat, fans, processor, memory,
graphics, free space, battery and the busiest programs; `toren-assistant
hardware`), but commands, files and connected services are off. If it says
**Connect an AI first**, open OpenCode, type `/connect` and sign in to a
provider; OpenRouter has free models. What you type is sent to the company of
the AI you picked.

## In a terminal

Toren installs **OpenCode**, a coding and system assistant that runs in the
terminal, and gives it Toren's own knowledge: how this desktop works, how to
update, install, theme and fix it. Open **OpenCode** from the launcher
(**Super + Space**) or run `opencode` in a terminal and ask, for example,
"make the dock always visible" or "why is my Wi-Fi slow".

It needs an AI provider account (OpenCode asks on first start). It asks before
it runs commands; read them before you agree, especially anything with sudo.

OpenCode is the default. To use another tool, such as Claude Code or
Antigravity, install it, then open **Settings** (**Super + comma**), **AI**,
**AI tools**, and pick it under **Default assistant**. Crash reports and questions
then open in that tool, with its own account and permission settings. In a
terminal, `toren-agent agent` lists the choices and `toren-agent agent use
claude` changes it. If the chosen tool is uninstalled, OpenCode is used again.

`toren-agent status` shows which assistants on this machine have Toren's
knowledge; the installed ones are set up at every login, and
`~/.local/state/toren/ai-tools.log` says how that went. The same switches are
in **Settings** (**Super + comma**), under **AI**, **AI tools**: connect Toren's
skills to each coding tool, see where your API keys come from (`toren-agent
keys` names the file and line, never the value), and write the map of this
machine that agents read (`toren map`).

`toren-agent diagnose` triages a first boot or a crash: it collects the
`toren doctor` report and the recent logs, then hands the brief to the default assistant in
a terminal to explain the root cause and suggest a fix. `toren-agent vault`
writes the resident agent knowledge vault under `~/.local/share/toren/agent/`
and its engine config at `~/.config/toren/agent/config.json`.

## Letting it control the desktop

Turn on **Settings**, **AI**, **AI control**, and an assistant can do simple
things when you ask: open an app, switch to, move, float or close a window,
change workspace, volume, brightness, theme or layout. It is off until you turn
it on. A notification shows each thing it does, the page lists the last ones,
and closing a window always asks you first. Turn the switch off to stop it.

This keeps an assistant from doing the wrong thing by mistake. It does not limit
what else an assistant may run: that is decided by its own permission settings.
