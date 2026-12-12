"""Offline speech. All blocking operations run outside the GTK thread."""

import fcntl
import io
import json
import re
import select
import subprocess as sp
import sys
import threading
import time
import wave
from collections import deque
from pathlib import Path

import models
import numpy as np

SCRIPT = Path(__file__).resolve().parents[1] / "Source/Voice/speech.py"
CALL = re.compile(
    r"^[\s.,!?-]*(?:(?:эй|hey)[\s,]+)?(?:(?:син[ьг]?|сим|шин)[\s,-]*(?:син[ьг]?|сим|шин)|xing[\s,-]*xing)\b[\s,.!?-]*",
    re.I,
)


def phrases(text):
    text = re.sub(r"```.*?```|https?://\S+|[*_`#~]", "", text[:1800], flags=re.S).strip()
    first = True
    while text:
        limit = 85 if first else 240
        cuts = [m.start() for m in re.finditer(r"(?<=[.!?…])\s+", text[:limit]) if m.start() >= 9]
        if len(text) <= limit and (not first or len(text) <= 50):
            cut = len(text)
        elif cuts:
            cut = cuts[0 if first else -1]
        else:
            cut = len(text) if len(text) <= limit else text.rfind(" ", 0, limit)
            if cut <= 0:
                cut = limit
        part, text = text[:cut].strip(), text[cut:].strip()
        if any(c.isalnum() for c in part):
            yield part
            first = False


def halt(proc):
    if proc and proc.poll() is None:
        proc.terminate()
        try:
            proc.wait(timeout=1)
        except sp.TimeoutExpired:
            proc.kill()
            proc.wait()


