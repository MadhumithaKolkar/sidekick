#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p Vendor build/vendor
zip=build/vendor/llama-b6500-xcframework.zip
if [ ! -d Vendor/llama.xcframework ]; then
 [ -f "$zip" ] || curl -fL --retry 3 https://github.com/ggml-org/llama.cpp/releases/download/b6500/llama-b6500-xcframework.zip -o "$zip"
 echo "00e8636fdb02a2cbfec5612d8835b1cc33a1a23242195db331933ce7d4514975  $zip" | shasum -a 256 -c -
 unzip -qo "$zip" -d build/vendor
 cp -R build/vendor/build-apple/llama.xcframework Vendor/
fi
model=qwen2.5-0.5b-instruct-q4_k_m.gguf
revision=9217f5db79a29953eb74d5343926648285ec7e67
cached="$HOME/.cache/huggingface/hub/models--Qwen--Qwen2.5-0.5B-Instruct-GGUF/snapshots/$revision/$model"
if [ ! -f Vendor/sidekick.gguf ]; then
 if [ -f "$cached" ]; then cp -L "$cached" Vendor/sidekick.gguf
 else curl -fL --retry 3 "https://huggingface.co/Qwen/Qwen2.5-0.5B-Instruct-GGUF/resolve/$revision/$model" -o Vendor/sidekick.gguf; fi
fi
echo "74a4da8c9fdbcd15bd1f6d01d621410d31c6fc00986f5eb687824e7b93d7a9db  Vendor/sidekick.gguf" | shasum -a 256 -c -
whisper=build/vendor/whisper-b5907-xcframework.zip
if [ ! -d Vendor/whisper.xcframework ]; then
 [ -f "$whisper" ] || curl -fL --retry 3 https://github.com/ggml-org/whisper.cpp/releases/download/b5907/whisper-b5907-xcframework.zip -o "$whisper"
 echo "2482ad38f3c8f25a0521d284c9ad3e5838aaa812f57c936f32624b9b7b1bc36c  $whisper" | shasum -a 256 -c -
 unzip -qo "$whisper" -d build/vendor/whisper
 cp -R build/vendor/whisper/build-apple/whisper.xcframework Vendor/
fi
[ -f Vendor/ggml-small-q5_1.bin ] || curl -fL --retry 3 https://huggingface.co/ggerganov/whisper.cpp/resolve/main/ggml-small-q5_1.bin -o Vendor/ggml-small-q5_1.bin
echo "ae85e4a935d7a567bd102fe55afc16bb595bdb618e11b2fc7591bc08120411bb  Vendor/ggml-small-q5_1.bin" | shasum -a 256 -c -
vad=ggml-silero-v6.2.0.bin
[ -f "Vendor/$vad" ] || curl -fL --retry 3 "https://huggingface.co/ggml-org/whisper-vad/resolve/main/$vad" -o "Vendor/$vad"
echo "2aa269b785eeb53a82983a20501ddf7c1d9c48e33ab63a41391ac6c9f7fb6987  Vendor/$vad" | shasum -a 256 -c -
