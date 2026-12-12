# Xing Xing on Ubuntu and niri

Xing Xing runs as a transparent Wayland layer. She takes up no space in the tiling layout and leaves the keyboard with your focused application. The layer namespace and chat app ID are both `xing-xing`. The app renders in SDR and leaves display colour management to the compositor.

## Build and launch

Target **Ubuntu 26.04 x86-64** with Python 3.14, GTK 3, Wayland layer-shell and EGL with OpenGL 4.3. The build host needs Python 3.11 or later, CA certificates and dpkg. From the repository root, run the following commands.

```bash
bash Linux/build.sh
sudo apt install ./Build/linux/xing-xing_2.4.0-1_amd64.deb
xing-xing --doctor
xing-xing
```

The build verifies two sherpa-onnx wheels and bundles the recognition engine. APT installs dependencies including the CPU build of PyTorch from Ubuntu Universe. Allow more than 1 GB for dependencies. The voice models download separately when needed. There is no CUDA dependency.

Launch **Xing Xing** from your application menu or use `xing-xing --chat` to open the existing pet’s chat. The interface is currently in Russian.

## Controls

| Gesture | Result |
| --- | --- |
| Click or drag | Pat her or move her on the current display |
| Double-click or Ctrl-click | Open chat |
| Middle-click or Alt-click | Start or stop the microphone |
| Right-click | Choose a monitor, size, outfit, object, voice or activity |
| Esc in the input field | Remove staged attachments and stop the current turn |

The app remembers her position relative to the selected output. To add a shortcut, place the following line in the existing `binds` block in your niri config if the combination is free.

```kdl
Mod+Shift+X { spawn "xing-xing" "--chat"; }
```

For automatic startup, add `spawn-at-startup "xing-xing"` at the top level. Xing Xing never edits your compositor configuration.

## Chat

Install [Codex CLI](https://developers.openai.com/codex/cli/) and run `codex login` if needed. Settings and `--doctor` show the detected executable. The app searches PATH, common system locations, npm, NVM, fnm, Volta, mise, asdf, Bun, Snap and the VS Code extension. For a custom installation, launch from a terminal where Codex works.

```bash
XING_CODEX="$(command -v codex)" xing-xing
```

Set a model ID in chat settings or use `XING_MODEL`. An empty field leaves the model choice to Codex. For optional API chat, set both `XING_API_MODEL` and `OPENAI_API_KEY` in the launch environment. API usage is billed separately. Set `HTTPS_PROXY` before launch if needed. Restart the existing pet after changing environment variables.

Ordinary chat uses a temporary [Codex exec](https://developers.openai.com/codex/noninteractive/) session with shell tools disabled or the selected API. Long conversations combine recent messages with a summary and relevant excerpts. History and summaries are stored in plain text at `~/.local/share/xing-xing/history.json` with owner-only permissions. Turn off saving in settings to delete this copy. Attachments are excluded, but your questions and the answers may quote them. The app respects `XDG_DATA_HOME` and `XDG_CACHE_HOME`.

## Files and screen questions

Use **+** for up to four PNG, JPEG or text files. Images may be up to 12 MiB each and text files up to 80,000 bytes. Use the camera button, right-click the pet and choose **Спросить об экране**, or ask “Look at my screen. What does this error mean?”

The app requests one snapshot of the focused monitor using `niri msg action screenshot-screen --path`. It can include chat, notifications and anything else visible. Niri can also copy the image to the system clipboard. Review the preview, choose **Прикрепить** to attach it and press Send to share it with the model. Esc discards the staged image. The app cleans up its temporary files. If the compositor lacks this command, attach a screenshot manually.

## Coordinate Codex agents

Ask in chat or by voice. For example, try “Which Codex agents were updated yesterday?”, then “What did they do?” or “Ask agent 2 to summarize its findings.” In Russian, try “Син Син, создай агента и попроси его придумать три названия для игры”.

A temporary coordinator uses the local [Codex app-server](https://developers.openai.com/codex/app-server/), even if ordinary chat uses an API key. It can search session titles and project paths, filter by local update date, read recent exchanges, start a persistent worker or resume a saved session. It receives recent conversation context and requested tool results. Session numbers stay stable until you clear chat or restart. Refresh the list after restarting.

**A spoken or typed request can submit a task immediately.** The coordinator can submit one assignment per request. Workers use a read-only sandbox. Send agent requests without attachments. A message with files goes to ordinary chat. This version cannot steer an active turn owned by another process.

| Optional shortcut | Result |
| --- | --- |
| `/agents` | List up to 50 recent Codex sessions |
| `/read 3` | Show recent messages from session 3 |
| `/new task` | Start a new worker |
| `/send 3 message` | Resume session 3 with a message |

Raw shortcut output stays out of the saved chat. Answers from the coordinator can include summaries and excerpts. Codex stores its sessions independently.

## Voice

The first microphone request downloads [GigaAM v3 E2E-RNN-T](https://huggingface.co/pantinor/gigaam-v3). The first spoken reply downloads [Silero v5.6](https://github.com/snakers4/silero-models), licensed under CC BY-NC 4.0. Together the models take about 452 MiB. The app checks SHA-256 hashes and caches the files in `~/.cache/xing-xing/models`. Speech runs locally. Generating replies needs a connection to your chosen service.

Baya is the default Russian voice. Wake listening is off at launch. Enable it in settings to say “Син Син” followed by a question. You have 12 seconds after a spoken answer to continue without the name. **Nearby speech during that window can be sent as text.** Say “стоп” to end the conversation. To fully disable listening, turn off wake mode and stop any current recording.

## Troubleshooting

- Run `xing-xing --doctor` inside your Wayland session. Check `niri msg layers` for the layer. If the wrong GPU is selected, try `XING_EGL_DEVICE=0 xing-xing --doctor` and then other device indices. Quit the pet before trying `xing-xing --software` for Mesa software rendering.
- Run `xing-xing --download-voices` to prefetch or retry interrupted transfers. Verified files are reused. Run `xing-xing --test-audio` to synthesize and recognize a test phrase without opening a microphone or speaker.
- Use PulseAudio or PipeWire with pipewire-pulse. Check `pactl info` and `pactl list short sources` if the microphone is silent.
- After installation run `python3 Linux/test_linux.py` and `python3 Linux/test_companion.py` from the repository root for offline regression checks.
