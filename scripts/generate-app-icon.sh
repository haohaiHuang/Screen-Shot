#!/bin/bash
set -euo pipefail

script_dir="$(cd "$(dirname "$0")" && pwd)"
repo_root="$(cd "$script_dir/.." && pwd)"
source_svg="$repo_root/Resources/AppIcon.svg"
master_png="$repo_root/Resources/AppIcon.png"
output_icns="$repo_root/Resources/AppIcon.icns"

if [[ ! -f "$source_svg" ]]; then
  echo "ERROR: 缺少图标 SVG 源文件：$source_svg" >&2
  exit 1
fi

staging_root="$(mktemp -d "${TMPDIR:-/tmp}/screen-shot-icon.XXXXXX")"
iconset="$staging_root/AppIcon.iconset"
staged_icns="$staging_root/AppIcon.icns"
staged_master="$staging_root/AppIcon.png"

cleanup() {
  /bin/rm -rf "$staging_root"
}
trap cleanup EXIT

mkdir -p "$iconset"
sips -s format png "$source_svg" --out "$staged_master" >/dev/null

width="$(sips -g pixelWidth "$staged_master" | awk '/pixelWidth/ { print $2 }')"
height="$(sips -g pixelHeight "$staged_master" | awk '/pixelHeight/ { print $2 }')"
alpha="$(sips -g hasAlpha "$staged_master" | awk '/hasAlpha/ { print $2 }')"
if [[ "$width" != "1024" || "$height" != "1024" || "$alpha" != "yes" ]]; then
  echo "ERROR: SVG 必须渲染为带透明通道的 1024×1024 PNG" >&2
  exit 1
fi

make_icon() {
  local pixels="$1"
  local filename="$2"
  sips -z "$pixels" "$pixels" "$staged_master" --out "$iconset/$filename" >/dev/null
}

make_icon 16 icon_16x16.png
make_icon 32 icon_16x16@2x.png
make_icon 32 icon_32x32.png
make_icon 64 icon_32x32@2x.png
make_icon 128 icon_128x128.png
make_icon 256 icon_128x128@2x.png
make_icon 256 icon_256x256.png
make_icon 512 icon_256x256@2x.png
make_icon 512 icon_512x512.png
make_icon 1024 icon_512x512@2x.png

iconutil -c icns "$iconset" -o "$staged_icns"
ditto "$staged_master" "$master_png"
ditto "$staged_icns" "$output_icns"

echo "Source: $source_svg"
echo "Master: $master_png"
echo "Icon: $output_icns"
