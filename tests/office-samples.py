"""Generate local synthetic files for device and cross-library tests. No user data or network."""
from pathlib import Path
import sys
from docx import Document
from pptx import Presentation
from openpyxl import Workbook

folder = Path(sys.argv[1])
folder.mkdir(parents=True, exist_ok=True)
doc = Document()
doc.add_heading('实验报告', 1)
doc.add_paragraph('测试项目 A & B < 测试值')
table = doc.add_table(rows=2, cols=2)
table.cell(0, 0).text = '时钟'
table.cell(0, 1).text = '单位'
table.cell(1, 0).text = '112'
table.cell(1, 1).text = 'MHz'
doc.save(folder / 'Report.docx')

deck = Presentation()
for n in [1, 2, 3]:
    slide = deck.slides.add_slide(deck.slide_layouts[1])
    slide.shapes.title.text = '演示第' + str(n) + '项'
    slide.placeholders[1].text = '这是样本的正文'
    slide.notes_slide.notes_text_frame.text = '注释' + str(n)
seq = deck.slides._sldIdLst
seq.insert(0, seq[-1])
deck.save(folder / 'Talk.pptx')

wb = Workbook()
sheet = wb.active
sheet.title = '实验结果'
sheet.append(['序号', '测量值'])
for i in range(1, 1002):
    sheet.append([i, 1 if i <= 1000 else 10000])
sheet['C2'] = '=SUM(B2:B1002)'
wb.create_sheet('样本二').append(['中文', 12.5])
wb.save(folder / 'Lab.xlsx')
print('Generated 3 local samples')
