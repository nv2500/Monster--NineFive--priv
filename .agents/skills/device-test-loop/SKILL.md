---
name: device-test-loop
description: Decompile/compare/rebuild/deploy/test loop for MonsterROM S26+ SDK37-to-r9s ports — APK/JAR smali patches, native .so swaps/binary patches, safe bind-mount deployment to the running device, KernelSU overlay verification, and on-device log/UI capture without full ROM rebuilds.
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

## 5. Deploy one built APK/JAR to the running device

Prefer a **staged bind mount** for `/system` APKs/JARs. It avoids dm-verity/CoW growth failures, is reversible by reboot, and lets the live file be removed without editing the read-only system image. Direct overwrites are a last resort only.

### 5.1 Preflight the rebuilt artifact

- Rebuild only the target (see §4), then confirm the artifact exists in `out/target/r9s/work_dir/...`.
- Pull/backup the exact live file before deployment and compare ZIP entries (name, size, CRC) between live and rebuilt files. Deployment is safest when the delta is the intended DEX/entry only:

  ```python
  import zipfile
  with zipfile.ZipFile(live) as a, zipfile.ZipFile(new) as b:
      an = {i.filename: i for i in a.infolist()}
      bn = {i.filename: i for i in b.infolist()}
      changed = [n for n in sorted(set(an) & set(bn))
                if an[n].CRC != bn[n].CRC or an[n].file_size != bn[n].file_size]
      print("only-live", sorted(set(an) - set(bn)))
      print("only-new", sorted(set(bn) - set(an)))
      print("changed", changed)
  ```

- For a boot-classpath/framework JAR change, sanity-run the *exact patched class logic* before binding when practical (for example, rename only a test copy and invoke the method through `app_process`). This catches ART verifier errors and malformed invokes—especially wide `J`/register-pair mistakes—without risking zygote.
- Capture a **baseline** if the reported symptom is UI-visible (see §7 example below), and clear logcat immediately before the trigger: `adb logcat -c`.

### 5.2 Stage, relabel, and bind-mount

```bash
export PATH="$PWD/out/tools/bin:$PATH"
adb pull /system/<path>/<file> /tmp/opencode/<file>.live
adb push out/target/r9s/work_dir/system/<path>/<file> /data/local/tmp/<file>.test
adb shell "su -c '
  chcon u:object_r:system_file:s0 /data/local/tmp/<file>.test
  chmod 644 /data/local/tmp/<file>.test
  mount --bind /data/local/tmp/<file>.test /system/<path>/<file>
  md5sum /data/local/tmp/<file>.test /system/<path>/<file>
'"
```

- Match the destination context with `ls -lZ` on the live file. `framework.jar` used `u:object_r:system_file:s0`; libraries may need their existing system-lib context. Never bind a file still labelled as a generic `/data/local/tmp` file.
- Verify **both** staging and destination md5s on device match the rebuilt artifact.
- **ENOSPC/dm-snapshot trap:** growing a file in place can fail/truncate. Restore stock if a direct write was attempted, then use the bind-mount path. Check `df -h /` first.
- A bind mount does not modify the underlying system image and is cleared by a full reboot. Record the staging path and live backup path in the test notes; clean experiments up afterwards (§0).

### 5.3 Restart only what the artifact requires

- Regular app APK already loaded by a process: force-stop that package so it re-reads the file.
- Boot-classpath JAR (for example `/system/framework/framework.jar`): restart zygote:

  ```bash
  OLD_SS=$(adb shell pidof system_server | tr -d '\r')
  adb shell "su -c 'setprop ctl.restart zygote'"
  # Poll: sys.boot_completed=1, init.svc.zygote=running, NEW system_server PID,
  # init.svc.bootanim=stopped. Uptime should NOT reset for a zygote-only restart.
  ```

- After boot-classpath changes, force-stop affected long-lived packages too (for PIF: `com.android.vending` and GMS processes); already-running processes retain old classes/static fields.
- Heavy post-restart load can delay new app processes for tens of seconds. Wait for `pidof` + resumed activity instead of treating an early empty PID as failure.
- If zygote restart fails or the device fully reboots, the bind mount is gone: recheck destination md5 before assuming the new jar is active. Repeat only with a preflight-verified artifact.

### 5.4 KernelSU module overlays: verify the mount, not the listing

A correctly structured KSU module (`module.prop` + `system/framework/framework.jar`, `0644`, system-file context) is *not* sufficient evidence that the overlay is active.

On r9s/KernelSU 3.3.2 in the PIF test, `ksud module list` reported the temporary module as enabled with `"mount": "true"`, yet:

- `/system/framework/framework.jar` retained the live-file md5;
- init, `zygote64`, Play Store, and root-shell mount namespaces all saw the old md5;
- no `framework.jar` overlay appeared in mountinfo;
- KSU logs showed module/service activity but no successful file-overlay mount.

Therefore, after installing/rebooting a module, verify in the **target process namespace**, e.g.:

```bash
adb shell "su -c '
  ZP=\$(pidof zygote64)
  nsenter -t \$ZP -m md5sum /system/framework/framework.jar
  grep framework.jar /proc/\$ZP/mountinfo
'"
```

