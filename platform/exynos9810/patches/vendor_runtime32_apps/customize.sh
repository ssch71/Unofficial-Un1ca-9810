# The One UI 9 donor (S721B) is 64-bit only. SM-S911N ships the same Android 17
# system build (CP2A.260605.016) with the 32-bit runtime still in place and the
# same preinstalled APEX versions, so its 32-bit pieces drop in cleanly.
S23="SM-S911N/KOO"
S23_DIR="$FW_DIR/SM-S911N_KOO/system/system"

[ -d "$S23_DIR/lib" ] || ABORT "SM-S911N firmware not extracted (add it to SOURCE_EXTRA_FIRMWARES)"

LOG_STEP_IN "- Adding 32-bit system runtime"
ADD_TO_WORK_DIR "$S23" "system" "system/lib"
ADD_TO_WORK_DIR "$S23" "system" "system/bin/app_process32"
ADD_TO_WORK_DIR "$S23" "system" "system/etc/init/hw/init.zygote64_32.rc"
for f in system/bin/linker system/bin/bootstrap/linker; do
    if [ -e "$S23_DIR/${f#system/}" ] || [ -L "$S23_DIR/${f#system/}" ]; then
        [ -e "$WORK_DIR/system/$f" ] || [ -L "$WORK_DIR/system/$f" ] || ADD_TO_WORK_DIR "$S23" "system" "$f"
    fi
done
LOG_STEP_OUT

# Swap the donor's 64-bit-only APEXes for the S23 builds of the same version
# (they carry both lib and lib64). Donor-only or newer modules stay as they are.
LOG_STEP_IN "- Replacing system APEXes with 64/32-bit builds"
for a in "$S23_DIR"/apex/*; do
    n="$(basename "$a")"
    case "$n" in
        com.samsung.android.shell.apex|com.samsung.android.mediacontextanalyzer*) continue ;;
    esac
    [ -f "$WORK_DIR/system/system/apex/$n" ] || continue
    ADD_TO_WORK_DIR "$S23" "system" "system/apex/$n"
done
LOG_STEP_OUT

LOG_STEP_IN "- Enabling zygote64_32"
# Drop empty 64-bit-only leftovers (e.g. "ro.odm.product.cpu.abilist32=") first,
# GET_PROP reads them as unset and SET_PROP would append a duplicate.
for f in "$WORK_DIR/system/system/build.prop" "$WORK_DIR/vendor/build.prop" "$WORK_DIR/odm/etc/build.prop"; do
    [ -f "$f" ] && sed -i -E '/^ro\.(system\.|vendor\.|odm\.)?product\.cpu\.abilist(32|64)?=$/d' "$f"
done
SET_PROP "system" "ro.zygote" "zygote64_32"
[ "$(GET_PROP "vendor" "ro.zygote")" ] && SET_PROP "vendor" "ro.zygote" "zygote64_32"
for p in system vendor odm; do
    SET_PROP "$p" "ro.$p.product.cpu.abilist" "arm64-v8a,armeabi-v7a,armeabi"
    SET_PROP "$p" "ro.$p.product.cpu.abilist32" "armeabi-v7a,armeabi"
    SET_PROP "$p" "ro.$p.product.cpu.abilist64" "arm64-v8a"
done
SET_PROP "vendor" "dalvik.vm.isa.arm.variant" "cortex-a55"
SET_PROP "vendor" "dalvik.vm.isa.arm.features" "default"
LOG_STEP_OUT
unset S23 S23_DIR a n f p
