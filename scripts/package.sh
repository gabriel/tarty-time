#!/bin/bash
set -euo pipefail

python3 -B scripts/packages.py mac -quiet -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath .build/mac CODE_SIGN_IDENTITY=- build
mkdir -p dist
work=$(mktemp -d dist/.package.XXXXXXXX)
trap 'rm -rf "$work"' EXIT
bash scripts/stage-app.sh mac "$work/Tarty.app"
ditto -c -k --keepParent "$work/Tarty.app" "$work/Tarty.zip"
if [[ -e dist/Tarty.app ]]; then
  mv dist/Tarty.app "$work/previous.app"
fi
mv "$work/Tarty.app" "$work/Tarty.zip" dist/
echo "Created dist/Tarty.app and dist/Tarty.zip for local use."
