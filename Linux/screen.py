"""One focused niri output, requested by the user and reviewed before sending."""

import re
import subprocess
import tempfile
import time
from pathlib import Path


def requested(text):
    return bool(
        re.match(
            r"(?i)^(?:пожалуйста[, ]+|please )?(?:(?:посмотри|взгляни|глянь)[, ]+(?:на |что (?:у меня )?на )(?:мой )?экране?"
            r"|что (?:ты видишь |у меня |сейчас )?на (?:моём |моем )?экране|(?:сделай|приложи) (?:скриншот|снимок экрана)"
            r"|look at (?:my |the )?screen|what(?:'s| is) on my screen|take a screenshot)\b",
            text.strip(),
        )
    )


def capture(cancel):
    import gi

    gi.require_version("GdkPixbuf", "2.0")
    from gi.repository import GdkPixbuf, GLib

    with tempfile.TemporaryDirectory() as folder:
        path = Path(folder).resolve() / "screen.png"
        if cancel.is_set():
            raise InterruptedError()
        try:
            subprocess.run(
                ["niri", "msg", "action", "screenshot-screen", "--path", str(path)],
                check=True,
                timeout=6,
                capture_output=True,
            )
        except (OSError, subprocess.SubprocessError) as e:
            raise RuntimeError(
                "Нужен niri с поддержкой screenshot-screen --path. Можно приложить снимок через +."
            ) from e
        # The IPC acknowledgement precedes the asynchronous PNG write.
        deadline = time.monotonic() + 8
        while time.monotonic() < deadline:
            if cancel.wait(0.06):
                raise InterruptedError()
            if path.exists() and path.stat().st_size >= 12:
                with path.open("rb") as file:
                    file.seek(-12, 2)
                    if file.read(12) != b"\x00\x00\x00\x00IEND\xaeB`\x82":
                        continue
                try:
                    pix = GdkPixbuf.Pixbuf.new_from_file_at_scale(str(path), 2048, 2048, True)
                    ok, data = pix.save_to_bufferv("jpeg", ["quality"], ["90"])
                    if ok:
                        return pix, bytes(data)
                except GLib.Error as error:
                    raise RuntimeError("Не удалось прочитать снимок.") from error
        raise RuntimeError("Снимок не получен. Проверь версию niri и доступ к экрану.")
