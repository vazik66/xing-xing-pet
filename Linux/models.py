"""Per-user, lazy model store. Publish only verified files, including on retries."""

import fcntl
import hashlib
import os
import subprocess
import tempfile
import time
from pathlib import Path

CACHE = Path(os.getenv("XDG_CACHE_HOME") or Path.home() / ".cache") / "xing-xing" / "models"
SILERO = "v5_6_ru.pt"
PREFIX = "gigaam_v3_e2e_rnnt_"
VOCABULARY_SHA256 = "7ddf22514c42c531358182c81446a8159771e9921019f09ae743ea622d40221d"
GIGA = {
    PREFIX + k: v
    for k, v in {
        "decoder.onnx": "781971998e6a355d6a714f6932a30eab295e7ba0d14fd7e0f78c83b87e811860",
        "encoder_int8.onnx": "2cac62d0c270bd128f898f2be1a2d34780d524a6e9483888ebac7b00f97410f1",
        "joint.onnx": "602ff7017a93311aad34df1437c8d7f49911353c13d6eae7a6ee7b041339465c",
        "tokens.txt": VOCABULARY_SHA256,
    }.items()
}
HASHES = {**GIGA, SILERO: "04cc9b1d08ce38bcaa9d02c488d80d3e6806d17f7eaa7c95982f36a3cbf50b2e"}


def fetch(name, progress=print, folder=CACHE, cancel=None, cached_only=False):
    expected = HASHES[name]
    folder.mkdir(mode=0o700, parents=True, exist_ok=True)
    file = folder / name
    url = (
        "https://models.silero.ai/models/tts/ru/" + name
        if name == SILERO
        else "https://huggingface.co/pantinor/gigaam-v3/resolve/main/" + name + "?download=true"
    )
    with (folder / (name + ".lock")).open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        if cancel and cancel.is_set():
            raise InterruptedError()
        if file.is_file():
            with file.open("rb") as f:
                if hashlib.file_digest(f, "sha256").hexdigest() == expected:
                    return file
        if cached_only:
            raise FileNotFoundError(name)
        progress("Загружаю " + name)
        with tempfile.NamedTemporaryFile(dir=folder, delete=False) as out:
            tmp = Path(out.name)
            try:
                # curl honors standard proxy and CA settings. Limit redirects
                # to HTTPS, bound the file size and retry transient failures.
                cmd = [
                    "curl",
                    "-q",
                    "--fail",
                    "--silent",
                    "--show-error",
                    "--location",
                    "--proto",
                    "=https",
                    "--proto-redir",
                    "=https",
                    "--retry",
                    "3",
                    "--connect-timeout",
                    "15",
                    "--speed-time",
                    "30",
                    "--speed-limit",
                    "4096",
                    "--max-time",
                    "600",
                    "--max-filesize",
                    "536870912",
                    "--output",
                    str(tmp),
                    url,
                ]
                with subprocess.Popen(cmd, stderr=subprocess.DEVNULL) as proc:
                    last = 0
                    while proc.poll() is None:
                        if cancel and cancel.is_set():
                            proc.terminate()
                            raise InterruptedError()
                        size = tmp.stat().st_size // 1024**2
                        if size != last:
                            progress(f"{name} · {size} МБ")
                            last = size
                        time.sleep(0.25)
                    if proc.returncode:
                        raise RuntimeError(
                            f"{name} · curl {proc.returncode}. Проверь сеть или HTTPS_PROXY."
                        )
                with tmp.open("rb") as f:
                    if hashlib.file_digest(f, "sha256").hexdigest() != expected:
                        raise ValueError("Ошибка проверки SHA-256 · " + name)
                os.replace(tmp, file)
            finally:
                tmp.unlink(missing_ok=True)
    return file


def download(progress=print):
    for name in HASHES:
        fetch(name, progress)
