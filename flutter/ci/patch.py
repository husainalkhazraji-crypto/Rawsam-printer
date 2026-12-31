# تعديلات على ملفات القالب: الاسم، الصلاحيات، والإصدار الأدنى.
import os, re, sys

platform = sys.argv[1]
here = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

def edit(path, fn):
    p = os.path.join(here, path)
    s = open(p, encoding='utf-8').read()
    n = fn(s)
    open(p, 'w', encoding='utf-8').write(n)
    print('patched', path)

if platform == 'android':
    def manifest(s):
        s = re.sub(r'android:label="[^"]*"', 'android:label="Rawsam Printer"', s, count=1)
        perms = '''
    <uses-permission android:name="android.permission.INTERNET" />
    <uses-permission android:name="android.permission.BLUETOOTH" android:maxSdkVersion="30" />
    <uses-permission android:name="android.permission.BLUETOOTH_ADMIN" android:maxSdkVersion="30" />
    <uses-permission android:name="android.permission.ACCESS_FINE_LOCATION" android:maxSdkVersion="30" />
    <uses-permission android:name="android.permission.BLUETOOTH_SCAN" android:usesPermissionFlags="neverForLocation" />
    <uses-permission android:name="android.permission.BLUETOOTH_CONNECT" />
    <uses-feature android:name="android.hardware.bluetooth_le" android:required="false" />
'''
        if 'xmlns:tools' not in s:
            s = s.replace('<manifest ', '<manifest xmlns:tools="http://schemas.android.com/tools" ', 1)
        s = re.sub(r'(<manifest[^>]*>)', lambda m: m.group(1) + perms, s, count=1)
        queries = '''
        <intent>
            <action android:name="android.intent.action.VIEW" />
            <data android:scheme="https" />
        </intent>'''
        if '<queries>' in s:
            s = s.replace('<queries>', '<queries>' + queries, 1)
        else:
            s = s.replace('</manifest>', '    <queries>' + queries + '\n    </queries>\n</manifest>')
        return s
    edit('android/app/src/main/AndroidManifest.xml', manifest)

    kts = os.path.exists(os.path.join(here, 'android/app/build.gradle.kts'))
    def gradle(s):
        if kts:
            s = re.sub(r'minSdk\s*=\s*[^\n]+', 'minSdk = 24', s)
            s = re.sub(r'applicationId\s*=\s*"[^"]+"', 'applicationId = "com.husainalkhazraji.rawsamprinter"', s)
        else:
            s = re.sub(r'minSdk(Version)?\s+[^\n]+', 'minSdkVersion 24', s)
            s = re.sub(r'applicationId\s+"[^"]+"', 'applicationId "com.husainalkhazraji.rawsamprinter"', s)
        return s
    edit('android/app/build.gradle.kts' if kts else 'android/app/build.gradle', gradle)

    # مكتبة الذكاء الاصطناعي تنادي كلاساتها من كود C بالاسم، فلازم R8 ما يحذفها ولا يغير أسماءها (وإلا التطبيق يطلع).
    with open(os.path.join(here, 'android/app/proguard-rules.pro'), 'a', encoding='utf-8') as f:
        f.write('\n-keep class ai.onnxruntime.** { *; }\n-dontwarn ai.onnxruntime.**\n')

    # توقيع Google Play: يشتغل فقط إذا مفتاح الرفع موجود (أسرار GitHub)، وإلا يبقى توقيع التجربة.
    if os.environ.get('ANDROID_KEYSTORE_PATH'):
        assert kts, 'القالب تغير: نتوقع build.gradle.kts'
        def signing(s):
            block = '''android {
    signingConfigs {
        create("upload") {
            storeFile = file(System.getenv("ANDROID_KEYSTORE_PATH"))
            storePassword = System.getenv("ANDROID_KEYSTORE_PASSWORD")
            keyAlias = "upload"
            keyPassword = System.getenv("ANDROID_KEYSTORE_PASSWORD")
        }
    }
'''
            n = s.replace('android {\n', block, 1)
            m = n.replace('signingConfig = signingConfigs.getByName("debug")', 'signingConfig = signingConfigs.getByName("upload")')
            assert n != s and m != n, 'ما انضاف توقيع الرفع'
            return m
        edit('android/app/build.gradle.kts', signing)

if platform == 'windows':
    def main_cpp(s):
        s = s.replace('L"rawsam_printer"', 'L"Rawsam Printer"')
        s = re.sub(r'Win32Window::Size size\([^)]*\);', 'Win32Window::Size size(1280, 820);', s)
        return s
    edit('windows/runner/main.cpp', main_cpp)
    def rc(s):
        s = re.sub(r'(VALUE "FileDescription", )"[^"]*"', r'\1"Rawsam Printer"', s)
        s = re.sub(r'(VALUE "ProductName", )"[^"]*"', r'\1"Rawsam Printer"', s)
        s = re.sub(r'(VALUE "CompanyName", )"[^"]*"', r'\1"Rawsam Tattoo"', s)
        return s
    edit('windows/runner/Runner.rc', rc)

if platform == 'linux':
    def app(s):
        return re.sub(r'gtk_window_set_default_size\(window, \d+, \d+\);',
                      'gtk_window_set_default_size(window, getenv("WIN_W") ? atoi(getenv("WIN_W")) : 1280, getenv("WIN_H") ? atoi(getenv("WIN_H")) : 820);', s)
    edit('linux/runner/my_application.cc' if os.path.exists(os.path.join(here, 'linux/runner/my_application.cc')) else 'linux/my_application.cc', app)
