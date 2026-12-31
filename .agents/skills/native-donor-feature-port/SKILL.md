---
name: native-donor-feature-port
description: Port a feature that exists natively on a sibling Samsung device (e.g. optical FOD on S26 FE / SM-S741B) onto the S26+ base running on r9s stock hardware — find the native donor, audit the full cross-APK chain, adapt logic site-by-site, and avoid PMS/KnoxGuard/runtime-push traps. Use for any "works on device X, ours is device Y hardware, base is S26+" feature port.
---

# Native-Donor Feature Port (sibling device → S26+ base → r9s hardware)

Use when the S26+ donor (SM-S947B) lacks a feature/behaviour that r9s stock
hardware has, but a *sibling* Samsung firmware implements it natively
(e.g. optical UDFPS on SM-S741B vs ultrasonic on SM-S947B). Proven on the
optical-FOD port (`unica/patches/optical-fod/`); generalises to face,
display, sensor, and HAL-adjacent features. Complements `smali-diff-patch`
(patch mechanics), `device-test-loop` (push/test loop), `hal-shim-audit`
(HW limits), `hidl-seh-bridge` (HIDL→SEH biometrics).

## Core principle: the native donor is ground truth, our base is guesswork

Never invent feature logic from the ultrasonic/donor variant alone. The
8.0-derived FOD patch "worked" but contained invented sites, a missing
flag fix, and two missing mask sites — all found only by diffing the
native S26 FE firmware. If a sibling device ships the feature natively,
its implementation is the spec; our job is adaptation, not invention.

## Workflow

### 1. Cheap triage before any decode (minutes, not hours)
- Extract `.dex` strings from both firmwares' copies of every candidate
  artifact and count feature keywords (`Optical`, `MaskView`, `FP_FEATURE`, `ULTRASONIC`…).
  This localises *which* artifacts actually differ (FOD: SystemUI +
  SecSettings + framework only; services/BioSetting were already
  feature-complete in the ultrasonic donor).
- Check the native donor's `floating_feature.xml`
  (`SEC_FLOATING_FEATURE_BIOAUTH_CONFIG_FINGERPRINT_FEATURES` etc.) and
  build props (One UI / SDK version delta — expect restructuring noise).

### 2. Decode three corners, diff per artifact
S26+ donor (`out/fw/SM-S947B_EUX`), native sibling (`out/fw/SM-S741B_EUX`),
r9s stock (`out/fw/SM-G990E_THL`). Decode with `out/tools/bin/apktool`
into `tmp_re/` (gitignored, regenerable — delete when disk is tight).
Flatten `smali_classesN/` when comparing; expect package moves between
One UI versions (SystemUI 9.0→9.5 moved whole UDFPS controllers) — map
*logic*, not file paths. Dead placeholder loads in the donor (e.g.
`LsRune;->VALUE_SUB_DISPLAY_POLICY` string loads whose result is
immediately overwritten) are breadcrumbs marking where the native
branch was stripped: replace exactly those.

### 3. Audit the whole chain, not one app
A feature is a chain across artifacts; a fix in one link silently
breaks another. For FOD: framework (sensor-type reporting:
`SemFingerprintManager$Characteristics` 2=optical vs 3=ultrasonic,
`HidlFingerprintSensorConfig` HIDL→AIDL mapping) → services
(`SemBiometricFeature` flags, touch dispatch) → SystemUI (mask-view
lifecycle) → BiometricSetting (light source/HBM) → SecSettings
(enroll UI). Check *every* artifact's copy of shared constants/flags:
services was fixed (`IS_ULTRASONIC` from substring) while the identical
derivation in BiometricSetting `Utils$Config` was missed for months,
leaving both optical+ultrasonic true on r9s.

### 4. Classify every change: FE-verbatim vs r9s workaround
- **Native-verbatim**: copy the sibling's logic/constants exactly
  (flag derivations, mask add/remove bodies, alpha/shade flags, error
  string choices). Verify the donor string/resource IDs exist in our
  base — 9.5 dropped the optical error string, so that branch stays
  skipped (document it).
- **r9s workaround**: behaviour the native device gets from its panel
  driver/HAL that our S26 SF/HWC stack never triggers
  (`actual_mask_brightness` stays 0 → skip HBM gate, WM brightness
  override, sysfs panel pulse), or HIDL-vs-AIDL differences. Each
  workaround has side effects (flash, dark capture, gate removal
  deleting a readiness wait) — state them in the patch header with
  device evidence. Drop invented sites the native donor doesn't have
  (e.g. FOD `KeyguardViewMediator` mask call) even if harmless.

