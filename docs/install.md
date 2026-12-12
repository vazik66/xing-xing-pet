# Install Xing Xing

[Back to the project](../README.md) · [Mac guide](macos.md) · [Ubuntu guide](../Linux/README.md)

Build from source. The repository includes the character meshes. You only need the sculpting dependencies if you want to rebuild them.

```sh
git clone https://github.com/vazik66/xing-xing-pet.git
cd xing-xing-pet
```

## macOS 14 or later · Apple silicon

Use a logged-in desktop with Metal and the Xcode command line tools. Install the tools with `xcode-select --install` if needed.

```sh
./build.sh
open "Build/Xing Xing.app"
```

The build downloads and verifies roughly 335 MB of speech recognition resources, runs the diagnostics and signs the app locally. Quit any earlier copy before opening this one. You can move the app into Applications.

**⌘-click** opens chat. **⌥-click** starts a voice question. To add the optional Russian neural voices, install [uv](https://docs.astral.sh/uv/), run `bash Source/Voice/install-voice.sh` and relaunch. Otherwise the app uses a system voice.

[Gestures, settings and troubleshooting →](macos.md)

## Ubuntu 26.04 · x86-64 · niri

Run the following inside your Wayland session. The builder needs Python 3.11 or newer, CA certificates and `dpkg-deb`. The installed package targets Ubuntu’s Python 3.14 and requires OpenGL 4.3 through EGL.

```sh
bash Linux/build.sh
sudo apt install ./Build/linux/xing-xing_2.4.0-1_amd64.deb
xing-xing --doctor
xing-xing
```

**Double-click** opens chat. **Middle-click** starts a voice question. The interface is currently in Russian. Speech models download on first use. APT installs the CPU audio runtime, including PyTorch from Universe, which can require over a gigabyte of disk space.

[Display selection, audio, niri shortcuts and troubleshooting →](../Linux/README.md)

## Connect chat

Install the [Codex CLI](https://developers.openai.com/codex/cli/) and sign in with `codex login` if needed. Check the current login with `codex login status`. Open chat and type a message. A separate API key is optional for ordinary chat. Agent orchestration requires the local Codex CLI.

The pet works without chat. Microphone and screen access are only needed for their respective features.
