#!/bin/bash
set -euo pipefail

script_dir="$(cd "$(dirname "$0")" && pwd)"
repo_root="$(cd "$script_dir/.." && pwd)"
temp_base="${TMPDIR:-/tmp}"
temporary_root="$(mktemp -d "${temp_base%/}/screen-shot-package-tests.XXXXXX")"
app_version="$(/usr/bin/plutil -extract CFBundleShortVersionString raw -o - "$repo_root/Packaging/Info.plist")"
dmg_name="Screen-Shot-$app_version.dmg"
cleanup() {
  if [[ "${KEEP_PACKAGE_TESTS:-0}" == 1 ]]; then
    echo "Fixtures kept at $temporary_root" >&2
  else
    rm -rf "$temporary_root"
  fi
}
trap cleanup EXIT

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

make_fixture() {
  local name="$1"
  local fixture="$temporary_root/$name"
  mkdir -p "$fixture/scripts" "$fixture/Packaging" "$fixture/Resources" "$fixture/fake-build" "$fixture/mocks" "$fixture/.build/app"
  cp "$repo_root/scripts/package-app.sh" "$fixture/scripts/package-app.sh"
  cp "$repo_root/Packaging/Info.plist" "$fixture/Packaging/Info.plist"
  cp "$repo_root/Resources/AppIcon.icns" "$fixture/Resources/AppIcon.icns"
  cp "$repo_root/LICENSE" "$fixture/LICENSE"
  printf '%s\n' 'new release executable' >"$fixture/fake-build/ScreenShot"
  chmod 755 "$fixture/fake-build/ScreenShot"
  write_mocks "$fixture"
  printf '%s' "$fixture"
}

write_mocks() {
  local fixture="$1"
  local mock_dir="$fixture/mocks"

  cat >"$mock_dir/swift" <<'MOCK'
#!/bin/bash
set -euo pipefail
case " $* " in
  *" --package-path "* ) ;;
  *) exec /usr/bin/swift "$@" ;;
esac
if [[ "$*" == *"--show-bin-path"* ]]; then
  printf '%s\n' "$PACKAGE_APP_FIXTURE/fake-build"
fi
MOCK

  cat >"$mock_dir/ditto" <<'MOCK'
#!/bin/bash
set -euo pipefail
[[ "$1" == "$PACKAGE_APP_FIXTURE"/* && "$2" == "$PACKAGE_APP_FIXTURE"/* ]]
/bin/cp -R "$1" "$2"
MOCK

  cat >"$mock_dir/codesign" <<'MOCK'
#!/bin/bash
set -euo pipefail
for argument in "$@"; do
  [[ "$argument" == "$PACKAGE_APP_FIXTURE"/* ]] && exit 0
done
exit 1
MOCK

  cat >"$mock_dir/hdiutil" <<'MOCK'
#!/bin/bash
set -euo pipefail
if [[ "${PACKAGE_APP_FAULT:-}" == "hdiutil-create" && "$1" == "create" ]]; then
  exit 71
fi
case "$1" in
  create)
    while (($#)); do
      output_path="$1"
      shift
    done
    [[ "$output_path" == "$PACKAGE_APP_FIXTURE"/*/candidate/* ]]
    printf '%s\n' 'mock disk image bytes' >"$output_path"
    ;;
  verify)
    [[ "$2" == "$PACKAGE_APP_FIXTURE"/*/candidate/* && -f "$2" ]]
    ;;
  *) exit 1 ;;
esac
MOCK

  cat >"$mock_dir/mv" <<'MOCK'
#!/bin/bash
set -euo pipefail
source_path="$1"
if [[ "$source_path" == "$PACKAGE_APP_FIXTURE"/*/candidate/Screen-Shot.app \
  && "${PACKAGE_APP_FAULT:-}" == "final-app-mv" ]]; then
  exit 72
