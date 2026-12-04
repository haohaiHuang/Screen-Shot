#!/bin/bash
set -euo pipefail

echo "=== Repository checks ==="
node --test scripts/check-repository.test.js
node scripts/check-repository.js
bash scripts/test-init.sh

echo "=== Swift formatting ==="
bash scripts/swift-format.sh lint

echo "=== Swift 6 language mode ==="
swift package dump-package | node -e '
  const manifest = JSON.parse(require("node:fs").readFileSync(0, "utf8"));
  const [mode] = manifest.swiftLanguageVersions ?? [];
  if (mode !== "6" || manifest.swiftLanguageVersions.length !== 1) {
    throw new Error("Set swiftLanguageModes to [.v6] in Package.swift.");
  }
  for (const target of manifest.targets) {
    for (const { tool, kind } of target.settings) {
      const flags = kind.unsafeFlags?._0 ?? [];
      if (tool === "swift" &&
          (kind.swiftLanguageMode || flags.some(flag => /^-swift-version(?:=|$)/.test(flag)))) {
        throw new Error(`${target.name} must inherit the package Swift 6 language mode.`);
      }
    }
  }
  console.log("Swift 6 language mode is active for all app and test targets.");
'

echo "=== SwiftUI design tokens ==="
swift build --package-path Tools/RepoChecks --force-resolved-versions --product RepoChecks
checks="$(swift build --package-path Tools/RepoChecks --show-bin-path)/RepoChecks"
"$checks" self-test
"$checks" design-tokens

echo "=== Build and application tests ==="
./init.sh
