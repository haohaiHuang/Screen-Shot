#!/bin/bash
set -euo pipefail

fixture="$(mktemp -d)"
trap 'rm -rf "$fixture"' EXIT
mkdir "$fixture/repo" "$fixture/bin"
cp init.sh "$fixture/repo/init.sh"
export CHECK_SWIFT_LOG="$fixture/swift.log"

cat > "$fixture/bin/swift" <<'SWIFT'
#!/bin/bash
printf '%s\n' "$*" >> "$CHECK_SWIFT_LOG"
if [[ "$*" == "${CHECK_SWIFT_FAIL:-}" ]]; then
  exit "${CHECK_SWIFT_STATUS:?}"
fi
SWIFT
chmod +x "$fixture/bin/swift"
export PATH="$fixture/bin:$PATH"

run_case() {
  local name="$1" directory="$2" expected_status="$3" expected_last_call="$4" expected_message="$5"
  local status=0 last_call
  : > "$CHECK_SWIFT_LOG"
  (cd "$directory" && "$fixture/repo/init.sh") > "$fixture/output" 2>&1 || status=$?
  last_call="$(tail -n 1 "$CHECK_SWIFT_LOG")"
  if [[ "$status" != "$expected_status" || "$last_call" != "$expected_last_call" ]] ||
    ! /usr/bin/grep -Fq -- "$expected_message" "$fixture/output"; then
    echo "FAIL $name (status $status; last Swift call: $last_call)" >&2
    cat "$fixture/output" >&2
    return 1
  fi
  if [[ "$expected_status" != 0 ]] && /usr/bin/grep -Fq 'Verification Complete' "$fixture/output"; then
    echo "FAIL $name reported success after failing" >&2
    return 1
  fi
  echo "PASS $name"
}

repo="$fixture/repo"
run_case "wrong directory" "$fixture" 1 "" "仓库根目录"
run_case "missing manifest" "$repo" 1 "" "缺少 Package.swift"
touch "$repo/Package.swift"
run_case "missing runner" "$repo" 1 "" "缺少测试目录"
for runner in StitchingTests ExportTests CaptureLifecycleTests CapturePermissionTests; do
  mkdir -p "$repo/Tests/$runner"
done
CHECK_SWIFT_FAIL="--version" CHECK_SWIFT_STATUS=41 \
  run_case "toolchain failure" "$repo" 41 "--version" "--- Toolchain ---"
CHECK_SWIFT_FAIL=build CHECK_SWIFT_STATUS=42 \
  run_case "build failure" "$repo" 42 "build" "--- Build ---"
CHECK_SWIFT_FAIL="run ExportTests" CHECK_SWIFT_STATUS=43 \
  run_case "runner failure" "$repo" 43 "run ExportTests" "--- Test: ExportTests ---"
run_case "verification success" "$repo" 0 "run CapturePermissionTests" "Verification Complete"

diff -u - "$CHECK_SWIFT_LOG" <<'CALLS'
--version
build
run StitchingTests
run ExportTests
run CaptureLifecycleTests
run CapturePermissionTests
CALLS
