#!/bin/bash
# يلتقط صور Google Play (هاتف، تابلت 7 و10 إنش) من محاكي أندرويد.
set -uo pipefail
PKG=com.husainalkhazraji.rawsamprinter
ACT=$PKG/com.husainalkhazraji.rawsam_printer.MainActivity
mkdir -p shots
adb install -r flutter/build/app/outputs/flutter-apk/app-release.apk || exit 1
for p in BLUETOOTH_SCAN BLUETOOTH_CONNECT; do adb shell pm grant $PKG android.permission.$p; done
adb shell settings put global sysui_demo_allowed 1
demo() { adb shell am broadcast -a com.android.systemui.demo -e command "$@" >/dev/null; }

shoot() {   # الاسم، المقاس، الكثافة
  adb shell wm size "$2"; adb shell wm density "$3"; sleep 8
  demo enter; demo clock -e hhmm 0941; demo battery -e level 100 -e plugged false
  demo network -e wifi show -e level 4 -e mobile hide; demo notifications -e visible false
  mkdir -p "shots/$1"
  for scene in library1 library editor ai settings; do
    adb shell am force-stop $PKG
    adb shell am start -W -n $ACT --esal dart_entrypoint_args "--shot=$scene" | tee -a shots/log.txt
    sleep 35
    adb exec-out screencap -p > "shots/$1/$scene.png"
  done
}
shoot phone 1080x1920 400
shoot tablet7 1200x1920 320
shoot tablet10 1600x2560 320
adb logcat -d -t 400 | grep -iE "flutter|AndroidRuntime|onnx" >> shots/log.txt || true
adb shell dumpsys package $PKG | grep -E "granted=true|targetSdk" >> shots/log.txt || true
adb shell wm size reset; adb shell wm density reset; adb shell input keyevent HOME; sleep 6; adb exec-out screencap -p > shots/home.png
ls -laR shots
exit 0
