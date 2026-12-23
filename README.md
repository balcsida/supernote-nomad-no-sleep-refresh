# Supernote Nomad: no full-screen refresh on sleep and wake

With the Sleep Screen option set to **Last Viewed Page**, the Supernote Nomad
keeps your page on screen while it sleeps, but still flashes the whole e-ink
panel when it goes to sleep and again when it wakes up. This Magisk module
removes both flashes. The small "Supernote Sleeping" label is still shown.

It is unofficial, needs a rooted tablet, and is built for exactly one firmware
version. Read [Risks](#risks) before installing.

## Compatibility

| | |
|---|---|
| Device | Supernote Nomad (A6 X2) |
| Firmware | Chauvet 3.32.46 (`Chauvet.E103.2612031001.2605_release`) |
| Root | Magisk (tested with v27.0 and v31.1) |
| Computer | Linux, macOS or WSL with `adb` and `python3` |

The installer checks the SHA-256 of the two stock files it patches and refuses
to continue on anything else. Other firmware versions and other Supernote
models need the patch offsets to be found again, see
[Porting](#porting-to-another-firmware).

| Stock file | SHA-256 |
|---|---|
| `/system_ext/app/SupernoteLauncher/SupernoteLauncher.apk` | `9902d396b54014649375a1e56240fc17cd1eb1ba6a24cc9208adca03eb119aa7` |
| `/vendor/lib64/hw/hwcomposer.rk30board.so` | `5c1ec7b4ba5b548f2e124af9d41f3fffdd0c3173ac58bed069e74983b7f04bfb` |

## Risks

- This replaces the component that drives the screen. If something goes wrong
  the screen can stay blank after boot. `adb` keeps working in that case, so
  `./uninstall.sh` followed by `adb reboot` gets you back; the last resort is
  flashing the stock `boot.img` from fastboot, which removes Magisk and with it
  every module.
- The full refresh exists to clear e-ink ghosting. Without it a faint trace of
  the label, or of earlier content, can remain after waking. The normal manual
  full-refresh gesture still works.
- Rooting can brick a device and may affect your warranty. You do this at your
  own risk.

## Install

1. Root the tablet, see [Rooting the Nomad](#rooting-the-nomad).
2. On the tablet, turn on sideloading (this enables `adb`) and set the Sleep
   Screen option to **Last Viewed Page**.
3. Connect it over USB and check that `adb shell su -c id` prints `uid=0`.
   The first time, Magisk asks on the tablet whether Shell may have root. If
   you miss the prompt, allow it under Magisk > Superuser.
4. Run:

   ```sh
   git clone https://github.com/balcsida/supernote-nomad-no-sleep-refresh
   cd supernote-nomad-no-sleep-refresh
   ./install.sh
   adb reboot
   ```

`install.sh` pulls the two stock files from your own tablet into `work/`,
patches them locally and installs the result as a Magisk module in
`/data/adb/modules/supernote_no_wake_refresh`. The stock files on the system
and vendor partitions are not modified. This repository contains no Ratta
code or binaries.

## Check that it works

Put the tablet to sleep and wake it. Neither should flash the whole screen.

To see what the display driver does, turn on its verbose log (this resets on
reboot), do one sleep/wake cycle and read the log:

```sh
adb shell service call eink 14 i32 4004 i32 2 i32 1 i32 0
adb logcat -c
# sleep and wake the tablet now
adb logcat -d -s eink | grep -E "DeliverDone|after resume"
```

With the module active, the full-screen frames are `GL` and the wake line reads
`NoGC after resume`:

```
DeliverDone(...):GL[0,0-1872,1404] ...
Prepare: NoGC after resume cause slpDlyGc=0
```

On stock firmware the same two places read `GC[0,0-1872,1404]` and
`Prepare: setGC after resume cause keyguard(Id=-1) Hide!`.

## Uninstall

```sh
./uninstall.sh
adb reboot
```

You can also remove the module in the Magisk app.

## Updating

`install.sh` needs the stock files, so remove the old version first:
`./uninstall.sh`, `adb reboot`, `git pull`, `./install.sh`, `adb reboot`.

Version 1.1 fixes a flash that 1.0 still had on some wake-ups, mostly on the
home screen.

## Firmware updates

A firmware update replaces the boot image, which removes Magisk and this
module, so the flashes come back. If you root again without reinstalling, the
old module is still on `/data`; on boot it compares the stock files with the
hashes above and disables itself if they changed, so a stale patched driver is
never loaded on a new firmware.

## Rooting the Nomad

This follows the community guide, available
[on GitHub](https://github.com/dwongdev/sugoi-supernote/blob/main/Guides/How%20to%20root%20SN%20A6X2.md)
and [on Reddit](https://www.reddit.com/r/Supernote/comments/1erbjno/how_to_root_supernote_a6_x2_nomad_guide/).
In short:

1. Download the official firmware package for the version your tablet is
   running and extract `boot.img` from it. Keep this file; it is your way back.
2. Install the Magisk app on the tablet (`adb install Magisk-v27.0.apk`) and
   patch `boot.img` with the same version. The guide uses v27.0; v31.1 was
   tested here as well and boots fine. Either:
   - on an x86-64 Linux computer, with the script in this repository, which
     runs Magisk's own patch tools from the APK and produces the same image
     byte for byte as patching on the tablet:

     ```sh
     ./patch_boot.sh Magisk-v27.0.apk boot.img magisk_patched.img
     ```

   - or on the tablet: copy `boot.img` to it, patch it in the app (Install >
     Select and Patch a File) and copy the patched image back.
3. Flash it:

   ```sh
   adb reboot bootloader
   fastboot flash:raw boot magisk_patched.img
   fastboot reboot
   ```

4. Open Magisk on the tablet and accept "Requires Additional Setup"; it reboots
   once more.

Things worth knowing:

- Use `fastboot flash:raw`, as the guide says. `fastboot boot` (booting an
  image from RAM without flashing) does not work on this bootloader: it resets
  and boots whatever is on flash, which makes it look as if the patched image
  failed or, worse, succeeded.
- To unroot, flash the stock image the same way
  (`fastboot flash:raw boot boot.img`) or use Uninstall in the Magisk app.
- Back up your notes first.
- If `adb devices` stops listing the tablet although it is plugged in and
  awake, restart the server on the computer with `adb kill-server`.

## How it works

Four places force a full-screen "GC" waveform, the one that flashes black and
white:

1. **Display HAL, going to sleep.** `tcon_display_jpg()` in
   `hwcomposer.rk30board.so` draws the sleeping label into the current frame
   and queues the whole screen with engine mode 3 (GC). The patch changes the
   constant to 4 (GL, no flash), the mode the HAL itself uses for normal
   updates.
2. **Display HAL, waking up.** `tcon_display_prepare_display_ctrls()` sets the
   "force GC" flag on the first frame after resume. The HAL already has a
   branch that skips this (`NoGC after resume`); the patch removes the
   conditional jump so that branch is always taken.
3. **Display HAL, when nothing redraws after waking.** If no app draws within
   500 ms after resume (typical on the home screen, where nothing changed),
   the HAL redraws the whole screen itself to erase the label, with a
   rectangle in GC mode (`add full-bottem-rect for ScreenOnTimeout` in the
   log). The patch changes the mode to GL, the one app frames get.
4. **Launcher, 0.8 s after waking.** The launcher's screen-on listener posts a
   delayed message that calls `EinkManager.screenRefresh()`. The patch replaces
   that one call with no-ops. The edit is done in place inside the APK, without
   moving any bytes, and the system accepts it because APKs on system
   partitions are not checked against their content digests.

| File | Offset | Stock | Patched | Meaning |
|---|---|---|---|---|
| `hwcomposer.rk30board.so` | `0x23F20` | `77 00 80 52` | `97 00 80 52` | `mov w23, #3` → `mov w23, #4` |
| `hwcomposer.rk30board.so` | `0x34BD8` | `08 0c 00 34` | `1f 20 03 d5` | `cbz w8, <set GC>` → `nop` |
| `hwcomposer.rk30board.so` | `0x34CA0` | `41 00 80 52` | `61 00 80 52` | `mov w1, #2` → `mov w1, #3` |
| `classes3.dex` in the launcher | found by pattern | `invoke-virtual sendEmptyMessageDelayed` | 3 × `nop` | in `GestureService$31.on()` |

**Why the module has a boot script.** The launcher is a normal Magisk overlay
under `system/`. The HAL cannot be: the composer service starts before Magisk
mounts modules, so it would already have loaded the stock library. The
module's `post-fs-data.sh` therefore bind-mounts the patched library itself and
restarts the composer and SurfaceFlinger. This happens before Android's
framework starts, so it is not noticeable.

## Porting to another firmware

`patch_hal.py` and `patch_launcher.py` are small and commented. For a new
firmware:

- Launcher: `patch_launcher.py` finds its target by class, method and callee
  name, so it may work unchanged. Update the two hashes at the top.
- HAL: load the new `hwcomposer.rk30board.so` in a disassembler and find the
  code that references the log strings `power_off and display sleepTips Bmp`
  (the mode constant is set shortly before the full-screen rectangle is queued
  in the function it calls) and `NoGC after resume cause slpDlyGc` (the
  `cbz` just before it) and `add full-bottem-rect for ScreenOnTimeout` (the
  `mov w1, #2` before the call that follows it). Update the offsets and hashes.
- Update the two stock hashes in `module/post-fs-data.sh`.

## Disclaimer

Not affiliated with or endorsed by Ratta. "Supernote" is their trademark. The
patches are provided for interoperability with a device you own; use them at
your own risk. Licensed under the [MIT License](LICENSE).
