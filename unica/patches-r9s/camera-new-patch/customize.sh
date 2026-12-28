source "$SRC_DIR/scripts/utils/common_utils.sh"
source "$SRC_DIR/scripts/utils/module_utils.sh"
source "$SRC_DIR/scripts/utils/smali_utils.sh"

# MODPATH="$SRC_DIR/unica/patches/camera"

# DELETE_FROM_WORK_DIR "system" "system/priv-app/SamsungCamera"
# DELETE_FROM_WORK_DIR "system" "system/priv-app/SingleTakeService"
# ADD_TO_WORK_DIR "$MODPATH" "system" "system/priv-app/SamsungCamera/SamsungCamera.apk" 0 0 644 "u:object_r:system_file:s0"
# ADD_TO_WORK_DIR "$MODPATH" "system" "system/priv-app/SingleTakeService/SingleTakeService.apk" 0 0 644 "u:object_r:system_file:s0"
# ADD_TO_WORK_DIR "$MODPATH" "system" "system/cameradata/singletake/service-feature.xml" 0 0 644 "u:object_r:system_file:s0"


DECODE_APK "system" "system/priv-app/SamsungCamera/SamsungCamera.apk"

# Super-night MPI pair: keep the stock r9s libAIQSolution_MPI +
# libMultiFrameProcessing30 from the target assembly (already in
# system/lib64; the r9s MPI dlopens both from /system/lib64, and
# the SwIsp wrapper/core shipped below completes the set).
# The S26 pair cannot work on r9s, in three successive ways:
# (1) S26 MPI dlopens MFP30 from hardcoded /vendor/lib64/...,
#     which the camera app (system namespace) cannot load on r9s:
#     Initialize fails, engine pointer null, and
#     SetProperty(0x205040) (setSupportHybridCapture, first night
#     frame) dereferences it unguarded -> SIGSEGV
#     (23_12-08-22-45_622). Same-length path patch to /system/lib64/
#     plus shipping S26 MFP30 there fixes that step.
# (2) With the path patched, S26 MPI's SetPropertyValue(0x12e9d2)
#     aborts at Initialize_SWISP: r9s sensor name is not in
#     MFP30's SWISP-supported list, GetPropertyValue returns <1,
#     and the /vendor SwIsp wrapper does not exist on r9s/S26,
#     so the capture-info forward (which resizes the per-frame
#     Config vector) never happens and setInputData's vector::at()
#     throws uncaught std::out_of_range. Forcing
#     persist.aiq.aimfp=0 skips SWISP and forwards.
# (3) Even then, S26 libMultiFrameProcessing30 contains ~4467 SVE
#     instructions (FilterGraph VecOps auto-vectorized for
#     Exynos 2500); Exynos 2100 has no SVE, so first AddFrame ->
#     BayerMFP::initialize -> Pipeline::finalize SIGILLs on
#     `ptrue p0.d`. The S26 MFP30 can never process a frame here.
# Stock r9s pair on device (2026-12-23): first night capture
# succeeded (valid JPEG, no crash), a later capture in the same
# session crashed again in libSwIsp_core DLISP_process <-
# processSWISP <- AiqWrapper::Process (tombstone_22, same
# signature as tombstone_18). Root cause: DLISP_process calls
# SnapSessionImpl::Execute (session from CreateSnapSession in
# DLISP_core_init, stored unchecked at DLISPCore+0x20) and
# dereferences its second out-vector unchecked; when the Snap
# session was never successfully opened (handle [session+0xa8]
# still -1 — session is created/opened per processSWISP frame),
# Execute returns error without writing the out-param and the
# stale/zero stack slot is dereferenced (ldr x22,[x8] at
# DLISP_process+6440). Not a BufferData/swISPMeta field.
# Skipping SWISP via a wrapper no-op patch was also tested and
# removed (MPI then waits minutes for SWISP completion that
# never comes; finals never finalize). Patch 0010 (smali RAW
# bypass, enabled) makes this pair reliable instead: MPI RAW
# processing is skipped entirely and the maker saves the HAL
# draft JPEG immediately. Patch 0008 remains as safety net.
# Remove any stale S26 MFP30 vendor copy from earlier module
# versions in a reused work dir:
DELETE_FROM_WORK_DIR "vendor" "lib64/libMultiFrameProcessing30.camera.samsung.so"
# EVAL "echo \"libAIQSolution_MPI.camera.samsung.so\" >> \"$WORK_DIR/system/system/etc/public.libraries-camera.samsung.txt\""
# echo "system/lib64/libAIQSolution_MPI.camera.samsung.so 0 0 644 capabilities=0x0" >> "$WORK_DIR/configs/fs_config-system"
# echo "/system/lib64/libAIQSolution_MPI\.camera\.samsung\.so u:object_r:system_lib_file:s0" >> "$WORK_DIR/configs/file_context-system"
# remove extra one?!
DELETE_FROM_WORK_DIR "system" "system/lib64/libAIQSolution_MPISingleRGB40.camera.samsung.so"