If the destination md5 is unchanged, treat the module overlay as not deployed, remove/disable the ineffective test module (`ksud module uninstall <id>` and clean staged dirs), and use §5.2 instead. Do not leave a module that merely *looks* installed.

### 5.5 Worked example: PIF `framework.jar` on SDK 37

The framework patch initially ran in `com.google.android.gms.unstable` and Play Store, but SDK 37 rejected reflection writes to `Build.FINGERPRINT` (`IllegalAccessException` on `public static final` fields). The shipped fix is `unica/mods/pif/framework.jar/0002-Write-spoofed-Build-fields-through-Unsafe.patch`, applied after `0001` from `unica/mods/pif/customize.sh`.

Deployment/verification sequence that worked:

1. Baseline first: Play Store → profile → Settings → About → Developer options → Play Integrity → **Check integrity** reported the donor `samsung/m2sxxx/m2s:...` fingerprint.
2. Exact-class `app_process` test printed `HOOK_OK fp=google/bluejay_beta/... patch=2026-10-05 api=32`.
3. ZIP comparison showed only `classes6.dex` changed vs the pulled live jar.
4. Bind-mounted the rebuilt jar with `system_file` context, restarted zygote, and confirmed new zygote/system_server PIDs with unchanged uptime.
5. Force-stopped Play Store/GMS, relaunched, and reran **Check integrity**. The UI hierarchy (not just a screenshot) reported `Build fingerprint: google/bluejay_beta/bluejay:CANARY/...`.

Expected scope: this validates Java `Build` consumers. It does **not** prove native `__system_property_get` consumers, DroidGuard internals, or Samsung TEE/attestation verdicts; test those paths separately before claiming broader Play Integrity success.

## 6. Drive the device deterministically

- Wake/dismiss first: `input keyevent 224; wm dismiss-keyguard`, then `am start -n <pkg>/<activity>` or `monkey -p <pkg> -c android.intent.category.LAUNCHER 1`.
- Find controls by dumping UI and parsing bounds (`uiautomator dump`, regex the `content-desc`/text + `bounds`), tap centers — never hardcode blind coordinates.
- **Wait for readiness** (pid exists + shutter node present) before tapping; early taps silently do nothing. Screen timeouts between tool calls also eat taps — do launch+tap+verify in one python/shell sequence.
- Expect launch races (e.g. TFLite voice thread crashing at ~50% of rapid force-stop/relaunches): retry launch patiently, confirm via `pidof` + `topResumedActivity`, check for *new* tombstones before blaming your change.

## 7. Verify artifacts, not just "no crash"

- For UI-reported values, capture the exact text baseline **before** deployment and the same screen **after** restart/force-stop. Treat `uiautomator dump` node text as evidence and screenshots only as visual confirmation. Navigation labels/positions can change after restart or app updates, so rediscover each step from the hierarchy instead of reusing stale coordinates.
- Poll outputs with timeouts and counts (`su -c 'ls /data/media/0/DCIM/Camera/'` — FUSE `/sdcard` view lags; stat precise mtimes vs filename capture times to measure finalization delay).
- Pull the produced file and validate: JPEG EOI + Samsung 112-byte trailer, `PIL verify/load`, `ffmpeg -v error -i … -f null -`, pixel histogram sanity; MediaStore row (`content query … _display_name=…`) width/height/size.
- **Trap:** temp files (`/data/sec/0/camera/native/*_temp.jpg`) complete ≠ finalized. Pending/unfinalized ⇒ Gallery infinite spinner is a symptom of maker/MPI never completing, not a Gallery bug. Check Gallery trash (`/data/media/0/Android/.Trash/com.sec.android.gallery3d/`) for deleted-but-complete evidence.
- Wedged process? `/proc/<pid>/task/*/syscall` + utime-delta sampling distinguishes spinning (computing) from blocked (idle-waiting on a condition/missing frame).

## 8. Land it in the module, document the failure chain

- Encode the fix in the appropriate module `customize.sh` (copies, seds, binary patches with byte-exact patterns + `LOGE` if pattern changes) and/or numbered `.patch` files with a subject header explaining *why r9s needs it*. Use `unica/ll/<mod>/` for manual experiments and `unica/mods/<feature>/` when the proven change must ship in the full ROM (e.g. `unica/mods/pif/`). Register patches in application order in `customize.sh` and verify the sequence with `git apply` on a pristine project decode.
- Comment every dead end in customize.sh/NOTES (e.g. S26 MFP30 SVE wall, hybrid property-ID mismatch, wrapper no-op never-finalizes) so nobody re-tries them.
- Record deferred bugs in `unica/ll/NOTES.md` with root cause + what a real fix needs (e.g. seccomp policy regeneration unavailable in-repo).
- Final device state must match what the module builds; state trade-offs honestly (quality loss vs reliability) and let the user pick direction (bypass vs native dive) at genuine forks.
- Distinguish verification method in the handoff: a bind-mounted test file disappears on reboot and is not persistent deployment. Persistent claims require either the rebuilt ROM/module path verified in the target process namespace, or a direct file whose md5/context were rechecked after reboot.
