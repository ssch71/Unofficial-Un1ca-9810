#!/usr/bin/env bash
# Copyright (c) 2026 ssch71
# SPDX-License-Identifier: GPL-3.0-or-later

# Gathers what is needed to fix the steps listed by collect mode (scripts/utils/collect_utils.sh)
# in $OUT_DIR/mismatch: the donor's files, the patches and the donor's own feature values.

# [
[ -n "$OUT_DIR" ] || { echo "Build environment not set" >&2; exit 1; }

OUT="$OUT_DIR/mismatch"
DONOR="$FW_DIR/$(cut -d "/" -f 1 <<< "$SOURCE_FIRMWARE")_$(cut -d "/" -f 2 <<< "$SOURCE_FIRMWARE")"

# COUNT <file>
# Prints the number of lines, 0 if the file does not exist.
COUNT() { if [ -f "$1" ]; then wc -l < "$1"; else echo 0; fi; }

# COPY <file> <destination relative to $OUT>
COPY()
{
    [ -f "$1" ] || return 0
    mkdir -p "$(dirname "$OUT/$2")"
    cp -f "$1" "$OUT/$2"
}

# COPY_SMALI <decoded apk/jar relative to $APKTOOL_DIR> <smali>
# The class can be in any dex folder.
COPY_SMALI()
{
    local d
    for d in "$APKTOOL_DIR/$1"/smali "$APKTOOL_DIR/$1"/smali_classes*; do
        COPY "$d/${2#*/}" "files/$1/$(basename "$d")/${2#*/}"
    done
    [[ "$2" == "smali"* ]] || COPY "$APKTOOL_DIR/$1/$2" "files/$1/$2"
}
# ]

mkdir -p "$OUT"

if [ -f "$OUT/calls.bin" ]; then
    while IFS= read -r -d '' MODULE && IFS= read -r -d '' FUNC && IFS= read -r -d '' A && \
            IFS= read -r -d '' B && IFS= read -r -d '' C; do
        echo "$MODULE: $FUNC ${A//"$SRC_DIR"\//} ${B//"$SRC_DIR"\//} ${C//"$SRC_DIR"\//}" >> "$OUT/calls.tmp"
        case "$FUNC" in
            "APPLY_PATCH")
                COPY "$C" "patches/${C#"$SRC_DIR"/}"
                while IFS= read -r s; do
                    COPY_SMALI "$A/${B//system\//}" "$s"
                done < <(sed -n "s|^--- a/||p" "$C" 2> /dev/null)
                ;;
            "SMALI_PATCH" | "SMALI_SET_BOOL")
                COPY_SMALI "$A/${B//system\//}" "$C"
                ;;
        esac
    done < "$OUT/calls.bin"
    sort -u "$OUT/calls.tmp" > "$OUT/calls.txt"
    rm -f "$OUT/calls.tmp" "$OUT/calls.bin"
fi

COPY "$WORK_DIR/.deferred_patches" "deferred_patches.txt"
COPY "$OUT_DIR/config.sh" "config.sh"
COPY "$OUT_DIR/build.log" "build.log"

# Resource names, to check the IDs used by the patches
COPY "$APKTOOL_DIR/system/priv-app/SecSettings/SecSettings.apk/res/values/public.xml" "donor/SecSettings-public.xml"

# Calls to compiler helpers that this donor does not have (they only fail at runtime)
python3 "$SRC_DIR/scripts/internal/check_smali_refs.py" "$APKTOOL_DIR" > "$OUT/missing_refs.txt"

# Donor values for unica/configs/essi.sh
COPY "$DONOR/.extracted" "donor/version.txt"
while IFS= read -r f; do
    COPY "$f" "donor/${f#"$DONOR"/}"
done < <(find "$DONOR" -type f \( -name "build.prop" -o -name "floating_feature.xml" \) 2> /dev/null)

{
    echo "### Donor: \`$SOURCE_FIRMWARE\` $(cat "$DONOR/.extracted" 2> /dev/null)"
    echo ""
    if [ -f "$DONOR/system/system/lib/libandroid_runtime.so" ] && [ -f "$DONOR/system/system/bin/app_process32" ]; then
        echo "- 32-bit runtime: **yes**"
    else
        echo "- 32-bit runtime: **no**"
    fi
    # Written by the modules that decide at build time
    cat "$OUT"/status-*.txt 2> /dev/null
    echo "- Would stop the build: $(COUNT "$OUT/failures.txt")"
    echo "- Failed patch/file calls: $(COUNT "$OUT/calls.txt")"
    echo "- Deferred by --debug: $(COUNT "$OUT/deferred_patches.txt")"
    echo "- Missing compiler helpers: $(COUNT "$OUT/missing_refs.txt")"
    for f in failures calls runtime32 deferred_patches missing_refs; do
        [ -s "$OUT/$f.txt" ] || continue
        printf '\n<details><summary>%s</summary>\n\n```\n' "$f"
        head -n 300 "$OUT/$f.txt"
        printf '```\n</details>\n'
    done
} > "$OUT/summary.md"

[ -n "$GITHUB_STEP_SUMMARY" ] && cat "$OUT/summary.md" >> "$GITHUB_STEP_SUMMARY"
cat "$OUT/summary.md"

exit 0
