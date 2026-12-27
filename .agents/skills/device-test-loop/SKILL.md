---
name: device-test-loop
description: Decompile/compare/rebuild/push/test loop for MonsterROM S26+ SDK37-to-r9s ports — APK/JAR smali patches, native .so swaps/binary patches, and on-device log capture, without full ROM rebuilds.
---

# Device Test Loop (decompile → compare → rebuild → push → log → artifact-verify)

Use for any crash/malfunction porting S26+ (SM-S947B, SDK 37, One UI 9.5) onto r9s (Galaxy S21 FE, Exynos 2100). Prefer this loop over full ROM rebuilds: quick device tests via pushed files/rebuilt APKs, then bake the proven change into an `ll` module / patch. Do not touch the user's other in-progress edits.

## 0. Scope & safety first

- Work in `unica/ll/<feature>/` modules the user applies manually (`customize.sh` + `module.prop` + `smali/.../*.patch`); never commit `tmp_re/`, `tmp_logs/`, `/tmp/opencode/` artifacts.
- **Backup before every device overwrite:** copy the stock file to `/data/local/tmp/<name>.bak<topic>` first, verify md5 after restore. Restores must be byte-identical (md5) to stock.
- Never blind-overwrite r9s vendor HAL binaries (Camera/Audio/RIL/Fingerprint/HWC). Keep stock `target/r9s/camera/camera-feature.xml` unmodified on disk — match it only via module `customize.sh` seds.
- Clean up experiments afterwards: unmount bind-mounts, unset test props (`setprop persist.x ""; rm -f /data/property/persist.x`), restore libs/APKs.

## 1. Get evidence before theorizing

Sources, in order: user log file (often `out/logs/crash-*.log`), device `/data/tombstones/` (`su -c 'head -40 tombstone_XX'`), live logcat.

- Ring buffers rotate fast — **stream to file during the action**, don't tap then dump:
  ```bash
  adb logcat -c
  timeout 45 adb logcat -b all -v threadtime > /tmp/opencode/run.log 2>/dev/null &
  # ... trigger capture ...
  wait
  ```
- Native libs are often log-silent by default. Force tags first: `su -c 'setprop persist.log.tag.<Tag> V'` (e.g. `AIQSolution`, `MFP30IF`), verify with `getprop`.
- Read the tombstone fully: signal, fault addr, registers (null `x0` = unchecked deref), top frames, BuildIds — match BuildId to the exact `.so` shipped.

## 2. Decompile (Java logic first, then project smali)

- `jadx -d /tmp/opencode/<name> <apk> --no-res` to read Java logic (never guess smali blindly); `rg` the tree for methods/props/native decls.
- Patches must apply against the **project decode** (`scripts/apktool.sh`, `--no-debug-info`, no `.line` directives) under `out/target/r9s/apktool/...`, not standalone decodes — context mismatch otherwise.
- Native: host `objdump` is x86-only and fails on aarch64 — use `llvm-objdump-21 -d --start-address/--stop-address`. Inspect `readelf -d/-n/-S`, `nm -D`,
  `strings`. Audit `.locals`/`.registers` and live registers before smali edits; verify with single-class `android-smali.jar assemble --api 34` (SDK 37 unsupported by this smali build).

## 3. Compare the three corners

Always diff all three, never assume work_dir == donor:

| Corner | Path |
|---|---|
| S26 donor | `out/fw/SM-S947B_EUX/` |
| r9s stock | `out/fw/SM-G990E_THL/` |
| Actually shipped | `out/target/r9s/work_dir/` and on-device file |

Checklist: md5 + `NT_GNU_BUILD_ID` + SONAME + NEEDED deps (and whether each dep exists in work_dir/vendor/system); exported symbols vs Java-declared natives (count present/missing — e.g. videoscan was 3/18); hardcoded paths in `strings` (`/vendor/lib64/` vs `/system/lib64/` — system-namespace apps often cannot dlopen vendor libs on r9s); CPU features (count SVE `ptrue/whilelo/...` in natives — Exynos 2100 has **no SVE**, S26 MFP30 has ~4467 and SIGILLs); kernel syscalls (openat2/SIGSYS on 5.4 → seccomp kill vs ENOSYS fallback).

Disassemble faulting/native functions to confirm root cause at instruction level (missing null-check branch vs guarded siblings; dlopen+dlsym+factory storing a possibly-null engine; `vector::at()` guards; vtable slot identity).

