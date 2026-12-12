#!/usr/bin/python3
"""Xing Xing for Linux. Run inside a Wayland session with layer-shell."""

import argparse
import fcntl
import os
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
sys.path.insert(0, str(HERE / "engine"))
import models
from brain import DATA, environment, find_codex


def doctor():
    import platform

    from renderer import Renderer

    print(platform.freedesktop_os_release().get("PRETTY_NAME"), platform.machine())
    for key in ("XDG_CURRENT_DESKTOP", "XDG_SESSION_TYPE", "WAYLAND_DISPLAY"):
        print(key, os.getenv(key, "—"))
    binary = find_codex()
    print("Codex:", binary or "not found, set XING_CODEX")
    if binary:
        print(
            subprocess.check_output(
                [binary, "--version"], env=environment(binary), text=True, timeout=12
            ).strip()
        )
    print("OpenGL:", Renderer().device)
    print("Audio:", models.CACHE)
    for name in models.HASHES:
        print("cached" if (models.CACHE / name).is_file() else "on demand", name)
    if os.getenv("WAYLAND_DISPLAY"):
        from desktop import Layer

        print("layer-shell:", Layer.is_supported())


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--software", action="store_true", help="Use Mesa software rendering")
    group = parser.add_mutually_exclusive_group()
    for arg in ("doctor", "download-voices", "test-audio", "chat"):
        group.add_argument("--" + arg, action="store_true")
    args = parser.parse_args()
    os.umask(0o077)
    if args.software:
        os.environ["LIBGL_ALWAYS_SOFTWARE"] = "1"
        os.environ["__EGL_VENDOR_LIBRARY_FILENAMES"] = "/usr/share/glvnd/egl_vendor.d/50_mesa.json"
        os.environ.pop("XING_EGL_DEVICE", None)
    os.environ["GDK_BACKEND"] = "wayland"
    from gi.repository import GLib

    GLib.set_prgname("xing-xing")
    GLib.set_application_name("Син Син")
    if args.download_voices:
        return models.download()
    if args.test_audio:
        from audio import loopback

        return loopback()
    if args.doctor:
        return doctor()
    if not os.getenv("WAYLAND_DISPLAY"):
        raise SystemExit("Запусти xing-xing из терминала внутри сессии niri.")
    DATA.mkdir(mode=0o700, parents=True, exist_ok=True)
    with (DATA / "lock").open("a") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            if args.chat:
                (DATA / "show-chat").touch()
            return
        from desktop import Desktop, GLib, Gtk

        pet = Desktop()

        def show():
            if (DATA / "show-chat").exists():
                (DATA / "show-chat").unlink()
                pet.chat.show()
            return True

        GLib.timeout_add(450, show)
        if args.chat:
            pet.chat.show()
        Gtk.main()
        return int(pet.error is not None)


if __name__ == "__main__":
    sys.exit(main())
