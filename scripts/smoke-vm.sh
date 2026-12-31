#!/bin/bash
set -euo pipefail

# Only this explicit task downloads media or boots a guest. Keep the image
# outside the library and attach it read-only on both start and resume.
work=$(mktemp -d "${TMPDIR:-/tmp}/tarty-installer.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
if [[ -z "${TARTY_TEST_ISO:-}" ]]; then
  file=alpine-virt-3.25.1-aarch64.iso
  url="https://dl-cdn.alpinelinux.org/alpine/v3.25/releases/aarch64/$file"
  checksum=cf1d3e11b10a910f56c09f5c72209f895ad568cc1bf05518958c3d1675bd4ebd
  curl --proto '=https' --fail --location --retry 2 --max-time 180 --output "$work/$file" "$url"
  (cd "$work" && echo "$checksum  $file" | shasum -a 256 -c -)
  export TARTY_TEST_ISO="$work/$file"
fi
TARTY_BOOT=1 python3 -B scripts/packages.py test
