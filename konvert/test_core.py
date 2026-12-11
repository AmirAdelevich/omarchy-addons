#!/usr/bin/env python3
"""Тесты ядра: размеры, ориентации, имена файлов, отказы. Дисплей не нужен.

Бланк для тестов рисуется тут же: настоящий PDF сервиса печати содержит
персональные данные, а в этом репозитории их быть не должно.
"""

from __future__ import annotations

import sys
import tempfile
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

import pymupdf as fitz  # noqa: E402

import core  # noqa: E402

MM = core.MM


def make_pdf(path: Path, w_mm: float, h_mm: float, text: str = "SENDER RECIPIENT 123022",
             pages: int = 1) -> Path:
    """Пустой бланк нужного размера: рамка, полоски вместо ШПИ и строка текста."""
    doc = fitz.open()
    for _ in range(pages):
        p = doc.new_page(width=w_mm * MM, height=h_mm * MM)
        p.draw_rect(fitz.Rect(5 * MM, 5 * MM, (w_mm - 5) * MM, (h_mm - 5) * MM), width=0.5)
        for i in range(20):
            x = 10 * MM + i * 1.6 * MM
            p.draw_rect(fitz.Rect(x, 12 * MM, x + 0.9 * MM, 30 * MM), fill=(0, 0, 0))
        p.insert_text(fitz.Point(10 * MM, 40 * MM), text, fontname="helv", fontsize=9)
    doc.save(str(path))
    doc.close()
    return path


class CoreTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.dir = Path(self.tmp.name)

    def tearDown(self):
        self.tmp.cleanup()

    def test_landscape_blank_becomes_c5_on_a4(self):
        src = make_pdf(self.dir / "blank.pdf", 162, 114)
        out = core.build(src, dest_dir=self.dir)
        self.assertTrue(Path(out["out"]).is_file())
        self.assertEqual(out["face_mm"], (229.0, 162.0))
        self.assertEqual(out["sheet_mm"], (297.0, 210.0))
        self.assertEqual(out["extra_pages_ignored"], 0)
        with fitz.open(out["out"]) as d:
            self.assertEqual(d.page_count, 1)
            self.assertAlmostEqual(d[0].rect.width / MM, 297, delta=0.2)
            self.assertAlmostEqual(d[0].rect.height / MM, 210, delta=0.2)
            self.assertIn("RECIPIENT", " ".join(d[0].get_text().split()))
            self.assertGreater(len(d[0].get_drawings()), 8, "нет меток реза")

    def test_text_stays_vector_and_fonts_travel(self):
        src = make_pdf(self.dir / "blank.pdf", 162, 114)
        out = core.build(src, dest_dir=self.dir)
        with fitz.open(out["out"]) as d:
            self.assertIn("SENDER", d[0].get_text())
            self.assertTrue(d[0].get_fonts(), "шрифты не переехали — страница растрирована")

    def test_portrait_blank_gives_portrait_sheet(self):
        src = make_pdf(self.dir / "c6p.pdf", 114, 162)
        out = core.build(src, dest_dir=self.dir)
        self.assertEqual(out["face_mm"], (162.0, 229.0))
        self.assertEqual(out["sheet_mm"], (210.0, 297.0))
        with fitz.open(out["out"]) as d:
            self.assertAlmostEqual(d[0].rect.height / MM, 297, delta=0.2)

    def test_foreign_ratio_is_flagged(self):
        src = make_pdf(self.dir / "dl.pdf", 110, 220)
        out = core.build(src, dest_dir=self.dir)
        self.assertGreater(out["distortion_pct"], 10)
        self.assertTrue(Path(out["out"]).is_file())

    def test_multipage_takes_first(self):
        src = make_pdf(self.dir / "multi.pdf", 162, 114, pages=3)
        out = core.build(src, dest_dir=self.dir)
        self.assertEqual(out["extra_pages_ignored"], 2)
        with fitz.open(out["out"]) as d:
            self.assertEqual(d.page_count, 1)

    def test_output_lands_next_to_source(self):
        sub = self.dir / "sub"
        sub.mkdir()
        src = make_pdf(sub / "blank.pdf", 162, 114)
        out = core.build(src)
        self.assertEqual(Path(out["out"]).parent, Path(src).parent)
        self.assertTrue(Path(out["out"]).name.endswith("_C5-A4.pdf"))

    def test_second_run_does_not_overwrite(self):
        src = make_pdf(self.dir / "blank.pdf", 162, 114)
        a = core.build(src)["out"]
        b = core.build(src)["out"]
        self.assertNotEqual(a, b)
        self.assertTrue(Path(a).is_file() and Path(b).is_file())

    def test_missing_file_raises(self):
        with self.assertRaises(FileNotFoundError):
            core.build(self.dir / "нет-такого.pdf")

    def test_cut_line_and_control_ruler_present(self):
        """Линию реза видно на белом листе, а линейка 100 мм ловит масштабирование."""
        src = make_pdf(self.dir / "blank.pdf", 162, 114)
        out = core.build(src, dest_dir=self.dir)
        with fitz.open(out["out"]) as d:
            text = d[0].get_text()
            self.assertIn("100", text, "нет контрольной линейки")
            self.assertIn("масштаб 100", text.replace("\n", " "))
            face_pt = 229 * MM
            spans = [dr for dr in d[0].get_drawings()
                     if abs(dr["rect"].width - face_pt) < 0.5 and abs(dr["rect"].height) < 2]
            self.assertTrue(spans, "нет сплошной линии реза по верхнему/нижнему краю")


if __name__ == "__main__":
    unittest.main(verbosity=2)
