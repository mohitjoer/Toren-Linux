package main

import (
	"bytes"
	"reflect"
	"testing"

	"toren/desktop/internal/runner"
	"toren/desktop/internal/runner/runnertest"
)

// pkgArgv is the table the verbs stand on, so the tests are the table: every
// backend-verb pair this file claims, and the pieces that ride with them —
// the sudo prefix, the -R repository, the package list.

// withNoSudo takes the sudo decision out of the machine's hands: the test
// runs as the same user the operator does, and the argv tables are about the
// commands, not about who runs them.
func withNoSudo(t *testing.T) {
	t.Helper()
	original := pkgSudoPick
	pkgSudoPick = func() []string { return nil }
	t.Cleanup(func() { pkgSudoPick = original })
}

func TestPkgArgvXbps(t *testing.T) {
	withNoSudo(t)
	cases := []struct {
		name     string
		verb     string
		packages []string
		repo     string
		want     []string
	}{
		{"install", "install", []string{"cpu"}, "", []string{"xbps-install", "-S", "-y", "cpu"}},
		{"sync", "update", nil, "", []string{"xbps-install", "-S"}},
		{"upgrade everything", "upgrade", nil, "", []string{"xbps-install", "-Su"}},
		{"remove", "remove", []string{"pkg2"}, "", []string{"xbps-remove", "-y", "pkg2"}},
		{"search", "search", []string{"ghostty"}, "", []string{"xbps-query", "-Rs", "ghostty"}},
		{"hold", "hold", []string{"hyprland"}, "", []string{"xbps-pkgdb", "-m", "hold", "hyprland"}},
		{"unhold", "unhold", []string{"hyprland"}, "", []string{"xbps-pkgdb", "-m", "unhold", "hyprland"}},
		{"the repository rides first", "install", []string{"cpu"},
			"https://torenos.dev/xbps/unstable",
			[]string{"xbps-install", "-R", "https://torenos.dev/xbps/unstable", "-S", "-y", "cpu"}},
	}
	for _, c := range cases {
		got, ok := pkgArgv("xbps", c.verb, c.packages, c.repo)
		if !ok {
			t.Errorf("%s: not composed", c.name)
			continue
		}
		if !reflect.DeepEqual(got, c.want) {
			t.Errorf("%s = %s, want %s", c.name, got, c.want)
		}
	}
}

func TestPkgSearchNeedsNoSudo(t *testing.T) {
	original := pkgSudoPick
	pkgSudoPick = func() []string { return []string{"sudo"} }
	defer func() { pkgSudoPick = original }()

	want := []string{"xbps-query", "-Rs", "ghostty"}
	got, ok := pkgArgv("xbps", "search", []string{"ghostty"}, "")
	if !ok || !reflect.DeepEqual(got, want) {
		t.Errorf("search argv = %v, want %v unchanged by the sudo pick", got, want)
	}
}

func TestPkgArgvNeedsPackages(t *testing.T) {
	if _, ok := pkgArgv("xbps", "install", nil, ""); ok {
		t.Error("install without packages composed — the manager would run without a package")
	}
	if _, ok := pkgArgv("xbps", "ghost", nil, ""); ok {
		t.Error("a verb that is not in the table composed")
	}
	if _, ok := pkgArgv("unknown", "install", []string{"cpu"}, ""); ok {
		t.Error("an unknown backend composed")
	}
	// update takes exactly none, and that is also what it gets.
	if _, ok := pkgArgv("xbps", "update", nil, ""); !ok {
		t.Error("update with no packages is the normal form")
	}
}

func TestPkgArgvMise(t *testing.T) {
	withNoSudo(t)
	cases := []struct {
		verb string
		args []string
		want []string
	}{
		{"install", []string{"node"}, []string{"mise", "use", "-g", "node"}},
		{"update", nil, []string{"mise", "upgrade"}},
		{"upgrade", nil, []string{"mise", "upgrade"}},
		{"remove", []string{"node"}, []string{"mise", "uninstall", "node"}},
		{"search", []string{"node"}, []string{"mise", "search", "node"}},
	}
	for _, c := range cases {
		got, ok := pkgArgv("mise", c.verb, c.args, "")
		if !ok || !reflect.DeepEqual(got, c.want) {
			t.Errorf("mise %s = %v, %v; want %v", c.verb, got, ok, c.want)
		}
	}
}

func TestPkgCatalogResolvesAliasesAndFallsBack(t *testing.T) {
	backend, got, ok := resolvePkgCatalog("xbps", []string{"spotify"})
	if !ok || backend != "flatpak" || !reflect.DeepEqual(got, []string{"com.spotify.Client"}) {
		t.Fatalf("spotify = %q %v %v", backend, got, ok)
	}
	backend, got, ok = resolvePkgCatalog("xbps", []string{"unlisted"})
	if !ok || backend != "xbps" || !reflect.DeepEqual(got, []string{"unlisted"}) {
		t.Fatalf("fallback = %q %v %v", backend, got, ok)
	}
	if _, _, ok = resolvePkgCatalog("xbps", []string{"spotify", "node"}); ok {
		t.Error("mixed catalog backends resolved")
	}
}

