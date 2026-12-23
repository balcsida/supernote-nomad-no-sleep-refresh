#!/system/bin/sh
# Magisk module supernote_no_wake_refresh. Runs before Magisk mounts the module.
# If a firmware update changed the stock launcher or display HAL, the patched
# copies are stale and must not be used.
MODDIR=${0%/*}
HAL=/vendor/lib64/hw/hwcomposer.rk30board.so
stock() { [ "$(sha256sum "$1" | cut -d' ' -f1)" = "$2" ]; }
if stock /system_ext/app/SupernoteLauncher/SupernoteLauncher.apk 9902d396b54014649375a1e56240fc17cd1eb1ba6a24cc9208adca03eb119aa7 &&
   stock $HAL 5c1ec7b4ba5b548f2e124af9d41f3fffdd0c3173ac58bed069e74983b7f04bfb; then
  # The composer starts before Magisk mounts modules, so a module overlay is too
  # late for the HAL: bind it here and restart the two display services. stop +
  # start instead of kill, so init does not run their onrestart chains (zygote).
  mount -o bind "$MODDIR/hwcomposer.rk30board.so" $HAL || exit 0
  /system/bin/stop surfaceflinger; /system/bin/stop vendor.hwcomposer-2-1
  for i in $(seq 50); do
    [ "$(/system/bin/getprop init.svc.surfaceflinger)$(/system/bin/getprop init.svc.vendor.hwcomposer-2-1)" = stoppedstopped ] && break
    sleep 0.1
  done
  /system/bin/start vendor.hwcomposer-2-1; /system/bin/start surfaceflinger
else
  rm -rf "$MODDIR/system"; touch "$MODDIR/disable"
fi
