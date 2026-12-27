source "$SRC_DIR/scripts/utils/common_utils.sh"
source "$SRC_DIR/scripts/utils/module_utils.sh"
source "$SRC_DIR/scripts/utils/smali_utils.sh"


LOG "- Fixing services.jar buid failed."

# /home/kl2500/Documents/github/MonsterROM/out/target/r9s/apktool/system/framework/
# services.jar/smali_classes2/com/android/server/utils/WatchedSparseBooleanMatrix.smali

if [ "$TARGET_CODENAME" = "r9s" ] && \
        [[ "$SOURCE_PLATFORM_SDK_VERSION" =~ ^[0-9]+$ ]] && [ "$SOURCE_PLATFORM_SDK_VERSION" -ge 37 ]; then
    FRAMEWORK_APKTOOL_DIR="$APKTOOL_DIR/system/framework/services.jar"
    SECURITY_EVENT_PRIMARY_DIR="$FRAMEWORK_APKTOOL_DIR/smali_classes2/com/android/server/utils"
    SECURITY_EVENT_SECONDARY_DIR="$FRAMEWORK_APKTOOL_DIR/smali_classes3/com/android/server/utils"
    SECURITY_EVENT_CLASSES=(
        "WatchedSparseBooleanMatrix.smali"
    )

    if [ -f "$SECURITY_EVENT_PRIMARY_DIR/WatchedSparseBooleanMatrix.smali" ]; then
        LOG "- Moving WatchedSparseBooleanMatrix to services.jar classes2 to avoid the primary dex reference limit"
        mkdir -p "$SECURITY_EVENT_SECONDARY_DIR"
        for f in "${SECURITY_EVENT_CLASSES[@]}"; do
            if [ -f "$SECURITY_EVENT_PRIMARY_DIR/$f" ]; then
                if [ -e "$SECURITY_EVENT_SECONDARY_DIR/$f" ]; then
                    LOGE "Refusing to overwrite existing framework class: $SECURITY_EVENT_SECONDARY_DIR/$f"
                    return 1
                fi
                mv -- "$SECURITY_EVENT_PRIMARY_DIR/$f" "$SECURITY_EVENT_SECONDARY_DIR/$f"
            fi
        done
    fi

    unset FRAMEWORK_APKTOOL_DIR SECURITY_EVENT_PRIMARY_DIR SECURITY_EVENT_SECONDARY_DIR SECURITY_EVENT_CLASSES f
fi