# Use the stock r9s camera-feature.xml, not the S26+ donor file copied into
# the work dir by default. The S26+ file makes Camera 17.5 offer S26 sensor
# sizes/features (front 4000x3000 / sensor-crop 3056x2296, 8K camcorder maps,
# HLG/APV) that the Exynos 2100 HAL cannot configure: switching to Video
# fails with stream buffer errors and the front camera stays black
# (20_12-19-47-52 / 20_12-19-50-04, no Java crash). Keys present only in the
# S26+ file are safely absent on r9s: 17.5 defaults them off.
# Then match r9s resolutions to Camera 17.5: 17.5 dd/m2 has no
# 6528x4896-class front high-resolution sizes and no 3648x1684 / 3216x1484
# front full-ratio sizes declared by stock r9s; dd/m2.j() throws
# "getResolution : argument is invalid" from bg.k/bc.x static init
# (crash 20_12-00-52-26). Drop the front high-resolution keys
# (SUPPORT_FRONT_HIGH_RESOLUTION=false, as on S26 stock) and map the front
# full-ratio sizes to the closest sizes present in the 17.5 enum.
# Saving-notification FGS icon (saving_notification, 0x7f080e38) is a
# Samsung SPR sprite (.bmp with "SPR\0" magic), whose decoder is not
# present in this framework build: posting it from
# NotificationService.c() throws BadForegroundServiceNotificationException
# ("Couldn't create icon") and kills the camera process whenever a
# long-processing capture (night) shows the saving notification
# (crash 27_12-21-45-08_256). Same SPR-vs-PNG issue as SingleTake's
# stat_notify_camera. The post-processing progress notification icon
# (ic_ppp_notification, 0x7f080bd9, posted by PostProcessNotification /
# PostProcessorLoggingService as notification id 100) fails the same
# way: it ships as a vector drawable, which this framework's
# StatusBarIcon cannot instantiate (first seen in FOOD mode,
# 27_12-21-53-42_531 follow-up). Replace both drawables with the
# framework ic_menu_camera PNG (same resource ids).
CAMERA_BOOTSTRAP_PNG="$WORK_DIR/system/system/framework/framework-res.apk"
CAMERA_DECODE_DRAWABLE_DIR="$APKTOOL_DIR/system/priv-app/SamsungCamera/SamsungCamera.apk/res/drawable"
if [ -f "$CAMERA_BOOTSTRAP_PNG" ] && [ -d "$CAMERA_DECODE_DRAWABLE_DIR" ]; then
    LOG "- Replacing SPR saving_notification / vector ic_ppp_notification icons with PNG"
    python3 - "$CAMERA_BOOTSTRAP_PNG" "$CAMERA_DECODE_DRAWABLE_DIR" << 'EOF'
