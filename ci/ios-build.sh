#!/bin/bash
# Builds the unsigned Jarvis.ipa on a macOS runner. Run from the repo root.
set -euo pipefail

newest=$(ls -d /Applications/Xcode_*.app | grep -vi beta | sort -V | tail -1)
echo "Using $newest"
sudo xcode-select -s "$newest"
xcodebuild -version

brew install xcodegen
xcodegen generate

# Signing is off on purpose: Sideloadly signs the app when it is installed.
set +e
xcodebuild build \
  -project Jarvis.xcodeproj \
  -scheme Jarvis \
  -configuration Release \
  -destination 'generic/platform=iOS' \
  -derivedDataPath build \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY="" \
  > xcodebuild.log 2>&1
status=$?
set -e

if [ "$status" -ne 0 ]; then
  echo "xcodebuild failed with status $status"
  grep -n -A8 "error:" xcodebuild.log | head -300 || tail -100 xcodebuild.log
  exit "$status"
fi
grep -E "warning:" xcodebuild.log | sort -u | head -40 || true
grep "BUILD SUCCEEDED" xcodebuild.log

app=build/Build/Products/Release-iphoneos/Jarvis.app
test -f "$app/Jarvis" || { echo "App executable is missing"; exit 1; }

rm -rf Payload Jarvis.ipa
mkdir Payload
cp -R "$app" Payload/
zip -qry Jarvis.ipa Payload
ls -la Jarvis.ipa
