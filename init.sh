#!/bin/bash
set -e

if [[ ! . -ef "$(dirname -- "${BASH_SOURCE[0]}")" ]]; then
  echo "ERROR: 请在 Screen-Shot 仓库根目录运行 ./init.sh" >&2
  exit 1
fi

if [ ! -f Package.swift ]; then
  echo "ERROR: 缺少 Package.swift" >&2
  exit 1
fi

runners=(StitchingTests ExportTests CaptureLifecycleTests CapturePermissionTests)
for runner in "${runners[@]}"; do
  if [ ! -d "Tests/$runner" ]; then
    echo "ERROR: 缺少测试目录 Tests/$runner" >&2
    exit 1
  fi
done

echo "=== Harness Initialization ==="

# 环境检查：macOS 开发环境
echo "--- Platform ---"
uname -s
sw_vers

echo "--- Toolchain ---"
echo "要求 Apple Swift 6.2+（Command Line Tools 即可）。"
swift --version

echo "--- Build ---"
swift build

# 无框架断言 runner 通过可执行程序的退出码报告结果。
for runner in "${runners[@]}"; do
  echo "--- Test: $runner ---"
  swift run "$runner"
done

echo "=== Verification Complete ==="
