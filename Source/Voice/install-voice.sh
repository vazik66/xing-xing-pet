#!/bin/bash
# Optional local Silero environment, separate from the signed app and system Python.
set -euo pipefail
export PATH="$HOME/.local/bin:/opt/homebrew/bin:/usr/local/bin:$PATH"
dir="$HOME/Library/Application Support/Xing Xing/Speech-v1"
mkdir -p "$dir"
cd "$dir"
hash=04cc9b1d08ce38bcaa9d02c488d80d3e6806d17f7eaa7c95982f36a3cbf50b2e
if ! command -v uv >/dev/null; then
  echo 'Install uv first (brew install uv), then run this installer again.' >&2
  exit 1
fi
if ! echo "$hash  v5_6_ru.pt" | shasum -a 256 -c - 2>/dev/null; then
  curl -fsSL --retry 3 --connect-timeout 20 --max-time 600 https://models.silero.ai/models/tts/ru/v5_6_ru.pt -o voice.part
  echo "$hash  voice.part" | shasum -a 256 -c -
  mv voice.part v5_6_ru.pt
fi
if [[ ! -x venv/bin/python ]]; then uv venv --python 3.12 venv; fi
uv pip install --python venv/bin/python 'torch==2.8.0' 'numpy==2.2.6'
echo 'Silero v5.6 installed for Xing Xing. CC BY-NC 4.0, https://github.com/snakers4/silero-models'
