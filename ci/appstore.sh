#!/bin/bash
# يبني التطبيق ويوقّعه ويرفعه لـ App Store Connect (TestFlight) بمفتاح الـ API.
set -euo pipefail

: "${ASC_KEY_ID:?ناقص السر ASC_KEY_ID}"
: "${ASC_ISSUER_ID:?ناقص السر ASC_ISSUER_ID}"
: "${ASC_PRIVATE_KEY:?ناقص السر ASC_PRIVATE_KEY}"
TEAM_ID="4D8YRU5WDL"
APP_VERSION="${APP_VERSION:-1.0}"
BUILD_NUMBER="${BUILD_NUMBER:-1}"
ASC_KEY_ID="$(echo "$ASC_KEY_ID" | tr -d '[:space:]')"
ASC_ISSUER_ID="$(echo "$ASC_ISSUER_ID" | tr -d '[:space:]')"

echo "== ملف المفتاح (يصلّح الفراغات والأسطر إذا تخربطت بالنسخ)"
KEY_DIR="$HOME/private_keys"; mkdir -p "$KEY_DIR"
KEY_PATH="$KEY_DIR/AuthKey_${ASC_KEY_ID}.p8"
python3 - "$KEY_PATH" <<'PY'
import os, re, sys
raw = os.environ["ASC_PRIVATE_KEY"]
body = re.sub(r"-+\s*(BEGIN|END)\s+PRIVATE\s+KEY\s*-+", "", raw)
body = re.sub(r"[^A-Za-z0-9+/=]", "", body)
lines = [body[i:i+64] for i in range(0, len(body), 64)]
open(sys.argv[1], "w").write("-----BEGIN PRIVATE KEY-----\n" + "\n".join(lines) + "\n-----END PRIVATE KEY-----\n")
PY
chmod 600 "$KEY_PATH"
openssl pkey -in "$KEY_PATH" -noout || { echo "ملف المفتاح مو صحيح، راجع السر ASC_PRIVATE_KEY"; exit 1; }
AUTH=(-allowProvisioningUpdates -authenticationKeyPath "$KEY_PATH" -authenticationKeyID "$ASC_KEY_ID" -authenticationKeyIssuerID "$ASC_ISSUER_ID")

echo "== اختيار Xcode (أبل تطلب iOS 26 SDK أو أحدث)"
ls -d /Applications/Xcode*.app || true
XC=$(ls -d /Applications/Xcode_2[6-9]*.app 2>/dev/null | grep -v -i beta | sort -V | tail -1 || true)
if [ -z "$XC" ]; then echo "ماكو Xcode 26 على هذا الجهاز"; exit 1; fi
sudo xcode-select -s "$XC/Contents/Developer"
xcodebuild -version

echo "== الأيقونة واللوكو"
python3 -m venv /tmp/art
/tmp/art/bin/pip install -q pillow
/tmp/art/bin/python tools/make_art.py

echo "== مشروع Xcode (الإصدار ${APP_VERSION}، البناء ${BUILD_NUMBER})"
brew install xcodegen
sed -i '' "s/MARKETING_VERSION: \"[^\"]*\"/MARKETING_VERSION: \"$APP_VERSION\"/; s/CURRENT_PROJECT_VERSION: \"[^\"]*\"/CURRENT_PROJECT_VERSION: \"$BUILD_NUMBER\"/; s/DEVELOPMENT_TEAM: \"[^\"]*\"/DEVELOPMENT_TEAM: \"$TEAM_ID\"/" project.yml
xcodegen generate

echo "== البناء (Archive بدون توقيع، التوقيع يصير وقت الرفع بشهادة التوزيع من سيرفر أبل)"
xcodebuild -project RawsamPrinter.xcodeproj -scheme RawsamPrinter -configuration Release \
  -destination 'generic/platform=iOS' -archivePath build/RawsamPrinter.xcarchive \
  DEVELOPMENT_TEAM="$TEAM_ID" CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" archive 2>&1 \
  | grep -E "error:|BUILD|ARCHIVE|Signing|Provisioning" | head -80 || true
test -f build/RawsamPrinter.xcarchive/Products/Applications/RawsamPrinter.app/RawsamPrinter || { echo "الـ Archive فشل"; exit 1; }

echo "== الرفع لـ App Store Connect"
cat > build/ExportOptions.plist <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>method</key><string>app-store-connect</string>
  <key>destination</key><string>upload</string>
  <key>teamID</key><string>$TEAM_ID</string>
  <key>signingStyle</key><string>automatic</string>
  <key>uploadSymbols</key><true/>
  <key>manageAppVersionAndBuildNumber</key><false/>
</dict></plist>
PLIST
xcodebuild -exportArchive -archivePath build/RawsamPrinter.xcarchive \
  -exportOptionsPlist build/ExportOptions.plist -exportPath build/export "${AUTH[@]}"

rm -f "$KEY_PATH"
echo "== تم الرفع. النسخة $APP_VERSION ($BUILD_NUMBER) راح تظهر بـ TestFlight بعد ما أبل تعالجها (5-30 دقيقة)."
