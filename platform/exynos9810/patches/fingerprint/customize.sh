# Donor-independent part of the rear sensor patch. Register numbers and values differ
# between donors (S24 FE: optical, A25 5G: side), so do not use line-based patches here.

# FP_SET_FALSE <partition> <apk/jar> <smali> <field>
FP_SET_FALSE()
{
    local SMALI
    DECODE_APK "$1" "$2" || return 1
    SMALI="$(SMALI_PATH "$1" "$2" "$3")" || { LOGE "Smali not found: \"/$1/$2/$3\""; return 1; }
    if ! grep -q "sput-boolean .*, $4\$" "$SMALI"; then
        LOGW "${4##*->} is not set in this donor, skipping"
        return 0
    fi
    SMALI_SET_BOOL "$1" "$2" "$3" "$4" "false"
}

# FP_SET_RETURN <smali> <method> <value>
# SMALI_PATCH fails when the donor already returns the value, so check it first.
FP_SET_RETURN()
{
    local SMALI
    DECODE_APK "system" "system/framework/framework.jar" || return 1
    SMALI="$(SMALI_PATH "system" "system/framework/framework.jar" "$1")" || { LOGE "Smali not found: \"$1\""; return 1; }
    if awk -v FN="$2" '/^\.method/ && index($0, FN) { p = 1 } p; /^\.end method/ { p = 0 }' "$SMALI" | \
            tr -s "\n " " " | grep -qE "\.locals [0-9]+ const/4 ([vp][0-9]+), 0x$3 return \1 \.end method"; then
        LOG "- $2 already returns $3"
        return 0
    fi
    SMALI_PATCH "system" "system/framework/framework.jar" "$1" "return" "$2" "$3"
}

FP_SET_RETURN "smali_classes2/android/hardware/fingerprint/FingerprintManager.smali" "semGetSensorPosition()I" "3"
FP_SET_RETURN "smali_classes6/com/samsung/android/bio/fingerprint/SemFingerprintManager\$Characteristics.smali" "getSensorType()I" "1"
FP_SET_FALSE "system" "system/framework/framework.jar" "smali_classes6/com/samsung/android/rune/InputRune.smali" \
    "Lcom/samsung/android/rune/InputRune;->PWM_FINGERPRINT_SIDE_TOUCH:Z"

for f in "IN_DISPLAY_TYPE" "OPTICAL" "SIDE"; do
    FP_SET_FALSE "system" "system/framework/services.jar" "smali/com/android/server/biometrics/SemBiometricFeature.smali" \
        "Lcom/android/server/biometrics/SemBiometricFeature;->FP_FEATURE_SENSOR_IS_$f:Z"
done

for f in "SECURITY_FINGERPRINT_IN_DISPLAY" "SECURITY_FINGERPRINT_IN_DISPLAY_OPTICAL"; do
    FP_SET_FALSE "system_ext" "priv-app/SystemUI/SystemUI.apk" "smali/com/android/systemui/LsRune.smali" \
        "Lcom/android/systemui/LsRune;->$f:Z"
done
