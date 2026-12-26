#!/bin/bash
# Builds the unsigned Jarvis.ipa on a macOS runner. Run from the repo root.
set -euo pipefail

# GitHub's Macs keep several Xcode_*.app; a home Mac has one Xcode.app, already chosen.
newest=$(ls -d /Applications/Xcode_*.app 2>/dev/null | grep -vi beta | sort -V | tail -1 || true)
if [ -n "$newest" ]; then
  echo "Using $newest"
  sudo xcode-select -s "$newest"
fi
xcodebuild -version

# The neural voice model (Kokoro, about 330 MB), from the sherpa-onnx project's releases.
if [ ! -f voicemodel/kokoro-en-v0_19/model.onnx ]; then
  mkdir -p voicemodel
  curl -fL --retry 3 -o kokoro.tar.bz2 \
    https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/kokoro-en-v0_19.tar.bz2
  tar xjf kokoro.tar.bz2 -C voicemodel
  rm kokoro.tar.bz2
fi
# The Gujarati voice (about 80 MB), from the same releases.
if [ ! -f voicemodel/vits-mimic3-gu_IN-cmu-indic_low/gu_IN-cmu-indic_low.onnx ]; then
  curl -fL --retry 3 -o gujarati.tar.bz2 \
    https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/vits-mimic3-gu_IN-cmu-indic_low.tar.bz2
  tar xjf gujarati.tar.bz2 -C voicemodel
  rm gujarati.tar.bz2
fi
# Tells voices apart in a meeting (30 MB, 3D-Speaker's CAM++), from the same releases.
if [ ! -f voicemodel/speaker/campplus.onnx ]; then
  mkdir -p voicemodel/speaker
  curl -fL --retry 3 -o voicemodel/speaker/campplus.onnx \
    https://github.com/k2-fsa/sherpa-onnx/releases/download/speaker-recongition-models/3dspeaker_speech_campplus_sv_en_voxceleb_16k.onnx
fi
echo "98daf9bcf1c8abf3db374fec4c27a5eda7c58705bb3f180d057b085a72a88bb5  voicemodel/speaker/campplus.onnx" | shasum -a 256 -c -
# Hears "Hey Jarvis" (7 MB, LiveKit WakeWord, Apache-2.0).
if [ ! -f voicemodel/wake/hey_jarvis.onnx ]; then
  mkdir -p voicemodel/wake
  curl -fL --retry 3 -o voicemodel/wake/hey_jarvis.onnx \
    https://github.com/livekit/livekit-wakeword/releases/download/v2.2.0/hey_jarvis.onnx
fi
echo "8b554c50809888ac14f67fa21acc3bd85e58f5678ee4f2be5d0041f9a2e62843  voicemodel/wake/hey_jarvis.onnx" | shasum -a 256 -c -
# llama.cpp, pinned: its interface changes often.
if [ ! -d vendor/build-apple/llama.xcframework ]; then
  mkdir -p vendor
  curl -fL --retry 3 -o llama.zip \
    https://github.com/ggml-org/llama.cpp/releases/download/b13526/llama-b13526-xcframework.zip
  echo "5e0f93927309dd54248778bef5f442d78cc8fe85502e3eba803a43c803d45e8e  llama.zip" | shasum -a 256 -c -
  unzip -q llama.zip -d vendor
  rm llama.zip
fi
# transcribe.cpp (MIT), for the throwaway test of Flex on the phone.
if [ ! -d vendor/TranscribeCpp.xcframework ]; then
  curl -fL --retry 3 -o transcribe.zip \
    https://github.com/handy-computer/transcribe.cpp/releases/download/v0.6.0/TranscribeCpp.xcframework.zip
  echo "f28118bb9223a5165319fff039af5ba0c8d645b55840ea9644c7d9ca88363ccd  transcribe.zip" | shasum -a 256 -c -
  unzip -q transcribe.zip -d vendor
  rm transcribe.zip
