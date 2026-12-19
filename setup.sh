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

# Local Zipformer keyword spotting. Match the static Swift package checksums.
fetch_wake_asset() {
  local target="build/kws/$1"
  [ -s "$target" ] || curl -fL --retry 3 "$2" -o "$target"
  echo "$3  $target" | shasum -a 256 -c -
}
mkdir -p build/kws Vendor/Wake
fetch_wake_asset pkg.zip https://github.com/k2-fsa/sherpa-onnx/releases/download/xcframework/sherpa-onnx-v2.0.4-ios-static.xcframework.zip 4a4e58ea56acfb240003cb2fcf15c88117b3afbc75e779ab7fa12c7a005c8979
fetch_wake_asset ort2.zip https://github.com/csukuangfj/onnxruntime-libs/releases/download/v1.28.2/onnxruntime-ios-static-xcframework-1.28.2.xcframework.zip 2c2299acbb461d26d4bac4bc85985d40e7c7177ed6072703ae0846d88b0b4599
unzip -qo build/kws/pkg.zip -d Vendor
unzip -qo build/kws/ort2.zip -d Vendor
kws=sherpa-onnx-kws-zipformer-gigaspeech-3.3M-2024-01-01
fetch_wake_asset normal.tar.bz2 "https://github.com/k2-fsa/sherpa-onnx/releases/download/kws-models/$kws.tar.bz2" f170013b4716e41b62b9bfd809687c207cef798ef9bc6534d524e17af9b6561a
tar xf build/kws/normal.tar.bz2 -C build/kws
cp "build/kws/$kws"/encoder-*.int8.onnx Vendor/Wake/encoder.onnx
cp "build/kws/$kws"/joiner-*.int8.onnx Vendor/Wake/joiner.onnx
cp "build/kws/$kws/decoder-epoch-12-avg-2-chunk-16-left-64.onnx" Vendor/Wake/decoder.onnx
cp "build/kws/$kws/tokens.txt" Vendor/Wake/
printf '▁HE Y ▁ SIDE K IC K\n▁HE Y ▁ SIDE ▁K IC K\n' > Vendor/Wake/keywords.txt
