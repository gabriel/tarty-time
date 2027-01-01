#!/bin/bash
set -euo pipefail

variant=mac
name=TartyTime
bundle=dev.fritz.Tarty
if [[ "${1:-}" == beta ]]; then
  variant=beta
  name=TartyTimeBeta
  bundle=dev.fritz.Tarty.beta
fi
python3 -B scripts/packages.py "$variant" -quiet -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath ".build/$variant" \
  TARTYTIME_PRODUCT="$name" TARTYTIME_BUNDLE_ID="$bundle" CODE_SIGN_IDENTITY=- build
mkdir -p dist
work=$(mktemp -d dist/.package.XXXXXXXX)
trap 'rm -rf "$work"' EXIT
bash scripts/stage-app.sh "$variant" "$work/$name.app"
ditto -c -k --keepParent "$work/$name.app" "$work/$name.zip"
if [[ "$variant" == beta ]]; then
  mv "$work/$name.zip" dist/
  echo "Created dist/TartyTimeBeta.zip for local use."
  exit 0
fi
if [[ -e dist/TartyTime.app ]]; then
  mv dist/TartyTime.app "$work/previous.app"
fi
mv "$work/TartyTime.app" "$work/TartyTime.zip" dist/
echo "Created dist/TartyTime.app and dist/TartyTime.zip for local use."
