---
name: logcat-triage
description: Analyze Android 17 / One UI 9.5 bootloops, SystemUI crashes, and Exynos 2100 HAL errors from logcat dumps.
---

# Logcat Crash & Bootloop Triage (S21 FE Exynos `r9s`)

When provided with a `logcat` file, snippet, or tombstone, execute this diagnostic sequence:

## Step 1: Extract Fatal Signatures
Filter the log for high-priority failure patterns:
1. `FATAL EXCEPTION` / `AndroidRuntime` (Java/Smali crashes).
2. `UnsatisfiedLinkError` / `NoSuchMethodError` / `NoSuchFieldError` / `ClassNotFoundException` (SDK 37 API mismatch or missing S26+ JNI/libs).
3. `SIGSEGV` / `SIGABRT` / `DEBUG` tombstones (Native C++ crashes in `surfaceflinger`, `cameraserver`, `audioserver`, `hwcomposer`).
4. `avc: denied` (SELinux denials blocking Exynos 2100 vendor services).
5. `ServiceManager: Waiting for service` or `init: Control message: Could not find` (Dead/missing HIDL or AIDL HALs).

## Step 2: Map to `r9s` Architecture
- **Vendor vs. System Boundary:** Determine whether the crash originates from the S26+ ESSI (`system` / `system_ext` / `product`) or the `r9s` vendor partition (Exynos 2100 / Mali-G78 MP14 / Android 14-15 stock vendor blobs).
- **Exynos-Specific Culprits:** Check for Exynos NPU/Eden (`npu_run_wlock`, `eden`), Exynos MFC/codec (`libExynosOMX`, `c2.exynos`), or Samsung LSI Camera HAL (`libexynoscamera3.so`) mismatches.

## Step 3: Trace to Repository & Propose Fix
- Use `rg` across `target/r9s/`, `platform/`, and `unica/` to locate the exact prop, overlay, debloat rule, or Smali file responsible.
- Provide the exact fix (prop override, `.smali` patch, library shim, or `floating_feature.xml` toggle) and explain how to verify it.
