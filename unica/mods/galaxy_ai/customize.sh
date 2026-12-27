# The Galaxy A25 5G has the Galaxy AI pages in its Settings app, but turns the feature off and ships the
# basic versions of the apps behind it. Take both from the first extra firmware (Galaxy S24+), which is on
# the same Android version. What runs on the NPU (on-device language model) is left out.
AI_FW="$(cut -d ":" -f 1 <<< "$SOURCE_EXTRA_FIRMWARES" | cut -d "/" -f 1-2)"
AI_DIR="$FW_DIR/${AI_FW//\//_}"
AI_SYS="$AI_DIR/system/system"
AI_XML="$AI_SYS/etc/floating_feature.xml"
SYS="$WORK_DIR/system/system"

if [[ "$(GET_FLOATING_FEATURE_CONFIG "SEC_FLOATING_FEATURE_COMMON_DISABLE_NATIVE_AI")" != "TRUE" ]]; then
    LOG "- The donor already has Galaxy AI"
elif [ ! "$AI_FW" ] || [ ! -f "$AI_XML" ]; then
    LOGW "No SOURCE_EXTRA_FIRMWARES to take Galaxy AI from, skipping"
elif [[ "$(GET_FLOATING_FEATURE_CONFIG "$AI_XML" "SEC_FLOATING_FEATURE_COMMON_DISABLE_NATIVE_AI")" == "TRUE" ]]; then
    LOGW "$AI_FW has no Galaxy AI either, skipping"
else
    LOG_STEP_IN "- Enabling Galaxy AI"
    SET_FLOATING_FEATURE_CONFIG "SEC_FLOATING_FEATURE_COMMON_DISABLE_NATIVE_AI" --delete
    for f in COMMON_CONFIG_AI_VERSION COMMON_CONFIG_AWESOME_INTELLIGENCE COMMON_SUPPORT_AI_AGENT \
            FRAMEWORK_SUPPORT_PERSONALIZED_DATA_CORE FRAMEWORK_SUPPORT_SMART_SUGGESTIONS_WIDGET; do
        VALUE="$(GET_FLOATING_FEATURE_CONFIG "$AI_XML" "SEC_FLOATING_FEATURE_$f")"
        if [ "$VALUE" ] && [[ "$VALUE" != "$(GET_FLOATING_FEATURE_CONFIG "SEC_FLOATING_FEATURE_$f")" ]]; then
            SET_FLOATING_FEATURE_CONFIG "SEC_FLOATING_FEATURE_$f" "$VALUE"
        fi
    done
    LOG_STEP_OUT

    LOG_STEP_IN "- Adding the Galaxy AI apps from $AI_FW"
    AI_APPS=()
    AI_REPORT="- Galaxy AI: **on**"
    # replace: the A series gets a basic build of these, or none; add: only when the donor does not have the app
    # SamsungSmartSuggestions is Personal Data Intelligence, Bixby is also what the S9's Bixby button opens
    for a in replace:SamsungSmartSuggestions replace:SamsungIntelliVoiceServices replace:PhotoEditor_AIFull \
            replace:VisualCloudCore replace:Bixby replace:BixbyWakeup replace:BixbyInterpreter \
            add:SamsungAiCore add:Moments; do
        NAME="${a#*:}"
        APP=""
        for d in app priv-app; do
            [ ! -f "$AI_SYS/$d/$NAME/$NAME.apk" ] || APP="$d/$NAME"
        done
        if [ ! "$APP" ]; then
            LOG "- $NAME: not in $AI_FW"
            AI_REPORT+=$'\n'"  - $NAME: not in $AI_FW"
            continue
        fi
        # The Photo Editor folder is named after its flavor
        OLD="$NAME"
        [[ "$NAME" != "PhotoEditor_"* ]] || OLD="PhotoEditor_*"
        OLD="$(find "$SYS/app" "$SYS/priv-app" -mindepth 1 -maxdepth 1 -type d -name "$OLD")"
        if [ "$OLD" ] && [[ "$a" == "add:"* ]]; then
            LOG "- $NAME: keeping the donor's"
            AI_REPORT+=$'\n'"  - $NAME: donor"
            continue
        fi
        AI_REPORT+=$'\n'"  - $NAME: $AI_FW"
        while IFS= read -r d; do
            [ "$d" ] || continue
            DELETE_FROM_WORK_DIR "system" "${d#"$WORK_DIR/system/"}"
            AI_REPORT+=", replaces $(basename "$d")"
        done <<< "$OLD"
        AI_APPS+=("$APP")
    done

    ALLOWLIST="$SYS/etc/sysconfig/allowed-system-preload-apps.xml"
    PLAN="$(python3 "$SRC_DIR/scripts/internal/plan_donor_apps.py" "$AI_SYS" "$SYS" "${AI_APPS[@]}")" \
        || ABORT "Failed to read the Galaxy AI apps"
    while read -r KIND VALUE; do
        case "$KIND" in
            "add") ADD_TO_WORK_DIR "$AI_FW" "system" "system/$VALUE" ;;
            "package")
                # Samsung ignores preloaded packages that are not on this list
                if [ -f "$ALLOWLIST" ] && ! grep -qF "package=\"$VALUE\"" "$ALLOWLIST"; then
                    LOG "- Allowing $VALUE as a system preload"
                    sed -i "s|^\(\s*\)</config>|    <allowed-system-preload package=\"$VALUE\"/>\n\1</config>|" "$ALLOWLIST"
                fi
                ;;
            "missing")
                LOGW "$VALUE is in neither firmware"
                AI_REPORT+=$'\n'"  - missing library: $VALUE"
                ;;
        esac
    done <<< "$PLAN"

    # Object eraser models of the full Photo Editor (unica/patches/saiv only looks at the donor's app)
    MODELS="etc/saiv/image_understanding/db/hs_segmenter"
    if [ ! -d "$WORK_DIR/vendor/$MODELS" ] && [ -d "$AI_DIR/vendor/$MODELS" ]; then
        ADD_TO_WORK_DIR "$AI_FW" "vendor" "$MODELS" 0 0 755 "u:object_r:vendor_configs_file:s0"
    fi
    LOG_STEP_OUT

    mkdir -p "$OUT_DIR/mismatch"
    echo "$AI_REPORT" > "$OUT_DIR/mismatch/status-galaxy_ai.txt"
fi

unset AI_FW AI_DIR AI_SYS AI_XML AI_APPS AI_REPORT SYS ALLOWLIST PLAN MODELS NAME APP OLD KIND VALUE a d f
