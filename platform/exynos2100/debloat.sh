# Copyright (c) 2025 Salvo Giangreco
# SPDX-License-Identifier: GPL-3.0-or-later

# Debloat list for Samsung Exynos 2100 devices (exynos2100)
# - Add entries inside the specific partition containing that file (<PARTITION>_DEBLOAT+="")
# - DO NOT add the partition name at the start of any entry (eg. "/system/dpolicy_system")
# - DO NOT add a slash at the start of any entry (eg. "/dpolicy_system")

# Overlays
SYSTEM_DEBLOAT+="
system/app/WifiRROverlayAppLls
"
PRODUCT_DEBLOAT+="
overlay/SoftapOverlayQC
"

# DevGPUDriver
SYSTEM_DEBLOAT+="
system/priv-app/DevGPUDriver-EX2600
system/priv-app/GameDriver-EX2600
"

# GameDriver
SYSTEM_DEBLOAT+="
system/priv-app/GameDriver-EX2600
"

# more debloat for fitting ext4: only needed when every partition is
# uncompressed. With non-system partitions on EROFS the freed space
# (product+vendor ~1 GB on r9s) makes this unnecessary, so the apps
# stay in system.
if [ "$TARGET_OS_FILE_SYSTEM_TYPE" != "erofs" ]; then
SYSTEM_DEBLOAT+="
system/app/BixbyWakeup
system/app/SamsungTTS
system/app/SketchBook
system/app/UwbTest
system/app/TalkBack
"
SYSTEM_DEBLOAT+="
system/priv-app/Accessibility
system/priv-app/Bixby
system/priv-app/BixbyInterpreter
system/priv-app/SecMyFiles2020
"
fi