#!/usr/bin/env bash
# Build the amd64 package on Linux. Only the recognizer engine ships in the deb.
set -euo pipefail
cd "$(dirname "$0")/.."
out=${1:-"$PWD/Build/linux"}
mkdir -p "$out"
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
base="$stage/usr/lib/xing-xing"
mkdir -p "$stage/DEBIAN" "$base/Linux" "$base/Source/Voice" "$base/assets"
install -m644 Linux/{main,brain,agents,screen,models,audio,desktop,chat,renderer,shaders,rig,motion}.py "$base/Linux/"
install -m644 Source/Pet.metal "$base/Source/"
install -m644 Source/Voice/speech.py "$base/Source/Voice/"
install -m644 assets/*.mesh assets/icon.png "$base/assets/"
install -Dm644 Linux/xing-xing.desktop "$stage/usr/share/applications/xing-xing.desktop"
install -Dm644 assets/icon.png "$stage/usr/share/icons/hicolor/128x128/apps/xing-xing.png"
install -d "$stage/usr/share/doc/xing-xing" "$stage/usr/bin"
cat Source/Voice/Licenses/*.txt > "$stage/usr/share/doc/xing-xing/copyright"
install -m644 Linux/README.md "$base/"
python3 Linux/engine.py "$base/Linux/engine" "${XING_WHEEL_CACHE:-$out/cache-py}"
cat > "$stage/usr/bin/xing-xing" <<'EOF'
#!/bin/sh
exec /usr/bin/python3 -IB /usr/lib/xing-xing/Linux/main.py "$@"
EOF
chmod 755 "$stage/usr/bin/xing-xing" "$stage"
cat > "$stage/DEBIAN/control" <<EOF
Package: xing-xing
Version: 2.4.0-1
Architecture: amd64
Section: utils
Priority: optional
Maintainer: Xing Xing <xing-xing@localhost>
Installed-Size: $(du -sk "$stage/usr"|cut -f1)
Depends: python3 (>= 3.14), python3 (<< 3.15), python3-gi, python3-gi-cairo, python3-moderngl, python3-glcontext, python3-numpy, python3-torch, gir1.2-gtk-3.0, gir1.2-gtklayershell-0.1, libegl1, libgl1, libegl-mesa0, libgl1-mesa-dri, libstdc++6, libgomp1, pulseaudio-utils, ca-certificates, curl
Description: Xing Xing desktop companion for Wayland and niri
 Animated 3D layer-shell pet with local voice and Codex chat.
EOF
dpkg-deb --root-owner-group -Zxz -z4 --build "$stage" "$out/xing-xing_2.4.0-1_amd64.deb"
