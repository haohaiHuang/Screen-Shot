#!/bin/bash
set -euo pipefail

script_dir="$(cd "$(dirname "$0")" && pwd)"
repo_root="$(cd "$script_dir/.." && pwd)"
info_plist="$repo_root/Packaging/Info.plist"
icon_file="$repo_root/Resources/AppIcon.icns"
license_file="$repo_root/LICENSE"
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

if [[ ! -f "$license_file" ]]; then
  echo "ERROR: 缺少许可证：$license_file" >&2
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

mkdir -p "$output_root"
staging_root="$(mktemp -d "$output_root/.screen-shot-package.XXXXXX")"
candidate_dir="$staging_root/candidate"
backup_dir="$staging_root/backup"
staging_app="$candidate_dir/Screen-Shot.app"
lock_dir="$output_root/.screen-shot-package.lock"
artifacts=("Screen-Shot.app")
locked=0
publishing=0

cleanup() {
  local status=$? artifact target
  local rollback_failed=0
  if [[ "$publishing" == 1 ]]; then
    for artifact in "${artifacts[@]}"; do
      target="$output_root/$artifact"
      # A missing staged entry means its rename to the final path succeeded.
      if [[ ! -e "$candidate_dir/$artifact" ]] && ! /bin/rm -rf "$target"; then
        rollback_failed=1
        continue
      fi
      if [[ -e "$backup_dir/$artifact" || -L "$backup_dir/$artifact" ]]; then
        mv "$backup_dir/$artifact" "$target" || rollback_failed=1
      fi
    done
  fi
  if [[ "$rollback_failed" == 1 ]]; then
    echo "ERROR: 无法完整恢复原产物，备份保留在 $backup_dir" >&2
    status=1
  else
    /bin/rm -rf "$staging_root" || status=1
  fi
  if [[ "$locked" == 1 ]]; then
    rmdir "$lock_dir" || status=1
  fi
  exit "$status"
}
trap cleanup EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

mkdir -p "$staging_app/Contents/MacOS" "$staging_app/Contents/Resources"
ditto "$info_plist" "$staging_app/Contents/Info.plist"
ditto "$release_executable" "$staging_app/Contents/MacOS/ScreenShot"
chmod 755 "$staging_app/Contents/MacOS/ScreenShot"

ditto "$icon_file" "$staging_app/Contents/Resources/AppIcon.icns"
ditto "$license_file" "$staging_app/Contents/Resources/LICENSE"

codesign \
  --force \
  --deep \
  --sign - \
  --requirements "=designated => identifier \"$bundle_id\"" \
  "$staging_app"

plutil -lint "$staging_app/Contents/Info.plist"
codesign --verify --deep --strict --verbose=2 "$staging_app"

# 可选打包分发 DMG（默认开启，MAKE_DMG=0 只更新应用包）。
if [[ "${MAKE_DMG:-1}" != "0" ]]; then
  app_version="$(plutil -extract CFBundleShortVersionString raw -o - "$info_plist")"
  dmg_name="Screen-Shot-$app_version.dmg"
  dmg_path="$output_root/$dmg_name"
  artifacts+=("$dmg_name" "$dmg_name.sha256")
  echo ""
  echo "=== 构建 DMG: $dmg_path ==="
  dmg_stage="$staging_root/dmg"
  mkdir "$dmg_stage"
  ditto "$staging_app" "$dmg_stage/Screen-Shot.app"
  /bin/ln -s /Applications "$dmg_stage/Applications"
  hdiutil create \
    -volname "Screen-Shot" \
    -srcfolder "$dmg_stage" \
    -format UDZO \
    "$candidate_dir/$dmg_name" >/dev/null
  hdiutil verify "$candidate_dir/$dmg_name" >/dev/null
  (
    cd "$candidate_dir"
    shasum -a 256 "$dmg_name" >"$dmg_name.sha256"
    shasum -a 256 -c "$dmg_name.sha256"
  )
fi

mkdir "$backup_dir"
if ! mkdir "$lock_dir"; then
  echo "ERROR: 无法锁定产物目录：$output_root" >&2
  exit 1
fi
locked=1
publishing=1
for artifact in "${artifacts[@]}"; do
  target="$output_root/$artifact"
  if [[ -e "$target" || -L "$target" ]]; then
    mv "$target" "$backup_dir/$artifact"
  fi
  mv "$candidate_dir/$artifact" "$target"
done
publishing=0

if [[ "${MAKE_DMG:-1}" != "0" ]]; then
  echo "DMG: $dmg_path"
  echo "SHA256: $(awk '{print $1}' "$dmg_path.sha256")"
fi

echo "Bundle ID: $bundle_id"
echo "App: $app_bundle"
