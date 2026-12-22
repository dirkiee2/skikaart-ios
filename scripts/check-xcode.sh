#!/usr/bin/env bash
# Controleer de geselecteerde toolchain voordat we bouwen of ondertekenen.
set -euo pipefail
version=$(xcodebuild -version)
echo "$version"
if ! grep -Eq '^Xcode 27([.]|$)' <<<"$version"; then
  echo "::error::Skikaart vereist Xcode 27.x op de GitHub-runner"
  exit 1
fi
for sdk in iphoneos watchos; do
  number=$(xcrun --sdk "$sdk" --show-sdk-version)
  echo "$sdk $number"
  [[ "$number" == 27.* ]] || { echo "::error::SDK 27 voor $sdk ontbreekt"; exit 1; }
done
