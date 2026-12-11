#!/usr/bin/env python3
"""Конверт C5 → A4: выбираешь PDF бланка (C6), получаешь лист A4 с лицом C5.

Запуск без аргументов — окно. С аргументами — сразу обработка файлов и выход:

    konvert                       # окно
    konvert file.pdf              # сохранить рядом с файлом и выйти
    konvert file.pdf --out DIR    # сохранить в DIR
    konvert file.pdf --json       # машиночитаемый отчёт
"""

from __future__ import annotations

import argparse
import json
import os
import subprocess
import sys
import threading
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import gi

gi.require_version("Gtk", "4.0")
gi.require_version("Adw", "1")
from gi.repository import Adw, Gdk, Gio, GLib, Gtk  # noqa: E402

import core  # noqa: E402

APP_ID = "ru.omarchy.Konvert"
CONFIG = Path(os.environ.get("XDG_CONFIG_HOME", Path.home() / ".config")) / "konvert"

CSS = """
.dropzone {
    border: 1.5px dashed alpha(currentColor, 0.35);
    border-radius: 14px;
    padding: 22px;
}
.dropzone.drag-hover {
    border-color: @accent_color;
    background: alpha(@accent_color, 0.10);
}
.big {
    font-size: 15pt;
    font-weight: 600;
}
.dim {
    opacity: 0.65;
}
.result-name {
    font-weight: 600;
}
"""


def last_dir() -> str:
    try:
        d = (CONFIG / "last_dir").read_text(encoding="utf-8").strip()
        if d and os.path.isdir(d):
            return d
    except OSError:
        pass
    return GLib.get_user_special_dir(GLib.UserDirectory.DIRECTORY_DOWNLOAD) or str(Path.home())


def remember_dir(path: str) -> None:
    try:
        CONFIG.mkdir(parents=True, exist_ok=True)
        (CONFIG / "last_dir").write_text(str(Path(path).parent), encoding="utf-8")
    except OSError:
        pass


def human(n: int) -> str:
    return f"{n / 1024:.0f} КБ" if n < 1024 * 1024 else f"{n / 1024 / 1024:.1f} МБ"


def open_path(p: str) -> None:
    subprocess.Popen(["xdg-open", p], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


# ─────────────────────────────── окно ───────────────────────────────

class Window(Adw.ApplicationWindow):
    def __init__(self, app: Adw.Application):
        super().__init__(application=app, title="Конверт C5 → A4")
        self.set_default_size(600, 470)
        self.result: dict | None = None
        self._busy = False

        provider = Gtk.CssProvider()
        provider.load_from_data(CSS.encode("utf-8"))
        Gtk.StyleContext.add_provider_for_display(
            Gdk.Display.get_default(), provider, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)

        header = Adw.HeaderBar()
        header.set_title_widget(Adw.WindowTitle(
            title="Конверт C5", subtitle="бланк C6 → лист A4, вырезать и наклеить"))

        # — зона приёма файла —
        self.drop = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6,
                            valign=Gtk.Align.CENTER, halign=Gtk.Align.FILL)
        self.drop.add_css_class("dropzone")
        self.drop.set_vexpand(True)
        icon = Gtk.Image.new_from_icon_name("application-pdf-symbolic")
        icon.set_pixel_size(48)
        self.drop.append(icon)
        t1 = Gtk.Label(label="Перетащи сюда PDF бланка")
        t1.add_css_class("big")
        self.drop.append(t1)
        t2 = Gtk.Label(label="тот файл, что отдаёт сервис — обычно 162 × 114 мм (C6)")
        t2.add_css_class("dim")
        self.drop.append(t2)
        self.pick_btn = Gtk.Button(label="Выбрать файл…", halign=Gtk.Align.CENTER)
        self.pick_btn.add_css_class("pill")
        self.pick_btn.add_css_class("suggested-action")
        self.pick_btn.set_margin_top(8)
        self.pick_btn.connect("clicked", lambda *_: self.choose())
        self.drop.append(self.pick_btn)

        target = Gtk.DropTarget.new(Gdk.FileList, Gdk.DragAction.COPY)
        target.connect("enter", lambda *_: (self.drop.add_css_class("drag-hover"), Gdk.DragAction.COPY)[1])
        target.connect("leave", lambda *_: self.drop.remove_css_class("drag-hover"))
        target.connect("drop", self.on_drop)
        self._drop_target = target  # вешается на всё тело окна ниже

        # — результат —
        self.res_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        self.res_box.set_visible(False)
        row = Adw.ActionRow()
        self.res_icon = Gtk.Image.new_from_icon_name("emblem-ok-symbolic")
        row.add_prefix(self.res_icon)
        self.res_row = row
        self.btn_open = Gtk.Button(label="Открыть PDF")
        self.btn_open.add_css_class("pill")
        self.btn_open.connect("clicked", lambda *_: self.result and open_path(self.result["out"]))
        self.btn_dir = Gtk.Button(label="Папка")
        self.btn_dir.add_css_class("pill")
        self.btn_dir.connect("clicked", lambda *_: self.result and open_path(str(Path(self.result["out"]).parent)))
        row.add_suffix(self.btn_open)
        row.add_suffix(self.btn_dir)
        self.res_box.append(row)
        self.res_box.append(Gtk.Separator())

        self.status = Gtk.Label(xalign=0, wrap=True)
        self.status.add_css_class("dim")
        self.status.set_label(
            "Печатать A4, масштаб 100 %. На листе серая линия реза и линейка 100 мм: "
            "если она вышла длиннее — печать масштабирована."
        )

        body = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=16, margin_top=18,
                       margin_bottom=18, margin_start=18, margin_end=18)
        body.add_controller(self._drop_target)
        body.append(self.drop)
        body.append(self.res_box)
        body.append(self.status)

        tv = Adw.ToolbarView()
        tv.add_top_bar(header)
        tv.set_content(body)
        self.set_content(tv)

        for action, key in (("process", "o"), ("quit", "q")):
            a = Gio.SimpleAction.new(action, None)
            a.connect("activate", lambda *a, act=action: self.do(act))
            self.add_action(a)
        app.set_accels_for_action("win.process", ["<Control>o"])
        app.set_accels_for_action("win.quit", ["<Control>q"])

    # — действия —
    def do(self, act: str) -> None:
        if act == "quit":
            self.close()
        elif act == "process":
            self.choose()

    def choose(self) -> None:
        dlg = Gtk.FileDialog(title="PDF бланка конверта")
        dlg.set_initial_folder(Gio.File.new_for_path(last_dir()))
        f = Gtk.FileFilter()
        f.set_name("PDF")
        f.add_mime_type("application/pdf")
        f.add_pattern("*.pdf")
        dlg.set_default_filter(f)

        def done(d, res):
            try:
                gfile = d.open_finish(res)
            except GLib.Error:
                return
            self.process(gfile.get_path())

        dlg.open(self, None, done)

    def on_drop(self, _t, value, _x, _y):
        self.drop.remove_css_class("drag-hover")
        files = value.get_files()
        if files:
            self.process(files[0].get_path())
        return True

    def process(self, path: str | None) -> None:
        if not path or self._busy:
            return
        self._busy = True
        self.pick_btn.set_sensitive(False)
        self.status.set_label(f"Считаю {Path(path).name}…")

        def work():
            try:
                r = core.build(path)
            except Exception as exc:  # noqa: BLE001 - показываем причину в окне
                GLib.idle_add(self.fail, str(exc))
                return
            GLib.idle_add(self.done, r)

        threading.Thread(target=work, daemon=True).start()

    def done(self, r: dict) -> bool:
        self._busy = False
        self.pick_btn.set_sensitive(True)
        self.result = r
        remember_dir(r["out"])
        fw, fh = r["face_mm"]
        sw, sh = r["src_mm"]
        self.res_row.set_title(Path(r["out"]).name)
        self.res_row.set_subtitle(f"{Path(r['out']).parent}  ·  {human(r['size_bytes'])}")
        self.res_icon.set_from_icon_name("emblem-ok-symbolic")
        self.res_box.set_visible(True)
        notes = [f"Готово: лицо C5 {fw:g} × {fh:g} мм из бланка {sw:g} × {sh:g} мм."]
        if r["distortion_pct"] > 1:
            notes.append(f"Исходник не из A-серии — геометрия растянута на {r['distortion_pct']:.1f} %.")
        if r["extra_pages_ignored"]:
            notes.append(f"В файле ещё {r['extra_pages_ignored']} стр. — взята первая.")
        notes.append("Печать A4, 100 % — не «по размеру страницы»; на листе есть линейка 100 мм для проверки.")
        self.status.set_label(" ".join(notes))
        self.pick_btn.set_label("Ещё файл…")
        return False

    def fail(self, msg: str) -> bool:
        self._busy = False
        self.pick_btn.set_sensitive(True)
        self.res_box.set_visible(False)
        self.status.set_label(f"Не получилось: {msg}")
        return False


