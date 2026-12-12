# Xing Xing on macOS

[Installation](install.md) · [Gestures](#spending-time-with-xing-xing) · [Voice](#chat-and-voice) · [Agents](#delegating-through-xing-xing) · [Building the meshes](#optional-mesh-regeneration)

A draggable, animated desktop pet for Apple silicon Macs running macOS 14 or later. She lives in a transparent, borderless panel across Spaces. There is no Dock icon or permanent control bar. Transparent areas let clicks through.

Right-click for **Gestures** or **Как играть** to see the mouse shortcuts. **Language / Язык** switches between English, Russian and the macOS default. Other system languages use English.

## Personality and accessories

The hand rests low in every outfit. Xing Xing alternates between resting it on her knee and beside her foot. She may examine her palm, groom her cheek, listen, stretch, nod or greet you. Try giving her a treat and waiting a few seconds. Autonomous actions leave the nap timer alone.

Right-click and choose **Personality** to set her temperament. **Curious** is the default. **Mellow** takes longer breaks and prefers quiet gestures. **Playful** moves more often and occasionally attracts a butterfly. The app and system Reduce Motion settings suppress autonomous activities.

**Look** offers a blossom, straw hat, red bow, golden crown or no accessory. **Orange in lap** works independently. **In her hand** lets her hold an apple, a daisy, a bamboo sprig or a teddy bear, or leave her hand empty. She cuddles the bear during naps. Other items return after walking, eating, playing, waving or sleeping. These choices persist between launches.

## Baring her teeth

Right-click and choose **Bare teeth** or **Показать зубы**. She narrows her eyes, wrinkles her nose and pulls one corner of her upper lip up before opening her jaw. She also does this on her own every few minutes when awake and idle. Petting her interrupts the expression. Reduce Motion keeps it manual.

The reference for the lip movement, uneven incisors and side canines is [this close-up of Xing Xing](https://tenor.com/view/xingxing-monkey-xingxingsmiling-gif-17556337012429986974). The animation gives the desktop character a theatrical scowl. The shapes of the partly hidden teeth are approximations.

## Play catch

Right-click and choose **Play catch**. Watch her toss and catch the striped ball, click it to bounce it again, or drag and release it to throw it yourself. The ball stays inside the pet’s transparent window. Drag the figure outside the ball to move the pet. Use **Put ball away** to end play early. In Playful mode she sometimes starts a game herself.

## Movement

Right-click Xing Xing and choose **Take a walk**. She gets up, turns toward the side with more room, takes up to seven strides and sits down again. Click to interrupt, drag her anywhere, or choose **Sit down** during a walk. She stays on her current display. For occasional independent walks, turn on **Behavior → Wander occasionally**. This option starts off and respects reduced motion and naps.

Choose **Wave hello** or **Stretch legs** for a seated gesture. She uses her right hand to take food to her mouth, reaches toward the butterfly and occasionally shifts her feet. If the lap orange is enabled she tucks it under her short arm as she stands.

## Spending time with Xing Xing

| Gesture | Response |
| --- | --- |
| Command-click | Open chat. |
| Option-click | Ask by voice or finish recording. |
| Click | Pat her, or wake her from a nap. |
| Hold still for a third of a second | She closes her eyes and leans toward your hand. Release to stop. |
| Drag immediately | Pick her up and move her. She settles when you let go. |
| Hold, then stroke her fur | She leans into the movement. Rub her belly to tickle her. |
| Wave the pointer back and forth near her | She waves back when awake and free. This needs pointer tracking and normal motion. |
| Click her raised palm | Give her a high five. You can also use **Wave hello** to start. |
| Double-click | Give the last selected fruit. |
| Right-click or Control-click | Open the menu and pause on the current frame. |

Use **Give a treat** to feed her a mandarin, strawberry or banana slice. **Play with a butterfly** starts a 12-second visit. She tracks its flight and pauses to watch it hover near her cheek. **Stretch and yawn** starts a stretch on demand. **Copy portrait** puts the current transparent PNG on the clipboard, including any visitor or treat.

Choose **Size** for four sizes. **Behavior** controls pointer tracking, naps after 20 minutes without interaction and reduced motion. The app also honors the macOS Reduce Motion setting. Position, size, look, sleep state, treat choice, care times and behavior settings persist locally. Use **Quit Xing Xing** in her menu to close the app.

## Chat and voice

Command-click Xing Xing to open her single conversation. Click the four dots in the empty chat, Option-click her, press the microphone button or choose **Talk to Xing Xing** to start a voice conversation. Allow microphone access when macOS asks. Speak Russian, then pause or click the microphone again to finish. Use the square stop button to cancel. The speaker button mutes replies. Closing the window keeps the pet on the desktop.

**Listen for Xing Xing** is off on launch. When enabled it keeps the microphone active even with chat closed. Start with “Син Син, расскажи про мандарины” or say just “Син Син” and wait for her to listen. GigaAM v3 E2E-RNNT checks speech locally for the name and phonetic variants. Recognition may miss a name or match one incorrectly.

After a spoken question, the mic pauses during generation and playback, then opens for another question without the name. **Any nearby speech during this window may be sent as text.** Say “стоп”, use the square stop button or wait for silence. With wake mode enabled she goes back to listening for her name. Otherwise the mic turns off. The default interval is 12 seconds. In settings select 8, 12, 20 or 30 seconds or disable follow-ups. A phrase started in time can continue until the next pause or the recording cap. Typed questions and voice previews never start a follow-up. Screen sleep, leaving the login session and quitting turn off wake mode.

Click the sliders below the message field for settings. Turn off name listening first. Baya is the default Russian voice when Silero is installed. A voice you previously chose stays selected. **Russian voice → Preview** lets you compare Baya, Xenia and Kseniya from [Silero v5.6](https://github.com/snakers4/silero-models), plus macOS Milena. English replies use Samantha. The jaw follows the playback volume. The installer puts the neural voices in `~/Library/Application Support/Xing Xing/Speech-v1`. Install [uv](https://docs.astral.sh/uv/) and run `bash Source/Voice/install-voice.sh` before starting the pet. The same script is inside the app under `Contents/Resources`. It downloads and verifies the weights and creates an isolated Python 3.12 environment. The Russian model is licensed CC BY-NC 4.0. The ZIP does not contain the weights or Python environment. Without that installation the default is Milena.

With read-aloud enabled, Xing Xing silently warms up the selected neural speech engine at launch and when you open chat or start speaking. It stays ready while name listening is active and unloads after five minutes of inactivity otherwise. Once the model returns the text, playback starts with a short phrase while the next one is synthesized. Stop cancels queued audio. The wait for Codex or the API to write the answer is separate from speech synthesis.

The app discards unrelated wake-mode transcripts. Recognition and synthesis run locally. The conversation service gets the current question, any attachments you send with it and the shared chat context described below. Provider policies still apply. Clear chat before changing providers if you want to exclude earlier turns.

* The default uses [Codex CLI](https://developers.openai.com/codex/noninteractive/) with your existing login. Run `codex login` once if needed. Ordinary chat uses a fresh temporary working folder, ephemeral sessions, read-only sandbox and disabled shell, web search, apps and plugins. Her personality follows **Personality** in the pet menu.
* In chat settings you can supply an HTTP proxy such as `http://127.0.0.1:8080` for both services. Leave it empty for default networking. Turn off wake mode before changing settings. The app saves the proxy address locally and accepts no embedded credentials.
* Alternatively select **OpenAI API** in settings and enter an API key for the Responses API. The key stays in memory until quit. API billing is separate. This mode also uses local speech.

### Conversation memory

Typed messages, voice turns and the Codex coordinator share one conversation. This includes questions about agents, lists shown in chat and summaries. Raw worker replies and transcripts stay out of shared memory. The app can include a short reference to them. Only the current request includes attachment data.

* While the history fits, the model receives the entire text. The app estimates space by UTF-8 size plus a per-message allowance, with a 96 KiB history budget independent of the current question and files.
* As the chat grows, the model summarizes older messages in batches of up to 64 KiB, keeping roughly 36 KiB of recent dialogue verbatim after compaction. Subsequent batches update the existing summary. These extra calls use the selected conversation service and count toward usage. The agent coordinator uses Codex.
* The full transcript remains available for local keyword search. Relevant excerpts accompany the summary and recent turns. Both summaries and search can miss details. If a summary fails, the app keeps the last valid one, uses search and recent turns, and retries on the next request.
* Xing Xing automatically saves and restores your chat by default. To disable this, open the sliders below the message field and turn off **Keep chat on this Mac**. Your choice persists across launches. The app stores the transcript and summary as unencrypted text in `~/Library/Application Support/Xing Xing/Chat/history.json` with owner-only permissions. The archive excludes attachment payloads, the API key setting and live agent connections. Text you type and answers may still include sensitive information. Clearing chat or turning the option off deletes the local archive. Saved Codex sessions are separate.

### Models, files and screen questions

Click the model name below the input to select a model from your installed Codex account. **Auto · Codex** leaves the choice to the CLI. The app remembers your selection for chat and voice. The separate API mode and delegated workers have their own model settings.

* Choose **+ → Files and photos**, drag files into chat, or paste a Finder selection or image with ⌘V. Click an attachment to inspect it, zoom in on an image or use × to remove it before sending. You can attach up to six files, 25 MB per file and 80,000 text characters per message. Photos are sent as JPEGs up to 2048 pixels wide or tall. Text and code must be UTF-8. PDFs contribute selectable text from up to 200 pages. For scanned pages or diagrams, send images.
* Ask “Look at my screen. What does this error mean?” or click the screenshot button in chat (⇧⌘S). **Ask about the screen** also appears in the pet menu. Allow Screen Recording in macOS Privacy & Security if prompted. You may need to relaunch the app. A single capture of the display under the pointer excludes the pet and her windows. Other visible apps and notifications may appear. **Review the draft and press Send to share it.** While files are staged, voice input adds to the draft.
* The pet keeps attachments in memory for the current chat. Click **+** on an earlier attachment to send that snapshot again. Earlier answers may still include details from the files. A worker retains its own context after you confirm a handoff.
* Replies support Markdown headings, lists, quotes, inline formatting, tables, code blocks and HTTP(S) links. Click a numbered attachment reference to inspect the source. Check links and citations before relying on them. Ask for a text file and use the download button on its code block to save it. The app never runs the snippet.

When she is listening for a question she tilts her head and three gold bars respond to your volume. With Reduce Motion the bars stay steady. They disappear during recognition and playback. Background name detection has its own status in chat and keeps the bars hidden.

### Delegating through Xing Xing

You can use voice alone. Say “Син Син, покажи агентов из терминала” and use the number she reads back. A number identifies a native Codex conversation for this pet session. Filtering and paging keep the same numbers. After restarting or clearing chat, list agents again. The **+ → Codex agents** shortcut is optional.

These examples work as typed requests. For spoken requests use Russian, for example “Син Син, покажи агентов”.

| Request | Action |
| --- | --- |
| List agents | See recent sessions. Ask for more agents to get another page. |
| Which agents were updated yesterday? | Filter by the last update in your local timezone. |
| What did they do? | Review the latest tasks and replies for the displayed group. |
| List CLI agents | Filter to terminal sessions. |
| List subagents | Include stored child conversations. |
| List archived agents | Browse archived sessions in read-only mode. |
| Read history of agent 3 | Read recent messages in chronological order. Ask for older messages to go back one page. |
| Tell agent 3 to check the plan | Send an instruction to an existing agent. A running turn receives a steering message if supported. |
| Create an agent to suggest three names for a game | Start a new worker. |
| Stop agent 3 | Interrupt the task currently connected through Xing Xing. |

**Voice and typed instructions can act immediately.** Simple commands run through local routing. For compound requests such as “Find the agent for the garden project and ask it to review the tests”, a temporary Codex coordinator can search, read and send or create through native tools. It gets your request, shared chat context, visible agent numbers and tool results, which may include project names, titles and requested message text. It uses Codex even when ordinary replies use the separate API. The coordinator can submit one assignment per request. Worker replies appear in the same chat and voice requests get a spoken result when read-aloud is enabled. Follow-ups can use the current subject without repeating the word “agent”. An implicit follow-up only has access to lookup and reading tools. Only the latest instruction can authorize the coordinator to create or message a worker.

The app uses the [Codex App Server](https://developers.openai.com/codex/app-server/) for saved identity, paged history, resume, turn start and steering. The local Codex home determines which sessions are visible. A new task without a project runs without shell tools in `~/Library/Application Support/Xing Xing/Agents`. New automatic tasks and resumed idle tasks use a read-only sandbox. For project writes, use **+ → Create agent**, select a trusted folder, enable **Allow edits** and confirm. Existing live turns keep their existing permissions. Steering can affect ongoing work. Stopping cannot roll back changes.

Live access to the shared Codex daemon uses an existing local Unix socket and [websocat](https://github.com/vi/websocat) in `/opt/homebrew/bin` or `/usr/local/bin`. Without it the app uses an isolated stdio connection for local history and resumable sessions. Some terminals run their own isolated process. Xing Xing cannot steer a turn owned exclusively by another process or message a child that Codex marks as closed to direct input. She will not fork it silently. Clearing chat releases local connections and leaves saved Codex history intact. Independent T3 Code workspaces and remote machines do not automatically share this history.

## Build and check

Run from a logged-in Mac desktop with Metal and the Xcode command line tools. Quit an older running copy before opening another build.

```sh
./build.sh
open "Build/Xing Xing.app"
```

The first build downloads about 335 MB of [GigaAM ONNX weights](https://huggingface.co/pantinor/gigaam-v3) and [sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx) native libraries. The build verifies SHA-256 hashes, caches the downloads in `Build/talk` and bundles the recognizer and licenses. Speech recognition needs no further installation. Checks cover conversation continuity, date boundaries, agent references, screenshot intent, attachment isolation, Markdown, JPEG encoding, the listening indicator, phrase detection, wake filtering, proxy validation, response parsing, the rendered jaw and a local Silero or Milena loopback through GigaAM when a voice is available. Checks never activate the microphone or contact a chat service.

The build compiles the Swift app, runs the diagnostics, generates the icon, signs the app ad hoc, verifies it and packages `Build/Xing-Xing-Mac.zip`. The app is for local use and has no Apple notarization. The portrait meshes, limb geometry and accessories are included. Python is unnecessary for the app build.

The checks use temporary preferences, exercise synthetic AppKit mouse events, inspect the window style and alpha hit tests, and render the accessory combinations through Metal. The tests simulate twenty minutes for each temperament and check the resting hand height, interruptions and sleep. They check animation transitions, interruptions, saved choices, framing and transparent edges. A simulated walk checks screen bounds at four sizes, finite bone transforms, contact positions during stance and wrist speed. Look in `Build` for the PNG samples.

## Animation source

The original sculpt controls in `Source/Sculpt` define her head, face, coat and accessories. The mesh generator separates the torso from the moving parts. `Source/Rig.swift` solves the elbow and knees from the wrist and ankle targets. It uses the same stride phase as the window movement. `Source/Pet.metal` applies the joint transforms, curls the fingers and toes, and handles facial animation and lighting.

Movement studies used [CGTN's film of Xing Xing](https://news.cgtn.com/news/2024-06-10/Bonds-beyond-species-A-nun-a-monk-and-a-monkey-share-a-temple-1ui9WSEDu9i/share_amp.html), particularly the short walking sequences around 1m27s and 1m45s, hand feeding around 2m02s, and reaching around 3m45s. The gait is an interpretation. Waving and moving the orange under her short arm are invented gestures. The character uses overlapping joint surfaces, so some seams or intersections can show in deep bends.

### Fur

The renderer samples the mesh by surface area once at launch. A Metal compute shader combs the fibres in local coordinates, using separate growth directions for the brow, whisker pads, chin, belly, back and limbs. The eyes, nose, flower and straw hat have exclusion masks. Each tapered ribbon follows the same joint transforms as the surface, and the loose ends bend with the stride and raised arm. Small windows use fewer ribbons and retain a denser layer around the face.

The build checks for repeatable fur after a resize and outfit change, soft edges, premultiplied pixel colours and clipping at five render resolutions. The renderer blends transparent fibres against the depth of the opaque figure. Individual fine hairs can overlap at close range.

## Optional mesh regeneration

This regenerates the mesh files in `assets` from the included sculpt controls. Run from the project root using Python 3.12.

```sh
python3.12 -m venv .venv
.venv/bin/python -m pip install -r requirements.txt
./Source/rebuild.sh
./build.sh
```
