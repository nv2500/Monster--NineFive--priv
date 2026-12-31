# One UI 9.5 (SDK 37) framework: the keybox hooks land in classes4
# (KeyStore2 + IKeystore* Stub$Proxy), which already sits at the 64K
# method-reference limit. Relocate TelephonyManager (with its synthetic
# lambdas/inner classes) to classes7 to free headroom, mirroring the
# SecurityLog$SecurityEvent move in unica/mods/settings/customize.sh.
# The class descriptors are unchanged; only their dex container differs.
if [ -n "$SOURCE_PLATFORM_SDK_VERSION" ] && \
        [[ "$SOURCE_PLATFORM_SDK_VERSION" =~ ^[0-9]+$ ]] && \
        [ "$SOURCE_PLATFORM_SDK_VERSION" -ge 37 ]; then
    DECODE_APK "system" "system/framework/framework.jar" || return 1
    FRAMEWORK_APKTOOL_DIR="$APKTOOL_DIR/system/framework/framework.jar"
    TELEPHONY_PRIMARY_DIR="$FRAMEWORK_APKTOOL_DIR/smali_classes4/android/telephony"
    TELEPHONY_SECONDARY_DIR="$FRAMEWORK_APKTOOL_DIR/smali_classes7/android/telephony"

    if [ -f "$TELEPHONY_PRIMARY_DIR/TelephonyManager.smali" ]; then
        LOG "- Moving TelephonyManager to framework.jar classes7 to avoid the classes4 primary dex reference limit"
        mkdir -p "$TELEPHONY_SECONDARY_DIR"
        for f in "$TELEPHONY_PRIMARY_DIR"/TelephonyManager*.smali; do
            [ -f "$f" ] || continue
            if [ -e "$TELEPHONY_SECONDARY_DIR/$(basename "$f")" ]; then
                LOGE "Refusing to overwrite existing framework class: $TELEPHONY_SECONDARY_DIR/$(basename "$f")"
                return 1
            fi
            mv -- "$f" "$TELEPHONY_SECONDARY_DIR/"
        done
    fi

    unset FRAMEWORK_APKTOOL_DIR TELEPHONY_PRIMARY_DIR TELEPHONY_SECONDARY_DIR f
fi
