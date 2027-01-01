#!/bin/bash
set -euo pipefail

# Stage a copy so adding notices or signing never alters Xcode's build products.
variant=$1
app=$2
ditto ".build/$variant/Build/Products/Release/$(basename "$app")" "$app"
packages=$(python3 -B scripts/packages.py source-packages "$variant")
licenses="$app/Contents/Resources/Licenses"
bash scripts/notices.sh "$app" "$packages"
cp "$packages/artifacts/sparkle/Sparkle/LICENSE" "$licenses/Sparkle.txt"
cp TartyTime.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved "$licenses/Package.resolved"

"${PROJECT_KIT_ROOT:+$PROJECT_KIT_ROOT/}project-kit" sign-sparkle "$app" --sign -
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"

# Signature verification alone does not exercise dyld's library validation.
executable=$(plutil -extract CFBundleExecutable raw "$app/Contents/Info.plist")
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
test "$("$app/Contents/MacOS/$executable" --version)" = "TartyTime $version"