fi
if [[ "$source_path" == "$PACKAGE_APP_FIXTURE"/*/candidate/*.sha256 \
  && "${PACKAGE_APP_FAULT:-}" == "final-checksum-mv" ]]; then
  exit 73
fi
exec /bin/mv "$@"
MOCK

  chmod 755 "$mock_dir"/*
}

seed_prior_outputs() {
  local fixture="$1"
  local output_root="$fixture/.build/app"
  mkdir -p "$output_root/Screen-Shot.app/Contents"
  printf '%s\n' 'previous app executable' >"$output_root/Screen-Shot.app/Contents/ScreenShot"
  printf '%s\n' 'previous dmg bytes' >"$output_root/$dmg_name"
  (cd "$output_root" && shasum -a 256 "$dmg_name" >"$dmg_name.sha256")
  cp -R "$output_root" "$fixture/prior-snapshot"
}

assert_no_staging_or_lock() {
  local output_root="$1"
  shopt -s nullglob
  local staging=("$output_root"/.screen-shot-package.*)
  shopt -u nullglob
  [[ ! -e "$output_root/.screen-shot-package.lock" ]] || fail "lock left in $output_root"
  [[ ${#staging[@]} -eq 0 ]] || fail "staging directory left in $output_root"
}

run_packager() {
  local fixture="$1"
  local fault="${2:-}"
  set +e
  MAKE_DMG="${3:-1}" \
  PACKAGE_APP_FIXTURE="$fixture" \
  PACKAGE_APP_FAULT="$fault" \
  PATH="$fixture/mocks:$PATH" \
    /bin/bash -x "$fixture/scripts/package-app.sh" >"$fixture/run.log" 2>&1
  local status=$?
  set -e
  printf '%s' "$status"
}

assert_prior_outputs_unchanged() {
  local fixture="$1"
  diff -r "$fixture/prior-snapshot" "$fixture/.build/app" >/dev/null \
    || fail "prior app, DMG, or checksum changed in $fixture"
  (cd "$fixture/.build/app" && shasum -a 256 -c "$dmg_name.sha256" >/dev/null) \
    || fail "prior DMG checksum is invalid in $fixture"
  assert_no_staging_or_lock "$fixture/.build/app"
}

run_failure_case() {
  local name="$1"
  local fault="$2"
  local expected_status="$3"
  local fixture
  fixture="$(make_fixture "$name")"
  seed_prior_outputs "$fixture"
  local status
  status="$(run_packager "$fixture" "$fault")"
  [[ "$status" == "$expected_status" ]] \
    || fail "$name returned $status, expected $expected_status. See $fixture/run.log"
  assert_prior_outputs_unchanged "$fixture"
  echo "PASS $name preserves app, DMG, checksum, and cleans staging"
}

run_success_case() {
  local fixture
  fixture="$(make_fixture success)"
  seed_prior_outputs "$fixture"
  [[ "$(run_packager "$fixture")" == 0 ]] || fail "success case failed. See $fixture/run.log"
  [[ "$(cat "$fixture/.build/app/Screen-Shot.app/Contents/MacOS/ScreenShot")" == 'new release executable' ]] \
    || fail 'success case did not publish the new app'
  (cd "$fixture/.build/app" && shasum -a 256 -c "$dmg_name.sha256" >/dev/null) \
    || fail 'success case published an invalid DMG checksum'
  assert_no_staging_or_lock "$fixture/.build/app"
  echo 'PASS successful packaging publishes the new app and valid DMG checksum'
}

run_empty_output_failure_case() {
  local fixture
  fixture="$(make_fixture empty-output)"
  [[ "$(run_packager "$fixture" final-checksum-mv)" == 73 ]] \
    || fail 'empty-output fault did not reach the failing checksum move'
  [[ ! -e "$fixture/.build/app/Screen-Shot.app" ]] || fail 'empty-output rollback left an app bundle'
  [[ ! -e "$fixture/.build/app/$dmg_name" ]] || fail 'empty-output rollback left a DMG'
  [[ ! -e "$fixture/.build/app/$dmg_name.sha256" ]] || fail 'empty-output rollback left a checksum'
  assert_no_staging_or_lock "$fixture/.build/app"
  echo 'PASS checksum failure leaves an initially empty output directory empty'
}

run_no_dmg_case() {
  local fixture
  fixture="$(make_fixture no-dmg)"
  seed_prior_outputs "$fixture"
  [[ "$(run_packager "$fixture" "" 0)" == 0 ]] \
    || fail "MAKE_DMG=0 packaging failed. See $fixture/run.log"
  [[ "$(cat "$fixture/.build/app/Screen-Shot.app/Contents/MacOS/ScreenShot")" == 'new release executable' ]] \
    || fail 'MAKE_DMG=0 did not publish the new app'
  cmp "$fixture/prior-snapshot/$dmg_name" "$fixture/.build/app/$dmg_name" \
    || fail 'MAKE_DMG=0 changed the existing DMG'
  cmp "$fixture/prior-snapshot/$dmg_name.sha256" "$fixture/.build/app/$dmg_name.sha256" \
    || fail 'MAKE_DMG=0 changed the existing checksum'
  (cd "$fixture/.build/app" && shasum -a 256 -c "$dmg_name.sha256" >/dev/null) \
    || fail 'MAKE_DMG=0 left an invalid checksum'
  assert_no_staging_or_lock "$fixture/.build/app"
  echo 'PASS MAKE_DMG=0 updates the app and preserves the prior DMG and checksum'
}

run_success_case
run_failure_case hdiutil-failure hdiutil-create 71
run_failure_case app-mv-failure final-app-mv 72
run_failure_case checksum-mv-failure final-checksum-mv 73
run_empty_output_failure_case
run_no_dmg_case
echo 'All package-app rollback checks passed.'
