#!/bin/bash
set -e
cd "$(dirname "$0")/.."
mkdir -p build/audio
say -v Aman -o build/audio/en.aiff 'I feel unsafe. Someone is following me.'
say -v Lekha -o build/audio/hi.aiff 'मुझे डर लग रहा है। कोई मेरा पीछा कर रहा है।'
say -v Lekha -o build/audio/mix.aiff 'मुझे अनसेफ लग रहा है। कोई मुझे फॉलो कर रहा है।'
say -v Lekha -o build/audio/hi2.aiff 'मैं सुरक्षित नहीं हूँ। कृपया मदद कीजिए।'
say -v Lekha -o build/audio/mix2.aiff 'मेट्रो स्टेशन पे मुझे बहुत डर लग रहा है।'
say -v Aman -o build/audio/neutral.aiff 'Remember this spot near the station.'
for f in en hi mix hi2 mix2 neutral;do afconvert -f WAVE -d LEI16@16000 -c 1 build/audio/$f.aiff build/audio/$f.wav;done
