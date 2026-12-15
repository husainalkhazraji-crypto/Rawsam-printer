#!/bin/bash
# يلتقط صور الآب ستور تلقائياً على محاكي آيفون 6.9 إنش وآيباد 13 إنش.
set -euo pipefail

python3 -m venv /tmp/art
/tmp/art/bin/pip install -q pillow
/tmp/art/bin/python tools/make_art.py
brew install xcodegen >/dev/null
xcodegen generate

xcodebuild -project RawsamPrinter.xcodeproj -scheme RawsamPrinter -configuration Release -sdk iphonesimulator \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO build 2>&1 | grep -E "error:|BUILD (SUCCEEDED|FAILED)" || true
APP=build/Build/Products/Release-iphonesimulator/RawsamPrinter.app
test -d "$APP" || { echo "البناء فشل"; exit 1; }
BUNDLE=com.husainalkhazraji.rawsamprinter

RUNTIME=$(xcrun simctl list runtimes -j | python3 -c "import json,sys;r=[x for x in json.load(sys.stdin)['runtimes'] if x['platform']=='iOS' and x['isAvailable']];print(r[-1]['identifier'])")
echo "runtime: $RUNTIME"
mkdir -p shots

shoot() {   # $1 = اسم الجهاز، $2 = مجلد
  local type id
  type=$(xcrun simctl list devicetypes -j | python3 -c "import json,sys;n=sys.argv[1];print(next(d['identifier'] for d in json.load(sys.stdin)['devicetypes'] if d['name']==n))" "$1")
  id=$(xcrun simctl create "shot-$2" "$type" "$RUNTIME")
  xcrun simctl boot "$id"
  xcrun simctl bootstatus "$id" -b >/dev/null
  xcrun simctl status_bar "$id" override --time "9:41" --dataNetwork wifi --wifiBars 3 --cellularBars 4 --batteryState charged --batteryLevel 100
  xcrun simctl install "$id" "$APP"
  mkdir -p "shots/$2"
  # تشغيل أول للتسخين (أول فتح يكون بطيء)
  xcrun simctl launch "$id" "$BUNDLE" >/dev/null
  sleep 30
  n=1
  for scene in library library2 editor settings; do
    xcrun simctl terminate "$id" "$BUNDLE" 2>/dev/null || true
    xcrun simctl launch "$id" "$BUNDLE" -shot "$scene" >/dev/null
    sleep 25   # وقت تحميل المكتبة والصور
    xcrun simctl io "$id" screenshot "shots/$2/$n-$scene.png"
    n=$((n + 1))
  done
  xcrun simctl shutdown "$id"
}

shoot "iPhone 16 Pro Max" iphone-6.9
shoot "iPad Pro 13-inch (M4)" ipad-13
sips -g pixelWidth -g pixelHeight shots/*/*.png
