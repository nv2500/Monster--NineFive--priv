source "$SRC_DIR/scripts/utils/common_utils.sh"
source "$SRC_DIR/scripts/utils/module_utils.sh"
source "$SRC_DIR/scripts/utils/smali_utils.sh"

# crash_dump64 (Android 17 debuggerd) intermittently calls openat2,
# which is absent from crash_dump.arm64.policy (only openat is
# allowed): the seccomp filter kills it with SIGSYS (syscall 221).
# Allow openat2 in both crash_dump policies; on the r9s 5.4 kernel
# openat2 is absent, so bionic falls back to openat after ENOSYS.
# Note the effective crash_dump filter may be compiled-in (see
# ll/NOTES.md #3); this patch is harmless for file-based consumers.
for ST_CRASHDUMP_POLICY in "$WORK_DIR/system/system/etc/seccomp_policy/crash_dump.arm64.policy" "$WORK_DIR/system/system/etc/seccomp_policy/crash_dump.arm.policy"; do
    if [ -f "$ST_CRASHDUMP_POLICY" ] && ! grep -q "^openat2:" "$ST_CRASHDUMP_POLICY"; then
        LOG "- Allowing openat2 in $(basename "$ST_CRASHDUMP_POLICY")"
        EVAL "sed -i '/^openat: 1/a openat2: 1' \"$ST_CRASHDUMP_POLICY\""
    fi
done
unset ST_CRASHDUMP_POLICY
