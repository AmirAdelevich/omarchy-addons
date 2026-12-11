#!/usr/bin/env python3
"""Ядро: бланк конверта (C6 и любой формат A-серии) -> лист A4 с лицом C5.

Исходный PDF — то, что отдаёт сервис печати бланков (страница ровно по размеру
конверта, обычно 162x114 мм = C6). Мы пропорционально увеличиваем её до лица
конверта C5 (229x162 мм) и ставим по центру листа A4 с метками реза, чтобы
распечатать, вырезать и наклеить на конверт C5.
"""

from __future__ import annotations

import os
import shutil
import subprocess
from pathlib import Path

import pymupdf as fitz

MM = 72.0 / 25.4  # пунктов в миллиметре

C5 = (229.0, 162.0)   # лицо конверта C5, мм (альбомная ориентация)
A4 = (297.0, 210.0)   # лист A4, мм (альбомная ориентация)
ROUND_RATIO = 1.4142  # sqrt(2): соотношение сторон форматов A/B/C

# Подписи на листе кириллицей, а встроенный в PDF шрифт helv её не знает —
# без TrueType вместо букв печатаются точки. Берём первый найденный.
FONT_CANDIDATES = (
    "/usr/share/fonts/liberation/LiberationSans-Regular.ttf",
    "/usr/share/fonts/TTF/LiberationSans-Regular.ttf",
    "/usr/share/fonts/TTF/DejaVuSans.ttf",
    "/usr/share/fonts/dejavu/DejaVuSans.ttf",
    "/usr/share/fonts/Adwaita/AdwaitaSans-Regular.ttf",
    "/usr/share/fonts/noto/NotoSans-Regular.ttf",
    "/usr/share/fonts/gnu-free/FreeSans.ttf",
)


def note_font(page: fitz.Page) -> str:
    """Шрифт для служебных подписей: TrueType с кириллицей, иначе helv."""
    for path in FONT_CANDIDATES:
        if os.path.isfile(path):
            try:
                page.insert_font(fontname="note", fontfile=path)
                return "note"
            except Exception:
                continue
    fc = shutil.which("fc-match")
    if fc:
        try:
            out = subprocess.run([fc, "-f", "%{file}", "sans-serif:lang=ru"],
                                 capture_output=True, text=True, timeout=5)
            path = out.stdout.strip()
            if path and os.path.isfile(path):
                page.insert_font(fontname="note", fontfile=path)
                return "note"
        except Exception:
            pass
    return "helv"


def _fmt(v: float) -> str:
    return f"{v:.0f}" if abs(v - round(v)) < 0.05 else f"{v:.1f}"


def source_size_mm(path: str | os.PathLike) -> tuple[float, float]:
    with fitz.open(str(path)) as doc:
        r = doc[0].rect
        return r.width / MM, r.height / MM


def target_for(src_w: float, src_h: float) -> tuple[tuple[float, float], tuple[float, float]]:
    """Какое лицо C5 и какой лист A4 нужны для исходника данной ориентации."""
    if src_w >= src_h:              # исходник альбомный -> лицо C5 альбомное
        face, sheet = C5, A4
    else:                           # портретный -> портретное лицо и лист
        face, sheet = (C5[1], C5[0]), (A4[1], A4[0])
    return face, sheet


def default_output(src: str | os.PathLike, dest_dir: str | os.PathLike | None = None) -> Path:
    src = Path(src)
    folder = Path(dest_dir) if dest_dir else src.parent
    stem = src.stem
    out = folder / f"{stem}_C5-A4.pdf"
    n = 2
    while out.exists():
        out = folder / f"{stem}_C5-A4 ({n}).pdf"
        n += 1
    return out


def _crop_marks(page: fitz.Page, rect: fitz.Rect, gap_mm: float = 2.0, arm_mm: float = 6.0) -> None:
    """Линия реза по контуру лица C5 + уголки снаружи.

    Сплошная волосяная линия идёт ровно по краю лица: без неё на белом листе
    не видно, где кончается наклейка, и лист кажется «растянутым на весь A4».
    """
    g, arm = gap_mm * MM, arm_mm * MM
    L, T, R, B = rect.x0, rect.y0, rect.x1, rect.y1

    # линия реза: сплошная, тонкая, серая — по ней и режем
    for a, b in ((fitz.Point(L, T), fitz.Point(R, T)), (fitz.Point(R, T), fitz.Point(R, B)),
                 (fitz.Point(R, B), fitz.Point(L, B)), (fitz.Point(L, B), fitz.Point(L, T))):
        page.draw_line(a, b, color=(0.35, 0.35, 0.35), width=0.35)

    # уголки-метки снаружи прямоугольника
    lw = 0.4
    for cx, cy, dx, dy in ((L, T, -1, -1), (R, T, 1, -1), (L, B, -1, 1), (R, B, 1, 1)):
        page.draw_line(fitz.Point(cx + dx * g, cy), fitz.Point(cx + dx * (g + arm), cy),
                       color=(0, 0, 0), width=lw)
        page.draw_line(fitz.Point(cx, cy + dy * g), fitz.Point(cx, cy + dy * (g + arm)),
                       color=(0, 0, 0), width=lw)
    # продолжение линии реза за уголком — пунктиром
    for cx, cy, dx, dy in ((L, T, 1, 1), (R, T, -1, 1), (L, B, 1, -1), (R, B, -1, -1)):
        page.draw_line(fitz.Point(cx, cy), fitz.Point(cx + dx * 3 * MM, cy),
                       color=(0.6, 0.6, 0.6), width=0.2, dashes="[1 2] 0")
        page.draw_line(fitz.Point(cx, cy), fitz.Point(cx, cy + dy * 3 * MM),
                       color=(0.6, 0.6, 0.6), width=0.2, dashes="[1 2] 0")


