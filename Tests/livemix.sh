#!/usr/bin/env bash
# Exercise a debug APK in an explicitly selected Android 15 emulator.
# Start Full mix with a steady, authorized test signal and select DualSense.
set -euo pipefail
serial="${1:-}"
[[ "$serial" =~ ^emulator-[0-9]+$ ]] || { echo "Expected emulator serial" >&2; exit 2; }
device() { adb -P "${ANDROID_ADB_SERVER_PORT:-5037}" -s "$serial" "$@"; }
[[ "$(device shell getprop ro.kernel.qemu)" == 1 ]]
pkg=studio.undertone.music
pid=$(device shell pidof "$pkg")
uid=$(device shell pm list packages -U "$pkg" | awk -v p="package:$pkg" '$1==p {sub("uid:","",$2); print $2}')
[[ "$uid" =~ ^[0-9]+$ ]]
device shell dumpsys activity activities | grep -E 'mResumedActivity|topResumedActivity' | grep -F "$pkg/"
device shell ps -A | grep -E '^shell ' | grep -F "$pkg:livemix"
device shell dumpsys media_projection | grep -F "$pkg,"
policy=$(device shell dumpsys media.audio_policy | sed -n '/^ Audio Policy Mix:/,/^ Audio sources/p')
[[ $(grep -c 'MIX_TYPE_PLAYERS' <<<"$policy") == 1 ]]
grep -F 'Route Flags: MIX_ROUTE_FLAG_LOOP_BACK' <<<"$policy"
grep -F "RULE_EXCLUDE_UID $uid" <<<"$policy"
grep -F 'RULE_MATCH_ATTRIBUTE_USAGE AUDIO_USAGE_MEDIA' <<<"$policy"
grep -F 'RULE_MATCH_ATTRIBUTE_USAGE AUDIO_USAGE_GAME' <<<"$policy"
[[ $(grep -c 'Criterion ' <<<"$policy") == 3 ]]
# Wait for device registration, then hold left stick down, L1 and R1 in turn.
since=$(device shell date '+%s.000')
device shell uinput - <<'PAD'
{"id":1,"command":"register","name":"DualSense Test","vid":1356,"pid":3302,"bus":"bluetooth","configuration":[{"type":"UI_SET_EVBIT","data":[1,3]},{"type":"UI_SET_KEYBIT","data":[304,305,307,308,310,311,312,313,314,315,316,317,318]},{"type":"UI_SET_ABSBIT","data":[0,1]}],"abs_info":[{"code":0,"info":{"value":0,"minimum":-32767,"maximum":32767,"fuzz":0,"flat":0,"resolution":1}},{"code":1,"info":{"value":0,"minimum":-32767,"maximum":32767,"fuzz":0,"flat":0,"resolution":1}}]}
{"id":1,"command":"delay","duration":1200}
{"id":1,"command":"inject","events":[3,1,32767,0,0,0]}
{"id":1,"command":"delay","duration":2500}
{"id":1,"command":"inject","events":[3,1,0,0,0,0]}
{"id":1,"command":"delay","duration":600}
{"id":1,"command":"inject","events":[1,310,1,0,0,0]}
{"id":1,"command":"delay","duration":1800}
{"id":1,"command":"inject","events":[1,310,0,0,0,0]}
{"id":1,"command":"delay","duration":600}
{"id":1,"command":"inject","events":[1,311,1,0,0,0]}
{"id":1,"command":"delay","duration":2550}
{"id":1,"command":"inject","events":[1,311,0,0,0,0]}
{"id":1,"command":"delay","duration":700}
PAD
sleep 3
log=$(device logcat -d -t "$since" --pid="$pid" -s 'HaptiDeckInput:*' 'HaptiDeckFX:*')
grep -F 'pad=0 presses=0 sticks=1' <<<"$log"
[[ $(grep -c 'pad=0 presses=1' <<<"$log") -ge 2 ]]
grep -E 'remixed blocks=[1-9][0-9]+ underruns=' <<<"$log"
if grep -E 'LiveMix released|Audio stopped|no media signal' <<<"$log"; then exit 1; fi
