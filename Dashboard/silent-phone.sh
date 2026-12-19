#!/bin/bash
# Requires the current Sidekick Debug build on a paired, unlocked iPhone.
set -eu
cd "$(dirname "$0")/.."
device="${1:?Provide the paired iPhone device identifier}"
python3 Dashboard/stress.py
bash Dashboard/fixtures.sh
mkdir -p build/SpeechFixtures
cp build/audio/{en,hi,mix,hi2,mix2,neutral}.wav build/SpeechFixtures/
mkdir -p build/Conversation
cp Dashboard/CallerAudio/*.wav build/Conversation/
for folder in Stress SpeechFixtures Conversation; do
  xcrun devicectl device copy to --device "$device" --domain-type appDataContainer \
    --domain-identifier in.sidekick.voicehack --source "$PWD/build/$folder" \
    --destination "Documents/$folder" >/dev/null
done
xcrun devicectl device process launch --device "$device" --terminate-existing \
  in.sidekick.voicehack --silent-checks
