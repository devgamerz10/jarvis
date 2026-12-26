#!/bin/bash
# One line on a home Mac builds Jarvis.ipa and puts it on the Desktop:
#   bash -c "$(curl -fsSL https://raw.githubusercontent.com/devgamerz10/jarvis/spike/on-phone-voice/ci/mac-build.sh)"
# Needs Xcode from the App Store, opened once. Installs Homebrew if it is missing.
set -euo pipefail

say() { printf '\n\033[1;33m==> %s\033[0m\n' "$1"; }

if [ ! -d /Applications/Xcode.app ]; then
  echo "Xcode is not installed. Install it from the App Store, open it once, then run this again."
  exit 1
fi

say "Your Mac password may be asked for. Typing it shows nothing: that is normal, press Enter."
sudo xcode-select -s /Applications/Xcode.app
sudo xcodebuild -license accept

if ! command -v brew >/dev/null 2>&1 && [ ! -x /opt/homebrew/bin/brew ] && [ ! -x /usr/local/bin/brew ]; then
  say "Installing Homebrew (a helper for the build tools)"
  NONINTERACTIVE=1 /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
fi
for b in /opt/homebrew/bin/brew /usr/local/bin/brew; do [ -x "$b" ] && eval "$("$b" shellenv)"; done

folder="$HOME/jarvis-build"
if [ -d "$folder/.git" ]; then
  say "Getting the newest Jarvis code"
  git -C "$folder" fetch -q origin spike/on-phone-voice
  git -C "$folder" reset -q --hard origin/spike/on-phone-voice
else
  say "Downloading the Jarvis code"
  git clone -q -b spike/on-phone-voice https://github.com/devgamerz10/jarvis.git "$folder"
fi

# Each home build needs a higher number than the last, or iOS keeps the old widgets.
counter="$HOME/.jarvis-build-number"
number=$(( $(cat "$counter" 2>/dev/null || echo 82) + 1 ))
echo "$number" > "$counter"

say "Building Jarvis (build $number). The first time takes 20-30 minutes."
cd "$folder"
GITHUB_RUN_NUMBER=$number bash ci/ios-build.sh

cp Jarvis.ipa "$HOME/Desktop/Jarvis-$number.ipa"
say "Done: Jarvis-$number.ipa is on the Desktop. AirDrop it to the laptop and install with Sideloadly."
