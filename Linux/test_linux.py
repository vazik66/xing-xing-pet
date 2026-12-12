"""Offline regression checks. No account, microphone or user transcript required."""

import hashlib
import os
import tempfile
import threading
import unittest
from pathlib import Path
from unittest.mock import patch

import audio
import brain
import models
import numpy as np
from motion import Motion
from renderer import Renderer
from rig import skeleton


class PetTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        env = patch.dict(os.environ, {"PATH": "/usr/bin:/bin"}, clear=True)
        env.start()
        self.addCleanup(env.stop)

    def test_codex_from_minimal_path(self):
        exe = self.root / ".nvm/versions/node/v24.2.0/bin/codex"
        exe.parent.mkdir(parents=True)
        exe.write_text("""#!/usr/bin/python3
import sys,os,pathlib,json
assert pathlib.Path(sys.argv[0]).parent==pathlib.Path(os.environ['PATH'].split(':')[0])
assert '--ephemeral' in sys.argv and 'read-only' in sys.argv
body=json.loads(sys.stdin.read().split('\\n')[-1])
assert body['history'][0]['content']=='первое'
assert body['current']=='вопрос'
assert body['files'][0]['text']=='документ'
pathlib.Path(sys.argv[sys.argv.index('-o')+1]).write_text('ответ')
""")
        exe.chmod(0o700)
        with patch.object(brain, "HOME", self.root):
            b = brain.Brain()
            self.assertEqual(b.binary, str(exe))
            f = self.root / "note.txt"
            f.write_text("документ")
            rows = [dict(role="user", content="первое")] * 120
            text, _, _ = b.answer("вопрос", rows, [f], False, threading.Event(), lambda _: None)
            self.assertEqual(text, "ответ")
            os.environ["XING_CODEX"] = str(self.root / "missing")
            self.assertIsNone(brain.find_codex())

    def test_memory(self):
        b = brain.Brain()
        rows = [dict(role="user", content="Метеостанция КЕДР-51")] + [
            dict(role="assistant", content="запись " * 75)
        ] * 165
        rows.append(dict(role="user", content="теперь пятница"))
        with patch.object(b, "complete", return_value="сводка") as fn:
            ctx, memo = b.context(rows, "метеостанция", threading.Event(), lambda _: None)
            self.assertTrue(fn.called)
            self.assertIn("КЕДР-51", str(ctx["excerpts"]))
            self.assertEqual(ctx["recent"][-1], rows[-1])
        with patch.object(brain, "HISTORY", self.root / "history.json"):
            b.rows, b.summary = rows, memo
            b.store()
            restored = brain.Brain()
            restored.restore()
            self.assertEqual(restored.rows, rows)
            self.assertEqual(restored.summary, memo)
            self.assertEqual(brain.HISTORY.stat().st_mode & 0o777, 0o600)
            restored.rows = []
            restored.store()
            self.assertFalse(brain.HISTORY.exists())

    def test_download(self):
        name = models.SILERO
        file = self.root / name
        file.write_bytes(b"bad")
        with patch.object(models, "HASHES", {name: hashlib.sha256(b"good").hexdigest()}):
            with patch("subprocess.Popen") as popen:
                proc = popen.return_value.__enter__.return_value
                proc.poll.return_value = 0
                proc.returncode = 0
                with self.assertRaises(ValueError):
                    models.fetch(name, lambda _: None, self.root)
                self.assertEqual(file.read_bytes(), b"bad")
                file.write_bytes(b"good")
                models.fetch(name, lambda _: None, self.root)
                popen.assert_called_once()

    def test_speech(self):
        for phrase in ("Син-Син, привет", "Синь синь!", "Xing Xing hello"):
            self.assertIsNotNone(audio.CALL.match(phrase))
        self.assertIsNone(audio.CALL.match("Про Син Син"))
        text = "Давай проверим. " + "Три символа. " * 60
        parts = list(audio.phrases(text))
        self.assertEqual(parts[0], "Давай проверим.")
        self.assertEqual(" ".join(parts), text.strip())

    def test_renderer(self):
        r = Renderer()
        m = Motion()
        for hat in range(5):
            p, _ = m.pose(
                dict(size=210, hat=hat, item=hat, orange=hat == 1), "idle", 0, None, 1, 1280
            )
            p[12] = 1 if hat == 3 else 0
            anchors = skeleton(p)
            self.assertTrue(np.isfinite(anchors).all())
            frame = r.render(p, anchors, 210)
            self.assertTrue(frame[0, 0, 3] == 0 and frame[110, 110, 3] == 255)
            self.assertGreater((frame[:, :, 3] > 28).sum(), 12000)
        r.software = False
        p[3, 0] = 1
        self.assertEqual(r.render(p, skeleton(p), 292).shape, (292, 292, 4))


if __name__ == "__main__":
    unittest.main()