## 4. Rebuild ONE apk (not full ROM)

`scripts/make_rom.sh` has `BUILD_ROM=false` hardcoded for testing — use the targeted path:

```bash
LC_ALL=C git apply --directory="out/target/r9s/apktool/system/priv-app/<App>/<App>.apk" \
  --unsafe-paths unica/ll/<mod>/smali/.../<patch>.patch
bash -c 'source buildenv.sh r9s >/dev/null 2>&1; scripts/apktool.sh b system system/priv-app/<App>/<App>.apk'
```

This rebuilds+platform-signs into work_dir (deterministic — hash-stable across reverse/forward applies, useful proof). Only `*.patch` applies; `.patch.disabled` is skipped — check suffix state before relying on a patch. Lib-only changes need no rebuild: push the patched `.so` and verify ELF parses + BuildId unchanged (same-length path patches: `/vendor/lib64/`→`/system/lib64/` is 14=14 chars, 6 bytes differ).

## 5. Push to device

```bash
export PATH="$PWD/out/tools/bin:$PATH"
adb push <file> /data/local/tmp/
adb shell "su -c 'mount -o remount,rw /dev/block/dm-0 /; cat /data/local/tmp/<f> > /system/.../<f>; md5sum /system/.../<f>'"
```

- Verify md5 **on device** matches the file you built, and `ls -lZ` context is right.
- **ENOSPC trap:** dm-snapshot CoW can't grow a file in place (same-size overwrite works, growing fails mid-write leaving truncation). Fix: restore stock, then `chcon u:object_r:system_lib_file:s0 <staging>` + `mount --bind` for the test. Check `df -h /` first.
- Floating-feature/sepolicy changes need a reboot to take effect; lib/APK pushes do not.

## 6. Drive the device deterministically

- Wake/dismiss first: `input keyevent 224; wm dismiss-keyguard`, then `am start -n <pkg>/<activity>` or `monkey -p <pkg> -c android.intent.category.LAUNCHER 1`.
- Find controls by dumping UI and parsing bounds (`uiautomator dump`, regex the `content-desc`/text + `bounds`), tap centers — never hardcode blind coordinates.
- **Wait for readiness** (pid exists + shutter node present) before tapping; early taps silently do nothing. Screen timeouts between tool calls also eat taps — do launch+tap+verify in one python/shell sequence.
- Expect launch races (e.g. TFLite voice thread crashing at ~50% of rapid force-stop/relaunches): retry launch patiently, confirm via `pidof` + `topResumedActivity`, check for *new* tombstones before blaming your change.

## 7. Verify artifacts, not just "no crash"

- Poll outputs with timeouts and counts (`su -c 'ls /data/media/0/DCIM/Camera/'` — FUSE `/sdcard` view lags; stat precise mtimes vs filename capture times to measure finalization delay).
- Pull the produced file and validate: JPEG EOI + Samsung 112-byte trailer, `PIL verify/load`, `ffmpeg -v error -i … -f null -`, pixel histogram sanity; MediaStore row (`content query … _display_name=…`) width/height/size.
- **Trap:** temp files (`/data/sec/0/camera/native/*_temp.jpg`) complete ≠ finalized. Pending/unfinalized ⇒ Gallery infinite spinner is a symptom of maker/MPI never completing, not a Gallery bug. Check Gallery trash (`/data/media/0/Android/.Trash/com.sec.android.gallery3d/`) for deleted-but-complete evidence.
- Wedged process? `/proc/<pid>/task/*/syscall` + utime-delta sampling distinguishes spinning (computing) from blocked (idle-waiting on a condition/missing frame).

## 8. Land it in the module, document the failure chain

- Encode the fix in `unica/ll/<mod>/customize.sh` (copies, seds, binary patches with byte-exact patterns + `LOGE` if pattern changes) and/or numbered `.patch` files with a subject header explaining *why r9s needs it*.
- Comment every dead end in customize.sh/NOTES (e.g. S26 MFP30 SVE wall, hybrid property-ID mismatch, wrapper no-op never-finalizes) so nobody re-tries them.
- Record deferred bugs in `unica/ll/NOTES.md` with root cause + what a real fix needs (e.g. seccomp policy regeneration unavailable in-repo).
- Final device state must match what the module builds; state trade-offs honestly (quality loss vs reliability) and let the user pick direction (bypass vs native dive) at genuine forks.
