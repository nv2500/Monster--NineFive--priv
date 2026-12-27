# Project Context: MonsterROM (UN1CA Fork - SDK 37 / One UI 9.5 Port)

## 1. Repository Architecture & Build System
- `buildenv.sh` & `BUILDING.md`: Environment setup, target device selection (`r9s`), and ROM build commands.
- `target/r9s/`: Device-specific configs, stock vendor blobs, overlays, props, sepolicy, and patches for **Galaxy S21 FE (Exynos 2100 / s5e9915 / Mali-G78 MP14)**.
- `platform/`: Common platform sources & patches (ESSI: Galaxy S26+ One UI 9.0/9.5 SDK 37; QSSI: target base).
- `unica/`: Core UN1CA/MonsterROM mods (KnoxPatch, Prophide, BluetoothLibraryPatcher), debloat lists, and global patches.
- `security/`: Global SELinux policy rules.
- `scripts/`: Build automation scripts (`apktool`, `smali`, `erofs`, signing).

## 2. Hard Porting Constraints (`S26+ SDK 37` -> `r9s Exynos 2100`)
- **Vendor vs. ESSI Boundary:** `r9s` boots using stock Exynos 2100 vendor HALs and an older Linux kernel. NEVER overwrite `r9s` vendor HAL binaries (Camera, Audio, RIL, Fingerprint, HWC) blindly with S26+ binaries.
- **Subsystem Rules for `r9s`:**
  - **Camera:** Keep `libexynoscamera3` & stock `r9s` Camera HAL intact. Fix `SamsungCamera` crashes by patching Java/Smali checks or disabling unsupported S26+ keys in `floating_feature.xml`.
  - **Biometrics:** `r9s` uses an **optical** UDFPS sensor (not ultrasonic). Preserve optical HBM/UDFPS overlays and HAL interfaces.
  - **Graphics & NPU:** Account for Mali-G78 MP14 DDK limits and Exynos 2100 NPU (`eden`) limitations when auditing One UI 9.5 blur, shaders, or on-device Galaxy AI features.
- **Smali Patching Rules:**
  - Always inspect decompiled Java logic via `jadx` before writing Smali patches.
  - Output clean unified diffs (`.patch`) inside `target/r9s/patches/` or `unica/patches/` so changes survive upstream syncs.
  - Audit `.locals` / `.registers` counts carefully before introducing or modifying register assignments (`v0`, `p1`, etc.).

## 3. Installed Reverse Engineering CLI Toolchain
All tools below are installed in `$PATH` on Ubuntu 26 and ready for direct execution:
- `jadx`: Decompile APK/JAR to Java (`jadx -d tmp_re/<name> <file> --no-res`).
- `aapt2` & `apkanalyzer`: Inspect `AndroidManifest.xml`, permissions, resource IDs, and DEX structures.
- `baksmali` & `smali`: Disassemble/assemble `.dex` bytecode to verify syntax.
- `rg` (ripgrep) & `fd`: Fast search across `tmp_re/`, `target/r9s/`, `platform/`, and `unica/`.
- `readelf` / `nm` / `strings`: Audit ELF dependencies (`readelf -d`) and undefined symbols (`nm -D -u`) in `.so` libraries.
- `xmlstarlet` & `jq`: Query and validate `floating_feature.xml` and JSON configs.

## 4. Workspace & Custom Skills
- **Temporary Workspace:** Store all extracted APKs, decompiled trees (`tmp_re/`), and device logs (`tmp_logs/`) inside ignored temp folders. NEVER commit `tmp_re/` or `tmp_logs/` to Git.
- **Available Project Skills (`.agents/skills/`):**
  - `/logcat-triage`: Diagnose Android 17 / Exynos 2100 crashes, tombstones, and HAL errors.
  - `/hal-shim-audit`: Audit S26+ features against `r9s` hardware/VNDK limits.
  - `/smali-diff-patch`: Decompile, compare, and generate unified `.patch` files for Smali.
  - `/sepolicy-fix`: Convert `avc: denied` logs into minimal `.te` SELinux rules.
