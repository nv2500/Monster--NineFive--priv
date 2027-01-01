APPLY_PATCH "system" "system/framework/framework.jar" \
    "$MODPATH/framework.jar/0001-Introduce-PlayIntegrityHooks.patch"
APPLY_PATCH "system" "system/framework/framework.jar" \
    "$MODPATH/framework.jar/0002-Write-spoofed-Build-fields-through-Unsafe.patch"
SMALI_PATCH "system" "system/framework/framework.jar" \
    "smali/android/app/Instrumentation.smali" "replace" \
    'newApplication(Ljava/lang/Class;Landroid/content/Context;)Landroid/app/Application;' \
    'return-object p0' \
    '    invoke-static {p1}, Lio/mesalabs/unica/PlayIntegrityHooks;->setProps(Landroid/content/Context;)V\n\n    return-object p0' \
    > /dev/null
SMALI_PATCH "system" "system/framework/framework.jar" \
    "smali/android/app/Instrumentation.smali" "replace" \
    'newApplication(Ljava/lang/ClassLoader;Ljava/lang/String;Landroid/content/Context;)Landroid/app/Application;' \
    'return-object p0' \
    '    invoke-static {p3}, Lio/mesalabs/unica/PlayIntegrityHooks;->setProps(Landroid/content/Context;)V\n\n    return-object p0' \
    > /dev/null
# One UI 9.5 (SDK 37) services.jar classes2 sits at the 64K method-reference
# limit (65536 with the settings patches alone); the ATMS hook below would
# overflow it. Relocate NotificationManagerService (with its synthetic
# lambdas/inner classes) to classes3, mirroring the framework.jar dex moves
# in unica/mods/keybox and unica/mods/settings. Class descriptors unchanged.
DECODE_APK "system" "system/framework/services.jar" || return 1
NMS_PRIMARY_DIR="$APKTOOL_DIR/system/framework/services.jar/smali_classes2/com/android/server/notification"
NMS_SECONDARY_DIR="$APKTOOL_DIR/system/framework/services.jar/smali_classes3/com/android/server/notification"
if [ -f "$NMS_PRIMARY_DIR/NotificationManagerService.smali" ]; then
    LOG "- Moving NotificationManagerService to services.jar classes3 to avoid the classes2 dex reference limit"
    mkdir -p "$NMS_SECONDARY_DIR"
    for f in "$NMS_PRIMARY_DIR"/NotificationManagerService*.smali; do
        [ -f "$f" ] || continue
        if [ -e "$NMS_SECONDARY_DIR/$(basename "$f")" ]; then
            LOGE "Refusing to overwrite existing services class: $NMS_SECONDARY_DIR/$(basename "$f")"
            return 1
        fi
        mv -- "$f" "$NMS_SECONDARY_DIR/"
    done
fi
unset NMS_PRIMARY_DIR NMS_SECONDARY_DIR f

APPLY_PATCH "system" "system/framework/services.jar" \
    "$MODPATH/services.jar/0001-Introduce-PlayIntegrityHooks.patch"

if [ ! -f "$APKTOOL_DIR/system/framework/framework.jar/smali_classes6/io/mesalabs/unica/KeyboxImitationHooks.smali" ]; then
    SMALI_PATCH "system" "system/framework/framework.jar" \
        "smali_classes6/io/mesalabs/unica/PlayIntegrityHooks.smali" "return" \
        'shouldBlockKeyAttestation()Z' 'true'
fi
