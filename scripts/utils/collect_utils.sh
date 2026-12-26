# Copyright (c) 2026 ssch71
# SPDX-License-Identifier: GPL-3.0-or-later

# Collect mode (UNICA_COLLECT=true), used to bring up a new donor firmware.
# Every step that would have stopped the build is listed in $OUT_DIR/mismatch and the build goes on,
# so one run shows everything that does not fit. Sourced by scripts/internal/apply_modules.sh.

COLLECT_DIR="$OUT_DIR/mismatch"
mkdir -p "$COLLECT_DIR"

# Keep the originals as _COLLECT_<name> and note the arguments of the calls that fail.
# The exit code is unchanged, so "|| fallback" and DEBUG_TRY work as usual.
for f in APPLY_PATCH SMALI_PATCH SMALI_SET_BOOL HEX_PATCH ADD_TO_WORK_DIR; do
    eval "_COLLECT_$(declare -f "$f")"
    eval "$f() { _COLLECT_CALL $f \"\$@\"; }"
done
unset f

_COLLECT_CALL()
{
    local RC=0
    "_COLLECT_$1" "${@:2}" || RC=$?
    if [ "$RC" -ne 0 ]; then
        # NUL separated: module, function, 3 arguments
        printf '%s\0' "${COLLECT_MODPATH#"$SRC_DIR"/}" "$1" "${2:-}" "${3:-}" "${4:-}" >> "$COLLECT_DIR/calls.bin"
        # Files unpacked from an APEX are deleted by the module, keep them now
        if [[ "$1" == "HEX_PATCH" ]] && [ -f "$2" ]; then
            mkdir -p "$COLLECT_DIR/files/binaries"
            cp -f "$2" "$COLLECT_DIR/files/binaries/"
        fi
    fi
    return "$RC"
}

# ERR trap: runs in the same places where "set -e" would have stopped the build.
_COLLECT_ERR()
{
    # Command substitutions do not inherit "set -e"
    [ "$BASH_SUBSHELL" -eq "$COLLECT_SUBSHELL" ] || return 0

    local i
    local WHERE="${BASH_SOURCE[1]#"$SRC_DIR"/}:${BASH_LINENO[0]}"
    for ((i = 1; i < ${#BASH_SOURCE[@]}; i++)); do
        if [[ "${BASH_SOURCE[i]}" == *"/customize.sh" ]]; then
            WHERE="${BASH_SOURCE[i]#"$SRC_DIR"/}:${BASH_LINENO[i - 1]}"
            break
        fi
    done

    # The same failure is seen again by each calling function
    grep -qxF "$WHERE" "$COLLECT_DIR/failures.txt" 2> /dev/null || echo "$WHERE" >> "$COLLECT_DIR/failures.txt"
}

# COLLECT_MODULE <module path>
# Runs APPLY_MODULE in a subshell so that an explicit "exit" only ends that module.
COLLECT_MODULE()
{
    set +e
    (
        COLLECT_MODPATH="$1"
        COLLECT_SUBSHELL="$BASH_SUBSHELL"
        COLLECT_DONE=false
        trap '$COLLECT_DONE || echo "${COLLECT_MODPATH#"$SRC_DIR"/}: stopped early (exit)" >> "$COLLECT_DIR/failures.txt"' EXIT
        set -E
        trap '_COLLECT_ERR' ERR
        APPLY_MODULE "$1"
        COLLECT_DONE=true
    )
    return 0
}
