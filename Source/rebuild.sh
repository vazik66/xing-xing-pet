#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p Build
clang++ -O3 -std=c++17 -dynamiclib Source/occlusion.cpp -o Build/occlusion.dylib
clang++ -O3 -std=c++17 -dynamiclib Source/Sculpt/sculpt.cpp -o Build/sculpt.dylib
.venv/bin/python Source/bake.py
