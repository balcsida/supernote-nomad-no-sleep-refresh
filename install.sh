#!/bin/sh
# Builds the Magisk module from the stock files on the connected tablet and
# installs it. Nothing proprietary is shipped: both files are pulled from your
# own device, patched locally and pushed back into /data/adb/modules.
set -eu
cd "$(dirname "$0")"

MOD=/data/adb/modules/supernote_no_wake_refresh
APK=/system_ext/app/SupernoteLauncher/SupernoteLauncher.apk
HAL=/vendor/lib64/hw/hwcomposer.rk30board.so
TMP=/data/local/tmp/supernote_no_wake_refresh

die() { echo "error: $*" >&2; exit 1; }
root() { adb shell "su -c '$1'"; }

command -v adb >/dev/null || die "adb not found"
command -v python3 >/dev/null || die "python3 not found"
[ "$(adb get-state 2>/dev/null)" = device ] || die "no tablet on adb (plug it in, wake it, enable sideloading)"
[ "$(root 'id -u' 2>/dev/null | tr -d '\r')" = 0 ] ||
  die "no root shell: the tablet must be rooted with Magisk and Shell must be allowed under Magisk > Superuser"
[ "$(root "[ -e $MOD ] && echo yes" | tr -d '\r')" != yes ] ||
  die "module already installed: run ./uninstall.sh, reboot, then install again"

mkdir -p work
echo "Pulling the stock launcher and display HAL..."
# Copied out as root first: the HAL is not readable by the adb shell user, and
# piping binaries through su is not byte-clean.
adb shell "rm -rf $TMP && mkdir -p $TMP"
root "cp $APK $TMP/SupernoteLauncher.orig.apk && cp $HAL $TMP/hwcomposer.rk30board.orig.so && chmod 644 $TMP/*"
adb pull $TMP/SupernoteLauncher.orig.apk $TMP/hwcomposer.rk30board.orig.so work/ >/dev/null
# Both patchers refuse anything but the exact stock files they were written for.
python3 patch_launcher.py work/SupernoteLauncher.orig.apk work/SupernoteLauncher.apk
python3 patch_hal.py work/hwcomposer.rk30board.orig.so work/hwcomposer.rk30board.so

echo "Installing the module..."
root "rm -rf $TMP"
adb shell "mkdir -p $TMP/system/system_ext/app/SupernoteLauncher"
adb push module/module.prop module/post-fs-data.sh work/hwcomposer.rk30board.so $TMP/ >/dev/null
adb push work/SupernoteLauncher.apk $TMP/system/system_ext/app/SupernoteLauncher/ >/dev/null
root "cp -r $TMP $MOD && chown -R 0:0 $MOD && find $MOD -type d -exec chmod 755 {} + && find $MOD -type f -exec chmod 644 {} + && chmod 755 $MOD/post-fs-data.sh && chcon -R u:object_r:system_file:s0 $MOD && chcon u:object_r:vendor_file:s0 $MOD/hwcomposer.rk30board.so"
root "rm -rf $TMP"
[ "$(root "[ -x $MOD/post-fs-data.sh ] && [ -f $MOD/hwcomposer.rk30board.so ] && echo ok" | tr -d '\r')" = ok ] ||
  die "module files did not land in $MOD"

echo "Done. Reboot the tablet to activate it:  adb reboot"