### 5. Smali discipline (the #1 crash source)
- Assembler success ≠ verifier success. ART rejects register *merge
  conflicts* at join points: reusing a register that held a wide arg on
  one branch and an int/ref on another, or merging int vs ref paths,
  gives `VerifyError: type Conflict unexpected as arg to if-eqz` at
  *runtime class load* (service bind), not build time.
- Rules: fresh local for new state, initialise it *before* the branch
  on all paths, normalise types (int 0/1) before every merge, audit
  `.locals` and live registers around `invoke/range`. A label-name typo
  (`goto :goto_ls_done` vs `:cond_ls_done`) surfaces as a misleading
  "label hasn't been placed yet" at the packed-switch payload — bisect
  with single-file `android-smali.jar assemble` variants.
- Test class-load on device immediately after first push (kill only the
  app process); a VerifyError loops the service on every bind.

### 6. Runtime-push traps (why bind mounts bite)
- **PMS signature race**: bind-mounted APKs parse slower (userdata) and
  lose the parallel init-scan race for `android.uid.system` shared-user
  reconciliation → fatal `Signature mismatch on system package …`
  bootloop on framework restart. The same file baked into a full-build
  image boots fine. Mitigate: restart only the affected process
  (kill SystemUI/BioSetting pid), never zygote, for runtime tests.
- **KnoxGuard 8135 hard lock**: runtime-modified system files
  (especially bootclasspath `services.jar` binds) trip KG integrity
  within minutes → "Security issue detected / Error code: 8135" lock
  via RemoteLockInfo rows in `/data/system/locksettings.db`
  (`name GLOB '[0-9]*'`, e.g. `3locked=1`). Recovery (root): back up
  DB, delete those rows, reset `lockscreen.strong_bio_timeout=0`,
  restart zygote. Full-build AVB images do not trip it.
- **Direct push preferred for single APKs**: deterministic rebuilds are
  same-size → `mount -o remount,rw /dev/block/dm-0 /`, `dd conv=notrunc`
  in place, md5 verify, remount `ro`. Back up the on-device file to
  `/data/local/tmp` first; check `df /` (dm-snapshot CoW; growing a
  file in place can ENOSPC-truncate). Verify signer *digest + scheme*
  with `apksigner --print-certs --verbose` (DNs collide across keys).
- Keep bind mounts only for throwaway tests, lazy-unmount after.

### 7. On-device verification (physical user + streamed log)
- Stream `adb logcat -b all -v threadtime` to file *during* the action;
  correlate at ms precision. For touch features the decisive lines are
  binder cmds (`handleBioSysUiRequest: 8/9`), `Locking canvas...
  stopped=true/false`, DPC `BrightnessEvent` (override/panel ramps),
  sysfs readbacks (`getAlphaMaskLevel() CurrentPlatformBrightnessValue`),
  HAL `sehRequest/tfd`, and result codes. Distinguish failure classes:
  dark capture (canvas stopped → state-transition race), no-match
  (brightness/position), gate not firing (interactive-state check).
- Success criteria are counts, not vibes: boosts vs auths vs canvas
  locks; AOD vs ON-state paths exercise different code (DOZE pulse vs
  WM override) — test both, plus enroll if flags changed.
- Timing races hide in state transitions (OFF→DOZE wake): a touch in
  the first ~150ms can capture before the light source surface exists.
  If removing a readiness gate (HBM), replace it with a surface-ready
  condition, not unconditional immediacy.

## Patch hygiene
- Regenerate patches from pristine→patched diffs of the *project*
  decode (`out/target/r9s/apktool/...`, `--no-debug-info` layout);
  verify with `git apply --check` on a pristine decode and a hash-stable
  rebuild. Surgical patch edits must fix hunk counts (`@@ -a,b +c,d`).
- Headers: what the native donor does, what we changed, what is
  r9s-only and why, device evidence. Numbered `.patch` files per
  artifact under the module dir; never commit `tmp_re/`.

## Ship criteria
Runtime-pushed and rebuilt APKs agree (md5); device tests pass in every
display/power state the feature touches; no VerifyError/PMS/KG fallout
after a full reboot; patches apply clean to pristine donor decodes.
