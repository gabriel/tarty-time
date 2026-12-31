#!/bin/bash
set -euo pipefail

# Stage a copy so adding notices or signing never alters Xcode's build products.
variant=$1
app=$2
identity=${3:--}
ditto ".build/$variant/Build/Products/Release/$(basename "$app")" "$app"
packages=$(python3 -B scripts/packages.py source-packages "$variant")
licenses="$app/Contents/Resources/Licenses"
mkdir -p "$licenses"
for package in fritz model-catalog swift-component-catalog swift-forms-ui swift-settings-ui swift-toast swift-concurrency-extras; do
  cp "$packages/checkouts/$package/LICENSE" "$licenses/$package.txt"
done
cp "$packages/checkouts/model-catalog/"{Epoch-AI,Kingy-AI}.txt "$licenses/"
cp "$packages/checkouts/swift-component-catalog/Packages/Bonsplit/LICENSE" "$licenses/Bonsplit.txt"
cp "$packages/artifacts/sparkle/Sparkle/LICENSE" "$licenses/Sparkle.txt"
cp Tarty.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved "$licenses/Package.resolved"

options=(--sign "$identity")
if [[ "$identity" != "-" ]]; then
  options+=(--options runtime --timestamp)
fi
"${PROJECT_KIT_ROOT:+$PROJECT_KIT_ROOT/}project-kit" sign-sparkle "$app" "${options[@]}"
codesign --force "${options[@]}" "$app"
codesign --verify --deep --strict "$app"

# Signature verification alone does not exercise dyld's library validation.
executable=$(plutil -extract CFBundleExecutable raw "$app/Contents/Info.plist")
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
test "$("$app/Contents/MacOS/$executable" --version)" = "Tarty $version"
