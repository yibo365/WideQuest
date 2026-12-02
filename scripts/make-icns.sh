#!/bin/zsh
# assets/icon-1024.png → assets/AppIcon.icns (bundle.sh copies it into the app)
set -e
cd ${0:A:h}/..
export DEVELOPER_DIR=${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}
swift scripts/make-icon.swift assets/icon-1024.png
SET=$(mktemp -d)/AppIcon.iconset; mkdir -p $SET
for s in 16 32 128 256 512; do
  sips -z $s $s assets/icon-1024.png --out $SET/icon_${s}x${s}.png >/dev/null
  sips -z $((s*2)) $((s*2)) assets/icon-1024.png --out $SET/icon_${s}x${s}@2x.png >/dev/null
done
iconutil -c icns $SET -o assets/AppIcon.icns
echo "wrote assets/AppIcon.icns"