class App(Adw.Application):
    def __init__(self):
        super().__init__(application_id=APP_ID, flags=Gio.ApplicationFlags.HANDLES_COMMAND_LINE)
        self.win = None

    def do_activate(self):
        if not self.win:
            self.win = Window(self)
        self.win.present()

    def do_command_line(self, cl):
        # Файл открыт «Открыть с помощью» — сразу обрабатываем.
        args = cl.get_arguments()[1:]
        if self.win is None:
            self.win = Window(self)
        self.win.present()
        for a in args:
            if os.path.isfile(a):
                self.win.process(a)
                break
        return 0


# ─────────────────────────────── CLI ───────────────────────────────

def cli(argv: list[str]) -> int:
    ap = argparse.ArgumentParser(
        prog="konvert", description="Бланк конверта (C6) → лист A4 с лицом C5.")
    ap.add_argument("files", nargs="*", help="PDF бланка")
    ap.add_argument("--out", metavar="DIR", help="куда сохранить (по умолчанию рядом с исходником)")
    ap.add_argument("--json", action="store_true", help="вывести отчёт в JSON")
    ap.add_argument("--gui", action="store_true", help="открыть окно (в том числе для файлов)")
    ns = ap.parse_args(argv)

    if ns.gui or not ns.files:
        app = App()
        return app.run([sys.argv[0]] + (ns.files if ns.gui else []))

    rc = 0
    reports = []
    for f in ns.files:
        try:
            reports.append(core.build(f, dest_dir=ns.out))
        except Exception as exc:  # noqa: BLE001
            rc = 1
            if ns.json:
                reports.append({"src": f, "error": str(exc)})
            else:
                print(f"{f}: ошибка — {exc}", file=sys.stderr)
    if ns.json:
        print(json.dumps(reports, ensure_ascii=False, indent=2))
    else:
        for r in reports:
            if "error" in r:
                continue
            sw, sh = r["src_mm"]
            fw, fh = r["face_mm"]
            print(f"{r['out']}  ({fw:g}×{fh:g} мм из {sw:g}×{sh:g} мм, {human(r['size_bytes'])})")
    return rc


if __name__ == "__main__":
    sys.exit(cli(sys.argv[1:]))
