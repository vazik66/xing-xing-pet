"""Bind-space IK and pose channels shared with the desktop pet's shaders."""

from math import cos, pi, sin, sqrt

import numpy as np


def ease(t):
    t = min(1, max(0, t))
    return t * t * (3 - 2 * t)


def v(x, y, z):
    return np.array([x, y, z], float)


def rx(a):
    s, c = sin(a), cos(a)
    return np.array([[1, 0, 0], [0, c, -s], [0, s, c]])


def ry(a):
    s, c = sin(a), cos(a)
    return np.array([[c, 0, s], [0, 1, 0], [-s, 0, c]])


def rz(a):
    s, c = sin(a), cos(a)
    return np.array([[c, -s, 0], [s, c, 0], [0, 0, 1]])


def mix(a, b, t):
    return a + (b - a) * t


def rotate(a, b, t):
    if not t:
        return a
    if t >= 1:
        return b
    u, _, vt = np.linalg.svd(mix(a, b, t))
    return u @ vt


def frame(p, r):
    m = np.eye(4)
    m[:3, :3] = r
    m[:3, 3] = p
    return m


def shaft(start, end, length):
    # Shortest rotation from the downward bind axis to the bone.
    delta = end - start
    x, y, z = delta / max(0.001, np.linalg.norm(delta))
    k = np.array([[0, 0, -x], [0, 0, -y], [x, y, 0]])
    r = np.eye(3) + k + (k @ k) / max(1e-6, 1 - z) if z < 0.99999 else rx(pi)
    r[:, 2] = -delta / length
    return frame(start, r)


def solve(bones, i, start, end, pole, a, b):
    delta = end - start
    d = max(0.001, np.linalg.norm(delta))
    axis = delta / d
    plane = pole - axis * np.dot(pole, axis)
    along = (d * d + a * a - b * b) / (2 * d)
    joint = (
        start
        + axis * along
        + plane * (sqrt(max(0, a * a - along * along)) / max(0.001, np.linalg.norm(plane)))
    )
    bones[i] = shaft(start, joint, a)
    bones[i + 1] = shaft(joint, end, b)


