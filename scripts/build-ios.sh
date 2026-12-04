#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
work="$(mktemp -d "${TMPDIR:-/tmp}/deepseek-ipa.XXXXXX")"
trap 'rm -rf "$work"' EXIT
pnpm run build:ios-web
xcodebuild -project ios/DeepseekChat.xcodeproj -scheme DeepseekChat \
  -configuration Release -destination 'generic/platform=iOS' -derivedDataPath "$work/DerivedData" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build
mkdir -p "$work/Payload" artifacts
ditto "$work/DerivedData/Build/Products/Release-iphoneos/DeepseekChat.app" "$work/Payload/DeepseekChat.app"
(cd "$work" && /usr/bin/zip -qry DeepseekChat.ipa Payload)
unzip -tq "$work/DeepseekChat.ipa"
mv "$work/DeepseekChat.ipa" artifacts/DeepseekChat.ipa
echo "IPA: $PWD/artifacts/DeepseekChat.ipa"
