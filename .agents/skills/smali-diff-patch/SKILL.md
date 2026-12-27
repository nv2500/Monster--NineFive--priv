---
name: smali-diff-patch
description: Decompile Java/Smali, compare S26+ SDK37 with r9s base, and generate clean UN1CA/MonsterROM unified .patch files.
---

# Smali Reverse Engineering & Patch Generation Workflow

When asked to port a feature, bypass a hardware check, or modify an APK/JAR (`SystemUI.apk`, `framework.jar`, `services.jar`, `SamsungCamera.apk`, etc.), strictly follow these 4 steps:

## Step 1: Decompile & Inspect Logic in Java First
- Never guess Smali logic blindly. Use `jadx` CLI (`jadx -d /tmp/jadx_out <target_jar_or_apk>`) or `rg` on existing decompiled trees to read the Java source of the target class.
- Identify the exact method signature, parameters, return type, and any Samsung `SemFloatingFeature` / `SystemProperties` checks.

## Step 2: Locate Target Smali & Audit Registers
- Locate the corresponding `.smali` file inside the repo's working directory or decompiled apktool output.
- Before writing any bytecode, inspect the method's `.registers` or `.locals` count:
  - Do NOT overwrite parameter registers (`p0`, `p1`...) unless intended.
  - If introducing a new local variable (e.g., `const/4 v0, 0x1`), verify `v0` is not holding a live object/reference later in the method, or safely increment `.locals` by 1.
- Check Dalvik bytecode rules:
  - `invoke-direct` for constructors (`<init>`) and `private` methods.
  - `invoke-virtual` for standard instance methods; `invoke-static` for static methods.
  - Keep `if-eqz` / `if-nez` jump labels (`:cond_X`, `:goto_X`) unique within the method.

## Step 3: Validate Against MonsterROM Upstream Patches
- Search `unica/patches/` and `target/r9s/patches/` using `rg` to ensure the target class/method is not already patched by MonsterROM (e.g., `KnoxPatch`, `Prophide`, `BluetoothLibraryPatcher`, or QPR2 backports).
- If an existing patch touches the same file, either extend that patch cleanly or ensure line offsets do not conflict.

## Step 4: Output Unified Diff (`.patch`)
- Generate a clean unified diff (`diff -u original.smali modified.smali`) ready to be placed in `target/r9s/patches/<apk_or_jar_name>/` or `unica/patches/`.
- Always include a brief comment header explaining what the patch does and why `r9s` (Exynos 2100) requires it.
