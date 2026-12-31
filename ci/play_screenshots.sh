#!/bin/bash
# يلتقط صور Google Play (هاتف، تابلت 7 و10 إنش) من محاكي أندرويد.
set -uo pipefail
PKG=com.husainalkhazraji.rawsamprinter
ACT=$PKG/com.husainalkhazraji.rawsam_printer.MainActivity
mkdir -p shots
adb shell settings put global sysui_demo_allowed 1
adb shell settings put global hide_error_dialogs 1
demo() { adb shell am broadcast -a com.android.systemui.demo -e command "$@" >/dev/null; }

shoot() {   # الاسم، المقاس، الكثافة، المشهد
  adb shell wm size "$2"; adb shell wm density "$3"; sleep 5
  demo enter; demo clock -e hhmm 0941; demo battery -e level 100 -e plugged false
  demo network -e wifi hide -e mobile hide; demo notifications -e visible false
  mkdir -p "shots/$1"
  adb shell am force-stop $PKG
  adb shell am start -W -n $ACT >> shots/log.txt
  sleep 40
  adb exec-out screencap -p > "shots/$1/$4.png"
}
for scene in library1 editor ai settings; do
  adb uninstall $PKG >/dev/null 2>&1
  adb install -r flutter/shots-apk/$scene.apk || exit 1
  for p in BLUETOOTH_SCAN BLUETOOTH_CONNECT; do adb shell pm grant $PKG android.permission.$p; done
  shoot phone 1080x1920 400 $scene
  shoot tablet7 1080x2028 288 $scene     # الزيادة بالطول لشريط المهام وتنقص بعدين
  shoot tablet10 1440x2668 288 $scene
done
adb logcat -d | grep -E "flutter|AndroidRuntime|FATAL" | tail -60 >> shots/log.txt || true
adb shell wm size reset; adb shell wm density reset; adb shell input keyevent HOME; sleep 6; adb shell input swipe 700 2400 700 600; sleep 4; adb exec-out screencap -p > shots/home.png
# يفشل التشغيل إذا التطبيق طلع (crash) بأي صفحة
adb logcat -d | grep -E "Fatal signal.*rawsam|FATAL EXCEPTION" && exit 1
exit 0
