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
REMAINING COSMETIC: whole screen looks dimmer and Eye Comfort
Shield is not temporarily disabled during capture prep
(DisplayAdjustmentManager onOpticalUdfpsStarted path in
SemUdfpsOpticalHelper Lambda1 classIds 1/2 not observed firing;
mask overlay dim (a7 alpha) is by design while mask is up).
SecSettings 0001 patch is apply+assemble-verified only, not yet
device-tested. Module `disable` file removed 2026-12-28.
