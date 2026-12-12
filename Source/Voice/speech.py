"""One private Silero worker. Stdin JSON lines, stdout lengths and mono WAV bytes."""
import hashlib
import io
import json
from pathlib import Path
import re
import signal
import struct
import sys
import wave

# A stalled runtime must not block later utterances forever.
signal.alarm(45)
import torch

torch.set_num_threads(4)
weights = Path(sys.argv[1])
with weights.open('rb') as f:
    digest = hashlib.file_digest(f, 'sha256').hexdigest()
    if digest != '04cc9b1d08ce38bcaa9d02c488d80d3e6806d17f7eaa7c95982f36a3cbf50b2e':
        raise ValueError('Silero checksum mismatch')
    f.seek(0)
    model = torch.package.PackageImporter(f).load_pickle('tts_models', 'model')


@torch.inference_mode()
def speak(text, voice):
    if voice not in ('xenia', 'kseniya', 'baya'):
        raise ValueError('Unknown voice')
    text = re.sub(r'https?://\S+', 'ссылка', text[:1800])
    text = re.sub(r'[*_`#~]+', '', text)
    for name, spoken in [('Xing Xing', 'Син Син'), ('Codex', 'Кодекс'),
                         ('OpenAI', 'Опен эй ай'), ('API', 'эй пи ай')]:
        text = re.sub(rf'\b{name}\b', spoken, text, flags=re.I)
    data = io.BytesIO()
    with wave.open(data, 'wb') as out:
        out.setparams((1, 2, 24000, 0, 'NONE', ''))
        while text.strip():
            part = text[:650]
            if len(text) > 650:
                cut = max(part.rfind(c) for c in '.!?;')
                if cut < 120:
                    cut = part.rfind(' ')
                if cut > 0:
                    part = text[:cut + 1]
            text = text[len(part):].strip()
            audio = model.apply_tts(text=part.strip(), speaker=voice, sample_rate=24000)
            out.writeframes((audio.clamp(-1, 1)*32767).short().numpy().tobytes())
    return data.getvalue()


# Torch initializes parts of the speech graph on first inference. Run it
# silently while the app starts, before a real reply needs the worker.
if '--warm' in sys.argv[2:]:
    speak('Привет!', 'baya')

signal.alarm(0)
for line in sys.stdin:
    signal.alarm(35)
    try:
        job = json.loads(line)
        result = speak(job['text'], job['voice'])
    except Exception:
        result = b''
    sys.stdout.buffer.write(struct.pack('<I', len(result)) + result)
    sys.stdout.buffer.flush()
    signal.alarm(0)
