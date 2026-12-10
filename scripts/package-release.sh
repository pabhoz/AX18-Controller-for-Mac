#!/bin/bash
# Builds and zips a release: dist/AX18-Controller-<version>-macOS.zip (the app),
# dist/ax18-cli-<version>-macOS.zip (the CLI) and dist/SHA256SUMS.txt.
# Usage: VERSION=0.1.0 ./scripts/package-release.sh
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${VERSION:-0.1.0}"
export VERSION
./scripts/build-app.sh

swift run -c release ax18-checks

cd dist
APP_ZIP="AX18-Controller-${VERSION}-macOS.zip"
CLI_ZIP="ax18-cli-${VERSION}-macOS.zip"
rm -f "$APP_ZIP" "$CLI_ZIP" SHA256SUMS.txt
# ditto keeps the bundle structure, symlinks and the ad-hoc signature intact.
ditto -c -k --sequesterRsrc --keepParent "AX18 Controller.app" "$APP_ZIP"
ditto -c -k --sequesterRsrc ax18 "$CLI_ZIP"
shasum -a 256 "$APP_ZIP" "$CLI_ZIP" > SHA256SUMS.txt
cat SHA256SUMS.txt
