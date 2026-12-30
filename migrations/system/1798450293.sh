#!/bin/sh
echo "Let devices on this computer's hotspot get an address"

# The update brought the firewall file that allows it; load it without a restart,
# where Toren's firewall is on.
set -eu

[ -z "${ROOT:-}" ] || exit 0
command -v nft >/dev/null 2>&1 || exit 0
nft list table inet toren_filter >/dev/null 2>&1 || exit 0
nft -f /etc/nftables.conf