def skeleton(p):
    bones = np.tile(np.eye(4), (12, 1, 1))
    hat = p[2, 3] > 0
    _, item, fruit, grip = p[7]
    up, phase, direction, travel = p[13]
    tilt = rx(-0.98 * up)
    hip = v(
        -2.2 * sin(phase * 2 * pi) * travel,
        0,
        25 + 28 * up + travel * (1.55 * sin(phase * 4 * pi) - 1.4 * cos(phase * 2 * pi)),
    )

    def trunk(pt):
        return hip + tilt @ (pt - v(0, 0, 25))

    bones[0] = frame(trunk(v(0, 0, 0)), tilt)
    rise = p[1, 0] + 4.1 * p[3, 2] - 3.8 * p[3, 3]
    neck = v(2, 11, 78) if hat else v(0, 11, 81)
    look = rz(-p[0, 0]) @ ry(-p[0, 2]) @ rx(p[0, 1])

    def head(pt):
        return neck + look @ (pt + v(0, 0, rise) - neck)

    def step(offset):
        f = (phase + offset) % 1
        swing = ease((f - 0.62) / 0.38)
        d = (0.31 - f + swing) * 46 * travel
        return v(
            direction * cos(1.22 * up) * d, sin(1.22 * up) * d, sin(pi * swing) * 10.2 * travel
        )

    for side, i in [(-1, 4), (1, 7)]:
        shift = step(0 if side < 0 else 0.5)
        toe = p[6, 2 if side < 0 else 3]
        seat = v(side * 18, 48, 8) if fruit else v(side * 14, 36, 6)
        ankle = mix(seat + v(side * 14, 12, 11) * toe, v(side * 23, -4, 9) + shift, up)
        solve(
            bones,
            i,
            hip + v(side * 26, 0, 0),
            ankle,
            mix(v(side, 0.6, 0.03), v(side * 0.42, 1, 0), up),
            31,
            32,
        )
        yaw = side * ((0.53 if fruit else 0.46) * (1 - up) - 0.25 * toe - 0.1 * up)
        pitch = (0.21 if fruit else 0) * (1 - up) + 0.66 * toe - shift[2] * 0.02 - up * 0.16
        bones[i + 2] = frame(
            ankle, rz(yaw) @ rx(pitch) @ ry(side * (1.04 if fruit else 0.1) * (1 - up))
        )
    wave, sway, kick, _ = p[6]
    tuck = ease((up - 0.235) / 0.415)
    orange = mix(v(0, 54, 12 + 2 * kick), trunk(v(32, 38, 42)), tuck) + v(0, 5 * sin(pi * tuck), 0)
    bones[10] = frame(orange, rx(-3 * up))
    lap, groom, study, rub = p[8]
    rhythm = p[5, 3]
    brace = ease(kick * 2.7)
    wrist = mix(
        v(-35 - 18 * brace, 41 - 7 * brace, 7 + 2 * brace),
        v(-34, 44, 26 + 0.6 * p[1, 0]),
        lap * (1 - brace),
    )
    palm = rz(0.36 * brace - 0.39 - 0.76 * lap * (1 - brace))
    wrist = mix(wrist, v(-24, 48, 38 + 3.1 * rhythm), rub)
    palm = rotate(palm, rz(-1.34) @ rx(0.18), rub)
    wrist = mix(wrist, head(v(-29, 46, (60 if hat else 64) + 2.5 * rhythm)), groom)
    palm = rotate(palm, ry(0.26) @ rx(1.69 + 0.13 * rhythm), groom)
    lift = max(study, grip)
    wrist = mix(
        wrist,
        v(
            -34 + (4 if item >= 2 else 8) * study,
            53 + 4 * study,
            30 + (14 if item >= 2 else 19) * study + 1.6 * rhythm,
        ),
        lift,
    )
    palm = rotate(
        palm,
        rz(-0.18 if item == 1 else 0)
        @ rx(1.22)
        @ ry((-2.02 if item == 1 else -1.16) + 0.15 * rhythm),
        lift,
    )
    if item == 4:
        hug = p[11, 3]
        wrist = mix(wrist, v(-34 + 8 * hug, 55, 26 + 7 * study + 7 * hug + p[1, 0]), grip)
        palm = rotate(palm, rz(-0.23) @ rx(0.87) @ ry(-2.02), grip)
    wrist = mix(wrist, v(-48 + 4 * sway, 44, 77 + 2 * sway), wave)
    wrist[1] += sin(pi * wave) * 11
    palm = rotate(palm, ry(sway * 0.44 * wave) @ rx(1.45), wave)
    t = p[1, 3]
    if t >= 0:
        eat = ease((t - 0.23) / 0.49)
        amount = ease(t / 0.28) * (1 - ease((t - 0.81) / 0.36))
        bite = head(v(2.6, 46, 66.4) if hat else v(-2, 48, 75)) + v(-13, 10, -13)
        wrist = mix(wrist, mix(v(-27, 54, 21), bite, eat) + v(0, 10 * sin(pi * eat), 0), amount)
        wrist[1] += 9 * sin(pi * amount)
        palm = rotate(palm, ry(0.79) @ rz(-0.91) @ rx(0.9 + 0.68 * eat), amount)
    support = step(0.21)
    plant = up
    if fruit:
        catch = ease(sqrt(up / 0.24))
        plant = ease((up - 0.62) / 0.36)
        wrist = mix(wrist, orange + v(-19, 4 + 10 * tuck, 7 - 8 * tuck), catch)
        wrist[1] += 12 * sin(pi * catch)
        palm = rotate(palm, ry(1.15) @ rz(-1.05) @ rx(0.35), catch)
    wrist = mix(wrist, v(-24, 56, 6) + support, plant)
    wrist[1 if fruit else 2] += (11 if fruit else 4) * sin(pi * plant)
    palm = rotate(palm, rz(-0.09) @ rx(-support[2] * 0.017), plant)
    pole = mix(v(-1, 0.15 + brace * 0.48, -1.2), v(-0.45, -1, -0.3), up)
    solve(bones, 1, trunk(v(-34, 10, 68 + rise * 0.82)), wrist, pole, 35, 37)
    bones[3] = frame(wrist, palm)
    if item == 4:
        bones[11] = frame(
            wrist + v(12, -5, 9), ry(-0.19 + 0.29 * study - 0.18 * hug + 0.07 * p[1, 0]) @ rz(0.14)
        )
    else:
        bones[11] = frame(
            wrist + palm @ v(0, 12, -11.3 if item == 1 else -4.6),
            ry(-0.23 + 0.29 * study + 0.09 * rhythm),
        )
    return bones
