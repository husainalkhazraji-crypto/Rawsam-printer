# يجهز صور نسخة الويندوز والأندرويد وقت البناء: اللوكو، أيقونات التواصل، وأيقونة التطبيق.
import os, shutil
from PIL import Image, ImageChops

root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
fl = os.path.join(root, 'flutter')
images = os.path.join(fl, 'assets', 'images'); os.makedirs(images, exist_ok=True)
fonts = os.path.join(fl, 'assets', 'fonts'); os.makedirs(fonts, exist_ok=True)

for f in os.listdir(os.path.join(root, 'App', 'Fonts')):
    shutil.copy(os.path.join(root, 'App', 'Fonts', f), fonts)

# اللوكو بدون الحواف البيضاء
logo = Image.open(os.path.join(root, 'branding', 'logo.png')).convert('RGBA')
flat = Image.new('RGBA', logo.size, 'white'); flat.alpha_composite(logo); flat = flat.convert('RGB')
box = ImageChops.difference(flat, Image.new('RGB', flat.size, 'white')).convert('L').point(lambda v: 255 if v > 24 else 0).getbbox()
art = logo.crop(box); art.thumbnail((600, 300), Image.LANCZOS); art.save(os.path.join(images, 'logo.png'))

for n in ['instagram', 'facebook', 'tiktok', 'whatsapp']:
    im = Image.open(os.path.join(root, 'branding', 'social', n + '.png')).convert('RGBA')
    im.thumbnail((144, 144), Image.LANCZOS); im.save(os.path.join(images, f'social_{n}.png'))

icon = Image.open(os.path.join(root, 'branding', 'app_icon.png')).convert('RGBA').resize((1024, 1024), Image.LANCZOS)

# أيقونة الأندرويد
res = os.path.join(fl, 'android', 'app', 'src', 'main', 'res')
if os.path.isdir(res):
    for d, s in {'mdpi': 48, 'hdpi': 72, 'xhdpi': 96, 'xxhdpi': 144, 'xxxhdpi': 192}.items():
        p = os.path.join(res, f'mipmap-{d}'); os.makedirs(p, exist_ok=True)
        icon.resize((s, s), Image.LANCZOS).convert('RGB').save(os.path.join(p, 'ic_launcher.png'))
        # الأيقونة المتكيفة (أندرويد 8+): الرسم داخل منطقة الأمان على خلفية سودة
        c = round(s * 108 / 48); a = round(c * 0.66)
        fg = Image.new('RGBA', (c, c), (0, 0, 0, 255))
        fg.paste(icon.resize((a, a), Image.LANCZOS).convert('RGB'), ((c - a) // 2, (c - a) // 2))
        fg.save(os.path.join(p, 'ic_launcher_foreground.png'))
    p = os.path.join(res, 'mipmap-anydpi-v26'); os.makedirs(p, exist_ok=True)
    open(os.path.join(p, 'ic_launcher.xml'), 'w').write(
        '<?xml version="1.0" encoding="utf-8"?>\n'
        '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
        '    <background android:drawable="@android:color/black" />\n'
        '    <foreground android:drawable="@mipmap/ic_launcher_foreground" />\n'
        '</adaptive-icon>\n')

# أيقونة الويندوز
ico = os.path.join(fl, 'windows', 'runner', 'resources', 'app_icon.ico')
if os.path.isdir(os.path.dirname(ico)):
    icon.save(ico, sizes=[(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)])
print('assets ready')
