package main

import (
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
)

// First-boot and crash triage: the same brief the crash hand-off builds, plus
// the machine-wide evidence a first boot or a crash leaves behind — the doctor
// report and the recent logs.

// triageLogFiles are the recent log files a triage reads, under
// ~/.local/state/toren/.
var triageLogFiles = []string{
	"session.log",
	"quickshell.log",
	"session-safe.log",
	"torend.log",
}

// handoffArgs is what the triage commands take from the command line: the
// crash context, if any, and the free-form details that came with it.
type handoffArgs struct {
	App      string
	Summary  string
	DumpFile string
	Rest     []string
}

// parseHandoffArgs reads the triage flags: --app, --summary, --file, and the
// remaining words as free-form crash details.
func parseHandoffArgs(args []string) handoffArgs {
	var a handoffArgs
	for i := 0; i < len(args); i++ {
		switch args[i] {
		case "--app":
			if i+1 < len(args) {
				i++
				a.App = args[i]
			}
		case "--summary":
			if i+1 < len(args) {
				i++
				a.Summary = args[i]
			}
		case "--file":
			if i+1 < len(args) {
				i++
				a.DumpFile = args[i]
			}
		default:
			a.Rest = append(a.Rest, args[i])
		}
	}
	return a
}

// doctorTriage runs "toren doctor --json" and returns its report as text, or a
// short line when the doctor could not run.
func doctorTriage() string {
	toren, err := exec.LookPath("toren")
	if err != nil {
		return "doctor unavailable: the toren binary is not installed"
	}
	out, err := exec.Command(toren, "doctor", "--json").Output()
	if err != nil {
		return fmt.Sprintf("doctor failed: %v", err)
	}
	return strings.TrimSpace(string(out))
}

// triageLogs reads the recent lines of the log files a triage reads, from home.
func triageLogs(home string, maxLines int) string {
	if home == "" {
		home = getHome()
	}
	stateDir := filepath.Join(home, ".local", "state", "toren")
	var sections []string
	found := false
	for _, name := range triageLogFiles {
		data, err := os.ReadFile(filepath.Join(stateDir, name))
		if err != nil {
			continue
		}
		lines := strings.Split(string(data), "\n")
		if len(lines) > maxLines {
			lines = lines[len(lines)-maxLines:]
		}
		var live []string
		for _, l := range lines {
			if strings.TrimSpace(l) == "" {
				continue
			}
			live = append(live, l)
		}
		if len(live) == 0 {
			continue
		}
		found = true
		sections = append(sections, "=== "+name+" ===\n"+strings.Join(live, "\n"))
	}
	if !found {
		return "no recent ASURA log files found in ~/.local/state/toren/"
	}
	return strings.Join(sections, "\n\n")
}

// Diagnose triages a first-boot or crash situation on this machine: it collects
// the doctor report and the recent logs, then hands the combined brief to the
// default agent to explain the root cause, suggest a fix and draft a bug report.
func Diagnose(args []string, out io.Writer) int {
	a := parseHandoffArgs(args)

	var b strings.Builder
	b.WriteString("Triage this on Toren Linux (first boot or crash). Explain the root cause, suggest a fix, and draft a concise bug report:\n")
	if a.App != "" {
		fmt.Fprintf(&b, "App: %s\n", a.App)
	}
	if a.Summary != "" {
		fmt.Fprintf(&b, "Summary: %s\n", a.Summary)
	}
	if len(a.Rest) > 0 {
		fmt.Fprintf(&b, "Details:\n%s\n", strings.Join(a.Rest, " "))
	}
	if a.DumpFile != "" {
		if raw, err := os.ReadFile(a.DumpFile); err == nil {
			const maxDump = 16 * 1024
			if len(raw) > maxDump {
				raw = raw[:maxDump]
			}
			fmt.Fprintf(&b, "Crash dump (%s):\n%s\n", a.DumpFile, string(raw))
		}
	}
	b.WriteString("\nMachine doctor report:\n")
	b.WriteString(doctorTriage())
	b.WriteString("\n\nRecent logs:\n")
	b.WriteString(triageLogs(getHome(), 25))
	b.WriteString("\n")

	text, err := openInAssistant(strings.TrimSpace(b.String()))
	if err != nil {
		fmt.Fprintf(out, "toren-agent diagnose: %v\n", err)
		return 1
	}
	fmt.Fprintln(out, text)
	return 0
}
