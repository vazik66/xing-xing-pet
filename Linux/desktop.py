"""Small layer-shell surface per pet. Positions use compositor logical pixels."""

import queue
import random
import threading
import time
import traceback

import cairo
import gi
import numpy as np

gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
gi.require_version("GtkLayerShell", "0.1")
from brain import SETTINGS, read, save
from gi.repository import Gdk, GLib, Gtk
from gi.repository import GtkLayerShell as Layer
from motion import Motion
from renderer import Renderer
from rig import skeleton


def menu_item(menu, label, action=None, active=False):
    item = Gtk.MenuItem.new_with_label(("✓  " if active else "") + label)
    if action:
        item.connect("activate", lambda _: action())
    menu.append(item)
    return item


class Desktop:
    def __init__(self):
        if not Layer.is_supported():
            raise RuntimeError("Нужен Wayland с layer-shell. Запусти из сессии niri.")
        from chat import Chat

        self.settings = dict(
            size=292,
            hat=1,
            item=4,
            orange=True,
            wander=False,
            voice="baya",
            remember=True,
            aloud=True,
            output=0,
            x=0.94,
            y=0.95,
        )
        self.settings.update(read(SETTINGS, {}))
        self.motion = Motion()
        self.pending = False
        self.frame = self.pointer = self.drag = None
        self.frames = queue.Queue(1)
        self.running = True
        self.software = False
        self.error = None
        self.display = Gdk.Display.get_default()
        self.win = w = Gtk.Window()
        w.set_title("Xing Xing")
        w.set_decorated(False)
        w.set_app_paintable(True)
        w.set_visual(w.get_screen().get_rgba_visual())
        Layer.init_for_window(w)
        Layer.set_namespace(w, "xing-xing")
        Layer.set_layer(w, Layer.Layer.OVERLAY)
        Layer.set_keyboard_mode(w, Layer.KeyboardMode.NONE)
        Layer.set_exclusive_zone(w, -1)
        for anchor in (Layer.Edge.LEFT, Layer.Edge.TOP):
            Layer.set_anchor(w, anchor, True)
        self.place()
        for signal in ("monitor-added", "monitor-removed"):
            self.display.connect(signal, lambda *_: GLib.idle_add(self.place))
        w.add_events(
            Gdk.EventMask.BUTTON_PRESS_MASK
            | Gdk.EventMask.BUTTON_RELEASE_MASK
            | Gdk.EventMask.POINTER_MOTION_MASK
            | Gdk.EventMask.LEAVE_NOTIFY_MASK
        )
        w.connect("button-press-event", self.press)
        w.connect("button-release-event", self.release)
        w.connect("motion-notify-event", self.move)
        w.connect("leave-notify-event", self.leave)
        w.connect("draw", self.draw)
        w.connect("delete-event", lambda *_: self.quit())
        self.chat = Chat(self)
        self.last = 0
        self.walk_at = time.monotonic() + random.uniform(60, 140)
        threading.Thread(target=self.worker, daemon=True).start()
        GLib.timeout_add(16, self.tick)

    def quit(self):
        self.running = False
        self.chat.shutdown()
        if self.frames.empty():
            self.frames.put_nowait(None)
        Gtk.main_quit()
        return True

    def place(self):
        count = self.display.get_n_monitors()
        if not count:
            return False
        index = min(self.settings["output"], count - 1)
        monitor = self.display.get_monitor(index)
        if hasattr(self, "monitor"):
            for h in self.handlers:
                self.monitor.disconnect(h)
        self.monitor = monitor
        self.handlers = [
            monitor.connect("notify::" + key, lambda *_: GLib.idle_add(self.place))
            for key in ("geometry", "scale-factor")
        ]
        r = monitor.get_geometry()
        self.width, self.height = r.width, r.height
        self.size = s = min(self.settings["size"], r.width, r.height)
        Layer.set_monitor(self.win, monitor)
        self.win.set_size_request(s, s)
        self.win.resize(s, s)
        self.motion.walk = None
        self.position(self.settings["x"] * (r.width - s), self.settings["y"] * (r.height - s))
        return False

    def position(self, x, y):
        self.x = round(min(max(x, 0), self.width - self.size))
        self.y = round(min(max(y, 0), self.height - self.size))
        Layer.set_margin(self.win, Layer.Edge.LEFT, self.x)
        Layer.set_margin(self.win, Layer.Edge.TOP, self.y)
        self.win.queue_draw()

    def save_position(self):
        self.settings.update(
            x=self.x / max(1, self.width - self.size), y=self.y / max(1, self.height - self.size)
        )
        save(SETTINGS, self.settings)

    def press(self, _, e):
        if e.button == 3:
            self.menu(e)
        elif e.button == 2 or e.state & Gdk.ModifierType.MOD1_MASK:
            self.chat.microphone()
        elif e.type == Gdk.EventType.DOUBLE_BUTTON_PRESS or e.state & Gdk.ModifierType.CONTROL_MASK:
            self.drag = None
            self.chat.show()
        elif e.button == 1:
            self.motion.walk = None
            self.drag = (e.x, e.y, self.x, self.y, False)
        return True

    def move(self, _, e):
        if self.drag:
            # During niri's implicit button grab, coordinates remain relative
            # to the original surface. A commit can repeat the last motion.
            x, y, origin_x, origin_y, moved = self.drag
            dx, dy = e.x - x, e.y - y
            if moved or abs(dx) + abs(dy) > 4:
                self.drag = x, y, origin_x, origin_y, True
                self.position(origin_x + dx, origin_y + dy)
        self.pointer = (2 * e.x / self.size - 1, 1 - 2 * e.y / self.size)

    def leave(self, *_):
        self.pointer = None

    def release(self, _, e):
        if e.button == 1 and self.drag:
            if self.drag[-1]:
                self.save_position()
            else:
                self.action("pat")
            self.drag = None

    def set(self, key, value):
        self.settings[key] = value
        if key in ("size", "output"):
            self.place()
        save(SETTINGS, self.settings)
        self.last = 0

    def action(self, name):
        self.settings["sleep"] = False
        if name == "walk":
            self.motion.stroll(self.x, self.width, self.size)
        else:
            self.motion.perform(name, 4.2 if name == "eat" else 3.2)

    def menu(self, event):
        self.popup = m = Gtk.Menu()
        m.attach_to_widget(self.win, None)
        menu_item(m, "Чат с Син Син", self.chat.show)
        menu_item(m, "Спросить об экране", self.chat.capture)
        menu_item(m, "Говорить" if not self.chat.busy else "Стоп", self.chat.microphone)
        menu_item(m, "Слушать «Син Син»", self.chat.toggle_wake, self.chat.wake)
        menu_item(m, "Озвучивать ответы", self.chat.toggle_aloud, self.settings["aloud"])

        def options(title, values, fn, selected=None):
            sub = Gtk.Menu()
            menu_item(m, title).set_submenu(sub)
            for value, label in values:
                menu_item(sub, label, lambda v=value: fn(v), value == selected)

        options(
            "Голос",
            [(v, v.capitalize()) for v in ("baya", "xenia", "kseniya")],
            lambda v: self.set("voice", v),
            self.settings["voice"],
        )
        m.append(Gtk.SeparatorMenuItem())
        options(
            "Поиграть",
            [
                ("wave", "Помаши"),
                ("walk", "Прогулка"),
                ("eat", "Мандарин"),
                ("rub", "Погладь живот"),
                ("groom", "Причешись"),
                ("snarl", "Оскал"),
                ("stretch", "Потянись"),
                ("butterfly", "Бабочка"),
            ],
            self.action,
        )
        for title, key, labels in [
            ("На голове", "hat", ["Цветок", "Шляпка", "Без шляпки", "Бант", "Корона"]),
            ("В лапке", "item", ["Ничего", "Яблоко", "Ромашка", "Бамбук", "Мишка"]),
        ]:
            options(title, enumerate(labels), lambda n, k=key: self.set(k, n), self.settings[key])
        for title, key in [("Апельсин", "orange"), ("Гулять самой", "wander"), ("Спать", "sleep")]:
            menu_item(
                m,
                title,
                lambda k=key: self.set(k, not self.settings.get(k)),
                self.settings.get(key),
            )
        options(
            "Размер",
            [(s, str(s)) for s in (144, 210, 292, 400)],
            lambda n: self.set("size", n),
            self.settings["size"],
        )
        outputs = []
        for i in range(self.display.get_n_monitors()):
            screen = self.display.get_monitor(i)
            r = screen.get_geometry()
            outputs.append(
                (i, f"{i + 1} · {screen.get_model() or 'Монитор'} · {r.width}×{r.height}")
            )
        options("Монитор", outputs, lambda n: self.set("output", n), self.settings["output"])
        m.append(Gtk.SeparatorMenuItem())
        menu_item(m, "Закрыть Син Син", self.quit)
        m.show_all()
        m.popup_at_pointer(event)

    def worker(self):
        try:
            renderer = Renderer()
            self.software = renderer.software
            while self.running:
                job = self.frames.get()
                if job is None:
                    return
                pose, size = job
                frame = renderer.render(pose, skeleton(pose), size)
                GLib.idle_add(self.present, frame)
        except Exception as e:
            traceback.print_exc()
            GLib.idle_add(self.failed, str(e))

    def failed(self, error):
        self.error = error
        dialog = Gtk.MessageDialog(
            text="Xing Xing · OpenGL",
            message_type=Gtk.MessageType.ERROR,
            buttons=Gtk.ButtonsType.CLOSE,
        )
        dialog.format_secondary_text(error[:750] + "\nПопробуй xing-xing --software")
        dialog.run()
        dialog.destroy()
        self.quit()

    def tick(self):
        now = time.monotonic()
        quiet = self.chat.state in ("idle", "wake")
        if self.pending or now - self.last < (0.12 if self.software else 0.052 if quiet else 0.029):
            return True
        self.last = now
        if quiet and not self.drag and not self.settings.get("sleep") and now >= self.walk_at:
            self.walk_at = now + random.uniform(75, 200)
            if self.settings["wander"]:
                self.action("walk")
        level = self.chat.audio.level
        walking = self.motion.walk
        p, x = self.motion.pose(
            self.settings, self.chat.state, level, self.pointer, self.x, self.width
        )
        if walking:
            self.position(x, self.y)
            if not self.motion.walk:
                self.save_position()
        self.pending = True
        scale = 1 if self.software else max(1, self.win.get_scale_factor())
        self.frames.put_nowait((p, min(800, self.size * scale)))
        return True

    def present(self, bgra):
        self.pending = False
        if not self.running:
            return False
        n = bgra.shape[0]
        self.frame = cairo.ImageSurface.create_for_data(bgra, cairo.FORMAT_ARGB32, n, n, n * 4)
        if not self.win.get_visible():
            self.win.show_all()
        # The input region is in logical coordinates, independent of buffer
        # scale. Transparent pixels pass pointer events to other applications.
        ix = np.minimum(n - 1, (np.arange(self.size) * n / self.size).astype(int))
        mask = bgra[ix[:, None], ix, 3] > 28
        edges = np.diff(np.pad(mask.astype("i1"), ((0, 0), (1, 1))), axis=1)
        rows, starts = np.nonzero(edges == 1)
        ends = np.nonzero(edges == -1)[1]
        rects = [
            cairo.RectangleInt(int(l), int(y), int(r - l), 1) for y, l, r in zip(rows, starts, ends)
        ]
        self.win.get_window().input_shape_combine_region(cairo.Region(rects), 0, 0)
        self.win.queue_draw()
        return False

    def draw(self, _, cr):
        cr.set_operator(cairo.OPERATOR_SOURCE)
        cr.set_source_rgba(0, 0, 0, 0)
        cr.paint()
        if self.frame:
            cr.save()
            scale = self.size / self.frame.get_width()
            cr.scale(scale, scale)
            cr.set_source_surface(self.frame)
            cr.paint()
            cr.restore()
        cr.set_operator(cairo.OPERATOR_OVER)
        if self.chat.state in ("listen", "think", "loading"):
            cr.set_line_cap(cairo.LINE_CAP_ROUND)
            cr.set_line_width(self.size * 0.012)
            for i, h in enumerate((0.018, 0.032, 0.02)):
                height = h + self.chat.audio.level * 0.025
                cr.set_source_rgba(1, 0.79, 0.43, 0.98)
                x = self.size * (0.72 + i * 0.023)
                cr.move_to(x, self.size * (0.23 + height / 2))
                cr.line_to(x, self.size * (0.23 - height / 2))
                cr.stroke()
        return True
