"""Off-screen OpenGL renderer. GTK gets premultiplied BGRA, including the fur."""

import os
import struct

import moderngl as gl
import numpy as np
import shaders

MODELS = [
    "Blossom",
    "Hat-and-orange",
    "Limbs",
    "Bare",
    "Bow",
    "Crown",
    "Apple",
    "Daisy",
    "Bamboo",
    "Teddy",
]


class Renderer:
    def __init__(self):
        args = dict(require=430, backend="egl", libgl="libGL.so.1", libegl="libEGL.so.1")
        if "XING_EGL_DEVICE" in os.environ:
            args["device_index"] = int(os.environ["XING_EGL_DEVICE"])
        self.ctx = c = gl.create_standalone_context(**args)
        self.device = c.info["GL_RENDERER"]
        self.software = any(s in self.device.lower() for s in ("llvmpipe", "softpipe", "swrast"))
        self.uniforms = c.buffer(reserve=14 * 16 + 12 * 64)
        self.uniforms.bind_to_uniform_block(0)
        self.programs = {
            n: c.program(**shaders.program(n))
            for n in ("sculpture", "strand", "teeth", "butterfly", "snack", "ball")
        }
        self.effects = {
            n: c.vertex_array(self.programs[n], []) for n in ("teeth", "butterfly", "snack", "ball")
        }
        self.comb = c.compute_shader(shaders.COMB)
        self.mesh = {}
        self.coats = {}
        self.size = 0

    def load(self, number):
        if number in self.mesh:
            return
        c = self.ctx
        data = (shaders.ROOT / "assets" / (MODELS[number] + ".mesh")).read_bytes()
        n, m = struct.unpack_from("<II", data)
        if len(data) != 8 + 64 * n + 4 * m or not n or not m or m % 3:
            raise ValueError("Invalid mesh " + MODELS[number])
        v = np.frombuffer(data, "<f4", n * 16, 8).reshape(n, 16)
        f = np.frombuffer(data, "<u4", m, 8 + n * 64).reshape(-1, 3)
        if f.max() >= n:
            raise ValueError("Invalid vertex index")
        vertices, indices = c.buffer(v), c.buffer(f)
        self.mesh[number] = vertices, c.vertex_array(self.programs["sculpture"], [], indices)
        if number > 3:
            return
        # Same area-weighted root distribution as Renderer.swift. GPU combs
        # each strand once. Roots stay attached to the rig during movement.
        a, b, d = (v[i, :3] for i in f.T)
        part = v[f[:, 0], 15]
        face = (part == 0) & (v[f[:, 0], 3] > 0.45)
        density = np.where(part == 10, 0, np.where(face, 7, np.where(part == 0, 3.8, 3.6)))
        area = np.linalg.norm(np.cross(b - a, d - a), axis=1) * 0.5
        counts = np.diff(np.floor(0.5 + np.cumsum(area * density)), prepend=0).astype(int)
        roots = np.repeat(np.arange(0, m, 3, dtype="u4"), counts)
        count = len(roots)
        groom = c.buffer(reserve=count * 64)
        seeds = c.buffer(roots)
        for i, buf in enumerate((vertices, indices, seeds, groom)):
            buf.bind_to_storage_buffer(i)
        self.comb["variant"].value = number
        self.comb.run((count + 63) // 64)
        c.memory_barrier()
        seeds.release()
        ids = np.arange(count, dtype="u4")[:, None] * 5 + np.array(
            [0, 1, 2, 2, 1, 3, 2, 3, 4], dtype="u4"
        )
        self.coats[number] = (
            groom,
            count,
            c.vertex_array(self.programs["strand"], [], c.buffer(ids)),
        )

    def resize(self, size):
        if self.size == size:
            return
        if self.size:
            for obj in self.targets:
                obj.release()
        c = self.ctx
        self.size = size
        samples = 0 if self.software else min(4, c.max_samples)
        self.surface = c.simple_framebuffer((size, size), components=4, samples=samples)
        self.target = (
            c.framebuffer(c.renderbuffer((size, size), components=4)) if samples else self.surface
        )
        self.targets = [
            self.surface,
            *self.surface.color_attachments,
            self.surface.depth_attachment,
        ]
        if samples:
            self.targets.extend([self.target, *self.target.color_attachments])

    def render(self, pose, bones, size):
        c = self.ctx
        self.resize(size)
        outfit, item, _, grip = pose[7]
        body = {0: 0, 1: 1}.get(int(outfit), 3)
        layers = [body, 2]
        if outfit >= 3:
            layers.append(int(outfit) + 1)
        if grip > 0.015 and item:
            layers.append(5 + int(item))
        for layer in layers:
            self.load(layer)
        self.uniforms.write(
            pose.astype("f4").tobytes() + bones.transpose(0, 2, 1).astype("f4").tobytes()
        )
        self.surface.use()
        self.surface.depth_mask = True
        self.surface.clear(0, 0, 0, 0)
        c.enable_only(gl.DEPTH_TEST)
        for layer in layers:
            verts, vao = self.mesh[layer]
            verts.bind_to_storage_buffer(0)
            vao.render()
        if pose[12, 0] > 0:
            self.effects["teeth"].render(vertices=14 * 3072)
        if 0 < pose[1, 3] < 0.91:
            self.effects["snack"].render(vertices=(6 if pose[5, 2] == 1 else 1) * 3072)
        if pose[4, 3] > 0:
            self.effects["butterfly"].render(vertices=7 * 3072)
        if pose[9, 3] > 0:
            self.effects["ball"].render(vertices=3072)
        c.enable(gl.BLEND)
        c.blend_func = gl.ONE, gl.ONE_MINUS_SRC_ALPHA
        self.surface.depth_mask = False
        for layer in (body, 2):
            groom, count, vao = self.coats[layer]
            step = 5 if self.software else 3 if size <= 220 else 2 if size <= 480 else 1
            self.programs["strand"]["detail"].value = (162 / size, step)
            groom.bind_to_storage_buffer(0)
            vao.render(vertices=(count // step) * 9)
        if self.target is not self.surface:
            c.copy_framebuffer(self.target, self.surface)
        rgba = np.frombuffer(self.target.read(components=4), np.uint8).reshape(size, size, 4)
        return np.ascontiguousarray(rgba[::-1, :, [2, 1, 0, 3]])
