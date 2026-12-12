"""Small time-based controller for the same fourteen shader channels as macOS."""

import random
import time
from math import cos, sin

import numpy as np
from rig import ease


class Motion:
    def __init__(self):
        self.born = time.monotonic()
        self.start = self.born
        self.until = self.born
        self.later = self.born + 3
        self.blink = self.born + 1
        self.name = ""
        self.gaze = np.zeros(2)
        self.walk = None
        self.jaw = 0

    def perform(self, name, duration=3):
        self.name = name
        self.start = time.monotonic()
        self.until = self.start + duration
        self.later = self.until + random.uniform(3, 8)
        self.walk = None

    def stroll(self, x, width, size):
        direction = 1 if x < (width - size) / 2 else -1
        scale = 46 * 0.83 * size / 162
        count = min(6, int((width - size - x if direction > 0 else x) / scale))
        if count > 0:
            self.perform("walk", 1.8 + count * 0.92)
            self.walk = (x, direction, count, scale)

    def pose(self, settings, state, level, pointer, x, width):
        now = time.monotonic()
        size = settings["size"]
        if now >= self.later and state in ("idle", "wake"):
            if settings.get("wander") and random.random() < 0.14:
                self.stroll(x, width, size)
            else:
                self.perform(
                    random.choice(
                        [
                            "wave",
                            "rub",
                            "look",
                            "lap",
                            "snarl",
                            "stretch",
                            "groom",
                            "toes",
                            "lap",
                            "look",
                            "lap",
                            "butterfly",
                        ]
                    ),
                    random.uniform(2.4, 4.6),
                )
        age = now - self.start
        t = now - self.born
        span = self.until - self.start
        u = min(1.0, age / max(0.1, span))
        amount = ease(min(age, span - age) / 0.58)

        def act(what):
            return amount if self.name == what else 0

        hat, item = settings["hat"], settings["item"]
        sleeping = settings.get("sleep", False) and state in ("idle", "wake")
        if sleeping:
            amount = 0
        if now > self.blink + 0.21:
            self.blink = now + random.uniform(1.7, 5.4)
        blink = ease(1 - abs(now - self.blink - 0.10) / 0.105)
        p = np.zeros((14, 4))
        up = 0.0
        if self.walk:
            start, direction, count, scale = self.walk
            step = max(0.0, min(count, (age - 0.9) / 0.92))
            x = start + direction * scale * step
            up = ease(min(age, span - age) / 0.9)
            p[13] = up, step % 1, direction, ease((min(age, span - age) - 0.54) / 0.36)
            if u >= 1:
                self.walk = None
        listening = state == "listen"
        speaking = state == "talk"
        self.jaw += 0.61 * ((level if speaking else 0) - self.jaw)
        rhythm = sin(6 * age)
        grin = act("snarl")
        happy = act("pat")
        stretch = act("stretch")
        eat = act("eat")
        play = act("butterfly")
        gaze = (
            pointer
            if pointer is not None
            else (0.47 * sin(t * 0.71) + 0.22 * sin(t * 1.1), 0.29 * sin(t * 0.86))
        )
        if listening or speaking:
            gaze = (0.0, 0.22)
        elif play:
            gaze = (0.89 * sin(5 * u), 0.6)
        self.gaze += (np.array(gaze) - self.gaze) * 0.18
        gx, gy = self.gaze * (1 - up)
        p[0] = (
            0.29 * gx + 0.08 * rhythm * grin,
            (0.12 if hat == 1 else 0.04)
            + 0.19 * gy
            + 0.04 * listening
            + 0.035 * self.jaw
            - 0.24 * sleeping
            + 0.085 * stretch,
            0.036 * sin(1.5 * t) + 0.095 * listening + 0.13 * happy,
            max(float(sleeping), blink, happy * 0.87, stretch * 0.92),
        )
        p[1] = (
            0.59 * sin(t * (1.55 if sleeping else 2.35)),
            1.6 * happy * abs(rhythm),
            0.022 * sin(t * 1.1),
            u * 1.17 if eat else -1,
        )
        p[2] = gx, gy, eat * abs(sin(age * 10)) * (u > 0.53), int(hat == 1)
        p[3] = max(0.94 * self.jaw, 0.79 * stretch), happy, stretch, 0
        p[4] = 49 * sin(5 * u), 99 + 16 * sin(8 * u), 0.23 * cos(5 * u), play
        p[5] = 0.62 + 0.53 * sin(t * 22), -0.35 * sin(5 * u), settings.get("snack", 0), rhythm
        p[6] = (
            act("wave"),
            sin(age * 9),
            act("toes") * max(0, rhythm),
            act("toes") * max(0, -rhythm),
        )
        p[7] = (
            hat,
            item,
            settings["orange"],
            int(item != 0) * (1 - max(up, act("wave"), eat, act("groom"), act("rub"))),
        )
        p[8] = max(act("lap"), float(sleeping)), act("groom"), act("look"), act("rub")
        p[11] = 0, 0, happy, act("look")
        p[12] = grin, grin * (0.9 + 0.08 * rhythm), grin, grin * sin(age * 4)
        return p, x