func TestPkgCatalogListsEveryCuratedAlias(t *testing.T) {
	var out bytes.Buffer
	if code := pkgCatalogList(&out); code != exitOK {
		t.Fatalf("catalog exit %d", code)
	}
	for alias := range pkgCatalog {
		if !bytes.Contains(out.Bytes(), []byte(alias+"\t")) {
			t.Errorf("catalog lacks %q", alias)
		}
	}
}

// pkgMain runs through a delivered backend, because the machine's own answer
// is one of two possible systems and a test must not depend on which the
// test machine carries.
func TestPkgMainRoutesToFlatpak(t *testing.T) {
	var out, errOut bytes.Buffer
	fake := runnertest.New()
	fake.On("flatpak install -y org.mozilla.firefox", runnertest.Answer{Stdout: "installed\n"})

	code := pkgMain([]string{"install", "org.mozilla.firefox"}, &out, &errOut, fake.Run, "xbps")
	if code != exitOK {
		t.Errorf("exit %d, want %d; stderr %q", code, exitOK, errOut.String())
	}
	if !fake.Ran("flatpak install -y org.mozilla.firefox") {
		t.Errorf("ran %v, want the flatpak route", fake.Calls())
	}
}

func TestPkgMainRoutesCatalogAliasToFlatpak(t *testing.T) {
	var out, errOut bytes.Buffer
	fake := runnertest.New()
	fake.On("flatpak install -y com.spotify.Client", runnertest.Answer{Stdout: "installed\n"})

	code := pkgMain([]string{"install", "spotify"}, &out, &errOut, fake.Run, "xbps")
	if code != exitOK || !fake.Ran("flatpak install -y com.spotify.Client") {
		t.Errorf("exit %d, stderr %q, calls %v", code, errOut.String(), fake.Calls())
	}
}

func TestPkgMainRoutesCatalogAliasToMise(t *testing.T) {
	var out, errOut bytes.Buffer
	fake := runnertest.New()
	fake.On("mise use -g node", runnertest.Answer{Stdout: "installed\n"})

	code := pkgMain([]string{"install", "node"}, &out, &errOut, fake.Run, "xbps")
	if code != exitOK || !fake.Ran("mise use -g node") {
		t.Errorf("exit %d, stderr %q, calls %v", code, errOut.String(), fake.Calls())
	}
}

func TestPkgMainExplicitBackendSkipsCatalog(t *testing.T) {
	var out, errOut bytes.Buffer
	fake := runnertest.New()
	fake.On("flatpak install -y spotify", runnertest.Answer{Stdout: "installed\n"})

	code := pkgMain([]string{"-flatpak", "install", "spotify"}, &out, &errOut, fake.Run, "xbps")
	if code != exitOK || !fake.Ran("flatpak install -y spotify") {
		t.Errorf("exit %d, stderr %q, calls %v", code, errOut.String(), fake.Calls())
	}
}

func TestPkgMainRunsTheDeliveredBackend(t *testing.T) {
	var out, errOut bytes.Buffer
	fake := runnertest.New()
	fake.On("xbps-remove -y cpu", runnertest.Answer{Stdout: "removed\n"})

	original := pkgSudoPick
	pkgSudoPick = func() []string { return nil }
	defer func() { pkgSudoPick = original }()

	code := pkgMain([]string{"remove", "cpu"}, &out, &errOut, fake.Run, "xbps")
	if code != exitOK {
		t.Errorf("exit %d, want %d; stderr %q", code, exitOK, errOut.String())
	}
	if !bytes.Contains(out.Bytes(), []byte("removed")) {
		t.Errorf("stdout %q lacks the manager's own answer", out.String())
	}
}

func TestPkgMainPassesTheExitCodeThrough(t *testing.T) {
	var out, errOut bytes.Buffer
	fake := runnertest.New()
	fake.Fail("xbps-install -S -y cpu", &runner.ExitError{
		Name: "xbps-install", Args: []string{"-S", "-y", "cpu"}, Code: 1, Stderr: "mospheric"},
	)

	original := pkgSudoPick
	pkgSudoPick = func() []string { return nil }
	defer func() { pkgSudoPick = original }()
	// Ubuntu carries apt; deliver xbps directly means the fake answers anyway.
	code := pkgMain([]string{"install", "cpu"}, &out, &errOut, fake.Run, "xbps")
	if code != exitFail {
		t.Errorf("exit %d, want %d", code, exitFail)
	}
	if !bytes.Contains(errOut.Bytes(), []byte("xbps-install -S -y cpu")) {
		t.Errorf("stderr %q lacks the command that failed", errOut.String())
	}
}

func TestPkgMainUsage(t *testing.T) {
	var out, errOut bytes.Buffer
	if code := pkgMain([]string{}, &out, &errOut, runnertest.New().Run, "xbps"); code != exitUsage {
		t.Errorf("exit %d, want %d", code, exitUsage)
	}
}
