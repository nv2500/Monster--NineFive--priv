DECODE_APK "system" "system/priv-app/SecSettings/SecSettings.apk"

LOG_STEP_IN "- Adding MonsterROM Settings"

# SamsungPropsHooks (framework.jar 0002) needs init() once per process to
# learn the calling package; hook both Instrumentation.newApplication paths.
SMALI_PATCH "system" "system/framework/framework.jar" \
    "smali/android/app/Instrumentation.smali" "replace" \
    'newApplication(Ljava/lang/Class;Landroid/content/Context;)Landroid/app/Application;' \
    'invoke-virtual {p0, p1}, Landroid/app/Application;->attach(Landroid/content/Context;)V' \
    '    invoke-virtual {p0, p1}, Landroid/app/Application;->attach(Landroid/content/Context;)V\n\n    invoke-static {p1}, Lio/mesalabs/unica/SamsungPropsHooks;->init(Landroid/content/Context;)V' \
    > /dev/null
SMALI_PATCH "system" "system/framework/framework.jar" \
    "smali/android/app/Instrumentation.smali" "replace" \
    'newApplication(Ljava/lang/ClassLoader;Ljava/lang/String;Landroid/content/Context;)Landroid/app/Application;' \
    'invoke-virtual {p0, p3}, Landroid/app/Application;->attach(Landroid/content/Context;)V' \
    '    invoke-virtual {p0, p3}, Landroid/app/Application;->attach(Landroid/content/Context;)V\n\n    invoke-static {p3}, Lio/mesalabs/unica/SamsungPropsHooks;->init(Landroid/content/Context;)V' \
    > /dev/null

# 2500 ROM version
SET_PROP "system" "ro.artisanrom.version" "$ROM_VERSION"
SET_PROP "system" "ro.unica.version" "$ROM_VERSION"
SET_PROP "system" "ro.artisanrom.target" "$TARGET_CODENAME"
SET_PROP "system" "ro.unica.codename" "Miracle"
SET_PROP "system" "ro.artisanrom.official" "$ROM_IS_OFFICIAL"

# Dynamically patch SecSettings
# - Add missing/non-xml files in place
# - Patch existing files
#   - Use the first line of the file to tell sed how to apply the rest of the content
#   - Exception made for files under *res/values* where the "resources" tag gets nuked
while IFS= read -r f; do
    f="${f//$MODPATH\/SecSettings.apk\//}"

    if [ ! -f "$APKTOOL_DIR/system/priv-app/SecSettings/SecSettings.apk/$f" ] || \
            [[ "$f" != *".xml" ]]; then
        LOG "- Adding \"$f\" to /system/system/priv-app/SecSettings.apk"
        EVAL "mkdir -p \"$(dirname "$APKTOOL_DIR/system/priv-app/SecSettings/SecSettings.apk/$f")\""
        EVAL "cp -a \"$MODPATH/SecSettings.apk/${f//\$/\\$}\" \"$APKTOOL_DIR/system/priv-app/SecSettings/SecSettings.apk/${f//\$/\\$}\""
    else
        LOG "- Patching \"$f\" in /system/system/priv-app/SecSettings.apk"
        if [[ "$f" == *"res/values"* ]]; then
            PATCH_INST="/<\/resources>/i"
            CONTENT="$(sed -e "/?xml/d" -e "/resources>/d" "$MODPATH/SecSettings.apk/$f")"
        else
            PATCH_INST="$(head -n 1 "$MODPATH/SecSettings.apk/$f")"
            CONTENT="$(tail -n +2 "$MODPATH/SecSettings.apk/$f")"
        fi
        CONTENT="$(sed -e "s/\"/\\\\\"/g" -e "s/\\$/\\\\$/g" -e "s/ /\\\ /g" -e 's/\\n/\\\\n/g' <<< "$CONTENT")"
        CONTENT="$(sed -E ':a;N;$!ba;s/\r{0,1}\n/\\n/g' <<< "$CONTENT")"
        EVAL "sed -i \"$PATCH_INST $CONTENT\" \"$APKTOOL_DIR/system/priv-app/SecSettings/SecSettings.apk/$f\""
    fi
done < <(find "$MODPATH/SecSettings.apk" -type f)

# Expose the renderer toggle on devices that do not default to Vulkan.
if [[ "$(GET_PROP "ro.hwui.use_vulkan")" != "true" ]]; then
    SET_PROP "system" "persist.sys.unica.vulkan" "false"
fi

unset PATCH_INST CONTENT

# The r9s One UI 9.5 framework exceeds the primary dex reference limit in SecurityEvent.
# Keep the event and its synthetic Parcelable.Creator together in a secondary dex.
if [ "$TARGET_CODENAME" = "r9s" ] && \
        [[ "$SOURCE_PLATFORM_SDK_VERSION" =~ ^[0-9]+$ ]] && [ "$SOURCE_PLATFORM_SDK_VERSION" -ge 37 ]; then
    FRAMEWORK_APKTOOL_DIR="$APKTOOL_DIR/system/framework/framework.jar"
    SECURITY_EVENT_PRIMARY_DIR="$FRAMEWORK_APKTOOL_DIR/smali/android/app/admin"
    SECURITY_EVENT_SECONDARY_DIR="$FRAMEWORK_APKTOOL_DIR/smali_classes7/android/app/admin"
    SECURITY_EVENT_CLASSES=(
        "SecurityLog\$SecurityEvent.smali"
        "SecurityLog\$SecurityEvent\$1.smali"
    )

    if [ -f "$SECURITY_EVENT_PRIMARY_DIR/SecurityLog\$SecurityEvent.smali" ]; then
        LOG "- Moving SecurityLog.SecurityEvent to framework.jar classes7 to avoid the primary dex reference limit"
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

LOG_STEP_OUT
