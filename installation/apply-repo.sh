#!/bin/sh
# Apply a Toren Linux checkout to a running system: everything the ISO build
# installs from the repository, installed the same way, so a change merged into
# dev-unstable reaches an installed machine through `toren update`.
#
# Usage: installation/apply-repo.sh [--no-packages] [--no-build] REPO [ROOT]
#   REPO           an TOREN-OS checkout (toren update passes the one it pulled)
#   ROOT           the system to apply to (default /); a directory for tests
#   --no-packages  do not install packages new in system/packages-void.yaml
#   --no-build     do not rebuild the control binaries (the Rust workspace
#                  tools, toren-store, toren-prowl, toren-yazi, toren-viewer,
#                  toren-connect, toren-assistant, tpm)
#
# Runs as root. Mirrors the repository-to-system copies in
# installation/build-iso-void.sh; installation/apply-repo_test.sh fails if the
# build copies something from the repository that this script does not, so
# the two cannot drift apart. Live-ISO-only steps (autologin, the installer's
# desktop icons in skel, mklive) are not here.
set -eu

PACKAGES=1
BUILD=1
while [ $# -gt 0 ]; do
	case "$1" in
		--no-packages) PACKAGES=0; shift ;;
		--no-build) BUILD=0; shift ;;
		-*) echo "apply-repo: unknown option $1" >&2; exit 2 ;;
		*) break ;;
	esac
done
REPO=${1:?usage: apply-repo.sh [--no-packages] [--no-build] REPO [ROOT]}
ROOT=${2:-/}
REPO=$(CDPATH='' cd -- "$REPO" && pwd)
ROOT=${ROOT%/}

log() { printf 'apply-repo: %s\n' "$*"; }
# toren update shows these; the rest goes to its log
warn() { log "warning: $*"; }

# copy SRC DEST-DIR: a file or a directory's contents, created as needed.
put() {
	_src="$REPO/$1"
	_dst="$ROOT$2"
	[ -e "$_src" ] || return 0
	mkdir -p "$_dst"
	if [ -d "$_src" ]; then
		cp -rf "$_src"/. "$_dst"/
	else
		cp -f "$_src" "$_dst"/
	fi
}
# put_mirror SRC DEST-DIR: put, then delete the files under DEST-DIR that SRC
# no longer has, so a file removed from the repository (the desktop's old
# Settings app, say) does not stay on an updated system and keep running.
# Only regular files are removed (a symlink an older image
# added stays), then the directories left empty.
put_mirror() {
	put "$1" "$2"
	_src="$REPO/$1"
	_dst="$ROOT$2"
	[ -d "$_src" ] && [ -d "$_dst" ] || return 0
	(cd "$_dst" && find . -type f) | while IFS= read -r _f; do
		[ -e "$_src/$_f" ] || [ -L "$_src/$_f" ] || rm -f "$_dst/$_f"
	done
	find "$_dst" -mindepth 1 -depth -type d -empty -delete 2>/dev/null || true
}
# copy SRC to an exact DEST path.
put_as() {
	[ -e "$REPO/$1" ] || return 0
	mkdir -p "$(dirname "$ROOT$2")"
	cp -f "$REPO/$1" "$ROOT$2"
}
# install SRC as an executable at DEST path.
put_bin() {
	[ -f "$REPO/$1" ] || return 0
	mkdir -p "$(dirname "$ROOT$2")"
	install -m 0755 "$REPO/$1" "$ROOT$2"
}

