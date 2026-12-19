#!/bin/bash
# File-only synthetic caller. Never opens the microphone or contacts Messages.
set -euo pipefail
cd "$(dirname "$0")/.."
sim="${1:?Pass a booted simulator UDID}"
mkdir -p build
xcodebuild -project Sidekick.xcodeproj -scheme Sidekick -configuration Debug \
  -destination "platform=iOS Simulator,id=$sim" -derivedDataPath build/verifySim build >build/sim-verify.log
xcrun simctl install "$sim" build/verifySim/Build/Products/Debug-iphonesimulator/Sidekick.app
data="$(xcrun simctl get_app_container "$sim" in.sidekick.voicehack data)"
dest="$data/Documents/MetroPreview"
mkdir -p "$dest"
bash Dashboard/conversation.sh
cp build/Conversation/{start,worry,where,scene,memory,private,recall,missing}.wav "$dest/"
say -v Samantha -o "$dest/wakeOnly.wav" --file-format=WAVE --data-format=LEI16@16000 "Hey Sidekick."
xcrun simctl launch --terminate-running-process "$sim" in.sidekick.voicehack --metro-preview
echo 'Open http://127.0.0.1:8768/#metro to inspect the redacted trace.'
python3 Dashboard/server.py --port 8768 --folder "$data/Library/Application Support/SidekickTraces"
