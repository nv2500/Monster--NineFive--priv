---
name: hidl-seh-bridge
description: Bridge S26+ Samsung AIDL-SEH framework clients (ISessionWrapper/ISehSession) to r9s vendor HIDL HALs that expose Samsung SEH extensions (@2.0/@3.0 ISehBiometricsFace) — synthetic wrapper + HwParcel SEH transacts in framework smali, no native shim HAL needed. Proven for face enroll/auth/preview on Galaxy S21 FE (Exynos 2100); generalise to fingerprint/other Sem* HIDL services.
---

# HIDL→SEH Bridge (framework smali, no native shim)

Use when S26+ (SM-S947B, SDK 37) `Sem*` clients expect a Samsung AIDL
extension session (`ISessionWrapper`/`ISehSession`) but r9s vendor only
ships the HIDL HAL. **Key realisation (learned the hard way):** the r9s
vendor service is usually the *same Samsung SEH implementation speaking
HIDL* (`vendor.samsung.hardware.biometrics.face@3.0::ISehBiometricsFace`
sits next to `android.hardware.biometrics.face@1.0` in `lshal`). Its
extension interface is reachable with raw `HwParcel` transacts on the
HIDL binder from framework smali — **no native AIDL shim HAL required**
(an earlier "impossible without a shim" assessment was wrong).

Reference implementation (device-verified on r9s 2026-12-28: enroll +
preview + unlock): `platform/exynos2100/patches/face_hidl/` (adapted
from aaronthetechie1/MonsterROM `seventeenQPR2:platform/exynos2100/patches/face`).

## Symptoms that mean "bridge, don't null-guard"

- `ClassCastException: HidlToAidlSessionAdapter cannot be cast to ISessionWrapper`
  in system_server at enroll start → zygote reboot (`bootreason reboot,shell`).
- After null-guarding the casts: enroll completes, but auth *always*
  fails. Tell-tales in logcat: `fc_auth_result: 0` is the **FAILED**
  callback (`SemFaceAidlResponseHandler.onAuthenticationFailed`), not
  success; `RemoteException: session is null` at `doAuthenticate$1`;
  HAL engine logs `authenticated` yet framework reports no-match.
  Root cause: the V1_0 callback path loses the real result/HAT conversion.
- No enroll preview: adapter `enroll()` discards the preview
  `NativeHandle`; HIDL `enroll(token, features)` has no surface param.

Null-guarding casts (returning null wrapper) is a dead end for auth:
Samsung clients require a non-null wrapper on the success path.

## Recipe

1. **Inventory first:** `lshal | grep -i <subsystem>` — confirm both the
   AOSP HIDL service *and* the Samsung SEH HIDL service
   (`vendor.samsung.hardware.*@2.0/3.0`) are registered and running
   (`init.svc.vendor.<x>_hal`). Note the converter/adapter classes the
   framework already has (`HidlToAidlSensorAdapter`,
   `HidlToAidlCallbackConverter`, `HidlToAidlSessionAdapter`).

2. **Synthesise the wrapper** (framework `services.jar`):
   - `AidlSession`: add `mHidlSessionWrapper` field +
     `getSamsungSession()` (return stored wrapper if set, else real
     `check-cast` fallback for genuine AIDL HALs).
   - At HIDL session creation (`HidlToAidlSensorAdapter$$ExternalSyntheticLambda0`
     where `AidlSession.mSession` is assigned): `new ISessionWrapper`
     (via `Object.<init>` is fine — fields are set explicitly),
     set `mISession` = adapter session, `mCallback` = session callback,
     store into `mHidlSessionWrapper`.
   - Replace *every* `check-cast … ISessionWrapper` in Sem* clients
     (enroll/auth/TA-load/TA-unload/provider-close) with
     `getSamsungSession()`. Wrapper fields `mISehSession` stay null —
     downstream code already null-checks those paths.

