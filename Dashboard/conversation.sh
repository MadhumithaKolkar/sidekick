#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p build/Conversation
render_line() {
  say -v Samantha -o "build/Conversation/$1.wav" --file-format=WAVE --data-format=LEI16@16000 "$2"
}
render_line start "I feel unsafe. Someone is following me."
render_line worry "No, but I am panicking."
render_line where "I'm at the metro station near gate number two."
render_line scene "I can see a security guard and a ticket counter."
render_line sos "Send SOS."
render_line memory "Remember that Priya works at Razorpay."
render_line private "My PIN is four two eight six."
render_line recall "Who is Priya?"
render_line missing "Who is Neha?"
render_line poster "Read this poster."
