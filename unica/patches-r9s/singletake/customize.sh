source "$SRC_DIR/scripts/utils/common_utils.sh"
source "$SRC_DIR/scripts/utils/module_utils.sh"
source "$SRC_DIR/scripts/utils/smali_utils.sh"

# SingleTakeService (S26) adaptations for r9s, split out of the camera
# module so SingleTake fixes can be tested without rebuilding
# SamsungCamera. Smali patches under smali/ are applied by
# apply_modules.sh after this script; DECODE_APK makes make_rom
# rebuild+resign the apk with the swapped libs/icon below.
#
# SingleTakeService SmartCrop: ship the r9s-stock libfixsal +
# libengine_salient_smartCrop-jni pair inside the S26 apk. When
# SmartCrop init fails, initSalientSmartCrop destroys the object
# without clearing the fixSalObj global, and the unconditional
# native deinit in EngineSalientSmartCrop.k() then dereferences the
# freed object and segfaults (singletake.log: pc in
# deinitSalientSmartCrop, fault on "Engine I..." string bytes read
# as a vptr; see smali 0001 for the Java-side guard). The r9s pair exports
# the same JNI names and inits against the stock
# /vendor/etc/singletake/SmartCrop/SmartCrop.tflite in the work dir.
# Decoding here makes make_rom rebuild+resign the apk with the
# swapped libs in lib/arm64-v8a/.
DECODE_APK "system" "system/priv-app/SingleTakeService/SingleTakeService.apk"
if [ -z "$TARGET_FIRMWARE_PATH" ]; then TARGET_FIRMWARE_PATH="$(cut -d "/" -f 1 -s <<< "$TARGET_FIRMWARE")_$(cut -d "/" -f 2 -s <<< "$TARGET_FIRMWARE")"; fi
ST_DECODE_DIR="$APKTOOL_DIR/system/priv-app/SingleTakeService/SingleTakeService.apk"
ST_R9S_APK="$FW_DIR/$TARGET_FIRMWARE_PATH/system/system/priv-app/SingleTakeService/SingleTakeService.apk"
if [ -f "$ST_R9S_APK" ] && [ -d "$ST_DECODE_DIR/lib/arm64-v8a" ]; then
    LOG "- Swapping r9s SmartCrop libs into SingleTakeService"
    python3 - "$ST_R9S_APK" "$ST_DECODE_DIR/lib/arm64-v8a" << 'EOF'
import sys, zipfile
apk_path, out_dir = sys.argv[1], sys.argv[2]
for name in ("libfixsal.so", "libengine_salient_smartCrop-jni.so"):
    with zipfile.ZipFile(apk_path) as zf:
        data = zf.read("lib/arm64-v8a/" + name)
    with open(out_dir + "/" + name, "wb") as f:
        f.write(data)
EOF
else
    LOGW "r9s SingleTakeService.apk or decode lib dir not found; keeping S26 SmartCrop libs"
fi

# The foreground-service notification icon (stat_notify_camera,
# id 1010) is a Samsung SPR sprite (.bmp with "SPR\0" magic), whose
# decoder is not present in this framework build: posting it throws
# BadForegroundServiceNotificationException ("Couldn't create icon")
# and kills the service on every SingleTake attempt. Replace the
# drawable with the framework ic_menu_camera PNG (same resource id).
ST_BOOTSTRAP_PNG="$WORK_DIR/system/system/framework/framework-res.apk"
if [ -f "$ST_BOOTSTRAP_PNG" ] && [ -d "$ST_DECODE_DIR/res/drawable" ]; then
    LOG "- Replacing SPR stat_notify_camera icon with PNG"
    python3 - "$ST_BOOTSTRAP_PNG" "$ST_DECODE_DIR/res/drawable" << 'EOF'
import sys, zipfile, glob, os
fw_apk, drawable_dir = sys.argv[1], sys.argv[2]
with zipfile.ZipFile(fw_apk) as zf:
    entries = [n for n in zf.namelist() if n.endswith("/ic_menu_camera.png")]
    data = zf.read(entries[0])
