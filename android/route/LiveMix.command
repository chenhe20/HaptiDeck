#!/bin/bash
# Run next to the matching APK and route.jar. Audio stays on the phone.
set -euo pipefail
cd "$(dirname "$0")"
export PATH="${ANDROID_HOME:-$HOME/Library/Android/sdk}/platform-tools:$PATH"
fail() { echo "$1" >&2; exit 1; }
command -v adb >/dev/null || fail '请先安装 Android SDK Platform Tools。'
[[ -f HaptiDeck.apk && -f route.jar ]] || fail '请保留同目录中的 APK 和 route.jar。'
if [[ -z "${ANDROID_ADB_SERVER_PORT:-}" ]] && /usr/bin/nc -z 127.0.0.1 5147 2>/dev/null; then
  if adb -P 5147 devices | grep -q $'\tdevice$'; then export ANDROID_ADB_SERVER_PORT=5147; fi
fi
adb get-state 2>/dev/null |grep -q '^device' || fail '请连接一台已授权调试的手机，或通过 ANDROID_SERIAL 指定设备。'
[[ "$(adb shell am get-current-user | tr -d '\r')" == 0 ]] || fail '仅支持主用户。'
apk=$(adb shell pm path --user 0 studio.undertone.music | tr -d '\r' | sed -n 's/^package://p')
[[ "$apk" == /data/app/*/base.apk ]] || fail '请先安装配套的 HaptiDeck.apk。'
hash=$(shasum -a 256 HaptiDeck.apk | awk '{print $1}')
deviceHash=$(adb shell sha256sum "$apk" | awk '{print $1}')
[[ "$hash" == "$deviceHash" ]] || fail '手机上的 HaptiDeck 版本与工具包不一致。'
route_state() { adb shell content call --uri content://studio.undertone.music.route/pcm --method state --user 0; }
state=$(route_state)
if [[ "${1:-}" == "--check" ]]; then echo "$state"; exit 0; fi
if [[ "$state" == *route=bound* ]]; then echo '完整混音已连接。'; exit 0; fi
[[ "$state" == *route=ready* || "$state" == *route=idle* ]] || fail '手机未提供混音接口。'
echo '请在两分钟内连接手柄并允许系统声音。完整混音期间请保留此窗口。'
limit=$((SECONDS+120))
while [[ "$state" == *route=idle* ]]; do
  (( SECONDS < limit )) || fail '等待授权超时。请重新运行助手。'
  sleep 1
  state=$(route_state)
done
[[ "$state" == *route=ready* ]] || fail '未检测到空闲的音频会话。'
temp="/data/local/tmp/haptideck-route-$$-$RANDOM.jar"
cleanup() { adb shell rm -f "$temp" >/dev/null 2>&1 || true; }
trap cleanup EXIT
adb push route.jar "$temp" >/dev/null
adb shell chmod 444 "$temp"
echo '停止请在手机设置页关闭 HaptiDeck 总开关。'
adb shell "CLASSPATH=$temp app_process /system/bin Route once"
