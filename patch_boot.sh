#!/bin/sh
# Patches a stock Nomad boot.img with Magisk on the computer, without copying it
# to the tablet and back: the Magisk APK ships x86-64 builds of its own tools,
# and they run on x86-64 Linux as they are.
# Usage: ./patch_boot.sh Magisk-vXX.Y.apk boot.img [magisk_patched_boot.img]
set -eu
[ $# -ge 2 ] || { echo "usage: $0 Magisk.apk boot.img [out.img]" >&2; exit 1; }
[ "$(uname -sm)" = "Linux x86_64" ] || { echo "error: needs x86-64 Linux (otherwise patch in the Magisk app)" >&2; exit 1; }
APK=$(realpath "$1"); IMG=$(realpath "$2"); OUT=$(realpath "${3:-magisk_patched_boot.img}")

W=$(mktemp -d); trap 'rm -rf "$W"' EXIT; mkdir "$W/tmp"
# The arm64 binaries go into the image...
unzip -q -j "$APK" assets/boot_patch.sh assets/util_functions.sh 'lib/arm64-v8a/lib*.so' -d "$W"
unzip -q -j "$APK" assets/stub.apk -d "$W" 2>/dev/null || true                    # Magisk < 28 only
unzip -q -j "$APK" lib/armeabi-v7a/libmagisk32.so -d "$W" 2>/dev/null || true     # Magisk < 28 only
for f in "$W"/lib*.so; do n=${f##*/lib}; mv "$f" "$W/${n%.so}"; done
# ...and the x86-64 magiskboot and busybox do the work here.
unzip -q -j "$APK" lib/x86_64/libmagiskboot.so lib/x86_64/libbusybox.so -d "$W"
mv "$W/libmagiskboot.so" "$W/magiskboot"; mv "$W/libbusybox.so" "$W/busybox"
chmod 755 "$W"/*

# Clean environment: Magisk's script deletes $TMPDIR if it aborts. BOOTMODE=true
# keeps it away from its recovery-mode cleanup. PREINITDEVICE=cache is what
# `magisk --preinit-device` picks on the Nomad when the image is patched there.
cd "$W" && env -i PATH=/usr/bin:/bin HOME="$W/tmp" TMPDIR="$W/tmp" BOOTMODE=true \
  KEEPVERITY=true KEEPFORCEENCRYPT=true PATCHVBMETAFLAG=false RECOVERYMODE=false \
  PREINITDEVICE=cache ASH_STANDALONE=1 ./busybox sh ./boot_patch.sh "$IMG" >"$W/tmp/log" 2>&1 ||
  { cat "$W/tmp/log" >&2; echo "error: Magisk's boot_patch.sh failed" >&2; exit 1; }
./magiskboot cpio ramdisk.cpio test >/dev/null 2>&1 && rc=0 || rc=$?
[ "$rc" = 1 ] || { echo "error: the result does not look Magisk-patched" >&2; exit 1; }
cp new-boot.img "$OUT"
echo "ok: $OUT"
