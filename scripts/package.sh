#!/bin/bash
set -euo pipefail

variant=mac
name=Tarty
bundle=dev.fritz.Tarty
if [[ "${1:-}" == beta ]]; then
  variant=beta
  name=TartyBeta
  bundle=dev.fritz.Tarty.beta
fi
python3 -B scripts/packages.py "$variant" -quiet -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath ".build/$variant" \
  TARTY_PRODUCT="$name" TARTY_BUNDLE_ID="$bundle" CODE_SIGN_IDENTITY=- build
mkdir -p dist
work=$(mktemp -d dist/.package.XXXXXXXX)
trap 'rm -rf "$work"' EXIT
bash scripts/stage-app.sh "$variant" "$work/$name.app"
ditto -c -k --keepParent "$work/$name.app" "$work/$name.zip"
if [[ "$variant" == beta ]]; then
  mv "$work/$name.zip" dist/
  echo "Created dist/TartyBeta.zip for local use."
  exit 0
fi
if [[ -e dist/Tarty.app ]]; then
  mv dist/Tarty.app "$work/previous.app"
fi
mv "$work/Tarty.app" "$work/Tarty.zip" dist/
echo "Created dist/Tarty.app and dist/Tarty.zip for local use."
