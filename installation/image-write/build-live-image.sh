#!/bin/sh
# Pack the finished live root into LiveOS/squashfs.img.
#
# The squashfs holds one file, LiveOS/rootfs.img: a compressed Btrfs with the
# system in the subvolume @. The live session mounts it read-only under an
# overlay, and the installer writes that same file to the disk on all cores
# (toren-image-write), so the system is on the medium only once.
#
# Usage: build-live-image.sh ROOTFS OUTPUT MKSQUASHFS WRITER
#   ROOTFS      the live root; it is moved into the image and gone afterwards
#   MKSQUASHFS  the mksquashfs to use
#   WRITER      toren-image-write, which adds the checksum of every block
set -eu

ROOTFS=$1
OUTPUT=$2
MKSQUASHFS=$3
WRITER=$4
HERE=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
# Each read of the live session decodes one whole block; see omarchy-iso.
BLOCK=262144

WORK=$(mktemp -d "$(dirname -- "$ROOTFS")/live-image.XXXXXX")
trap 'rm -rf "$WORK"' EXIT
mkdir -p "$WORK/stage" "$WORK/sfs/LiveOS" "$WORK/tools"
chmod 0755 "$WORK/stage"
mv "$ROOTFS" "$WORK/stage/@"
root="$WORK/stage/@"

# The image's own btrfs-progs: the build host's may be too old for --subvol and
# --compress.
for tool in btrfs mkfs.btrfs; do
	cat >"$WORK/tools/$tool" <<EOF
#!/bin/sh
exec "$root/usr/lib/ld-linux-x86-64.so.2" --library-path "$root/usr/lib" "$root/usr/bin/$tool" "\$@"
EOF
	chmod +x "$WORK/tools/$tool"
done
PATH="$WORK/tools:$PATH"
export PATH

image="$WORK/sfs/LiveOS/rootfs.img"
size=$(du --apparent-size -sm "$root" | cut -f1)
truncate -s "$((size + size / 2 + 2048))M" "$image"
echo "build-live-image: filling the Btrfs image from ${size} MB"
mkfs.btrfs -q -f -L TOREN_ROOT --rootdir "$WORK/stage" --subvol default:@ \
	--compress zstd:3 --shrink "$image"

mkdir -p "$(dirname -- "$OUTPUT")"
rm -f "$OUTPUT"
"$MKSQUASHFS" "$WORK/sfs" "$OUTPUT" -comp zstd -Xcompression-level 3 -b "$BLOCK" \
	-no-fragments -noappend -no-xattrs -quiet -no-progress

# Which blocks hold nothing, so that the installer need not write them, and a
# checksum for each of the others.
python3 "$HERE/btrfs-skip-map.py" "$image" "$BLOCK" "$WORK/skip.map"
"$WRITER" seal "$OUTPUT" --skip-map "$WORK/skip.map"
chmod 444 "$OUTPUT"
# What the live session checks the medium against (toren-live-preload)
(cd "$(dirname -- "$OUTPUT")" && b2sum "$(basename -- "$OUTPUT")" >"$(basename -- "$OUTPUT").b2")
echo "build-live-image: $(du -m "$OUTPUT" | cut -f1) MB"
