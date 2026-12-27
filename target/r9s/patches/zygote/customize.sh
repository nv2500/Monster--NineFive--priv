source "$SRC_DIR/scripts/utils/common_utils.sh"
source "$SRC_DIR/scripts/utils/module_utils.sh"

PRELOAD_FILE="$WORK_DIR/system/system/etc/preloaded-classes"
POLICY_CLASS="android.app.admin.metadata.CrossDevicePolicies"
ANCHOR_CLASS="android.app.admin.metadata.BrandingPolicies"

if [ ! -f "$PRELOAD_FILE" ]; then
    ABORT "Missing donor preloaded-classes list"
fi

if ! grep -Fxq "$POLICY_CLASS" "$PRELOAD_FILE"; then
    if ! grep -Fxq "$ANCHOR_CLASS" "$PRELOAD_FILE"; then
        ABORT "Missing $ANCHOR_CLASS in donor preloaded-classes"
    fi

    sed -i "/^android\\.app\\.admin\\.metadata\\.BrandingPolicies$/a $POLICY_CLASS" "$PRELOAD_FILE" || \
        ABORT "Unable to preload $POLICY_CLASS"
    grep -Fxq "$POLICY_CLASS" "$PRELOAD_FILE" || \
        ABORT "Failed to add $POLICY_CLASS to preloaded-classes"
fi

unset PRELOAD_FILE POLICY_CLASS ANCHOR_CLASS
