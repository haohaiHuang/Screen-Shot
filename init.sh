#!/bin/bash
set -e

echo "=== Harness Initialization ==="

# 环境检查：macOS 开发环境
echo "--- Platform ---"
uname -s
sw_vers

echo "--- Toolchain ---"
if xcodebuild -version 2>/dev/null; then
  :
else
  echo "WARN: 完整 Xcode 未安装（当前仅有 Command Line Tools），原生 macOS 开发需要安装 Xcode"
fi
if swift --version 2>/dev/null; then
  :
else
  echo "WARN: swift 工具链不可用"
fi

# 构建与测试（Package.swift 存在后生效）
if [ -f Package.swift ]; then
  echo "--- Build ---"
  swift build
  if [ -d Tests ]; then
    echo "--- Test ---"
    # 无框架断言 runner：CLT 工具链无 XCTest/Testing 模块，
    # 用普通 executable + 退出码代替 swift test
    swift run StitchingTests
    swift run ExportTests
    swift run CaptureLifecycleTests
    swift run CapturePermissionTests
  else
    echo "SKIP: Tests/ 不存在"
  fi
else
  echo "SKIP: Package.swift 尚未创建（feat-002 后启用 build/test）"
fi

echo "=== Verification Complete ==="
echo ""
echo "Next steps:"
echo "1. Read feature_list.json to see current feature state"
echo "2. Pick ONE unfinished feature to work on"
echo "3. Implement only that feature"
echo "4. Re-run verification before claiming done"
