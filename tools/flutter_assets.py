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

# أيقونة الويندوز
ico = os.path.join(fl, 'windows', 'runner', 'resources', 'app_icon.ico')
if os.path.isdir(os.path.dirname(ico)):
    icon.save(ico, sizes=[(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)])
print('assets ready')
