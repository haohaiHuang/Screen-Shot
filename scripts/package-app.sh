#!/bin/bash
set -euo pipefail

script_dir="$(cd "$(dirname "$0")" && pwd)"
repo_root="$(cd "$script_dir/.." && pwd)"
info_plist="$repo_root/Packaging/Info.plist"
icon_file="$repo_root/Resources/AppIcon.icns"
output_root="$repo_root/.build/app"
app_bundle="$output_root/Screen-Shot.app"
bundle_id="com.huanghaohai.screenshot"

if [[ ! -f "$info_plist" ]]; then
  echo "ERROR: 缺少打包元数据：$info_plist" >&2
  exit 1
fi

if [[ ! -f "$icon_file" ]]; then
  echo "ERROR: 缺少正式应用图标：$icon_file" >&2
  echo "请先运行 ./scripts/generate-app-icon.sh" >&2
  exit 1
fi

plist_bundle_id="$(plutil -extract CFBundleIdentifier raw -o - "$info_plist")"
if [[ "$plist_bundle_id" != "$bundle_id" ]]; then
  echo "ERROR: Info.plist Bundle ID 为 $plist_bundle_id，预期为 $bundle_id" >&2
  exit 1
fi

echo "=== Build Screen-Shot.app ==="
swift build --package-path "$repo_root" -c release --product ScreenShot
release_bin_dir="$(swift build --package-path "$repo_root" -c release --show-bin-path)"
release_executable="$release_bin_dir/ScreenShot"

if [[ ! -x "$release_executable" ]]; then
  echo "ERROR: Release 可执行文件不存在：$release_executable" >&2
  exit 1
fi

staging_root="$(mktemp -d "${TMPDIR:-/tmp}/screen-shot-package.XXXXXX")"
staging_app="$staging_root/Screen-Shot.app"

cleanup() {
  /bin/rm -rf "$staging_root"
}
trap cleanup EXIT

mkdir -p "$staging_app/Contents/MacOS" "$staging_app/Contents/Resources"
ditto "$info_plist" "$staging_app/Contents/Info.plist"
ditto "$release_executable" "$staging_app/Contents/MacOS/ScreenShot"
chmod 755 "$staging_app/Contents/MacOS/ScreenShot"

ditto "$icon_file" "$staging_app/Contents/Resources/AppIcon.icns"

codesign \
  --force \
  --deep \
  --sign - \
  --requirements "=designated => identifier \"$bundle_id\"" \
  "$staging_app"

plutil -lint "$staging_app/Contents/Info.plist"
codesign --verify --deep --strict --verbose=2 "$staging_app"

mkdir -p "$output_root"
if [[ -e "$app_bundle" ]]; then
  expected_bundle="$repo_root/.build/app/Screen-Shot.app"
  if [[ "$app_bundle" != "$expected_bundle" ]]; then
    echo "ERROR: 拒绝替换非预期路径：$app_bundle" >&2
    exit 1
  fi
  /bin/rm -rf "$app_bundle"
fi
mv "$staging_app" "$app_bundle"

# ─── 可选:打包分发 DMG(默认开启,MAKE_DMG=0 关闭)────────────────
if [[ "${MAKE_DMG:-1}" != "0" ]]; then
  app_version="$(plutil -extract CFBundleShortVersionString raw -o - "$info_plist")"
  dmg_path="$output_root/Screen-Shot-$app_version.dmg"
  echo ""
  echo "=== 构建 DMG: $dmg_path ==="
  dmg_stage="$(mktemp -d "${TMPDIR:-/tmp}/screen-shot-dmg.XXXXXX")"
  /bin/cp -R "$app_bundle" "$dmg_stage/Screen-Shot.app"
  /bin/ln -s /Applications "$dmg_stage/Applications"
  /bin/rm -f "$dmg_path"
  hdiutil create \
    -volname "Screen-Shot" \
    -srcfolder "$dmg_stage" \
    -ov -format UDZO \
    "$dmg_path" >/dev/null
  /bin/rm -rf "$dmg_stage"
  if [[ ! -f "$dmg_path" ]]; then
    echo "ERROR: DMG 生成失败：$dmg_path" >&2
    exit 1
  fi
  shasum -a 256 "$dmg_path" >"$dmg_path.sha256"
  echo "DMG: $dmg_path"
  echo "SHA256: $(awk '{print $1}' "$dmg_path.sha256")"
fi

echo "Bundle ID: $bundle_id"
echo "App: $app_bundle"