import sys, zipfile, glob, os
fw_apk, drawable_dir = sys.argv[1], sys.argv[2]
with zipfile.ZipFile(fw_apk) as zf:
    entries = [n for n in zf.namelist() if n.endswith("/ic_menu_camera.png")]
    data = zf.read(entries[0])
for name in ("saving_notification", "ic_ppp_notification"):
    for f in glob.glob(drawable_dir + "/" + name + ".*"):
        os.remove(f)
    with open(drawable_dir + "/" + name + ".png", "wb") as f:
        f.write(data)
EOF
else
    LOGW "framework-res.apk or decode drawable dir not found; keeping SPR icon"
fi
unset CAMERA_BOOTSTRAP_PNG CAMERA_DECODE_DRAWABLE_DIR

CAMERA_FEATURE_FILE="$WORK_DIR/system/system/cameradata/camera-feature.xml"
TARGET_CAMERA_FEATURE_FILE="$SRC_DIR/target/$TARGET_CODENAME/camera/camera-feature.xml"
if [ -f "$CAMERA_FEATURE_FILE" ]; then
    if [ -f "$TARGET_CAMERA_FEATURE_FILE" ]; then
        LOG "- Using stock r9s camera-feature.xml for Camera 17.5"
        EVAL "cp -a \"$TARGET_CAMERA_FEATURE_FILE\" \"$CAMERA_FEATURE_FILE\""
    else
        LOGW "Target camera-feature.xml not found, keeping the donor file: $TARGET_CAMERA_FEATURE_FILE"
    fi
    LOG "- Matching r9s camera-feature.xml resolutions to Camera 17.5"
    EVAL "sed -i '/name=\"FRONT_CAMERA_RESOLUTION_SUPER_RESOLUTION\"/d; /name=\"FRONT_CAMERA_RESOLUTION_HIGH_RESOLUTION_16BY9\"/d; /name=\"FRONT_CAMERA_RESOLUTION_HIGH_RESOLUTION_1BY1\"/d; /name=\"FRONT_CAMERA_RESOLUTION_HIGH_RESOLUTION_FULL_RATIO\"/d' \"$CAMERA_FEATURE_FILE\""
    EVAL "sed -i 's/name=\"FRONT_CAMERA_RESOLUTION_FULL_RATIO\" value=\"3648x1684\"/name=\"FRONT_CAMERA_RESOLUTION_FULL_RATIO\" value=\"3392x1564\"/' \"$CAMERA_FEATURE_FILE\""
    EVAL "sed -i 's/name=\"FRONT_CAMERA_SENSOR_CROP_RESOLUTION_FULL_RATIO\" value=\"3216x1484\"/name=\"FRONT_CAMERA_SENSOR_CROP_RESOLUTION_FULL_RATIO\" value=\"3056x1412\"/' \"$CAMERA_FEATURE_FILE\""
    EVAL "sed -i 's/snapshot-size=\"3648x1684\"/snapshot-size=\"3392x1564\"/' \"$CAMERA_FEATURE_FILE\""
    # 17.5 derives BACK_CAMERA_RESOLUTION_HIGH_RESOLUTION (and
    # SUPPORT_BACK_HIGH_RESOLUTION) from BACK_CAMERA_RESOLUTION_SUPER_RESOLUTION,
    # which stock r9s does not declare for the back camera. Without it the
    # BACK_CAMERA_PICTURE_SIZE_TOGGLE_MENU entry is never built (v3/a.Q),
    # yet tb/t still requests it unconditionally, and bg.k.a() throws
    # Resources$NotFoundException at startup (20_12-20-55-08). Declare the
    # r9s native back capture size (4000x3000, registered 12MP in 17.5) as
    # the back super resolution; ULTRA stays absent so MULTI stays off.
    EVAL "sed -i 's|\\(<local name=\"BACK_CAMERA_RESOLUTION_4BY3_LARGE\"[^>]*/>\\)|\\1\\n    <local name=\"BACK_CAMERA_RESOLUTION_SUPER_RESOLUTION\" value=\"4000x3000\" />|' \"$CAMERA_FEATURE_FILE\""
    # The HIGH_RESOLUTION_<ratio> siblings must carry the r9s native sizes
    # too: ui/i0 maps picture-size index 2 (high) through them, and a missing
    # entry makes m2.f("") = -1, which crashes ui/d.j1() when the 12M toggle
    # is tapped in 16:9/1:1/full ratio (20_12-21-55-38). High == normal size
    # on r9s (single native sensor resolution), so toggling is a no-op.
    EVAL "sed -i 's|\\(<local name=\"BACK_CAMERA_RESOLUTION_16BY9_LARGE\"[^>]*/>\\)|\\1\\n    <local name=\"BACK_CAMERA_RESOLUTION_HIGH_RESOLUTION_16BY9\" value=\"4000x2252\" />|' \"$CAMERA_FEATURE_FILE\""
    EVAL "sed -i 's|\\(<local name=\"BACK_CAMERA_RESOLUTION_1BY1_LARGE\"[^>]*/>\\)|\\1\\n    <local name=\"BACK_CAMERA_RESOLUTION_HIGH_RESOLUTION_1BY1\" value=\"2992x2992\" />|' \"$CAMERA_FEATURE_FILE\""
    EVAL "sed -i 's|\\(<local name=\"BACK_CAMERA_RESOLUTION_FULL_RATIO\"[^>]*/>\\)|\\1\\n    <local name=\"BACK_CAMERA_RESOLUTION_HIGH_RESOLUTION_FULL_RATIO\" value=\"4000x1848\" />|' \"$CAMERA_FEATURE_FILE\""
    # SingleTake: 17.5 only captures master frames periodically when
    # SUPPORT_SINGLE_TAKE_BURST_CAPTURE is set, otherwise it waits for
    # HAL event-finder/RM results that the r9s HAL never returns, so
    # a session yields just the preview-derived videos (live log:
    # "Capture Frames processed: 0", "event finder result did not
    # comes in 2000ms", only _01/_99.mp4 written). Declare the S26
    # burst/single-lens/slow-mo/filtered-video keys on r9s single
    # main lens; MULTI_CAMERA stays absent (stock r9s behavior).
    EVAL "sed -i 's|\\(<local name=\"SUPPORT_SINGLE_TAKE_HIGHLIGHT_VIDEOS\"[^>]*/>\\)|\\1\\n    <local name=\"SUPPORT_SINGLE_TAKE_BURST_CAPTURE\" value=\"true\" />|' \"$CAMERA_FEATURE_FILE\""
    EVAL "sed -i 's|\\(<local name=\"SUPPORT_SINGLE_TAKE_HIGHLIGHT_VIDEOS\"[^>]*/>\\)|\\1\\n    <local name=\"SUPPORT_SINGLE_TAKE_DYNAMIC_SLOW_MO\" value=\"true\" />|' \"$CAMERA_FEATURE_FILE\""
    EVAL "sed -i 's|\\(<local name=\"SUPPORT_SINGLE_TAKE_HIGHLIGHT_VIDEOS\"[^>]*/>\\)|\\1\\n    <local name=\"SUPPORT_SINGLE_TAKE_FILTERED_VIDEOS\" value=\"true\" />|' \"$CAMERA_FEATURE_FILE\""
    EVAL "sed -i 's|\\(<local name=\"SUPPORT_SINGLE_TAKE_HIGHLIGHT_VIDEOS\"[^>]*/>\\)|\\1\\n    <local name=\"SINGLE_TAKE_USING_SINGLE_LENS_ONLY\" value=\"true\" />|' \"$CAMERA_FEATURE_FILE\""
