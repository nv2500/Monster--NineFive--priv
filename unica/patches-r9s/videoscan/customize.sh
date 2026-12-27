source "$SRC_DIR/scripts/utils/common_utils.sh"
source "$SRC_DIR/scripts/utils/module_utils.sh"
source "$SRC_DIR/scripts/utils/smali_utils.sh"

# VideoScan 9.5 (S26) MediaContextAnalyzer declares the new JNI API
# (nativeInit/nativeDeinit/nativeFileBasedStart/...), but the work
# dir ships the r9s-stock libcontextanalyzer_jni.media.samsung.so
# exporting only the old API (nativeStart/nativeRelease/...), so
# deinit throws UnsatisfiedLinkError and kills videoscan. Ship the
# matched S26 pair from the source firmware; deps of
# libmediacontextanalyzer (libauto-reframing-arm64-v8a,
# libvideo-highlight-arm64-v8a) are already in the work dir.
ADD_TO_WORK_DIR "$SOURCE_FIRMWARE" "system" "system/lib64/libcontextanalyzer_jni.media.samsung.so" 0 0 644 "u:object_r:system_lib_file:s0"
ADD_TO_WORK_DIR "$SOURCE_FIRMWARE" "system" "system/lib64/libmediacontextanalyzer.so" 0 0 644 "u:object_r:system_lib_file:s0"
