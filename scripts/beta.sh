#!/bin/bash
set -euo pipefail

# A configured app owns its build scripts, signing and publication settings.
if [[ -e release.toml ]]; then
  exec "${PROJECT_KIT_ROOT:+$PROJECT_KIT_ROOT/}project-kit" beta "$@"
fi

if (( $# )); then
  echo "Version arguments require the signed release.toml workflow." >&2
  exit 2
fi
if [[ -n "${MAC_DEVELOPER_ID:-}" || -n "${MAC_NOTARY_PROFILE:-}" ]]; then
  : "${MAC_DEVELOPER_ID:?Set a Developer ID Application signing identity}"
  : "${MAC_NOTARY_PROFILE:?Set a notarytool Keychain profile}"
  [[ "$MAC_DEVELOPER_ID" == "Developer ID Application: "* ]] || {
    echo "Expected a Developer ID Application identity." >&2
    exit 2
  }
fi

python3 -B scripts/packages.py beta -quiet -configuration Release \
  -destination 'generic/platform=macOS' -derivedDataPath .build/beta \
  TARTY_PRODUCT=TartyBeta TARTY_BUNDLE_ID=dev.fritz.Tarty.beta CODE_SIGN_IDENTITY=- build
mkdir -p dist
work=$(mktemp -d dist/.beta.XXXXXXXX)
trap 'rm -rf "$work"' EXIT
app="$work/TartyBeta.app"
bash scripts/stage-app.sh beta "$app" "${MAC_DEVELOPER_ID:--}"

if [[ -n "${MAC_DEVELOPER_ID:-}" ]]; then
  ditto -c -k --keepParent "$app" "$work/submit.zip"
  xcrun notarytool submit "$work/submit.zip" --keychain-profile "$MAC_NOTARY_PROFILE" --wait
  xcrun stapler staple "$app"
  xcrun stapler validate "$app"
else
  echo "Local beta only. Set MAC_DEVELOPER_ID and MAC_NOTARY_PROFILE for a notarized ZIP."
fi
codesign --verify --deep --strict "$app"
ditto -c -k --keepParent "$app" "$work/TartyBeta.zip"
mv "$work/TartyBeta.zip" dist/
echo "Created dist/TartyBeta.zip"
