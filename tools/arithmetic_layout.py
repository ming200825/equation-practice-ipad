"""Copy-text reconstruction for reviewed rational arithmetic PDF layouts.

Printed math remains a rendered PDF image. This reads fraction bars, absolute-value
bars and the Symbol font's multipart delimiters for the separate copyable text.
"""
import re
import pymupdf as fitz
from import_pdf_questions import SYMBOLS

PIECES = {0xf0e6: '(', 0xf0e7: '(', 0xf0e8: '(', 0xf0f6: ')', 0xf0f7: ')', 0xf0f8: ')',
          0xf0e9: '[', 0xf0ea: '[', 0xf0eb: '[', 0xf0f9: ']', 0xf0fa: ']', 0xf0fb: ']',
          0xf0ec: '{', 0xf0ed: '{', 0xf0ee: '{', 0xf0fc: '}', 0xf0fd: '}', 0xf0fe: '}'}
ARITHMETIC_SYMBOLS = {**SYMBOLS, 0xf0d7: '·', 0xf05b: '[', 0xf05d: ']', 0xf07b: '{', 0xf07d: '}',
                      **{0xf030 + i: str(i) for i in range(10)}}


def plain_arithmetic_page(page, region, mixed=False):
    chars, pieces = [], []
    for block in page.get_text('rawdict')['blocks']:
        for line in block.get('lines', []):
            for span in line['spans']:
                # This mixed-operation source uses a smaller type size for
                # exponents. Keep the whole exponent as one explicit token.
                if mixed and span['size'] < 8.5:
                    selected = [c for c in span['chars'] if region.contains(
                        ((c['bbox'][0]+c['bbox'][2])/2, (c['bbox'][1]+c['bbox'][3])/2))]
                    exponent = ''.join(c['c'].translate(ARITHMETIC_SYMBOLS) for c in selected)
                    if exponent and re.fullmatch(r'[+−-]?\d+', exponent):
                        boxes = [fitz.Rect(c['bbox']) for c in selected]
                        left, right = min(b.x0 for b in boxes), max(b.x1 for b in boxes)
                        y = (min(b.y0 for b in boxes)+max(b.y1 for b in boxes))/2 + 5
                        chars.append(dict(text='^('+exponent+')', x=(left+right)/2,
                                          y=y, left=left, right=right))
                        continue
                for c in span['chars']:
                    box = fitz.Rect(c['bbox'])
                    x, y = (box.x0+box.x1)/2, (box.y0+box.y1)/2
                    if not region.contains((x, y)): continue
                    item = dict(text=c['c'].translate(ARITHMETIC_SYMBOLS), x=x, y=y, left=box.x0, right=box.x1)
                    if ord(c['c']) in PIECES:
                        item['text'] = PIECES[ord(c['c'])]; pieces.append(item)
                    else: chars.append(item)
    groups = []
    for c in sorted(pieces, key=lambda c: (c['x'], c['y'])):
        group = next((g for g in groups if g[0]['text']==c['text'] and abs(g[0]['x']-c['x'])<2 and abs(g[-1]['y']-c['y'])<25), None)
        if group is None: group=[]; groups.append(group)
        group.append(c)
    for group in groups:
        chars.append(dict(group[0], y=(min(c['y'] for c in group)+max(c['y'] for c in group))/2))
    fractions=[]
    for drawing in page.get_drawings():
        for item in drawing['items']:
            if item[0]!='l': continue
            p1,p2=item[1:3]
            left,right=sorted([p1.x,p2.x]); top,bottom=sorted([p1.y,p2.y])
            if not region.contains(((left+right)/2,(top+bottom)/2)): continue
            if right-left<0.2 and 7<bottom-top<45:
                chars.append(dict(text='|',x=left,y=(top+bottom)/2,left=left,right=right))
            if abs(p1.y-p2.y)>0.1 or not 3<=right-left<=90: continue
            above=[c for c in chars if left-1<=c['x']<=right+1 and 2<c['y']-p1.y<22]
            below=[c for c in chars if left-1<=c['x']<=right+1 and -22<c['y']-p1.y<-2]
            # PDF y increases downward.
            numerator=sorted(below,key=lambda c:c['x']); denominator=sorted(above,key=lambda c:c['x'])
            n=''.join(c['text'] for c in numerator).strip(); d=''.join(c['text'] for c in denominator).strip()
            if not n or not d or re.search(r'[\u4e00-\u9fff]',n+d): continue
            for c in numerator+denominator:
                if c in chars: chars.remove(c)
            whole=[c for c in chars if c['text'].isdigit() and 0<=left-c['right']<18 and abs(c['y']-p1.y)<8
                   and not any(c['x']<between['x']<left and abs(between['y']-p1.y)<8 and between['text'].strip()
                               for between in chars)]
            text=('又' if whole else '')+f'({n})/({d})'
            chars.append(dict(text=text,x=(left+right)/2,y=p1.y,left=left,right=right))
            fractions.append(dict(numerator=n,denominator=d,mixed_number=bool(whole)))
    rows=[]
    for c in sorted(chars,key=lambda c:(c['y'],c['x'])):
        row=next((r for r in rows if abs(r['y']-c['y'])<(12 if mixed else 5)),None)
        if row is None: row=dict(y=c['y'],chars=[]);rows.append(row)
        row['chars'].append(c)
    lines=[]
    for row in sorted(rows,key=lambda r:r['y']):
        line,previous='',None
        for c in sorted(row['chars'],key=lambda c:c['x']):
            if previous and c['left']-previous['right']>20: line+='    '
            line+=c['text'];previous=c
        lines.append(line.strip())
    text='\n'.join(lines)
    if re.search(r'[\ue000-\uf8ff\ufffd]',text): raise ValueError('Unmapped arithmetic glyph')
    return text,fractions