fi
unset CAMERA_FEATURE_FILE TARGET_CAMERA_FEATURE_FILE

# Action classifier: ship the target TF runtime matching the r9s-stock
# libVideoClassifier already in the work dir (SingleTake dynamic viewing).
ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/lib64/libtensorflowLite2_11_0_dynamic_camera.so" 0 0 644 "u:object_r:system_lib_file:s0"

# SingleTakeService (S26) references libFacialBasedSelfieCorrection; the
# ARM64-only source firmware omits it, so ship the r9s stock library
# (deps libOpenCv/libBeauty_v4 already in the work dir).
ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/lib64/libFacialBasedSelfieCorrection.camera.samsung.so" 0 0 644 "u:object_r:system_lib_file:s0"

# other camera libs
# Add Polarr libs
ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/etc/public.libraries-polarr.txt" 0 0 644 "u:object_r:system_file:s0"
ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/lib64/libPolarrSnap.polarr.so" 0 0 644 "u:object_r:system_lib_file:s0"
ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/lib64/libYuv.polarr.so" 0 0 644 "u:object_r:system_lib_file:s0"

# Add 360 lite libs
DELETE_FROM_WORK_DIR "system" "system/lib64/libdualcam_portraitlighting_gallery_360.so"
ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/lib64/libdualcam_portraitlighting_gallery_360_lite.so" 0 0 644 "u:object_r:system_lib_file:s0"

