#!/bin/bash
set -euo pipefail

# Both Project Kit distributions and local packages include these notices.
licenses="$1/Contents/Resources/Licenses"
packages=$2
mkdir -p "$licenses"
for package in fritz model-catalog swift-component-catalog swift-forms-ui swift-settings-ui swift-toast swift-concurrency-extras; do
  cp "$packages/checkouts/$package/LICENSE" "$licenses/$package.txt"
done
cp "$packages/checkouts/model-catalog/"{Epoch-AI,Kingy-AI}.txt "$licenses/"
cp "$packages/checkouts/swift-component-catalog/Packages/Bonsplit/LICENSE" "$licenses/Bonsplit.txt"
