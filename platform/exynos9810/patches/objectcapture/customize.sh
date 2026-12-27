# The stretched lock screen clock waits until the subject of the wallpaper is cut out. That is done on the GPU by
# ArcSoft's object capture library, and the donor's only has kernels for newer Mali GPUs (Valhall and up), so it
# fails on the Mali-G72 with "ARC_SalientObjSeg_Init error, res = 3". Version 1.0.1.58 (from the UN1CA SM8250
# tree) still has Bifrost ones, up to driver r38p1, which is what this vendor uses. The apps support both versions.
# Its JNI library does not take a platform number, so both files have to be replaced together.
SYS="$WORK_DIR/system/system"
LIST="$SYS/etc/public.libraries-arcsoft.txt"

for l in libobjectcapture.arcsoft.so libobjectcapture_jni.arcsoft.so; do
    LOG "- Replacing /system/system/lib64/$l"
    cp -f "$MODPATH/lib64/$l" "$SYS/lib64/$l" || ABORT "Failed to copy $l"
    SET_METADATA "system" "system/lib64/$l" 0 0 644 "u:object_r:system_lib_file:s0"

    # Apps can only load it when it is listed here
    if ! grep -qE "^$l( |$)" "$LIST" 2> /dev/null; then
        LOG "- Adding $l to /system/system/etc/$(basename "$LIST")"
        [ ! -s "$LIST" ] || [ ! "$(tail -c 1 "$LIST")" ] || echo >> "$LIST"
        echo "$l" >> "$LIST"
        SET_METADATA "system" "system/etc/$(basename "$LIST")" 0 0 644 "u:object_r:system_file:s0"
    fi
done

# ArcSoft's own runtime, normally part of the donor
if [ ! -f "$SYS/lib64/libmpbase.so" ]; then
    MPBASE_FW="$(cut -d ":" -f 1 <<< "$SOURCE_EXTRA_FIRMWARES" | cut -d "/" -f 1-2)"
    if [ "$MPBASE_FW" ] && [ -f "$FW_DIR/${MPBASE_FW//\//_}/system/system/lib64/libmpbase.so" ]; then
        ADD_TO_WORK_DIR "$MPBASE_FW" "system" "system/lib64/libmpbase.so" 0 0 644 "u:object_r:system_lib_file:s0"
    else
        LOGW "libmpbase.so not found, object capture will not work"
    fi
    unset MPBASE_FW
fi

unset SYS LIST l