for f in glob.glob(drawable_dir + "/stat_notify_camera.*"):
    os.remove(f)
with open(drawable_dir + "/stat_notify_camera.png", "wb") as f:
    f.write(data)
EOF
else
    LOGW "framework-res.apk or decode drawable dir not found; keeping SPR icon"
fi
unset ST_DECODE_DIR ST_R9S_APK ST_BOOTSTRAP_PNG

# Match service-feature.xml to r9s: pet detection on (stock r9s true;
# the S26 donor file sets it false), and drop the AIFRC key the r9s
# HAL does not provide. UNIHAL_RM_SUPPORTED stays true: it gates
# creation of the RM-data surface whose per-frame scores the
# best-moment selectors read (clarity/exposure/blink); without it
# RMScores is always null. SUPPORT_DISTORTION_CORRECTION stays
# absent (= false).
ST_SERVICE_FEATURE_FILE="$WORK_DIR/system/system/cameradata/singletake/service-feature.xml"
if [ -f "$ST_SERVICE_FEATURE_FILE" ]; then
    LOG "- Matching r9s service-feature.xml for SingleTakeService"
    EVAL "sed -i 's/name=\"SUPPORT_PET_DETECTION\" value=\"false\"/name=\"SUPPORT_PET_DETECTION\" value=\"true\"/' \"$ST_SERVICE_FEATURE_FILE\""
    EVAL "sed -i '/name=\"USE_AIFRC_FOR_DYNAMIC_VIDEO\"/d' \"$ST_SERVICE_FEATURE_FILE\""
fi
unset ST_SERVICE_FEATURE_FILE

# The S26 floating feature carries "singletake.capture.support.off",
# which makes SamsungCamera 17.5 compute SUPPORT_SINGLE_TAKE_VIDEO_SNAPSHOT
# = false and run SingleTake in video-only capture type 2: no master
# frames are captured (live log: "Capture Frames processed: 0"), so
# only the preview-derived videos are produced. Dropping the .off
# token selects snapshot capture type 0 (periodic master captures)
# on r9s. BV level stays 0 on the r9s HAL, so the burst type-1 path
# is not taken.
SET_FLOATING_FEATURE_CONFIG "SEC_FLOATING_FEATURE_GALLERY_CONFIG_AI_EXPANSION" "AI_Timelapse,singletake.hidt.support.on,singletake.video_res.config.fhd"

# SingleTakeService runs as platform_app_36, but the stock r9s vendor
# policy only grants the older platform_app_30_0 domain access to
# the Snap HAL service (hal_snap_service find + snap_hidl binder).
# Without it snap_aidl cannot connect ("SELinux denied for service",
# "checkservice failed"), ESTPP detection produces no RM/clarity
# scores, and best-moment selection aborts on a null RMScores.
# Mirror the stock platform_app_30_0 rules for platform_app_36.
ST_VENDOR_POLICY_FILE="$WORK_DIR/vendor/etc/selinux/vendor_sepolicy.cil"
if [ -f "$ST_VENDOR_POLICY_FILE" ]; then
    LOG "- Granting platform_app_36 access to Snap HAL (hal_snap_service/snap_hidl)"
    grep -q "platform_app_36 hal_snap_service" "$ST_VENDOR_POLICY_FILE" || EVAL "echo '(allow platform_app_36 hal_snap_service (service_manager (find)))' >> \"$ST_VENDOR_POLICY_FILE\""
    grep -q "platform_app_36 snap_hidl" "$ST_VENDOR_POLICY_FILE" || EVAL "printf '%s\n' '(allow platform_app_36 snap_hidl (binder (call transfer)))' '(allow platform_app_36 snap_hidl (binder (transfer)))' '(allow snap_hidl platform_app_36 (binder (call transfer)))' '(allow snap_hidl platform_app_36 (binder (transfer)))' >> \"$ST_VENDOR_POLICY_FILE\""
fi
unset ST_VENDOR_POLICY_FILE
