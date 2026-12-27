# The S9 vendor props (Android 10 port for 64-bit-only donors) only start the 64-bit zygote. Donors that
# still ship the 32-bit system (Galaxy A25 5G) can run 32-bit apps, once system/lib gets the same
# gralloc2 and Linux 4.9 fixes as system/lib64.
SYS="$WORK_DIR/system/system"
UI32="$SRC_DIR/platform/exynos9810/patches/graphics/gralloc2/system/lib"
STATUS="off"

if [ ! -f "$SYS/bin/app_process32" ] || [ ! -f "$SYS/lib/libandroid_runtime.so" ] || \
        [ ! -f "$SYS/etc/init/hw/init.zygote64_32.rc" ]; then
    LOG "- The donor is 64-bit only, skipping"
    STATUS="off (64-bit only donor)"
elif ! EXTRA_LIBS="$(python3 "$SRC_DIR/platform/exynos9810/tools/app_runtime32.py" check "$SYS/lib" \
        "$UI32/libui.so" "$UI32/libui_shim.so" "$SRC_DIR/platform/exynos9810/blobs/runtime32-src/lib" 2>&1)"; then
    # A 32-bit zygote that cannot link keeps restarting the whole system: stay on the 64-bit one.
    LOGW "The 32-bit libraries do not fit, 32-bit apps stay off:"
    while IFS= read -r l; do LOGW "$l"; done <<< "$EXTRA_LIBS"
    STATUS="off (libraries do not fit, see runtime32.txt)"
    mkdir -p "$OUT_DIR/mismatch/files/lib32"
    echo "$EXTRA_LIBS" > "$OUT_DIR/mismatch/runtime32.txt"
    for f in libui libgui libandroid_runtime libhwui; do
        [ ! -f "$SYS/lib/$f.so" ] || cp -f "$SYS/lib/$f.so" "$OUT_DIR/mismatch/files/lib32/"
    done
else
    LOG_STEP_IN "- Patching the 32-bit system libraries"
    while IFS= read -r l; do
        [ "$l" ] || continue
        LOG "- Adding /system/system/lib/$l from runtime32-src"
        cp -f "$SRC_DIR/platform/exynos9810/blobs/runtime32-src/lib/$l" "$SYS/lib/$l"
        SET_METADATA "system" "system/lib/$l" 0 0 644 "u:object_r:system_lib_file:s0"
    done <<< "$EXTRA_LIBS"
    # Android 16 (S21 FE) build with gralloc2, plus the symbols that Android 17 added (libui_shim32.S)
    ADD_TO_WORK_DIR "$SRC_DIR/platform/exynos9810/patches/graphics/gralloc2" "system" \
        "system/lib/libui.so" 0 0 644 "u:object_r:system_lib_file:s0"
    ADD_TO_WORK_DIR "$SRC_DIR/platform/exynos9810/patches/graphics/gralloc2" "system" \
        "system/lib/libui_shim.so" 0 0 644 "u:object_r:system_lib_file:s0"
    while IFS= read -r l; do
        [ ! "$l" ] || LOG "- Linking /system/system/lib/libui.so to the donor's AIDL: $l"
    done <<< "$(python3 "$SRC_DIR/platform/exynos9810/tools/app_runtime32.py" aidl "$SYS/lib" "$SYS/lib/libui.so")"
    STATUS="on"
    for f in hwui meminfo; do
        [ -f "$SYS/lib/lib$f.so" ] || continue
        if RESULT="$(python3 "$SRC_DIR/platform/exynos9810/tools/app_runtime32.py" "$f" "$SYS/lib/lib$f.so" 2>&1)"; then
            LOG "- Patched /system/system/lib/lib$f.so: $RESULT"
        else
            # Not needed to boot: 32-bit apps run without it, with limits (large bitmaps, memory info)
            LOGW "lib$f.so (32-bit) not patched: $RESULT"
            STATUS+=", lib$f not patched"
            mkdir -p "$OUT_DIR/mismatch/files/lib32"
            cp -f "$SYS/lib/lib$f.so" "$OUT_DIR/mismatch/files/lib32/"
        fi
    done
    LOG_STEP_OUT

    LOG_STEP_IN "- Enabling zygote64_32"
    # GET_PROP reads "abilist32=" as unset and SET_PROP would then add a duplicate, drop the empty ones
    for f in "$SYS/build.prop" "$WORK_DIR/vendor/build.prop" "$WORK_DIR/odm/etc/build.prop"; do
        [ ! -f "$f" ] || sed -i -E '/^ro\.([a-z_]+\.)?product\.cpu\.abilist(32|64)?=$/d' "$f"
    done
    SET_PROP "vendor" "ro.zygote" "zygote64_32"
    [ ! "$(GET_PROP "system" "ro.zygote")" ] || SET_PROP "system" "ro.zygote" "zygote64_32"
    for p in system vendor odm; do
        SET_PROP "$p" "ro.$p.product.cpu.abilist" "arm64-v8a,armeabi-v7a,armeabi"
        SET_PROP "$p" "ro.$p.product.cpu.abilist32" "armeabi-v7a,armeabi"
        SET_PROP "$p" "ro.$p.product.cpu.abilist64" "arm64-v8a"
    done
    LOG_STEP_OUT
fi

mkdir -p "$OUT_DIR/mismatch"
echo "- 32-bit apps: **$STATUS**" > "$OUT_DIR/mismatch/status-runtime32.txt"
unset SYS UI32 STATUS EXTRA_LIBS RESULT f l p