fi
# MLX, under the Arjun voice, compiles its own graphics code.
xcrun metal --version || xcodebuild -downloadComponent MetalToolchain
ls -la voicemodel/kokoro-en-v0_19
test -d voicemodel/kokoro-en-v0_19/espeak-ng-data || { echo "Voice model is incomplete"; exit 1; }

brew install xcodegen
xcodegen generate

# The Meta values come from repository secrets. Without them the app builds for
# Meta's Developer Mode (ID 0), so a branch build with no secrets still works.
# Signing is off on purpose: Sideloadly signs the app when it is installed.
# The full log goes to a file; the console gets the lines worth reading.
# PIPESTATUS keeps xcodebuild's own exit code, so a failed build fails the job.
set +e
xcodebuild build   -project Jarvis.xcodeproj   -scheme Jarvis   -configuration Release   -destination 'generic/platform=iOS'   -derivedDataPath build   -skipPackagePluginValidation   CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY=""   CURRENT_PROJECT_VERSION="${GITHUB_RUN_NUMBER:-1}"   META_APP_ID="${META_APP_ID:-0}" META_CLIENT_TOKEN="${META_CLIENT_TOKEN:-0}" META_TEAM_ID="${META_TEAM_ID:-}"   OTHER_SWIFT_FLAGS='-Xfrontend -warn-long-expression-type-checking=500 -Xfrontend -warn-long-function-bodies=1000'   2>&1 | tee xcodebuild.log   | grep --line-buffered -E "^(Resolve|Fetching|Computing|Checking out|SwiftCompile|SwiftDriver|CompileSwift|Ld|GenerateDSYM|CopySwiftLibs|ProcessXCFramework|ExtractAppIntents|Strip|Copy) |error:|warning:|BUILD "   | cut -c1-200
status=${PIPESTATUS[0]}
set -e

if [ "$status" -ne 0 ]; then
  echo "xcodebuild failed with status $status"
  grep -n -A8 "error:" xcodebuild.log | head -300 || tail -100 xcodebuild.log
  exit "$status"
fi

app=build/Build/Products/Release-iphoneos/Jarvis.app
test -f "$app/Jarvis" || { echo "App executable is missing"; exit 1; }

test -f "$app/voicemodel/kokoro-en-v0_19/model.onnx" || { echo "Voice model is missing from the app"; exit 1; }
test -f "$app/voicemodel/speaker/campplus.onnx" || { echo "Speaker model is missing from the app"; exit 1; }

test -f "$app/voicemodel/wake/hey_jarvis.onnx" || { echo "Hey Jarvis model is missing from the app"; exit 1; }

test -f "$app/Frameworks/llama.framework/llama" || { echo "The language model library is missing from the app"; exit 1; }

test -f "$app/Frameworks/CTranscribe.framework/CTranscribe" || { echo "The Flex library is missing from the app"; exit 1; }
test -f "$app/testclips/gujarati.wav" || { echo "The test clips are missing from the app"; exit 1; }
find "$app" -name "*.metallib" | grep -qi cmlx || { echo "MLX's graphics code is missing from the app"; exit 1; }

test -f "$app/PlugIns/JarvisLive.appex/JarvisLive" || { echo "Dynamic Island extension is missing"; exit 1; }

# iOS keeps its old list of widgets when a new build carries an old number.
for plist in "$app/Info.plist" "$app/PlugIns/JarvisLive.appex/Info.plist"; do
  number=$(/usr/libexec/PlistBuddy -c "Print CFBundleVersion" "$plist")
  echo "$plist is build $number"
  test "$number" = "${GITHUB_RUN_NUMBER:-1}" || { echo "Wrong build number"; exit 1; }
done

rm -rf Payload Jarvis.ipa
mkdir Payload
cp -R "$app" Payload/
zip -qry Jarvis.ipa Payload
ls -la Jarvis.ipa