class Speech:
    def __init__(self):
        self.worker = self.recognizer = None
        self.lock = threading.Lock()
        self.level = 0.0
        self.last_use = 0.0

    def warm(self, progress, cancel=None, cached_only=False):
        with self.lock:
            self.last_use = time.monotonic()
            if self.worker and self.worker.poll() is None:
                return
            weights = models.fetch(models.SILERO, progress, cancel=cancel, cached_only=cached_only)
            progress("Готовлю голос…")
            self.worker = sp.Popen(
                [
                    sys.executable,
                    "-IB",
                    "-W",
                    "ignore::SyntaxWarning",
                    str(SCRIPT),
                    str(weights),
                    "--warm",
                ],
                stdin=sp.PIPE,
                stdout=sp.PIPE,
            )

    def unload(self, force=False):
        if not self.lock.acquire(blocking=False):
            return
        try:
            if force or time.monotonic() - self.last_use > 300:
                halt(self.worker)
                self.worker = None
                self.recognizer = None
        finally:
            self.lock.release()

    def synth(self, part, voice, progress, cancel=None):
        self.warm(progress, cancel)
        with self.lock:
            p = self.worker
            p.stdin.write(json.dumps(dict(text=part, voice=voice)).encode() + b"\n")
            p.stdin.flush()
            size = p.stdout.read(4)
            count = int.from_bytes(size, "little")
            if not 44 < count <= 16000000:
                raise RuntimeError("Silero не смог озвучить фразу")
            with wave.open(io.BytesIO(p.stdout.read(count))) as audio:
                return audio.readframes(audio.getnframes())

    def speak(self, text, voice, progress, cancel):
        # Keep a single Pulse stream open. Synthesize the following phrase
        # on a separate thread while the sink consumes the current one.
        from concurrent.futures import ThreadPoolExecutor

        parts = iter(phrases(text))
        part = next(parts, None)
        if not part:
            return
        sink = None
        try:
            with ThreadPoolExecutor(1) as pool:
                job = pool.submit(self.synth, part, voice, progress, cancel)
                while job and not cancel.is_set():
                    data = job.result()
                    if cancel.is_set():
                        return
                    if sink is None:
                        progress("Говорю")
                        sink = sp.Popen(
                            [
                                "pacat",
                                "--playback",
                                "--raw",
                                "--format=s16le",
                                "--rate=24000",
                                "--channels=1",
                                "--latency-msec=50",
                                "--client-name=Xing Xing",
                            ],
                            stdin=sp.PIPE,
                            bufsize=0,
                        )
                        # Avoid buffering seconds of lip motion in the pipe.
                        fcntl.fcntl(sink.stdin, fcntl.F_SETPIPE_SZ, 4096)
                    part = next(parts, None)
                    job = pool.submit(self.synth, part, voice, progress, cancel) if part else None
                    for i in range(0, len(data), 1440):
                        if cancel.is_set():
                            return
                        block = data[i : i + 1440]
                        self.level = min(
                            1.0, np.abs(np.frombuffer(block, "<i2").astype(float)).mean() / 2400
                        )
                        sink.stdin.write(block)
            if sink:
                sink.stdin.close()
                if sink.wait(timeout=6):
                    raise RuntimeError("Проверь выход звука PipeWire / PulseAudio")
        finally:
            self.level = 0.0
            halt(sink)

    def prepare_mic(self, progress, cancel=None):
        with self.lock:
            self.last_use = time.monotonic()
            if self.recognizer is not None:
                return
            import sherpa_onnx

            paths = {
                k.removeprefix(models.PREFIX): str(models.fetch(k, progress, cancel=cancel))
                for k in models.GIGA
            }
            progress("Готовлю распознавание…")
            self.recognizer = sherpa_onnx.OfflineRecognizer.from_transducer(
                encoder=paths["encoder_int8.onnx"],
                decoder=paths["decoder.onnx"],
                joiner=paths["joint.onnx"],
                tokens=paths["tokens.txt"],
                model_type="nemo_transducer",
                num_threads=3,
                feature_dim=64,
                sample_rate=16000,
                provider="cpu",
            )

    def decode(self, samples):
        stream = self.recognizer.create_stream()
        stream.accept_waveform(16000, samples)
        self.recognizer.decode_stream(stream)
        return stream.result.text.strip()

    def listen(self, progress, cancel, passive=False, timeout=22):
        self.prepare_mic(progress, cancel)
        if cancel.is_set():
            return ""
        source = sp.Popen(
            [
                "parec",
                "--raw",
                "--format=s16le",
                "--rate=16000",
                "--channels=1",
                "--latency-msec=50",
                "--client-name=Xing Xing",
            ],
            stdout=sp.PIPE,
        )
        try:
            while not cancel.is_set():
                progress("Жду «Син Син»" if passive else "Слушаю…")
                samples = self.capture(source, cancel, None if passive else timeout)
                if samples is None or cancel.is_set():
                    return ""
                if not passive:
                    progress("Распознаю…")
                text = self.decode(samples)
                match = CALL.match(text)
                if passive and not match:
                    continue
                if match:
                    text = text[match.end() :].strip()
                    if passive and not text:
                        passive = False
                        timeout = 12
                        continue
                return text
        finally:
            self.level = 0.0
            halt(source)

    def capture(self, source, cancel, timeout):
        start = time.monotonic()
        pre = deque(maxlen=13)
        frames = []
        noise = 0.0007
        voiced = quiet = 0
        while not cancel.is_set():
            if not frames and timeout and time.monotonic() - start > timeout:
                return
            if not select.select([source.stdout], [], [], 0.2)[0]:
                continue
            raw = source.stdout.read(640)
            if len(raw) < 640:
                raise RuntimeError("Микрофон недоступен. Проверь PipeWire / PulseAudio.")
            block = np.frombuffer(raw, "<i2").astype("f4") / 32768
            rms = float(np.sqrt((block * block).mean()))
            self.level = min(1.0, rms * 20)
            loud = rms > max(0.003, min(0.035, noise * 3.1))
            if not frames:
                if not loud:
                    noise = noise * 0.94 + rms * 0.06
                pre.append(block)
                voiced = voiced + 1 if loud else max(0, voiced - 1)
                if voiced >= 3:
                    frames = list(pre)
            else:
                frames.append(block)
                voiced += int(loud)
                quiet = 0 if loud else quiet + 1
                if quiet >= 32 or len(frames) >= 1200:
                    if voiced >= 9:
                        return np.concatenate(frames)
                    frames = []
                    pre.clear()
                    quiet = voiced = 0


def loopback():
    audio = Speech()
    try:
        audio.prepare_mic(print)
        raw = audio.synth("Син Син, привет!", "baya", print)
        pcm = np.frombuffer(raw, "<i2").astype("f4") / 32768
        resampled = np.interp(np.arange(0, len(pcm), 1.5), np.arange(len(pcm)), pcm).astype("f4")
        text = audio.decode(np.pad(resampled, (0, 12000)))
        print("Baya → GigaAM:", text)
        if not CALL.match(text) or "привет" not in text.lower():
            raise RuntimeError("Проверка распознавания не прошла")
    finally:
        audio.unload(True)
