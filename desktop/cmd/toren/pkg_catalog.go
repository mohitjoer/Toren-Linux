package main

import (
	"fmt"
	"io"
	"sort"
)

type pkgRecipe struct {
	Backend string
	Target  string
}

var pkgCatalog = map[string]pkgRecipe{
	"obsidian":    {Backend: "flatpak", Target: "md.obsidian.Obsidian"},
	"spotify":     {Backend: "flatpak", Target: "com.spotify.Client"},
	"discord":     {Backend: "flatpak", Target: "com.discordapp.Discord"},
	"cursor":      {Backend: "flatpak", Target: "com.cursor.Cursor"},
	"zed":         {Backend: "flatpak", Target: "dev.zed.Zed"},
	"bitwarden":   {Backend: "flatpak", Target: "com.bitwarden.desktop"},
	"steam":       {Backend: "flatpak", Target: "com.valvesoftware.Steam"},
	"vscode":      {Backend: "flatpak", Target: "com.visualstudio.code"},
	"libreoffice": {Backend: "flatpak", Target: "org.libreoffice.LibreOffice"},
	"kdenlive":    {Backend: "flatpak", Target: "org.kde.kdenlive"},
	"obs":         {Backend: "flatpak", Target: "com.obsproject.Studio"},
	"lazygit":     {Backend: "mise", Target: "lazygit"},
	"lazydocker":  {Backend: "mise", Target: "lazydocker"},
	"uv":          {Backend: "mise", Target: "uv"},
	"bun":         {Backend: "mise", Target: "bun"},
	"node":        {Backend: "mise", Target: "node"},
	"python":      {Backend: "mise", Target: "python"},
	"rust":        {Backend: "mise", Target: "rust"},
	"go":          {Backend: "mise", Target: "go"},
	"toren-prowl": {Backend: "xbps", Target: "toren-prowl"},
	"tode-voice":  {Backend: "xbps", Target: "tode-voice"},
}

func resolvePkgCatalog(backend string, packages []string) (string, []string, bool) {
	resolved := append([]string(nil), packages...)
	chosen := ""
	for i, name := range packages {
		recipe, ok := pkgCatalog[name]
		if !ok {
			continue
		}
		if chosen == "" {
			chosen = recipe.Backend
		} else if chosen != recipe.Backend {
			return "", nil, false
		}
		resolved[i] = recipe.Target
	}
	if chosen == "" {
		chosen = backend
	}
	return chosen, resolved, true
}

func pkgCatalogList(out io.Writer) int {
	aliases := make([]string, 0, len(pkgCatalog))
	for alias := range pkgCatalog {
		aliases = append(aliases, alias)
	}
	sort.Strings(aliases)
	for _, alias := range aliases {
		recipe := pkgCatalog[alias]
		fmt.Fprintf(out, "%s\t%s\t%s\n", alias, recipe.Backend, recipe.Target)
	}
	return exitOK
}
