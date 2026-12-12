"""One chat and one cancellable voice turn at a time."""

import html
import re
import tempfile
import threading
from pathlib import Path

import agents
import models
import screen
from audio import Speech
from brain import HISTORY, Brain
from gi.repository import Gdk, GdkPixbuf, GLib, Gtk, Pango


def formatted(text):
    text = html.escape(text, quote=True)
    text = re.sub(r"```[^\n]*\n(.*?)```", r"<tt>\1</tt>", text, flags=re.S)
    text = re.sub(r"\*\*(.+?)\*\*", r"<b>\1</b>", text)
    text = re.sub(r"`([^`\n]+)`", r"<tt>\1</tt>", text)
    text = re.sub(r"(?m)^#{1,4} (.+)$", r"<b>\1</b>", text)
    return re.sub(r"\[([^\]\n]+)\]\((https?://[^\s<>()]+)\)", r'<a href="\2">\1</a>', text)


class Chat:
    def __init__(self, desktop):
        self.pet = desktop
        self.settings = desktop.settings
        self.audio = Speech()
        self.brain = Brain()
        self.brain.model = self.brain.model or self.settings.get("model", "")
        self.state = "idle"
        self.wake = False
        self.cancel = threading.Event()
        self.win = None
        self.files = []
        self.snapshot = None
        self.notices = []
        if self.settings["remember"]:
            try:
                self.brain.restore()
            except (OSError, ValueError, TypeError):
                self.settings["remember"] = False
                self.notices.append("Не удалось открыть историю. Сохранение отключено.")
        GLib.timeout_add_seconds(30, self.idle)
        self.warm_cached()

    def warm_cached(self):
        # Do not start a network transfer just for launching the pet.
        if self.settings["aloud"] and (models.CACHE / models.SILERO).is_file():

            def prime():
                try:
                    self.audio.warm(lambda _: None, cached_only=True)
                except (OSError, ValueError, RuntimeError):
                    # The next explicit read-aloud reports any synthesis error.
                    return

            threading.Thread(target=prime, daemon=True).start()

    def idle(self):
        if not self.busy and not self.wake:
            self.audio.unload()
        return True

    @property
    def busy(self):
        return self.state not in ("idle", "wake")

    def build(self):
        self.win = w = Gtk.Window(title="Син Син")
        w.set_default_size(565, 630)
        w.set_role("xing-xing-chat")
        icon = str(Path(__file__).resolve().parents[1] / "assets/icon.png")
        w.set_icon_from_file(icon)
        w.connect("delete-event", self.hide)
        w.set_name("chat")
        css = Gtk.CssProvider()
        css.load_from_data(b"""
            #chat label {font-size: 15px;}
            #chat #mine {background: alpha(@theme_fg_color,.085); border-radius: 17px; padding: 10px 15px;}
            #chat #meta {font-size: 12px; color: alpha(@theme_fg_color,.72);}
            #chat #composer {border:1px solid alpha(@theme_fg_color,.19); border-radius:17px;padding:8px;}
            #chat entry {font-size:15px; background: transparent; border: none;box-shadow:none;}
            #chat button {border-radius: 12px;}
        """)
        Gtk.StyleContext.add_provider_for_screen(
            w.get_screen(), css, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION
        )
        root = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10, margin=16)
        w.add(root)

        def button(row, icon, tip, fn):
            b = Gtk.Button.new_from_icon_name(icon, Gtk.IconSize.BUTTON)
            b.set_tooltip_text(tip)
            b.set_relief(Gtk.ReliefStyle.NONE)
            b.connect("clicked", lambda *_: fn())
            row.pack_start(b, False, False, 0)
            return b

        top = Gtk.Box(spacing=6)
        root.pack_start(top, False, False, 0)
        title = Gtk.Label(xalign=0)
        title.set_markup("<b>Син Син</b>")
        top.pack_start(title, True, True, 0)
        self.speaker = button(
            top, "audio-volume-high-symbolic", "Озвучивать ответы", self.toggle_aloud
        )
        button(top, "preferences-system-symbolic", "Настройки", self.options)
        button(top, "edit-clear-all-symbolic", "Очистить историю", self.clear)
        scroller = Gtk.ScrolledWindow()
        scroller.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        overlay = Gtk.Overlay()
        overlay.add(scroller)
        self.welcome = Gtk.Box(
            orientation=Gtk.Orientation.VERTICAL,
            spacing=12,
            halign=Gtk.Align.CENTER,
            valign=Gtk.Align.CENTER,
        )
        picture = GdkPixbuf.Pixbuf.new_from_file_at_scale(icon, 88, 88, True)
        self.welcome.add(Gtk.Image.new_from_pixbuf(picture))
        greeting = Gtk.Label()
        greeting.set_markup('<span size="x-large" weight="bold">О чём поговорим?</span>')
        self.welcome.add(greeting)
        self.welcome.add(Gtk.Label(label="Напиши мне или нажми на микрофон", name="meta"))
        actions = Gtk.Box(spacing=8, halign=Gtk.Align.CENTER, margin_top=8)
        for label, callback in [
            ("Поговорить", self.microphone),
            ("Агенты Codex", self.list_agents),
        ]:
            choice = Gtk.Button(label=label)
            choice.connect("clicked", lambda _, fn=callback: fn())
            actions.add(choice)
        self.welcome.add(actions)
        overlay.add_overlay(self.welcome)
        root.pack_start(overlay, True, True, 0)
        self.list = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=18, margin=5)
        scroller.add(self.list)
        self.scroll = scroller.get_vadjustment()
        self.status = Gtk.Label(xalign=0, name="meta", ellipsize=Pango.EllipsizeMode.END)
        root.pack_start(self.status, False, False, 0)
        composer = Gtk.Box(spacing=3, name="composer")
        root.pack_start(composer, False, False, 0)
        self.attach = button(
            composer, "list-add-symbolic", "Добавить PNG, JPEG или текст", self.file
        )
        self.camera = button(
            composer,
            "camera-photo-symbolic",
            "Приложить снимок активного монитора",
            self.capture,
        )
        self.field = Gtk.Entry(placeholder_text="Спроси Син Син…")
        self.field.connect("activate", lambda *_: self.send())
        self.field.connect("key-press-event", self.key)
        composer.pack_start(self.field, True, True, 0)
        self.mic = button(
            composer,
            "audio-input-microphone-symbolic",
            "Говорить или остановить",
            self.microphone,
        )
        self.send_button = button(composer, "go-up-symbolic", "Отправить", self.send)
        for row in self.brain.rows:
            self.append(row["role"], row["content"])
        for text in self.notices:
            self.append("assistant", text)
        self.update("На связи" if self.brain.binary else "Codex не найден · открой настройки")
        w.show_all()
        self.welcome.set_visible(not self.list.get_children())

    def hide(self, *_):
        # A reviewed desktop image should never be sent with a later conversation.
        if self.snapshot:
            self.snapshot = None
            self.update(self.attachments())
        return self.win.hide_on_delete()

    def list_agents(self):
        if not self.busy and not self.files and not self.snapshot:
            self.ask("/agents", False)

    def show(self):
        if self.win is None:
            self.build()
        self.win.present()
        self.field.grab_focus()
        GLib.idle_add(self.bottom)

    def bottom(self):
        self.scroll.set_value(max(0, self.scroll.get_upper() - self.scroll.get_page_size()))
        return False

    def append(self, role, text):
        self.welcome.hide()
        mine = role == "user"
        label = Gtk.Label(
            xalign=0,
            selectable=True,
            wrap=True,
            wrap_mode=Pango.WrapMode.WORD_CHAR,
            max_width_chars=48 if mine else 70,
            halign=Gtk.Align.END if mine else Gtk.Align.FILL,
        )
        if mine:
            label.set_name("mine")
            label.set_text(text)
        else:
            markup = formatted(text)
            try:
                Pango.parse_markup(markup, -1, "\0")
                label.set_markup(markup)
            except (GLib.Error, ValueError):
                label.set_text(text)
        self.list.pack_start(label, False, False, 0)
        label.show()
        GLib.timeout_add(60, self.bottom)

    def update(self, message):
        if self.win:
            self.status.set_text(message)
            self.status.set_tooltip_text(message)
            self.send_button.set_sensitive(not self.busy)
            self.attach.set_sensitive(not self.busy)
            self.camera.set_sensitive(not self.busy and not self.snapshot)
            for button, icon in [
                (
                    self.mic,
                    "media-playback-stop" if self.busy else "audio-input-microphone",
                ),
                (
                    self.speaker,
                    "audio-volume-high" if self.settings["aloud"] else "audio-volume-muted",
                ),
            ]:
                button.set_image(
                    Gtk.Image.new_from_icon_name(icon + "-symbolic", Gtk.IconSize.BUTTON)
                )

    def options(self):
        d = Gtk.Dialog(title="Настройки", transient_for=self.win, modal=True)
        d.add_button("Готово", Gtk.ResponseType.OK)
        area = d.get_content_area()
        area.set_spacing(12)
        area.set_border_width(18)
        path = Gtk.Label(
            label=self.brain.binary or "Codex не найден · XING_CODEX=/путь/к/codex",
            selectable=True,
            xalign=0,
            max_width_chars=50,
            wrap=True,
            wrap_mode=Pango.WrapMode.CHAR,
        )
        area.add(path)
        model = Gtk.Entry(placeholder_text="Модель Codex · автоматически", text=self.brain.model)
        area.add(model)
        keep = Gtk.CheckButton(label="Сохранять историю на этом компьютере")
        keep.set_active(self.settings["remember"])
        area.add(keep)
        area.add(
            Gtk.Label(
                label="При отключении локальная копия чата удаляется.\nИстория хранится без шифрования, без вложений.",
                xalign=0,
            )
        )
        wake = Gtk.CheckButton(label="Слушать «Син Син» при закрытом окне")
        wake.set_active(self.wake)
        area.add(wake)
        area.add(
            Gtk.Label(
                label="Микрофон и озвучка работают локально. При первом\nиспользовании скачиваются модели. Модель получает текст и выбранные файлы.\n\nАгентам можно поручать задачи своими словами.\n/agents · список    /read N · переписка\n/new задача · создать    /send N текст · продолжить",
                xalign=0,
            )
        )
        d.show_all()
        if d.run() == Gtk.ResponseType.OK:
            self.brain.model = model.get_text().strip()
            self.pet.set("model", self.brain.model)
            if keep.get_active() != self.settings["remember"]:
                self.pet.set("remember", keep.get_active())
                self.store()
            if wake.get_active() != self.wake:
                self.toggle_wake()
        d.destroy()

    def capture(self, text="", spoken=False):
        if self.busy or self.snapshot:
            return

        def review(result):
            pix, data = result
            self.state = "idle"
            self.show()
            if text:
                self.field.set_text(text)
            dialog = Gtk.Dialog(
                title="Снимок активного монитора", transient_for=self.win, modal=True
            )
            dialog.add_buttons("Отмена", Gtk.ResponseType.CANCEL, "Прикрепить", Gtk.ResponseType.OK)
            ratio = min(620 / pix.get_width(), 400 / pix.get_height())
            thumb = pix.scale_simple(
                int(pix.get_width() * ratio),
                int(pix.get_height() * ratio),
                GdkPixbuf.InterpType.BILINEAR,
            )
            area = dialog.get_content_area()
            area.set_border_width(12)
            area.set_spacing(12)
            area.add(Gtk.Image.new_from_pixbuf(thumb))
            area.add(Gtk.Label(label="Снимок получит модель после отправки сообщения."))
            dialog.show_all()
            attach = dialog.run() == Gtk.ResponseType.OK
            dialog.destroy()
            if attach:
                self.snapshot = (data, spoken)
                self.update(self.attachments())
                self.field.grab_focus()
            else:
                self.stop()

        self.run(lambda _, cancel: screen.capture(cancel), review, "loading", "Делаю снимок…")

    def attachments(self):
        names = [f.name for f in self.files]
        if self.snapshot:
            names.append("Снимок экрана")
        return " · ".join(names) + "  ·  Esc — убрать" if names else "На связи"

    def file(self):
        d = Gtk.FileChooserDialog(
            title="Прикрепить файл",
            transient_for=self.win,
            action=Gtk.FileChooserAction.OPEN,
        )
        d.add_buttons("Отмена", Gtk.ResponseType.CANCEL, "Добавить", Gtk.ResponseType.OK)
        d.set_select_multiple(True)
        if d.run() == Gtk.ResponseType.OK:
            self.files = [Path(path) for path in d.get_filenames()][:4]
            self.update(self.attachments())
        d.destroy()

    def clear(self):
        d = Gtk.MessageDialog(
            transient_for=self.win,
            modal=True,
            text="Удалить историю чата?",
            buttons=Gtk.ButtonsType.YES_NO,
        )
        ok = d.run() == Gtk.ResponseType.YES
        d.destroy()
        if ok:
            self.wake = False
            self.stop()
            self.brain.rows = []
            self.brain.summary = {}
            self.brain.directory = agents.Directory()
            for row in self.list.get_children():
                row.destroy()
            self.welcome.show()
            self.files = []
            self.snapshot = None
            self.store()

    def store(self):
        try:
            if self.settings["remember"]:
                self.brain.store()
            else:
                HISTORY.unlink(missing_ok=True)
        except OSError as e:
            self.show()
            self.append("assistant", "Ошибка сохранения · " + str(e))

    def toggle_aloud(self):
        self.pet.set("aloud", not self.settings["aloud"])
        if not self.settings["aloud"] and self.state == "talk":
            self.stop()
        self.update("Озвучка включена" if self.settings["aloud"] else "Озвучка выключена")

    def toggle_wake(self):
        self.wake = not self.wake
        self.stop()

    def shutdown(self):
        self.wake = False
        self.cancel.set()
        self.audio.unload(True)

    def stop(self):
        self.cancel.set()
        self.state = "idle"
        self.update(self.attachments())
        if self.wake and not self.snapshot:
            self.listen(True)

    def microphone(self):
        if self.busy:
            self.stop()
        else:
            self.listen(False)

    def run(self, work, done, state, caption):
        self.cancel.set()
        token = self.cancel = threading.Event()
        self.state = state
        self.update(caption)

        def deliver(callback, *args):
            if not token.is_set():
                callback(*args)
            return False

        def status(text):
            self.state = {
                "Слушаю…": "listen",
                "Жду «Син Син»": "wake",
                "Говорю": "talk",
                "Распознаю…": "think",
                "Думаю…": "think",
            }.get(text, "loading")
            if self.state == "loading" and "МБ" in text and not self.win:
                self.show()
            self.update(text)

        def progress(text):
            GLib.idle_add(deliver, status, text)

        def failed(message):
            self.state = "idle"
            self.wake = False
            self.show()
            self.update("Ошибка")
            self.append("assistant", message)

        def worker():
            try:
                result = work(progress, token)
                GLib.idle_add(deliver, done, result)
            except Exception as e:
                GLib.idle_add(deliver, failed, str(e) or type(e).__name__)

        threading.Thread(target=worker, daemon=True).start()

    def listen(self, passive, follow=False):
        self.warm_cached()
        self.pet.settings["sleep"] = False

        def recognized(text):
            if not text or text.lower().strip(" !.,?") in (
                "стоп",
                "хватит",
                "stop",
                "спасибо всё",
            ):
                self.stop()
            elif self.files or self.snapshot:
                self.stop()
                self.show()
                self.field.set_text(text)
            else:
                self.ask(text, True)

        self.run(
            lambda progress, cancel: self.audio.listen(
                progress, cancel, passive, 12 if follow else 22
            ),
            recognized,
            "loading",
            "Готовлю микрофон…",
        )

    def key(self, _, event):
        if event.keyval == Gdk.KEY_Escape:
            self.files = []
            self.snapshot = None
            self.stop()
            return True
        return False

    def send(self):
        text = self.field.get_text().strip()
        if not self.busy and (text or self.files or self.snapshot):
            self.field.set_text("")
            self.ask(text or "Что во вложении?", bool(self.snapshot and self.snapshot[1]))

    def ask(self, text, spoken):
        self.pet.settings["sleep"] = False
        if not self.files and not self.snapshot and screen.requested(text):
            self.state = "idle"
            self.capture(text, spoken)
            return
        snapshot, self.snapshot = self.snapshot, None
        files, self.files = self.files, []
        rows = list(self.brain.rows)
        if self.win:
            self.append("user", text)
        self.brain.rows.append(dict(role="user", content=text))
        self.store()

        def answer(result):
            reply, memo, private = result
            self.brain.summary = memo
            if self.win:
                self.append("assistant", reply)
            elif private:
                self.show()
                self.append("assistant", reply)
            self.brain.rows.append(
                dict(
                    role="assistant",
                    content="Выведен результат команды Codex." if private else reply,
                )
            )
            self.store()

            def finished(_):
                if spoken:
                    self.listen(False, True)
                else:
                    self.stop()

            if self.settings["aloud"] and (spoken or not private):
                self.run(
                    lambda progress, cancel: self.audio.speak(
                        reply, self.settings["voice"], progress, cancel
                    ),
                    finished,
                    "talk",
                    "Готовлю голос…",
                )
            else:
                if spoken:
                    self.show()
                self.stop()

        def generate(progress, cancel):
            if snapshot:
                with tempfile.TemporaryDirectory() as folder:
                    path = Path(folder) / "screen.jpg"
                    path.write_bytes(snapshot[0])
                    return self.brain.answer(text, rows, files + [path], spoken, cancel, progress)
            return self.brain.answer(text, rows, files, spoken, cancel, progress)

        if not text.startswith("/"):
            self.warm_cached()
        self.run(generate, answer, "think", "Думаю…")
