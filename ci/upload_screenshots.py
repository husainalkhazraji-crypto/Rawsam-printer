# يرفع صور الآب ستور (فرع screenshots) لصفحة النسخة الحالية بـ App Store Connect.
# يمسح الصور القديمة بنفس الحجم ويرفع الجديدة بالترتيب.
import glob, hashlib, io, json, os, re, sys, time, urllib.error, urllib.request
import jwt
from PIL import Image

BUNDLE = "com.husainalkhazraji.rawsamprinter"
SETS = [("iphone-6.9", "APP_IPHONE_67"), ("ipad-13", "APP_IPAD_PRO_3GEN_129")]
EDITABLE = {"PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED", "REJECTED", "METADATA_REJECTED", "INVALID_BINARY"}
root = sys.argv[1] if len(sys.argv) > 1 else "shots"
CHECK = "--check" in sys.argv

kid = os.environ["ASC_KEY_ID"].strip()
iss = os.environ["ASC_ISSUER_ID"].strip()
raw = os.environ["ASC_PRIVATE_KEY"]
body = re.sub(r"[^A-Za-z0-9+/=]", "", re.sub(r"-+\s*(BEGIN|END)\s+PRIVATE\s+KEY\s*-+", "", raw))
key = "-----BEGIN PRIVATE KEY-----\n" + "\n".join(body[i:i+64] for i in range(0, len(body), 64)) + "\n-----END PRIVATE KEY-----\n"

def token():
    now = int(time.time())
    return jwt.encode({"iss": iss, "iat": now, "exp": now + 1100, "aud": "appstoreconnect-v1"}, key, algorithm="ES256", headers={"kid": kid, "typ": "JWT"})

def api(method, path, data=None):
    url = path if path.startswith("http") else "https://api.appstoreconnect.apple.com" + path
    req = urllib.request.Request(url, method=method, data=json.dumps(data).encode() if data else None,
                                 headers={"Authorization": "Bearer " + token(), "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req, timeout=60) as r:
            txt = r.read()
            return json.loads(txt) if txt else None
    except urllib.error.HTTPError as e:
        sys.exit(f"{method} {path} -> {e.code}\n{e.read().decode()[:2000]}")

app = api("GET", f"/v1/apps?filter[bundleId]={BUNDLE}")["data"][0]["id"]
versions = api("GET", f"/v1/apps/{app}/appStoreVersions?filter[platform]=IOS&limit=20")["data"]
def state(v): return v["attributes"].get("appVersionState") or v["attributes"].get("appStoreState")
version = next((v for v in versions if state(v) in EDITABLE), None)
if not version:
    sys.exit("ماكو نسخة قابلة للتعديل: " + ", ".join(f"{v['attributes']['versionString']}={state(v)}" for v in versions))
print("النسخة:", version["attributes"]["versionString"], state(version))

locs = api("GET", f"/v1/appStoreVersions/{version['id']}/appStoreVersionLocalizations")["data"]
for loc in locs:
    print("== اللغة:", loc["attributes"]["locale"])
    existing = {s["attributes"]["screenshotDisplayType"]: s["id"]
                for s in api("GET", f"/v1/appStoreVersionLocalizations/{loc['id']}/appScreenshotSets")["data"]}
    if CHECK:
        for dtype, sid in existing.items():
            for shot in api("GET", f"/v1/appScreenshotSets/{sid}/appScreenshots")["data"]:
                st = shot["attributes"].get("assetDeliveryState") or {}
                print(" ", dtype, shot["attributes"]["fileName"], st.get("state"), st.get("errors") or "")
        continue
    for folder, dtype in SETS:
        files = sorted(glob.glob(os.path.join(root, folder, "*.png")))
        if not files:
            print("  ماكو صور بـ", folder); continue
        sid = existing.get(dtype)
        if sid:
            for shot in api("GET", f"/v1/appScreenshotSets/{sid}/appScreenshots")["data"]:
                api("DELETE", f"/v1/appScreenshots/{shot['id']}")
        else:
            sid = api("POST", "/v1/appScreenshotSets", {"data": {"type": "appScreenshotSets",
                  "attributes": {"screenshotDisplayType": dtype},
                  "relationships": {"appStoreVersionLocalization": {"data": {"type": "appStoreVersionLocalizations", "id": loc["id"]}}}}})["data"]["id"]
        for f in files:
            buf = io.BytesIO(); Image.open(f).convert("RGB").save(buf, "PNG"); data = buf.getvalue()
            name = os.path.basename(f)
            shot = api("POST", "/v1/appScreenshots", {"data": {"type": "appScreenshots",
                   "attributes": {"fileName": name, "fileSize": len(data)},
                   "relationships": {"appScreenshotSet": {"data": {"type": "appScreenshotSets", "id": sid}}}}})["data"]
            for op in shot["attributes"]["uploadOperations"]:
                part = data[op["offset"]:op["offset"] + op["length"]]
                req = urllib.request.Request(op["url"], method=op["method"], data=part,
                                             headers={h["name"]: h["value"] for h in op.get("requestHeaders", [])})
                urllib.request.urlopen(req, timeout=120).read()
            api("PATCH", f"/v1/appScreenshots/{shot['id']}", {"data": {"type": "appScreenshots", "id": shot["id"],
                "attributes": {"uploaded": True, "sourceFileChecksum": hashlib.md5(data).hexdigest()}}})
            print("  ✓", folder, name)
print("تم رفع الصور.")
