#!/usr/bin/env bash
set -euo pipefail
ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"
for script in script/*.sh; do
  bash -n "$script"
done
git diff --check
cmp LICENSE Textend/Resources/Textend-LICENSE.txt
swift format lint --strict --recursive Textend Tests Package.swift
python3 script/test_release.py
python3 script/test_provisioning.py
swift test
./script/build_and_run.sh --build-only
