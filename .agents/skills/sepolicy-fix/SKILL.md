---
name: sepolicy-fix
description: Convert SELinux avc: denied logs into clean, minimal sepolicy rules for MonsterROM security/ and target/r9s/.
---

# SELinux Policy Generator (`avc: denied` -> `.te` rules)

When given `avc: denied` lines from `dmesg` or `logcat`, follow these rules:

## Step 1: Parse & Deduplicate Denials
Extract the core fields from every denial:
- `scontext` (Source context, e.g., `u:r:system_server:s0` or `u:r:hal_camera_default:s0`)
- `tcontext` (Target context, e.g., `u:object_r:sysfs_graphics:s0`)
- `tclass` (Target class, e.g., `file`, `dir`, `chr_file`, `hwservice_manager`, `binder`)
- `{ permissions }` (e.g., `{ read write open getattr }`)

## Step 2: Check Existing Policies in Repo
- Search `security/` and `target/r9s/sepolicy/` using `rg` to see if the type or rule already exists or if it is blocked by a `neverallow` rule in AOSP/Samsung SDK 37 plat_sepolicy.

## Step 3: Generate Minimal `allow` Rules
- Group permissions by identical `(scontext, tcontext, tclass)` tuples.
- Format as clean SELinux policy statements:
  `allow <source_type> <target_type>:<tclass> { <merged_permissions> };`
- **Never** suggest broad rules like `permissive` domains or `allow * *:* *` that break Play Integrity / Knox / security posture.
- If a rule violates an AOSP `neverallow` (e.g., `system_server` accessing raw vendor `chr_file` directly), warn the user and propose routing the access through an existing vendor HAL or init property instead.
