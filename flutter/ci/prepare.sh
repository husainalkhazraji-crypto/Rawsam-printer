#!/bin/bash
# يولّد ملفات الأندرويد/الويندوز من قالب Flutter ويعدّلها لتطبيق Rawsam Printer.
set -euo pipefail
cd "$(dirname "$0")/.."
PLATFORM="$1"   # android أو windows

flutter create --org com.husainalkhazraji --project-name rawsam_printer --platforms "$PLATFORM" . >/dev/null
rm -rf test
test -f assets/models/lineart.onnx || { echo "نموذج الذكاء الاصطناعي غير موجود"; exit 1; }
python -m pip install -q pillow
python ../tools/flutter_assets.py
python ci/patch.py "$PLATFORM"