# Add Snap libs
ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/etc/public.libraries-snap.samsung.txt" 0 0 644 "u:object_r:system_file:s0"
ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/lib64/libeden_wrapper_system.so" 0 0 644 "u:object_r:system_lib_file:s0"
DELETE_FROM_WORK_DIR "system" "system/lib64/libenn_wrapper_system.so"
ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/lib64/libsecuresnap_aidl.snap.samsung.so" 0 0 644 "u:object_r:system_lib_file:s0"
ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/lib64/libsnap_aidl.snap.samsung.so" 0 0 644 "u:object_r:system_lib_file:s0"

# Add camera libs
ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/lib64/libFacialStickerEngine.arcsoft.so" 0 0 644 "u:object_r:system_lib_file:s0"
ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/lib64/libFood.camera.samsung.so" 0 0 644 "u:object_r:system_lib_file:s0"
EVAL "echo \"libFood.camera.samsung.so\" >> \"$WORK_DIR/system/system/etc/public.libraries-camera.samsung.txt\""
ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/lib64/libFoodDetector.camera.samsung.so" 0 0 644 "u:object_r:system_lib_file:s0"
EVAL "echo \"libFoodDetector.camera.samsung.so\" >> \"$WORK_DIR/system/system/etc/public.libraries-camera.samsung.txt\""
ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/lib64/libLocalTM_pcc.camera.samsung.so" 0 0 644 "u:object_r:system_lib_file:s0"
# ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/lib64/libMultiFrameProcessing30.camera.samsung.so" 0 0 644 "u:object_r:system_lib_file:s0"
# ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/lib64/libMultiFrameProcessing30Tuning.camera.samsung.so" 0 0 644 "u:object_r:system_lib_file:s0"

# this 2 libs are related to night mode
# ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/lib64/libSwIsp_core.camera.samsung.so" 0 0 644 "u:object_r:system_lib_file:s0"
# ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/lib64/libSwIsp_wrapper_v1.camera.samsung.so" 0 0 644 "u:object_r:system_lib_file:s0"

