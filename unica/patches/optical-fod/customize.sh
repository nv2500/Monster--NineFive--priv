source "$SRC_DIR/scripts/utils/common_utils.sh"
source "$SRC_DIR/scripts/utils/module_utils.sh"
source "$SRC_DIR/scripts/utils/smali_utils.sh"

# Optical in-display fingerprint support for r9s (Exynos 2100), ported
# from the One UI 8.0 optical_fod patch set
# (unica/patches/product_feature/fingerprint/optical_fod) and
# regenerated against the SM-S947B One UI 9.5 (SDK 37) decodes.
# Smali patches under smali/ are applied by apply_modules.sh after
# this script; the DECODE_APK calls make the decode explicit.
DECODE_APK "system" "system/framework/framework.jar"
DECODE_APK "system" "system/framework/services.jar"
DECODE_APK "system" "system/priv-app/BiometricSetting/BiometricSetting.apk"
DECODE_APK "system_ext" "priv-app/SystemUI/SystemUI.apk"
DECODE_APK "system" "system/priv-app/SecSettings/SecSettings.apk"