3. **Register the SEH callback** instead of plain V1_0 `setCallback`:
   `HwParcel` transact code **15** (`sehSetCallback`) on
   `IBiometricsFace.asBinder()`, interface token
   `vendor.samsung.hardware.biometrics.face@2.0::ISehBiometricsFace`,
   `writeStrongBinder(converter.asBinder())`. Fall back to V1_0
   `setCallback` on any failure. Save the daemon binder in a static
   (`sHidlDaemon`) for extension transacts.
   Spoof the converter's identity so the HAL talks SEH to it:
   `interfaceDescriptor()` → `…@2.0::ISehBiometricsFaceClientCallback`,
   `interfaceChain()`/`getHashChain()` declare the SEH interface first
   (hash bytes from the HAL's `ISehBiometricsFaceClientCallback.hal`).

4. **Handle SEH callback codes** at the top of the converter's
   `onTransact` (before the V1_0 packed-switch), codes verified for face:
   - `8` onPreviewUpdated: embedded buffer (NV21 w/h/format in parcel)
     → draw (step 5).
   - `9` onAuthenticated: read `enrollmentId:int`, `hat:vec<uint8>` →
     `id != 0` ? `onAuthenticationSucceeded(id, HAT)` (pad HAT to 69
     bytes) : `onAuthenticationFailed()`. **This is what makes unlock
     actually succeed** — the V1_0 path converts matches to failures.
   - `10` onPreviewFrame: `HidlMemory` + w/h/format/rotation → draw.
   Reply with `writeStatus(0); send()` on the reply parcel.

5. **Preview drawing:** enroll client stashes its preview `Surface` in a
   static (`sPreviewSurface`, cleared in `destroy()`/`stopHalOperation()`).
   Converter `drawPreviewFrame(bytes,w,h,format,rotation)`: NV21
   `YuvImage`→JPEG→`BitmapFactory`, then `Surface.lockCanvas`, matrix
   (translate −centre, rotate, mirror-scale −1/1, aspect scale,
   translate to centre), `drawBitmap`, `unlockCanvasAndPost`. All
   exceptions swallowed — preview must never break enrollment.

6. **Extension transacts:** `callSehNoArgTx(code)` helper (interface
   token + transact on `sHidlDaemon`, return first int32 or −1).
   Wire `ISessionWrapper.loadTA/unloadTA` null-SEH fallthroughs to
   codes `0x14`/`0x15`. Guard `resetLockout` against null HAT in the
   adapter (zeroed 69-byte array) — post-unlock reset clients run
   with null tokens and only catch `RemoteException` (NPE = reboot).

## Pitfalls (all hit for real)

- `git apply` run manually inside a repo subdir **silently skips**
  patches (exit 0, "Skipped patch") unless `--directory=<decode>` is
  given — always verify the *built jar* (baksmali: `getSamsungSession`/
  `instance-of` present), not just build exit codes.
- A patch file ending mid-line (truncated final context blank) is
  rejected by `git apply` ("corrupt patch") though GNU `patch` tolerates it.
- `fc_auth_result: 0` = onAuthentication**Failed**; HAL log
  "authenticated" only means the engine finished an attempt.
  Engine status 3 (not recognised) with status-7 ("no face detected")
  floods during blind enroll = positioning, fixed by preview (step 5).
- SemFace auth success path triggers `daemonCancel` whose HIDL cancel
  response arrives as `onError(5)`; with the SEH callback delivering a
  real success+HAT first, the listener is already notified — don't
  reintroduce null-wrapper fallbacks that re-create this race.

## Verification

- Build-style `git apply --check --directory=<decode>` for every patch
  against a *pristine* decode; rebuild jar; baksmali-check new symbols.
- Device: enroll completes **with live preview**, lock→face unlock
  succeeds, `dumpsys face` shows `accept>0`, zero new
  `system_server_crash` dropbox entries, no reboot on enroll/auth.
- Bake proven patches into the platform module
  (`platform/exynos2100/patches/face_hidl/`), restore decode + work_dir
  to pristine after device tests. See `device-test-loop` skill.
