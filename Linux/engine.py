"""Install the CPU recognizer into a package staging area, never system Python."""

import shutil
import sys
import urllib.request
import zipfile
from hashlib import file_digest
from pathlib import Path

WHEELS = {
    "sherpa_onnx-2.0.4-cp314-cp314-manylinux2014_x86_64.manylinux_2_17_x86_64.whl": (
        "d1/44/58b27ae47779c51bc4a4b530f8cfa4971dced655ebd5457fb15d9ec00df7",
        "2995513aec4686ff2f47b50550a08455120543bf7093abdf69c0dc2aa13da901",
    ),
    "sherpa_onnx_core-2.0.4-py3-none-manylinux2014_x86_64.whl": (
        "eb/49/72fc824414b42d3f0729f9b6ed7f43c1c506b085b0f927f6217ebcbe6c02",
        "085a997fd0d12f1b0dcc98c72dfeed8127be31d88399fb28122c524cb4585698",
    ),
}


def stage(target, cache):
    cache.mkdir(parents=True, exist_ok=True)
    for name, (path, expected) in WHEELS.items():
        local = cache / name
        if not local.exists():
            url = f"https://files.pythonhosted.org/packages/{path}/{name}"
            with urllib.request.urlopen(url, timeout=90) as response, local.open("wb") as out:
                shutil.copyfileobj(response, out)
        with local.open("rb") as f:
            if file_digest(f, "sha256").hexdigest() != expected:
                local.unlink()
                raise ValueError(f"Checksum failed for {name}. Retry the build.")
        with zipfile.ZipFile(local) as wheel:
            wheel.extractall(target)


if __name__ == "__main__":
    stage(Path(sys.argv[1]), Path(sys.argv[2]))
