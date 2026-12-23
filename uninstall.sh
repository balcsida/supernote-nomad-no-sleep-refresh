#!/bin/sh
# Marks the module for removal; Magisk deletes it on the next boot.
set -eu
[ "$(adb get-state 2>/dev/null)" = device ] || { echo "error: no tablet on adb" >&2; exit 1; }
adb shell "su -c 'touch /data/adb/modules/supernote_no_wake_refresh/remove'"
echo "Done. Reboot the tablet to finish:  adb reboot"
