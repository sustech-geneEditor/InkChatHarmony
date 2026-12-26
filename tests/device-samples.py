"""Reproducible, non-personal picker fixtures. No credentials, API access or phone automation.

Usage: python tests/device-samples.py <empty-fixture-directory>
Requires PyMuPDF, Pillow, pillow-heif, python-docx, python-pptx, openpyxl and XlsxWriter.
The chart reference JPEGs and their text layers are for the offline gateway, not device evidence.
"""
from pathlib import Path
import io
import json
import subprocess
import sys

from PIL import Image, ImageDraw, ImageFont
import pymupdf as pdf
import pillow_heif
from pptx import Presentation
from pptx.util import Inches
import xlsxwriter

out = Path(sys.argv[1])
out.mkdir(parents=True, exist_ok=True)
if any(out.iterdir()) and not (out / "inkchat-fixtures.json").exists():
    raise SystemExit("Use an empty fixture directory")
ref = out / "reference"
ref.mkdir(exist_ok=True)
subprocess.run([sys.executable, str(Path(__file__).with_name("office-samples.py")), str(out)], check=True)
pillow_heif.register_heif_opener()
paper = "#f4f6f2"
ink = "#183d37"
teal = "#157a69"


def rgb(hexcode):
    return tuple(int(hexcode[i:i + 2], 16)/255 for i in (1, 3, 5))


def chart(doc, bars):
    p = doc.new_page(width=316, height=220)
    p.draw_rect(p.rect, fill=rgb(paper), color=None)
    p.insert_text((22, 33), "Throughput", fontname="hebo", fontsize=17, color=rgb(ink))
    p.insert_text((250, 33), "items/s", fontname="cour", fontsize=10, color=rgb(ink))
    for y in (66, 94, 122, 150, 178):
        p.draw_line((22, y), (294, y), color=rgb("#d5ded9"))
    for x, h, label in zip([68, 158, 248], bars, "ABC"):
        p.draw_rect(pdf.Rect(x-23, 178-h, x+23, 178), color=None,
                    fill=rgb(teal if h == max(bars) else "#97b9b0"))
        p.insert_text((x-4, 200), label, fontname="hebo", fontsize=13, color=rgb(ink))


def jpeg(page, edge=1600):
    z = edge / max(page.rect.width, page.rect.height)
    return page.get_pixmap(matrix=pdf.Matrix(z, z)).tobytes("jpeg", jpg_quality=91)


def winner(data):
    im = Image.open(io.BytesIO(data)).convert("RGB")
    points = [(round(x*im.width/316), round(80*im.height/220)) for x in (68, 158, 248)]
    return "ABC"[min(range(3), key=lambda j: im.getpixel(points[j])[0])]


def charts():
    with pdf.open() as d:
        chart(d, (44, 108, 72))
        pic = jpeg(d[0])
        p = d.new_page(width=316, height=220)
        p.insert_image(p.rect, stream=pic)
        chart(d, (44, 72, 108))
        d.set_toc([[1, "Vector", 1], [1, "Scan", 2], [1, "Changed bars", 3]])
        d.save(out / "Charts-BBC.pdf", deflate=True)
    pages = []
    with pdf.open(out / "Charts-BBC.pdf") as d:
        for n, p in enumerate(d):
            data = jpeg(p)
            (ref / f"page-{n+1}.jpg").write_bytes(data)
            pages.append({"text": p.get_text().strip(), "winner": winner(data),
                          "objects": [3] * len(p.get_images()) + [2] * len(p.get_drawings())})
    assert pages[0]["text"] == pages[2]["text"] and pages[0]["text"] and not pages[1]["text"]
    assert "".join(x["winner"] for x in pages) == "BBC"
    return pages