def _ruler(page: fitz.Page, x_mm: float, y_mm: float, length_mm: float = 100.0,
           font: str = "helv") -> None:
    """Контрольная линейка: после печати 100 мм должны быть 100 мм.

    Принтер или просмотрщик с галочкой «по размеру страницы» растянет лист —
    линейка это сразу покажет, а размер лица C5 придётся пересчитать.
    """
    x0, y = x_mm * MM, y_mm * MM
    grey = (0.45, 0.45, 0.45)
    page.draw_line(fitz.Point(x0, y), fitz.Point(x0 + length_mm * MM, y), color=grey, width=0.5)
    step = 0
    while step <= length_mm + 0.01:
        tall = step % 20 == 0
        h = (3.0 if tall else 1.6) * MM
        px = x0 + step * MM
        page.draw_line(fitz.Point(px, y), fitz.Point(px, y - h), color=grey, width=0.4)
        if tall:
            page.insert_text(fitz.Point(px - (1.6 if step else 0) * MM, y + h + 3.2 * MM),
                             str(step), fontname=font, fontsize=4.5, color=grey)
        step += 10
    page.insert_text(fitz.Point(x0 - 0.5 * MM, y - 1.4 * MM),
                     "мм при печати 100 %", fontname=font, fontsize=4.5, color=grey)



def build(src: str | os.PathLike, out: str | os.PathLike | None = None,
          dest_dir: str | os.PathLike | None = None) -> dict:
    """Собрать лист A4 с лицом C5. Возвращает отчёт о результате."""
    src = str(src)
    if not os.path.isfile(src):
        raise FileNotFoundError(src)

    with fitz.open(src) as sdoc:
        if sdoc.page_count < 1:
            raise ValueError("в PDF нет страниц")
        sp = sdoc[0]
        sw, sh = sp.rect.width / MM, sp.rect.height / MM
        face, sheet = target_for(sw, sh)

        doc = fitz.open()
        page = doc.new_page(width=sheet[0] * MM, height=sheet[1] * MM)

        fw, fh = face[0] * MM, face[1] * MM
        x0 = (page.rect.width - fw) / 2
        y0 = (page.rect.height - fh) / 2
        rect = fitz.Rect(x0, y0, x0 + fw, y0 + fh)

        # show_pdf_page переносит страницу как форму: текст остаётся текстом,
        # штрихкод не растрируется — важно для сканера на почте.
        page.show_pdf_page(rect, sdoc, 0)
        _crop_marks(page, rect)
        font = note_font(page)
        _ruler(page, rect.x0 / MM, (sheet[1] - 16.0), length_mm=100.0, font=font)

        distortion = 0.0
        if sw and sh:
            ratio = max(sw, sh) / min(sw, sh)
            distortion = abs(ratio / ROUND_RATIO - 1) * 100

        if font != "helv":
            cap1 = (f"Лицо C5 {_fmt(face[0])} × {_fmt(face[1])} мм"
                    f"   ·   бланк {_fmt(sw)} × {_fmt(sh)} мм"
                    f"   ·   лист A4 {_fmt(sheet[0])} × {_fmt(sheet[1])} мм")
            cap2 = ("Печать: A4, масштаб 100 % (не «по размеру страницы»)"
                    "   ·   резать по серой линии   ·   клеить на конверт C5")
        else:  # запасной вариант без кириллицы
            cap1 = (f"C5 face {_fmt(face[0])} x {_fmt(face[1])} mm"
                    f"  ·  blank {_fmt(sw)} x {_fmt(sh)} mm"
                    f"  ·  sheet A4 {_fmt(sheet[0])} x {_fmt(sheet[1])} mm")
            cap2 = ("Print: A4, scale 100% (not 'fit to page')"
                    "  ·  cut along the grey line  ·  glue onto a C5 envelope")
        page.insert_text(fitz.Point(x0, page.rect.height - 8.5 * MM), cap1,
                         fontname=font, fontsize=6.4, color=(0.45, 0.45, 0.45))
        page.insert_text(fitz.Point(x0, page.rect.height - 5.0 * MM), cap2,
                         fontname=font, fontsize=5.4, color=(0.55, 0.55, 0.55))

        doc.set_metadata({"title": f"Конверт C5 {_fmt(face[0])}x{_fmt(face[1])} на A4",
                          "creator": "konvert"})
        out_path = Path(out) if out else default_output(src, dest_dir)
        out_path.parent.mkdir(parents=True, exist_ok=True)
        try:  # встраиваем только реально использованные глифы
            doc.subset_fonts()
        except Exception:
            pass
        doc.save(str(out_path), garbage=4, deflate=True)
        pages_ignored = sdoc.page_count - 1
        doc.close()

    return {
        "src": src,
        "out": str(out_path),
        "src_mm": (round(sw, 1), round(sh, 1)),
        "face_mm": (round(face[0], 1), round(face[1], 1)),
        "sheet_mm": (round(sheet[0], 1), round(sheet[1], 1)),
        "distortion_pct": round(distortion, 2),
        "extra_pages_ignored": pages_ignored,
        "size_bytes": out_path.stat().st_size,
    }


if __name__ == "__main__":
    import json
    import sys

    print(json.dumps(build(sys.argv[1]), ensure_ascii=False, indent=2))
