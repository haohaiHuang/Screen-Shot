#!/bin/bash
set -euo pipefail

paths=(Package.swift Sources Tests Tools/RepoChecks/Package.swift Tools/RepoChecks/Sources)
case "$1" in
  lint)
    exec swift format lint --strict --configuration .swift-format --recursive "${paths[@]}"
    ;;
  format)
    exec swift format format --in-place --configuration .swift-format --recursive "${paths[@]}"
    ;;
esac

echo "Usage: bash scripts/swift-format.sh {lint|format}" >&2
exit 1
