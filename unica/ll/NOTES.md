# Known issues to fix later (from newcrashed.log, 2026-12-22)

## #2 com.samsung.videoscan UnsatisfiedLinkError — FIXED (ll/videoscan)
`java.lang.UnsatisfiedLinkError: No implementation found for int
com.sec.mediasolution.MediaContextAnalyzer.nativeDeinit()` on
BackgroundThread.

- Root cause: work dir shipped the r9s-stock
  `libcontextanalyzer_jni.media.samsung.so` (old JNI API:
  nativeStart/nativeRelease/...) while VideoScan 9.5 Java declares
  the new API (nativeInit/nativeDeinit/...). Only 3/18 declared
  natives existed in the shipped lib.
- Fix: `unica/patches-r9s/videoscan/` ships the matched S26 pair
  (libcontextanalyzer_jni + libmediacontextanalyzer) from
  $SOURCE_FIRMWARE. Verified on device: 18/18 natives present,
  test-mode scan start/stop completes with no UnsatisfiedLinkError.
- Rechecked 2026-12-27 (crash 27_12-21-39-53_209, same nativeDeinit
  signature): the videoscan module DID run in the Dec-27 build
  (make_rom log lines 1125-1127), but `unica/mods/paradigm` runs
  after patches-r9s and overwrote both libs with the A56 pair
  (log lines 1387-1388). On r9s the paradigm else-branch always
  runs: platform/exynos2100 has no runtime/component.sh defining
  the "mca" component, so RUNTIME_HAS_COMPONENT is false. Fixed
  paradigm/customize.sh to ship the $SOURCE_FIRMWARE (S26) pair
  in that branch (A56 models/libvideo-highlight kept; simulation
  verified S26 md5s land). videoscan module kept (now redundant
  but idempotent). Symbol audit vs the 20 declared natives:
  S26 lib missing 0, A56/stock lib missing 16. S26 pair also
  pushed to device directly (stock backups in
  /data/local/tmp/*.bak-stock); next full ROM build bakes it in.

## #3 SIGSYS seccomp kills (syscall 221 = openat2) — PARTIAL
`Fatal signal 31 (SIGSYS), code 1 (SYS_SECCOMP), syscall 221` in
com.android.phone (FasDbHanderThre thread) and intermittently in
crash_dump64 ("crash_dump helper failed to exec, or was killed").

Findings (2026-12-22):
- Kernel 5.4 lacks openat2 (ENOSYS), but seccomp kills first because
  openat2 is absent from the allowlists.
- `ll/seccomp` module adds `openat2: 1` to the shipped
  crash_dump.arm64/arm .policy files (harmless; may help file-based
  consumers like mediaextractor/mediacodec).
- BUT crash_dump's effective filter appears compiled-in: bind-mounting
  an empty policy over the APEX copy
  (/apex/com.android.media/etc/seccomp_policy/crash_dump.arm64.policy)
  did not change behavior, and tombstones are still written
  completely despite the helper SIGSYS. Real fix = regenerate
  debuggerd/libseccomp_policy arrays with openat2 (external/seccomp-policy
  generate.sh) — not available as buildable source in this repo.
- com.android.phone dies from the zygote-generated app filter
  (compiled-in libseccomp_policy lists; S26 .so also lacks openat2).
  Caller is a direct openat2 user (likely Rust std in FasDb), not
  bionic open(). Proper fix likewise needs libseccomp_policy regen.
- Deferred: needs seccomp-policy source rebuild or a zygote patch;
  revisit if phone restarts become user-visible.

## #4 Camera 17.5.02.1 post-update crashes (PRO / Night / Food) — FIXED (patches-r9s/camera-new-patch 0018/0019/0020 + icon swap)
Verified on device 2026-12-27; device APK md5 74c2401f... (pre-fix
backup /data/local/tmp/SamsungCamera.apk.bak-pro0018). All three
share the image_codec v1-vs-v2 fleet mismatch (r9s VENDOR_LIB_INFO
declares image_codec.samsung.v1; 17.5 only knows v2):

- PRO: ProPhotoMaker init dies in dummyInitialize() -> 0018 no-op
  override in ImageCodecDummyNode (pass-through OK: PRO input is
  already encoded).
- Night: saving FGS icon saving_notification is an SPR sprite ->
  customize.sh swaps it for framework ic_menu_camera.png.
  Post-processing icon ic_ppp_notification (id=100) is a vector ->
  same PNG swap; NOTE: SystemUI icon cache serves the stale
  vector until reboot (saving_notification PNG worked immediately,
  ic_ppp_notification needed a reboot to take effect).
- Food: YUV_420_888 reaches SEFInterface.e() -> AssertionError
  (0019: return input buffer on unsupported format; .locals 4->5,
  fresh local v4 - p1 is a StringBuilder by then, and v10 is out
  of range). But that alone writes raw YUV to a .jpg: the ENCODER
  chain (SecFilterNode -> ImageCodecNodeBase -> SefNode) needs the
  REAL codec. 0020: NodeFeatureUtil.c() falls back to
  IMAGE_CODEC_SAMSUNG_V2 for ImageCodecNodeBase when the snapshot
  has no entry (Class-to-Class equals via const-class; a
  String-name compare never matches). Shipped
  libimagecodec.quram.so already matches S26 (work_dir md5 =
  SM-S947B), and NodeFactory.b() falls back to dummy if the real
  node fails to construct. Verified: V2/SecImageCodecNode encodes
  YUV->JPEG; outputs PIL-verify, 4000x3000, Samsung trailer
  present (Camera_Capture_Mode_Info/Food). PRO mode unaffected
  (0018+0020 coexist; real codec now also serves PRO).

## #5 Document Scan SIGILL (STLURB/RCpc) — MITIGATED (document_scan enabled + patch 0021 guard)
Crash 27_12-22-35-47_895: SIGILL ILL_ILLOPC at 0x1902001f (STLURB,
ARMv8.3 RCpc store-release) in pristine S26
libDocRectifyWrapper.camera.samsung.so, from
nativeInitializeTaskListSingleScanAnim on ScanManagerBack thread.
Exynos 2100 (ARMv8.2) lacks RCpc. 12 STLUR sites in the lib.
Fix: removed mods-r9s/document_scan `disable` file and pushed its
pre-patched libs (source/patch_release_stores.py thunks each site
to plain STLR; 0 sites remain, exports identical 56/56). Device
verified: SIGILL gone, native init completes. Stock backups in
/data/local/tmp/*.bak-docscan.
REMAINING BLOCKER (feature cannot execute): S26
libDeepDocRectify opens deep_dewarp_cnn.onnx via SNAP ->
"Snap wrapper openSnap error = 1" on r9s vendor SNAP ->
initialize returns res:false. Stock r9s libDeepDocRectify
instead: init res:true, but execute SIGSEGVs in vendor
libsnap_compute OnnxNet::Forward (GetOutputTensorInfo null) +
Dewarper::outputReshapeChannelLast. S26 vendor info points to
an NPU tflite (eden NPU unsuitable). .sni descriptor path
tested on device: SNAP rejects it identically (error=1).
MITIGATION (patch 0021 in camera-new-patch): null-guard at
ScanManager.requestSingleScan (androidx/media3/common/util/e
case 15) before Bitmap.copy on the kg/b.e() result, which is
null by design on init failure. Verified on device
(APK md5 96038486...): guard fired 3x over ~3 min, pid stable,
0 FATAL/SIGILL; normal PHOTO capture finalizes (PIL OK
4000x3000); scan-rectified captures silently skip saving
instead of crashing. Device state: patched wrapper libs +
S26 DeepDocRectify (.bak-s26 backup), pre-0021 APK backup
/data/local/tmp/SamsungCamera.apk.bak-0020. NOTE device
vendor doc_rectifier_cnn.info was truncated to 0 bytes during
the .sni experiment (vendor dm snapshot ENOSPC); currently
bind-mounted from /data/local/tmp/docinfo_restore (190B,
correct content) — ROM vendor image unaffected; drop the
bind or reflash vendor to normalize. True Document Scan
execution needs vendor SNAP/model work (newer SNAP service
or .sni compiled for r9s SNAP).

## #6 Optical FOD (unica/patches/optical-fod) — FIXED, device-verified
Enroll UI showed but holding a finger on the circle did nothing
(no illumination, no capture). Four stacked causes, fixed in the
module patches (all apply build-style against project decodes):
1. services 0002 (new): S26 SemUdfpsFodDispatcher passes
   requestId 0; BiometricSchedulerOperation.isMatchingRequestId(0)
   failed for the HIDL enroll client (requestId 2) ->
   "onPointerDown received during client: null". Patch the
   getCurrentClientIfMatches runnable: requestId 0 = current
   client (cmp-long; branching on a long low half is a
   VerifyError). Stock r9s passed the real requestId.
2. framework 0001: map HIDL sensor type 2 -> sensorType 3
   (isOpticalType) + Characteristics.getSensorType 3->2. Without
   it BiometricSetting mIsOptical=false, brightness bundle unread
   (B=0.0), mask stays dark.
3. BiometricSetting 0002 (new): handleOnFodTouchDown queued the
   light action until isEnabledHbm() (actual_mask_brightness!=0);
   on this panel/SF combo actual stays 0 -> never queued action
   ran. Bypass the gate (nop the pending branch).
4. SystemUI 0001 fixes: CentralSurfacesImpl.start() hunk used
   v9/v10 but v9 (ShadeSurface) is live across the insertion ->
   use v10/v11 (was the black-screen/crash cause); canned-unlock
   lambda hunk used p0 which by then holds UnlockRoute -> use
   the v0 controller copy; addMaskViewForOpticalFpSensor used
   wrong package com.android.systemui.keyguard.* for 4 field
   refs (real: com.android.keyguard.*) -> NoClassDefFoundError
   at keyguard show.
Verified on device via pushed jars/APKs (backups
/data/local/tmp/*.bak-fod*): boot OK, enroll completes,
pattern unlock OK, fingerprint unlock OK (accept increments),
no FATAL/VerifyError.
REMAINING (investigated 2026-12-28, live AOD log fod-aod.log):
whole screen dim+warm while fingerprint icon displayed; AOD
unlock inconsistent (works in bright ambient, fails in dark).
Root cause chain (all verified in logs/code):
- DisplayAdjustmentManager DOES fire: BioSet cmd7 sub0 ->
  handleBioSysOpticalControl -> onOpticalUdfpsStarted (tint
  controllers locked, getMatrix()=identity); mDNIe
  setNightModeBlock(true->false) + "DDI setNightMode:false,
  index:11, str:(0 11)" + BLF disable=true all fire at mask
  show. Eye Comfort (system blue_light_filter=1, QS tile
  toggles tint visibly) still appears warm during icon
  display — remaining tint path not isolated (sysfs node
  reads "0 10" with tint ON, "0 11" at rest DOZE; manual
  sysfs write "1 11" produced NO tint, so node first field
  is not an enable flag; S26 setNightMode has no
  DisplayAiqeManager.setBlueLightFilterMode call unlike
  stock r9s).
- Dim screen: UdfpsMaskWindow.updateBackgroundColor sets a
  black overlay with alpha=getAlphaMaskLevel(platform,
  fpNit)/255 capped 0.93. Platform brightness read from
  /sys/class/lcd/panel/device/backlight/panel/brightness
  via FileObserver (vendor.display.enable_brightness_drm_prop
  unset on r9s -> DRM-prop path off). At mask show the file
  reads 0 -> alpha 0.93 flash; then 56-82 -> alpha 0.61-0.69.
  Stock-identical logic: on stock the panel driver boosts
  actual brightness to mask_brightness (486=max) for the
  mask window and the alpha compensates. Here
  actual_mask_brightness stays 0 always (HBM=0 in every
  BioSet log line) because the S26 SF/HWC combo never
  triggers the r9s driver mask mode (mask window lp flags
  incl. sem private flag 0x20000000 are stock-identical).
  Net: perceived brightness = platform*(1-alpha) = dim.
- AOD: capture success tracks panel brightness (ambient):
  bright ambient (82+) works, dark ambient (56 / 0-flash)
  fails/times out. AOD tap -> DisplayLimitState works;
  HAL captures (vendor 10002/10003/10005) succeed in ~0.3s
  when brightness suffices. Sensor gets panel light only —
  no boost exists in this combo.
FIXED + device-verified 2026-12-28 (user-approved combo;
stock r9s comparison done first — mask alpha math, BLF
disable logic, night-mode sysfs format "0 11", mask lp
flags and SemFpOpticalClient lifecycle are all
stock-identical; the ONLY mechanistic difference is the
driver mask-brightness boost that stock SF/HWC triggers
and S26 SF/HWC does not):
5. BioSet 0003 (UdfpsMaskWindow): brightness 0 -> invalid
   (0x7f default, was alpha 0.93 flash); mask alpha cap
   0.93f -> 0 (no dim overlay at icon display); new
   mScreenBrightness field applied as LayoutParams
   .screenBrightness when >0 — turnOnLightSource (touch
   down) sets 1.0 + updateViewLayout (WM override works
   in ON state), turnOffLightSource clears. Overrides are
   ignored in DOZE, hence (6).
6. services 0003: in semBioSysUiRequest cmd8 acquire
   (BioSet touch-down), save panel brightness, write
   mask_brightness (486) to backlight sysfs, post new
   MonsterBoostRunnable (ExtImpl inner class) re-writing
   every 30ms x40 (~2s; SF/DPC reapplies within ~100ms
   and the driver ramps slowly, one-shot writes measured
   useless), then restore saved value. cmd8 release also
   restores if it arrives. (First attempt in
   SemFpOpticalClient.start with a mask-lifecycle
   one-shot write failed: VerifyError from clobbering the
   live session-command register, and SF overwrote the
   write within ~100ms anyway.)
Residual: warm tint during icon display persists (node
rewritten to "0 10" after the "0 11" block; all Java
paths stock-identical — SF/driver application side).
Capture brightness now reaches 486 in both ON (WM
override) and DOZE (sysfs pulse); unlock succeeds in
dark ambient; brief ~2s flash at touch (user accepted
after shortening from ~4.6s). Patches apply-checked
build-style + re-apply byte-identical vs tested decode.
REGIONAL REVISION 2026-12-28 (device-verified): stock
r9s has NO hardware LHBM (FF LOCAL_HBM=0 +
SELFMASK_VERSION=0 on stock and S26; no local_hbm /
lhbm_mode_set sysfs node on device) — its regional
effect is software: global mask boost + alpha
compensation + LightSourceView circle. Rev2 attempt
(restore stock alpha formula + boost at mask-show)
still flashed surroundings ~3x platform and flashed
the lockscreen pre-touch — rejected. Final shipped
form: BioSet 0003 alpha select (0.97 while boost
active, else 0; no boost/dim at icon display), WM
override 0.5 applied AFTER alpha at touch-down only;
services 0003 saved-brightness made static +
monsterRestoreBoost() called from
SemFingerprintAuthenticationClient.onAuthenticated
(restore at auth completion kills the post-unlock
splash; pulse keeps running otherwise ~2s). Verified:
AOD lights circle only, dark unlock OK; ON flash
halved (above-mask keyguard layers still brighten
briefly during capture, stock-like; WM0.5 test
accept=9 reject=2); auth-complete restore in logs.
Patches regenerated vs pristine fw files, scratch
apply + byte-identical verified, build-style
apply-check OK on pristine decodes (decodes restored
pristine, work_dir jars restored services 31cf26ac /
BioSet eae8e0cb; device runs equivalent test builds
services d84e4b65 incl. face bridge, BioSet 0d02b188).
SecSettings 0001 patch is apply+assemble-verified only, not
yet device-tested. Module `disable` file removed 2026-12-28.

## #7 SystemUI plugin dexopt context discarded by ART — DEFERRED (revisit on stable One UI 9.5)
Found via CyberK report (2026-12-28); device-tested, fix
attempted and abandoned (see below). Current base is One UI
9.5 beta 3.5-era; recheck when Samsung ships stable 9.5.
Claim: Samsung loads SystemUI plugins (LockStar, QuickStar,
NavStar, MultiStar, AOD, facewidget...) in a way Android
doesn't support, so ART discards their precompiled code and
re-verifies/interprets them on every SystemUI start.
VERIFIED, mechanism precisely:
- Both loader sites hand-roll `new PathClassLoader(...)`
  instead of `ClassLoaderFactory`:
  `PluginInstance$PluginFactory.createClassLoader()` (AOSP
  side) and `SPluginManagerImpl.getClassLoader()` (Samsung
  side), each parented on a custom `ClassLoaderFilter`.
- The filter is the fatal part, worse than the hand-rolled
  PCL: ART native `CreateInfoFromClassLoader` requires every
  loader in the chain to be exact-class PCL/DLC/InMemory
  (subclasses rejected); one custom loader -> context
  creation fails -> oat rejected. PMS-side
  `DexoptUtils.processContextForDexLoad` likewise returns
  null on any invalid loader name -> context never recorded
  -> bgdexopt never compiles a SystemUI-context oat.
- Evidence: LockStar oat is compiled speed-profile for its
  own app context (oatdump classpath PCL[]{sharedlibs});
  own process maps base.art, SystemUI maps only base.apk
  (no odex/vdex/art). `--secondary-dex` produces nothing.
Attempted fix (device-tested 2026-12-28, then reverted):
factory loader via
`ClassLoaderFactory.createClassLoader(dex, lib, parent,
"dalvik.system.PathClassLoader", null, null)` (name is the
FQCN on this ART, not "PCL"; 6-arg invoke needs
invoke-static/range; SPlugin site needs .locals 4->7) with
parent = SystemUI's real app classloader (valid PCL chain,
interface identity preserved). Result: LockStar base.vdex
mapped in SystemUI (quickened dex finally usable) — but
dropping the filter breaks plugins that bundle R8-obfuscated
kotlin/androidx, since parent-first resolution binds them to
host copies:
- AODService: NoSuchFieldError kotlin.Unit.a (host: INSTANCE)
  — shimmed by adding alias field `a` to SystemUI kotlin/Unit
  (initialized to the singleton); AOD then loaded.
- Next cascade: AODService VerifyError (its obfuscated
  androidx.lifecycle.j vs host MutableLiveData split-brain);
  LockStar: NoSuchMethodError LazyKt.lazy. Each shim reveals
  the next skew — whack-a-mole, not shippable.
- Delegate-last alternative also dead: plugins bundle the
  interface classes themselves (com.android.systemui.plugins.*
  / splugins.* present in their dexes), so child-first loads
  split-identity copies -> ClassCastException.
Conclusion: no clean fix until plugins ship without bundled
obfuscated libs (or ART tolerates custom filter loaders).
Device restored to stock SystemUI (89613880...), decode
pristine, no repo changes. REVISIT on stable One UI 9.5:
re-decompile AODService/LockStar and check (a) loader sites
unchanged?, (b) kotlin/androidx still bundled+obfuscated?
(/Unit field name/, LazyKt presence). If Samsung de-obfuscated
or de-bundled, re-apply the factory+de-filter patch above
(Unit.a shim may still be needed) and verify via
/proc/<sysui>/maps (plugin vdex/odex mapped) + plugin load
logs. Test artifacts (may be stale): /tmp/opencode/systemui-clf/.
