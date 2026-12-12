#!/bin/bash
# Called from the project root. Cache verified artifacts between builds.
set -euo pipefail
app=$1
cache=Build/talk
res="$app/Contents/Resources"
lib="$app/Contents/Frameworks"
mkdir -p "$cache/model" "$lib" "$res/GigaAM"
fetch() {
  local file=$1 hash=$2 url=$3
  if [[ ! -f "$file" || "$(shasum -a 256 "$file" | cut -d' ' -f1)" != "$hash" ]]; then
    curl -fsSL --retry 3 --connect-timeout 20 --max-time 600 "$url" -o "$file.part"
    echo "$hash  $file.part" | shasum -a 256 -c -
    mv "$file.part" "$file"
  fi
}
fetch "$cache/core.zip" e5ee190b0ec1ffb00b8bacb1b4b3aed1ad6ae4d4d16b9a4f245244cfe9c18e4a \
  https://files.pythonhosted.org/packages/23/9b/28d6b76762ced68a3f90328b14117edece2e833f276526b4ef24a1d1197e/sherpa_onnx_core-2.0.4-py3-none-macosx_11_0_arm64.whl
unzip -oq "$cache/core.zip" -d "$cache/core"
core="$cache/core/sherpa_onnx"
for name in onnxruntime sherpa-onnx-c-api; do
  cp "$core/lib/lib$name.dylib" "$lib/"
  codesign -f -s - "$lib/lib$name.dylib"
done
while read -r hash suffix; do
  file=gigaam_v3_e2e_rnnt_$suffix
  fetch "$cache/model/$file" "$hash" "https://huggingface.co/pantinor/gigaam-v3/resolve/main/$file?download=true"
  cp "$cache/model/$file" "$res/GigaAM/"
done <<'FILES'
781971998e6a355d6a714f6932a30eab295e7ba0d14fd7e0f78c83b87e811860 decoder.onnx
2cac62d0c270bd128f898f2be1a2d34780d524a6e9483888ebac7b00f97410f1 encoder_int8.onnx
602ff7017a93311aad34df1437c8d7f49911353c13d6eae7a6ee7b041339465c joint.onnx
7ddf22514c42c531358182c81446a8159771e9921019f09ae743ea622d40221d tokens.txt
FILES
cp Source/Voice/speech.py Source/Voice/install-voice.sh "$res/"
cp -R Source/Voice/Licenses "$res/"
bin="$app/Contents/MacOS/Recognize"
clang++ -std=c++17 -target arm64-apple-macosx14.0 -O3 -I"$core/include" Source/Voice/recognize.cpp \
  -L"$lib" -lsherpa-onnx-c-api -Wl,-rpath,@executable_path/../Frameworks -o "$bin"
codesign -f -s - "$bin"