def documents():
    with pdf.open() as d:
        for i in range(1, 504):
            p = d.new_page(width=420, height=590)
            p.insert_text((44, 74), f"Page {i} - InkChat test sheet", fontsize=16)
            p.insert_text((44, 110), f"Reference {1000+i}. This is synthetic test data.", fontsize=11)
        d.set_toc([[1, f"Chapter {i}", i] for i in range(1,504,50)])
        d.save(out / "Pages-503.pdf", deflate=True, garbage=3)
    with pdf.open(out / "Pages-503.pdf") as d:
        assert len(d) == 503 and "Reference 1501" in d[500].get_text()
    with pdf.open() as d:
        p = d.new_page(width=500, height=360)
        p.insert_text((30, 42), "实验要求与数据验证", fontname="china-s", fontsize=20, color=rgb(ink))
        p.insert_text((30, 82), "Clock frequency must be at least 100 MHz.", fontsize=14)
        p.insert_text((30, 111), "Power = V x I. Verify the circuit and compare trials A, B and C.", fontsize=12)
        for x, label in [(30, "CLK"), (185, "DFF"), (340, "OUT")]:
            p.draw_rect((x, 171, x + 92, 245), fill=rgb(paper), color=rgb(teal), width=2)
            p.insert_text((x+25, 215), label, fontsize=17, color=rgb(ink))
            if x < 340:
                p.draw_line((x+92, 208), (x+155, 208), color=rgb(teal), width=2)
                p.draw_line((x+146, 202), (x+155, 208), color=rgb(teal), width=2)
                p.draw_line((x+146, 214), (x+155, 208), color=rgb(teal), width=2)
        snap = jpeg(p)
        (out / "Circuit.jpg").write_bytes(snap)
        d.save(out / "Lab-guide.pdf", deflate=True)
        d.save(out / "Locked.pdf", encryption=pdf.PDF_ENCRYPT_AES_256,
               owner_pw="fixture-owner-33", user_pw="inkchat-demo")
    with pdf.open(out / "Locked.pdf") as d:
        assert d.needs_pass and not d.authenticate("wrong") and d.authenticate("inkchat-demo")
    with pdf.open() as doc:
        p = doc.new_page(width=500, height=360)
        p.insert_image(p.rect, stream=snap)
        doc.new_page(width=500, height=360)
        p = doc.new_page(width=500, height=360)
        p.insert_text((20, 50), "End of scan. Marker INK-33.", fontsize=14)
        doc.save(out / "Scan-blank-text.pdf", deflate=True)
    (out / "Damaged.pdf").write_bytes(b"%PDF-1.6\nincomplete-document\n")
    (out / "Damaged.png").write_bytes(b"\x89PNG\r\n\x1a\ninvalid-image")
    (out / "Counter.sv").write_text("module counter(input logic clk, output logic [3:0] value);\n"
                                   "  always_ff @(posedge clk) value <= value + 1;\nendmodule\n", encoding="utf-8")
    (out / "Measurements.csv").write_text("trial,MHz\nA,96\nB,103\nC,112\n", encoding="utf-8-sig")
    (out / "Notes-GB18030.txt").write_bytes("实验时钟\n验收阈值 100 MHz\n".encode("gb18030"))


def images():
    photo = Image.open(out / "Circuit.jpg").convert("RGB")
    for suffix, fmt in [("png","PNG"), ("webp","WEBP"), ("bmp","BMP"), ("heic","HEIF"), ("gif","GIF")]:
        path = out / f"Circuit.{suffix}"
        photo.save(path, format=fmt)
        with Image.open(path) as saved:
            saved.load()
            assert saved.size == photo.size
    exif = Image.Exif()
    exif[274] = 6
    photo.transpose(Image.Transpose.ROTATE_90).save(out / "Rotate-90.jpg", exif=exif)
    strip = Image.new("RGB", (800, 7600), paper)
    draw = ImageDraw.Draw(strip)
    for n in range(20):
        y = 28 + n * 378
        draw.rounded_rectangle((30, y, 770, y + 336), radius=18, fill="white")
        draw.text((58, y+24), f"Block {n+1:02} / 20", font=ImageFont.load_default(size=38), fill=ink)
        draw.text((58, y+94), f"Clock: {90+n} MHz", font=ImageFont.load_default(size=28), fill=teal)
        draw.rectangle((58,y+200,90+n*31,y+235), fill=teal)
    strip.save(out / "Long-20.png")


def office():
    deck = Presentation(out / "Talk.pptx")
    slide = deck.slides.add_slide(deck.slide_layouts[6])
    slide.shapes.add_picture(str(out / "Circuit.png"), Inches(1), Inches(1), width=Inches(8))
    deck.save(out / "Talk-image.pptx")
    with xlsxwriter.Workbook(out / "Clock.xlsx") as wb:
        data = wb.add_worksheet("时钟")
        data.write_row("A1", ["组别", "MHz", "是否通过"])
        for n, value in enumerate((96, 103, 112)):
            data.write_row(n+1, 0, ["ABC"[n], value])
            data.write_formula(n+1, 2, f"=B{n+2}>=100", None, value >= 100)
        tests = wb.add_worksheet("全量测量")
        tests.write_row("A1", ["序号", "测量值"])
        for i in range(1, 1002):
            tests.write_row(i, 0, [i, 1 if i <= 1000 else 10000])
        tests.write_formula("C2", "=SUM(B2:B1002)", None, 11000)


documents()
images()
office()
reference = {"pages": charts(), "pdf_page_501": "Reference 1501", "complete_sum": 11000,
             "rows": 1001, "cached_sum": 11000, "clock_mhz": [96,103,112]}
(out / "inkchat-fixtures.json").write_text(json.dumps(reference, ensure_ascii=False, indent=2), encoding="utf-8")
print(f"Verified {len(list(out.glob('*.*')))} files, {len(reference['pages'])} chart pages. Highest bars: BBC")
