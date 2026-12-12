<picture>
  <source media="(prefers-reduced-motion: reduce)" srcset="docs/images/still.webp">
  <img src="docs/images/xing-xing.webp" width="100%" alt="Xing Xing — A little company for your desktop. A 3D macaque with a flower in her hair waves hello.">
</picture>

<p align="center">
  <a href="docs/install.md"><strong>Get started</strong></a> &nbsp; · &nbsp;
  <a href="#meet-xing-xing">Meet Xing Xing</a> &nbsp; · &nbsp;
  <a href="#one-conversation">Chat &amp; voice</a> &nbsp; · &nbsp;
  <a href="#working-with-codex">Codex</a> &nbsp; · &nbsp;
  <a href="#what-stays-on-your-device">Privacy</a>
</p>

## Meet Xing Xing

Xing Xing is a little 3D macaque who lives on your desktop. Drag her to a quiet corner, give her a mandarin, then get back to work. She might groom her cheek, follow a butterfly or get up and wander off.

The pet runs on its own without an account. There’s no frame around her, and you can click through the empty space around her fur.

<img src="docs/images/wardrobe.png" width="100%" alt="Four looks rendered by the app. A straw hat and orange, a red bow and teddy bear, a bamboo sprig, and a crown with an apple.">

**Right-click her** to change her look, give her something to hold or start a walk. The orange in her lap is a separate choice, so she can keep it while she hugs her bear.

[Build and launch Xing Xing →](docs/install.md)

## One conversation

Open chat from her menu. Type a question, attach a file or press the microphone. Her head tilts when she listens, and her jaw follows the sound of her reply.

- **Talk in Russian.** Say “Син Син” with optional wake listening enabled. After she answers, you have 12 seconds by default to ask a follow-up without repeating her name.
- **Ask about your screen.** Type “Look at my screen. What does this error mean?” Review the snapshot before sending it.
- **Pick up where you left off.** Voice and text share a history. Long conversations use a summary, recent turns and relevant excerpts from earlier messages.

## Working with Codex

Connect a signed-in [Codex CLI](https://developers.openai.com/codex/cli/) to work with saved sessions from the same chat. Try these in sequence.

> Which agents worked on the garden project yesterday?
>
> What did they finish?
>
> Ask agent 3 to summarize the remaining work.

Use the number Xing Xing actually returns. You can also ask her to create a new agent. A direct spoken or typed request can submit work immediately.

## What stays on your device

| Feature | Data flow |
| --- | --- |
| Animation and play | The app renders the character locally. |
| Speech | GigaAM recognizes Russian speech locally. Silero can read replies aloud locally. Wake listening starts off. Nearby speech during a follow-up can become a message. |
| Chat | Codex or the configured OpenAI API receives your message, conversation context and any attachments you send. Agent requests can also include session titles and excerpts. |
| History | Chat text and summaries are saved locally in plain text by default. Turning off history removes that copy. Codex maintains its own sessions. |

## Inside the model

The [sculpt](Source/Sculpt) defines her face, coat and accessories. The [rig](Source/Rig.swift) solves the arm and leg poses, and the [shader](Source/Pet.metal) bends individual fur ribbons as she moves. The images above use the same meshes and renderer as the pet.

[Build instructions](docs/install.md) · [Regenerate the meshes](docs/macos.md#optional-mesh-regeneration) · [Third-party notices](Source/Voice/Licenses)

The optional [Silero voice model](https://github.com/snakers4/silero-models) is licensed under [CC BY-NC 4.0](https://creativecommons.org/licenses/by-nc/4.0/).
