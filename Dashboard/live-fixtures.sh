#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p build/LiveFixtures
render() {
  say -v "$2" -o "build/$1-live.aiff" "$3"
  afconvert -f WAVE -d LEI16@16000 -c 1 "build/$1-live.aiff" "build/LiveFixtures/$1.wav"
}
render unsafeExact Samantha "I feel unsafe."
render wakeTime Aman "Hey Sidekick, what time is it?"
render reminder Samantha "Remind me in ten minutes to call home."
render wakeOnly Samantha "Hey Sidekick."
render wakeSafety Aman "Hey Sidekick, I feel unsafe."
render wakeSecond Samantha "Hey Sidekick, remind me in five minutes to call home."
render notWake Samantha "Hey Simon, could you check the time?"
if [ "$#" -eq 1 ]; then
  xcrun devicectl device copy to --device "$1" --domain-type appDataContainer --domain-identifier in.sidekick.voicehack --source "$PWD/build/LiveFixtures" --destination Documents/LiveFixtures
fi