# ── The desktop ─────────────────────────────────────────────────────────────
log "desktop shells, Hyprland, apps"
put_mirror shell /usr/share/toren/shell
put_mirror shell-desktop /usr/share/toren/shell-desktop
put session/hyprland /usr/share/toren/hyprland
put session/safe-mode /usr/share/toren/safe-mode
put apps /usr/share/toren/apps
put_as apps/mimeapps/toren-mimeapps.list /usr/share/applications/toren-mimeapps.list
put shell/agent/skills /usr/share/toren/skills
put docs/manual /usr/share/doc/toren/manual
# One-time fixes for installed machines; toren update runs the new ones
# (toren migrate). Marked done only on a fresh install, never here.
put migrations /usr/share/toren/migrations
for f in "$ROOT"/usr/share/toren/migrations/*/*.sh; do
	[ -f "$f" ] && chmod 0755 "$f"
done
put_mirror desktop/catalog /usr/share/toren/store/catalog
# `toren update` keeps a Brave the ISO installed current with it.
put packaging/xbps/build-brave.sh /usr/share/toren/packaging
# It also updates Toren's own apps when there is no new Toren.
put packaging/xbps/build-app.sh /usr/share/toren/packaging
put packaging/xbps/update-apps.sh /usr/share/toren/packaging
put system/runit/user-services /usr/share/toren/runit/services
put system/hardware/models /usr/share/toren/hardware/models
put system/hardware/components /usr/share/toren/hardware/components
# The files the models lay down (source: system/...)
put system/udev /usr/share/toren/hardware/system/udev
put system/modprobe.d /usr/share/toren/hardware/system/modprobe.d

# ── The session ─────────────────────────────────────────────────────────────
log "session files and scripts"
for f in toren-session toren-session-safe toren-activate; do
	put_as "session/$f" "/usr/share/toren/session/$f"
	put_bin "session/$f" "/usr/bin/$f"
done
put_as session/toren.desktop /usr/share/toren/session/toren.desktop
put_as session/toren.desktop /usr/share/wayland-sessions/toren.desktop
put_as session/toren-safe.desktop /usr/share/toren/session/toren-safe.desktop
put_as session/toren-safe.desktop /usr/share/wayland-sessions/toren-safe.desktop
put_as session/binds.json /usr/share/toren/session/binds.json
put_as session/runit/toren-user-services /usr/share/toren/session/toren-user-services
put_as session/toren-graphics-env /usr/share/toren/session/toren-graphics-env
put_bin session/runit/toren-user-services /usr/bin/toren-user-services
put_as session/toren-store /usr/share/toren/session/toren-store
put_as session/toren-portals.conf /usr/share/xdg-desktop-portal/toren-portals.conf
put_as session/toren-portals.conf /usr/share/toren/session/toren-portals.conf
put session/units /usr/share/toren/units
put session/units /usr/share/toren/session/units
put session/units /usr/lib/systemd/user
put session/grub /usr/share/toren/session/grub
if [ -d "$ROOT/etc/grub.d" ]; then
	put_bin session/grub/40_toren_snapshots /etc/grub.d/40_toren_snapshots
fi
put session/greeter /usr/share/toren/greeter
put session/greetd /usr/share/toren/session/greetd
# The portable still-wallpaper lock. Safe Mode's Super+L runs `toren-lock`,
# and the desktop's lock vendors the same Wallpaper.qml.
put session/toren-lock /usr/share/toren/session/toren-lock
put_bin session/toren-lock/run /usr/bin/toren-lock
chmod 0755 "$ROOT/usr/share/toren/session/toren-lock/run"
# The greeter's power buttons and splash handoff run as _greeter. sudo refuses
# a file anyone but root can write, so the mode is part of installing it.
put_as session/greetd/sudoers /etc/sudoers.d/zz-toren-greeter
if [ -f "$ROOT/etc/sudoers.d/zz-toren-greeter" ]; then
	chmod 0440 "$ROOT/etc/sudoers.d/zz-toren-greeter"
fi
# Where `toren greeter wallpaper` puts the picture _greeter reads before login.
# Only a live apply creates it; a package stage must not claim /var/lib/toren.
if [ -z "$ROOT" ]; then
	install -d -m 0755 /var/lib/toren/greeter
fi
for s in toren-hub toren-idle toren-installer-ui toren-pin toren-reload-cover toren-shot toren-wallpaper-ui toren-welcome toren-greeter; do
	put_bin "session/$s" "/usr/bin/$s"
	put_bin "session/$s" "/usr/share/toren/session/$s"
done
put_bin session/toren-restore-apps /usr/share/toren/session/toren-restore-apps
for f in "$REPO"/session/scripts/* "$REPO"/shell/scripts/*; do
	case "$f" in *.md | *_test.sh) continue ;; esac
	[ -f "$f" ] || continue
	b=$(basename "$f")
	put_bin "${f#"$REPO"/}" "/usr/bin/$b"
done
put session/applications /usr/share/applications
if [ "$ROOT" = "" ]; then
	# Tests that older versions installed with the scripts
	rm -f /usr/bin/crash_capture_test.sh /usr/bin/gpu_driver_test.sh /usr/bin/monitor_test.sh \
		/usr/bin/wifi_login_test.sh /usr/bin/workspace_test.sh
	rm -f /usr/bin/toren-vm /usr/share/toren/session/toren-vm \
		/usr/bin/toren-vmd /usr/bin/toren-vm-mon /usr/bin/toren-vm-ssh \
		/usr/share/applications/toren-vm.desktop \
		/usr/share/toren/shell/vm.qml \
		/usr/share/icons/hicolor/scalable/apps/toren-vm.svg
	rm -rf /usr/share/toren/shell/vm
	if [ ! -f /etc/toren-live ]; then
		rm -f /usr/share/applications/toren-installer.desktop
	fi
fi
put_as session/turnstile/turnstile.conf /etc/turnstile/turnstile.conf
# turnstile package owns /etc/turnstile/turnstiled.conf; only update it on a live system,
# never in XBPS package staging ($ROOT != "").
if [ -z "$ROOT" ] && [ -f /etc/turnstile/turnstiled.conf ]; then
	put_as session/turnstile/turnstile.conf /etc/turnstile/turnstiled.conf
fi

# ── Helpers and the installer ───────────────────────────────────────────────
log "helpers"
for hdir in audio display input perf pkg; do
	for f in "$REPO/system/helpers/$hdir"/*; do
		[ -f "$f" ] || continue
		case "$f" in *.sh) continue ;; esac
		put_bin "${f#"$REPO"/}" "/usr/bin/$(basename "$f")"
	done
done
for h in prime-run fan-profile systemctl journalctl toren-gpu with-mimalloc toren-charge-limit-apply toren-start-elogind; do
	put_bin "system/helpers/$h" "/usr/bin/$h"
done
put_bin installation/toren-installer.sh /usr/bin/toren-installer

# ── Settings schemas, branding, fonts, wallpapers ───────────────────────────
log "schemas, branding, fonts, wallpapers"
mkdir -p "$ROOT/usr/share/glib-2.0/schemas"
for f in "$REPO"/shell/org.toren.*.gschema.xml; do
	[ -f "$f" ] && cp -f "$f" "$ROOT/usr/share/glib-2.0/schemas/"
done
put public/branding /usr/share/toren/branding
put_as public/toren-logo.svg /usr/share/toren/branding/toren-logo.svg
put_as public/toren-logo-on-dark.svg /usr/share/toren/branding/toren-logo-on-dark.svg
put_as public/branding/toren-logo.txt /usr/share/toren/branding/fastfetch-ascii.txt
put public/fonts /usr/share/fonts/TTF
# Mirrored, so that a wallpaper taken out of Toren also leaves the picker
put_mirror public/wallpapers /usr/share/toren/backgrounds
put system/plymouth/toren /usr/share/plymouth/themes/toren
put_as shell/assets/toren-store.svg /usr/share/icons/hicolor/scalable/apps/toren-store.svg
put_as shell/assets/toren-installer.svg /usr/share/icons/hicolor/scalable/apps/toren-installer.svg
put_as shell/assets/toren-store.png /usr/share/icons/hicolor/512x512/apps/toren-store.png
put_as shell-desktop/assets/icons/org.toren.viewer.svg /usr/share/icons/hicolor/scalable/apps/org.toren.viewer.svg
put_as shell-desktop/assets/icons/toren-assistant.svg /usr/share/icons/hicolor/scalable/apps/toren-assistant.svg
put_as shell-desktop/assets/icons/toren-settings.svg /usr/share/icons/hicolor/scalable/apps/toren-settings.svg
put_as shell-desktop/assets/icons/preferences-system.svg /usr/share/icons/hicolor/scalable/apps/preferences-system.svg
put_as shell-desktop/assets/icons/preferences-system-network.svg /usr/share/icons/hicolor/scalable/apps/preferences-system-network.svg
put_as shell-desktop/assets/icons/computer.svg /usr/share/icons/hicolor/scalable/apps/computer.svg
put_as shell-desktop/assets/icons/utilities-terminal.svg /usr/share/icons/hicolor/scalable/apps/utilities-terminal.svg
put_as shell-desktop/assets/icons/utilities-system-monitor.svg /usr/share/icons/hicolor/scalable/apps/utilities-system-monitor.svg
put_as shell-desktop/assets/icons/opencode.svg /usr/share/icons/hicolor/scalable/apps/opencode.svg
gtk-update-icon-cache -qtf "$ROOT/usr/share/icons/hicolor" 2>/dev/null || true

# ── System configuration ────────────────────────────────────────────────────
log "system configuration"
for f in "$REPO"/system/udev/*.rules; do
	[ -f "$f" ] && put_as "${f#"$REPO"/}" "/etc/udev/rules.d/$(basename "$f")"
done
for f in "$REPO"/system/polkit/*.rules; do
	[ -f "$f" ] && put_as "${f#"$REPO"/}" "/etc/polkit-1/rules.d/$(basename "$f")"
done
for f in "$REPO"/system/polkit/*.policy; do
	[ -f "$f" ] && put_as "${f#"$REPO"/}" "/usr/share/polkit-1/actions/$(basename "$f")"
done
put system/modprobe.d /etc/modprobe.d
put system/modules-load.d /etc/modules-load.d
put system/dracut.conf.d /etc/dracut.conf.d
put system/tlp.d /etc/tlp.d
put system/sysctl.d /etc/sysctl.d
put system/runit/shutdown.d /etc/runit/shutdown.d
put_as system/xbps.d/toren.conf /etc/xbps.d/toren.conf
# thermald starts only where it can work (system/runit/sv-conf/thermald/conf)
put_as system/runit/sv-conf/thermald/conf /etc/sv/thermald/conf
# The lid and the sleep keys (elogind, which has the screen locked first) and the
# power button (acpid). Both read their settings again here, so one never acts
# together with what the other used to do.
put_as system/elogind/90-toren-powerkey.conf /etc/elogind/logind.conf.d/90-toren-powerkey.conf
put_bin system/acpi/handler.sh /usr/share/toren/acpi/handler.sh
put_as system/acpi/events/power /usr/share/toren/acpi/events/power
put_as system/runit/sv-conf/acpid/conf /etc/sv/acpid/conf
if [ "$ROOT" = "" ]; then
	pkill -HUP -x elogind 2>/dev/null || true
	sv restart acpid >/dev/null 2>&1 || true
fi
# elogind is started by runit only; takes effect at the next start of the computer
put_as system/dbus/org.freedesktop.login1.service /usr/local/share/dbus-1/system-services/org.freedesktop.login1.service
put system/runit/sv-conf/zramen/log /etc/sv/zramen/log
put_as system/xbps.d/toren.conf /etc/xbps.d/00-repository-main.conf
# Toren Linux repository signing key (installed only where missing is handled
# by the migration; here we always refresh from the checkout).
put system/xbps-keys /usr/share/toren/xbps/keys
put system/xbps-keys /var/db/xbps/keys
put_as system/nftables/nftables.conf /etc/nftables.conf
put system/ananicy /etc/ananicy.d
for svc in "$REPO"/system/runit/services/*; do
	[ -d "$svc" ] || continue
	name=$(basename "$svc")
	put "system/runit/services/$name" "/etc/sv/$name"
	[ -f "$ROOT/etc/sv/$name/run" ] && chmod +x "$ROOT/etc/sv/$name/run"
done

# ── Packages new in the manifest ────────────────────────────────────────────
# Before the control binaries: a machine from before they were written in Rust gets
# cargo and the libraries they build against here.
if [ "$PACKAGES" -eq 1 ] && [ "$ROOT" = "" ] && command -v xbps-query >/dev/null 2>&1; then
	missing=""
	# One listing of what is installed, not one xbps-query per package (the
	# manifest has a few hundred).
	installed=$(xbps-query -l 2>/dev/null | awk '{ n = $2; sub(/-[^-]*$/, "", n); print n }')
	for p in $(sed -n 's/^[[:space:]]\{4\}- \([A-Za-z0-9][A-Za-z0-9._+-]*\)[[:space:]]*\(#.*\)\?$/\1/p' "$REPO/system/packages-void.yaml"); do
		# The ISO brings Brave; a machine installed before that keeps its browser.
		[ "$p" != brave-browser ] || continue
		if [ -n "$installed" ]; then
			printf '%s\n' "$installed" | grep -qxF "$p" && continue
			# a virtual package or alternative provider: ask xbps itself
			xbps-query "$p" >/dev/null 2>&1 && continue
		elif xbps-query "$p" >/dev/null 2>&1; then
			continue
		fi
		missing="$missing $p"
	done
	if [ -n "$missing" ]; then
		log "installing packages new in the manifest:$missing"
		# shellcheck disable=SC2086
		xbps-install -Sy $missing || warn "some packages could not be installed:$missing"
	fi
fi

# ── The control binaries ───────────────────────────────────────────────────
# On a running system nothing is built when no Rust source changed since the commit
# this system last applied and every binary is in place. When one did, the programs
# CI built from the same sources are downloaded, signed with Toren's key
# (packaging/xbps/tools.sh). Only without those are they compiled here, which takes
# minutes; the build directory under /var/cache/toren is kept for the next time. An
# image build (ROOT set) always compiles, in a throwaway directory.
rust_bins="toren toren-sysd toren-userd toren-hubd toren-shell toren-wallpaper toren-agent toren-store"
tools="$REPO/packaging/xbps/tools.sh"
rust_unchanged() {
	[ "$ROOT" = "" ] || return 1
	[ "${TOREN_FORCE_BUILD:-0}" = 1 ] && return 1
	prev=$(cat /usr/share/toren/applied-commit 2>/dev/null) || return 1
	[ -n "$prev" ] || return 1
	for b in $rust_bins; do [ -x "/usr/bin/$b" ] || return 1; done
	# shellcheck disable=SC2046 # a list of paths
	git -c safe.directory='*' -C "$REPO" diff --quiet "$prev" HEAD -- $(sh "$tools" paths) 2>/dev/null
}
# 0 when a tool that should have been rebuilt was not
tools_ok=1
if [ "$BUILD" -eq 1 ]; then
	out=$(mktemp -d)
	if [ "$ROOT" = "" ]; then
		target=/var/cache/toren/cargo-target
		mkdir -p "$target"
		keep_target=1
	else
		target=$(mktemp -d)
		keep_target=0
	fi
	# toren-prowl lives in its own repository (Toren-Linux/Toren-prowl), so a commit
	# here says nothing about it. A machine records which commit it has.
	prowl_stamp=/var/cache/toren/toren-prowl.commit
	prowl_head=""
	need_prowl=1
	if [ "$ROOT" = "" ] && [ -z "${TOREN_PROWL_SRC:-}" ]; then
		prowl_head=$(timeout 20 git ls-remote https://github.com/Toren-Linux/Toren-prowl.git HEAD 2>/dev/null | cut -f1) || prowl_head=""
		if [ "${TOREN_FORCE_BUILD:-0}" != 1 ] && [ -x /usr/bin/toren-prowl ] &&
			{ [ -z "$prowl_head" ] || [ "$prowl_head" = "$(cat "$prowl_stamp" 2>/dev/null)" ]; }; then
			need_prowl=0
		fi
	fi
	need_tools=1
	if rust_unchanged; then
		need_tools=0
		log "no Rust source changed since the last update; control binaries are unchanged"
	fi
	if [ "$ROOT" = "" ] && [ "${TOREN_FORCE_BUILD:-0}" != 1 ] && [ $((need_tools + need_prowl)) -gt 0 ]; then
		ready=$(mktemp -d)
		if sh "$tools" fetch "$ready"; then
			if [ "$need_tools" = 1 ]; then
				log "downloaded the control binaries, signed with Toren's key"
				for b in $rust_bins; do cp -f "$ready/$b" "$out/$b"; done
				need_tools=0
			fi
			if [ "$need_prowl" = 1 ] && [ -n "$prowl_head" ] && [ -f "$ready/toren-prowl" ] &&
				[ "$(cat "$ready/prowl-commit" 2>/dev/null)" = "$prowl_head" ]; then
				cp -f "$ready/toren-prowl" "$out/toren-prowl"
				need_prowl=0
			fi
		fi
		rm -rf "$ready"
	fi
	if [ "$need_tools" = 0 ]; then
		:
	elif command -v cargo >/dev/null 2>&1; then
		log "building the control binaries (Rust workspace)"
		if [ -f "$REPO/Cargo.toml" ]; then
			if (
				cd "$REPO"
				cargo build --release --locked --target-dir "$target" \
					-p toren -p toren-sysd -p toren-userd \
					-p toren-agent -p toren-hubd -p toren-shell -p toren-wallpaper
			); then
				for b in toren toren-sysd toren-userd toren-hubd toren-shell toren-wallpaper toren-agent; do
					[ -f "$target/release/$b" ] && cp -f "$target/release/$b" "$out/$b"
				done
			else
				tools_ok=0
				warn "the Rust control-tool build failed; those tools are unchanged"
			fi
		else
			log "Cargo.toml is missing; control tools are unchanged"
		fi
		if [ -f "$REPO/desktop/cmd/toren-store/Cargo.toml" ]; then
			log "building toren-store"
			if cargo build --release --locked \
				--manifest-path "$REPO/desktop/cmd/toren-store/Cargo.toml" \
				--target-dir "$target" &&
				[ -f "$target/release/toren-store" ]; then
				cp -f "$target/release/toren-store" "$out/toren-store"
			else
				tools_ok=0
				warn "the toren-store build failed; the installed one is unchanged"
			fi
		else
			log "desktop/cmd/toren-store/Cargo.toml is missing; toren-store is unchanged"
		fi
	else
		tools_ok=0
		warn "cargo is not installed; control binaries are unchanged"
	fi
	# The helper finds $TOREN_PROWL_SRC, a checkout beside this one, or a fresh
	# clone. Offline with none of them, it leaves the binary as it is.
	if [ "$need_prowl" = 1 ] && command -v cargo >/dev/null 2>&1; then
		TOREN_PROWL_STAMP="${ROOT:+$ROOT/usr/share/toren/prowl-commit}" \
			sh "$REPO/packaging/xbps/build-prowl.sh" "$out" ||
			warn "toren-prowl did not build; the installed one is unchanged"
	fi
	if [ -f "$out/toren-prowl" ] && [ "$ROOT" = "" ] && [ -n "$prowl_head" ]; then
		mkdir -p "$(dirname "$prowl_stamp")"
		printf '%s\n' "$prowl_head" >"$prowl_stamp"
	fi
	# Toren Files, Viewer, Connect and Assistant are published as ready-made
	# binaries, so they need no cargo.
	sh "$REPO/packaging/xbps/update-apps.sh" "$ROOT" ||
		warn "not every Toren app could be updated; the installed ones are unchanged"
	if [ -n "$(ls -A "$out" 2>/dev/null)" ]; then
		for b in "$out"/*; do
			# Replace by rename: a running daemon keeps its old binary until it restarts.
			install -m 0755 "$b" "$ROOT/usr/bin/.$(basename "$b").new"
			mv -f "$ROOT/usr/bin/.$(basename "$b").new" "$ROOT/usr/bin/$(basename "$b")"
		done
	else
		log "no control binaries were built; the installed tools are unchanged"
	fi
	rm -rf "$out"
	[ "$keep_target" = 1 ] || rm -rf "$target"
	for f in "$ROOT/usr/share/toren/session"/toren-*; do
		[ -e "$f" ] || continue
		base=$(basename "$f")
		if [ -x "$f" ] && [ ! -e "$ROOT/usr/bin/$base" ]; then
			ln -sf "/usr/share/toren/session/$base" "$ROOT/usr/bin/$base"
		fi
	done
fi

# ── Beta system services ─────────────────────────────────────────────────────
if [ "$ROOT" = "" ]; then
	mkdir -p /etc/runit/runsvdir/default
	for svc in socklog-unix nanoklogd earlyoom toren-maintenance toren-sysd toren-boot-guard; do
		if [ -d "/etc/sv/$svc" ] && [ ! -e "/etc/runit/runsvdir/default/$svc" ]; then
			ln -sf "/etc/sv/$svc" "/etc/runit/runsvdir/default/$svc"
		fi
	done
	# its conf keeps it down on machines without Intel coretemp sensors
	if [ -d /etc/sv/thermald ] && [ ! -e /etc/runit/runsvdir/default/thermald ]; then
		ln -sf /etc/sv/thermald /etc/runit/runsvdir/default/thermald
	fi
fi

# ── Which commit this system now runs ───────────────────────────────────────
# toren update compares it with the branch: nothing new, nothing rebuilt. When the
# tools were not built the old commit stays, so the next update tries again.
if [ "$ROOT" = "" ] && [ "$tools_ok" -eq 0 ]; then
	warn "the tools are older than the desktop; run toren update again"
elif commit=$(git -c safe.directory='*' -C "$REPO" rev-parse HEAD 2>/dev/null); then
	printf '%s\n' "$commit" >"$ROOT/usr/share/toren/applied-commit"
	# And where it came from: toren update follows that checkout next time
	# instead of searching for one.
	printf '%s\n' "$REPO" >"$ROOT/usr/share/toren/applied-source"
fi

# ── Make the system notice ──────────────────────────────────────────────────
if [ "$ROOT" = "" ]; then
	command -v glib-compile-schemas >/dev/null 2>&1 && glib-compile-schemas /usr/share/glib-2.0/schemas
	command -v udevadm >/dev/null 2>&1 && udevadm control --reload-rules 2>/dev/null || true
	command -v fc-cache >/dev/null 2>&1 && fc-cache -f >/dev/null 2>&1 || true
else
	command -v glib-compile-schemas >/dev/null 2>&1 && glib-compile-schemas "$ROOT/usr/share/glib-2.0/schemas" || true
fi
log "done. toren update now refreshes the running desktop; or run: toren refresh"
