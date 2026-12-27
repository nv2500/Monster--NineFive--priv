---
name: hal-shim-audit
description: Audit S26+ One UI 9.5 features against Galaxy S21 FE Exynos 2100 (r9s) hardware, kernel, and VNDK limits.
---

# Hardware & HAL Compatibility Audit (`S26+ SDK 37` -> `r9s Exynos 2100`)

Use this skill when porting subsystems or evaluating why a feature fails on `r9s`:

## Hardware & Firmware Baseline for `r9s`
- **SoC / GPU:** Exynos 2100 (`s5e9915` / `universal2100`) + ARM Mali-G78 MP14.
- **Vendor / Kernel Gap:** `r9s` runs an older Linux kernel (4.19/5.x generation) and legacy HIDL/early-AIDL vendor HALs, whereas S26+ (Exynos 2600 / Snapdragon) runs modern AIDL HALs and newer kernel interfaces.

## Subsystem Audit Checklist
When auditing any feature or directory in `target/r9s/`, verify these 6 critical points:
1. **Graphics & Display (HWC / Mali-G78):**
   - Check Vulkan renderer flags, Live Blur (`SF_EFFECTS`), and AOD transition animations. Older Mali-G78 DDK blobs may fail on S26+ HWUI/Skia shaders unless downgraded or configured via `ro.hwui.*` / `debug.sf.*` props.
2. **Camera (`SamsungCamera` & Exynos Camera HAL3):**
   - S26+ One UI 9.5 camera-control styling and AI features rely on newer `libexynoscamera3` / CameraX / Samsung camera extensions. Audit `floating_feature.xml` (`SEC_FLOATING_FEATURE_CAMERA_*`) to disable unsupported S26 sensors/modes while keeping basic photo/video/portrait functional.
3. **Biometrics (Optical UDFPS):**
   - `r9s` uses an optical under-display fingerprint sensor (`biometrics.fingerprint`), not S26+'s ultrasonic sensor. Verify `SystemUI` UDFPS icon positioning, HBM (High Brightness Mode) sysfs paths, and fingerprint HAL version.
4. **Audio & RIL (Shannon Modem):**
   - Keep `r9s` stock RIL (`libril`, `secril`) and Audio HAL (`audio.primary.universal2100.so`) intact; block S26+ audio spatial/AI post-processing libs that expect newer DSP/NPU firmware.
5. **Galaxy AI & NPU (`Eden` / On-device models):**
   - Exynos 2100 NPU lacks the TOPS and instruction set for S26+ on-device LLM/vision models. Route supported features to cloud processing or stub out local NPU checks in `floating_feature.xml`.
6. **VNDK & Linking:**
   - Check `ld.config.txt` / linker namespaces for any S26+ system binary trying to link against missing `r9s` vendor `.so` libraries; recommend shims (`libshim_*.so`) only when a missing symbol cannot be patched out in Smali.