# NOTE: an entry patch making dlispWrapper::processSWISP a
# no-op (mov w0,wzr; ret) was tested 2026-12-23 and removed:
# MPI then waits minutes for SWISP completion signals that
# never come — temp JPEGs complete but finals never finalize
# (Gallery pending spinner). Patch 0010 below (smali/) bypasses
# MPI RAW processing entirely, so SWISP is never invoked and
# the maker saves the HAL draft JPEG immediately.
ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/lib64/libFaceRestoration.camera.samsung.so" 0 0 644 "u:object_r:system_lib_file:s0"
ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/saiv/facerestoration/settings.json" 0 0 644 "u:object_r:system_file:s0"
# Stock r9s portrait chain. The S26 libsrib/PortraitSolution set left in
# the base copy crashes front portrait two ways: libsrib_CNNInterface
# memset overflow in the humanaware Timer thread (dims from the S26
# app exceed the fixed mask buffer), and FaceRestoration::get null
# deref via ArcFaceRestoNode. Rear portrait works on the stock chain.
# Stock CNNInterface also needs the memset in SRIBCnnCLATNet::
# checkForErrors (file offset 0x78930, bl memset) NOPed: it zeroes
# w*h*2 for app-supplied dims into a 384x384x2 allocation; the CNN
# run fills the buffer afterwards. Device-verified 2026-12-28.
ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/lib64/libsrib_CNNInterface.camera.samsung.so" 0 0 644 "u:object_r:system_lib_file:s0"
ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/lib64/libsrib_humanaware_engine.camera.samsung.so" 0 0 644 "u:object_r:system_lib_file:s0"
ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/lib64/libPortraitSolution.camera.samsung.so" 0 0 644 "u:object_r:system_lib_file:s0"
ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/lib64/libBeauty_v4.camera.samsung.so" 0 0 644 "u:object_r:system_lib_file:s0"
SRIB_CNN="$WORK_DIR/system/system/lib64/libsrib_CNNInterface.camera.samsung.so"
if [ -f "$SRIB_CNN" ]; then
    LOG "- NOPing CLATNet checkForErrors memset in stock libsrib_CNNInterface (front portrait overflow)"
    python3 - "$SRIB_CNN" << 'EOF'
import struct, sys
path = sys.argv[1]
data = bytearray(open(path, "rb").read())
off = 0x78930  # SRIBCnnCLATNet::checkForErrors+0x7c: bl memset@plt
old = struct.unpack_from("<I", data, off)[0]
assert old == 0x94020124, f"unexpected instruction {old:#x} at {off:#x}; refusing to patch"
struct.pack_into("<I", data, off, 0xD503201F)  # nop
open(path, "wb").write(data)
EOF
else
    LOGW "libsrib_CNNInterface not found; skipping CLATNet memset patch"
fi
unset SRIB_CNN
ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/lib64/libfacialrestoration.arcsoft.so" 0 0 644 "u:object_r:system_lib_file:s0"
ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/lib64/libhigh_dynamic_range.arcsoft.so" 0 0 644 "u:object_r:system_lib_file:s0"
ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/lib64/libhigh_res.arcsoft.so" 0 0 644 "u:object_r:system_lib_file:s0"
EVAL "echo \"libhigh_res.arcsoft.so\" >> \"$WORK_DIR/system/system/etc/public.libraries-arcsoft.txt\""
ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/lib64/libhumantracking.arcsoft.so" 0 0 644 "u:object_r:system_lib_file:s0"
ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/lib64/libhumantracking_util.camera.samsung.so" 0 0 644 "u:object_r:system_lib_file:s0"
ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/lib64/libimage_enhancement.arcsoft.so" 0 0 644 "u:object_r:system_lib_file:s0"
ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/lib64/liblow_light_hdr.arcsoft.so" 0 0 644 "u:object_r:system_lib_file:s0"
ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/lib64/libsuperresolution.arcsoft.so" 0 0 644 "u:object_r:system_lib_file:s0"
EVAL "echo \"libsuperresolution.arcsoft.so\" >> \"$WORK_DIR/system/system/etc/public.libraries-arcsoft.txt\""
ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/lib64/libsuperresolution_wrapper_v2.camera.samsung.so" 0 0 644 "u:object_r:system_lib_file:s0"
EVAL "echo \"libsuperresolution_wrapper_v2.camera.samsung.so\" >> \"$WORK_DIR/system/system/etc/public.libraries-camera.samsung.txt\""
ADD_TO_WORK_DIR "$TARGET_FIRMWARE" "system" "system/lib64/libveengine.arcsoft.so" 0 0 644 "u:object_r:system_lib_file:s0"

