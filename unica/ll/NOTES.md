# Known issues to fix later (from newcrashed.log, 2026-12-22)

## #2 com.samsung.videoscan UnsatisfiedLinkError — FIXED (ll/videoscan)
`java.lang.UnsatisfiedLinkError: No implementation found for int
com.sec.mediasolution.MediaContextAnalyzer.nativeDeinit()` on
BackgroundThread.

- Root cause: work dir shipped the r9s-stock
  `libcontextanalyzer_jni.media.samsung.so` (old JNI API:
  nativeStart/nativeRelease/...) while VideoScan 9.5 Java declares
  the new API (nativeInit/nativeDeinit/...). Only 3/18 declared
  natives existed in the shipped lib.
- Fix: `unica/ll/videoscan/` ships the matched S26 pair
  (libcontextanalyzer_jni + libmediacontextanalyzer) from
  $SOURCE_FIRMWARE. Verified on device: 18/18 natives present,
  test-mode scan start/stop completes with no UnsatisfiedLinkError.

## #3 SIGSYS seccomp kills (syscall 221 = openat2) — PARTIAL
`Fatal signal 31 (SIGSYS), code 1 (SYS_SECCOMP), syscall 221` in
com.android.phone (FasDbHanderThre thread) and intermittently in
crash_dump64 ("crash_dump helper failed to exec, or was killed").

Findings (2026-12-22):
- Kernel 5.4 lacks openat2 (ENOSYS), but seccomp kills first because
  openat2 is absent from the allowlists.
- `ll/seccomp` module adds `openat2: 1` to the shipped
  crash_dump.arm64/arm .policy files (harmless; may help file-based
  consumers like mediaextractor/mediacodec).
- BUT crash_dump's effective filter appears compiled-in: bind-mounting
  an empty policy over the APEX copy
  (/apex/com.android.media/etc/seccomp_policy/crash_dump.arm64.policy)
  did not change behavior, and tombstones are still written
  completely despite the helper SIGSYS. Real fix = regenerate
  debuggerd/libseccomp_policy arrays with openat2 (external/seccomp-policy
  generate.sh) — not available as buildable source in this repo.
- com.android.phone dies from the zygote-generated app filter
  (compiled-in libseccomp_policy lists; S26 .so also lacks openat2).
  Caller is a direct openat2 user (likely Rust std in FasDb), not
  bionic open(). Proper fix likewise needs libseccomp_policy regen.
- Deferred: needs seccomp-policy source rebuild or a zygote patch;
  revisit if phone restarts become user-visible.
