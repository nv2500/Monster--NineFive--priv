# Copyright (c) 2025 Salvo Giangreco
# SPDX-License-Identifier: GPL-3.0-or-later

# SEC Floating Feature configuration file for Galaxy S21 FE 5G (Exynos) (r9s)

# Enable seamless refresh rate feature
SEC_FLOATING_FEATURE_LCD_CONFIG_HFR_MODE=2

# Enable extra brightness feature
SEC_FLOATING_FEATURE_LCD_SUPPORT_EXTRA_BRIGHTNESS=TRUE

# Camera: declare the S26 node-feature versions matching the shipped
# libs (17.5 registers image_codec.samsung.v2 only; without this the
# stock r9s list declares v1 -> dummy codec -> PRO/Food breaks).
SEC_FLOATING_FEATURE_CAMERA_CONFIG_VENDOR_LIB_INFO=ai_clear_zoom.arcsoft.v2,food.samsung.v1,mfhdr.arcsoft.v4,hybridhdr.arcsoft.v1,aebhdr.arcsoft.v1,image_enhance.arcsoft.v1,llhdr.arcsoft.v4,dual_bokeh.samsung.v1_1,swuwdc.arcsoft.v1,super_night.mpi.v2,beauty.samsung.v4,face_landmark.arcsoft.v2_1,facial_attribute.samsung.v1,human_tracking_hand.arcsoft.v4,fr_tracking.arcsoft.v1,single_bokeh.samsung.v2,aimode.samsung.v3,facial_restoration.arcsoft.v1,smart_scan.samsung.v2,selfie_correction.samsung.v2,event_detection.samsung.v2,localtm.samsung.v1_1,image_codec.samsung.v2,high_res.arcsoft.v1,super_resolution.arcsoft.v2_1

# Camera: restrict document scan to solutions the r9s vendor SNAP
# stack can attempt (key is blacklisted in __floating_feature, so
# without this line the S26 extended list ships).
SEC_FLOATING_FEATURE_CAMERA_DOCUMENTSCAN_SOLUTIONS=AI_DEWARPING,SHADOW_REMOVAL
