#!/bin/sh
# Writes stand-ins for the programs that reach the real computer into DIR, for the
# front of PATH. HOME and the sockets of a sandbox are its own, but the backlight and
# the system bus are not: without these, a check dims the screen of whoever runs it.
#
#   stand-ins.sh DIR    what they were asked to do is in DIR/asked
mkdir -p "$1"
for n in ddcutil nmcli bluetoothctl loginctl pkexec sudo toren toren-hubd; do
	printf '#!/bin/sh\necho "%s $*" >>"%s/asked"\nexit 1\n' "$n" "$1" >"$1/$n"
done
cat >"$1/brightnessctl" <<END
#!/bin/sh
echo "brightnessctl \$*" >>"$1/asked"
case \$1 in g | get) echo 507 ;; m | max) echo 1000 ;; esac
END
chmod +x "$1"/*
