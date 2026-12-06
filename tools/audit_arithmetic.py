"""Check reconstructed rational arithmetic against original printed answer heads.

Only the reviewed arithmetic layout is supported. Unsupported expressions and
source discrepancies are reported for review, never silently corrected.
"""
import argparse
import ast
from collections import Counter
from fractions import Fraction
import json
from pathlib import Path
import re
import unicodedata

import pymupdf
from import_pdf_questions import index_document, region_list
from arithmetic_layout import plain_arithmetic_page


def parts(text):
    text=unicodedata.normalize('NFKC',text).translate(str.maketrans({'−':'-','﹣':'-','—':'-','×':'*'}))
    text=text.replace('^', '**')
    text=re.sub(r'\s+','',text)
    number=r'[+-]?(?:\d+(?:\.\d*)?|\.\d+)'
    text=re.sub(r'(\d+)又\(('+number+r')\)/\(('+number+r')\)',r'(\1+(\2)/(\3))',text)
    # Fraction bars are copied as slash; printed division is still ÷ here.
    # Normalizing division first can swallow a power or a parenthesized sum.
    text=re.sub(r'\(('+number+r')\)/\(('+number+r')\)',r'(\1/\2)',text)
    text=text.replace('÷', '/')
    text=re.sub(r'^\d+\.', '',text)
    matches=list(re.finditer(r'(?<!\*\*)\(([1-9])\)',text))
    if matches:
        if [int(m[1]) for m in matches]!=list(range(1,len(matches)+1)):
            raise ValueError('Ambiguous subquestion labels')
        return [re.sub(r'^计算[:：]', '', text[m.end():matches[i+1].start() if i+1<len(matches) else len(text)]) for i,m in enumerate(matches)]
    return [re.split(r'[:：]',text)[-1]]


def calculate(text):
    text=re.sub(r'\s+|[;；。．,，:：]', '',text).rstrip('.')
    text=re.sub(r'\|([^|]+)\|',r'abs(\1)',text).translate(str.maketrans({'[':'(',']':')','{':'(','}':')'}))
    tree=ast.parse(text,mode='eval')
    def run(node):
        if isinstance(node,ast.Expression): return run(node.body)
        if isinstance(node,ast.Constant) and type(node.value) in [float,int]: return Fraction(str(node.value))
        if isinstance(node,ast.UnaryOp) and isinstance(node.op,(ast.USub,ast.UAdd)):
            return (-1 if isinstance(node.op,ast.USub) else 1)*run(node.operand)
        if isinstance(node,ast.BinOp):
            a,b=run(node.left),run(node.right)
            if isinstance(node.op,ast.Add): return a+b
            if isinstance(node.op,ast.Sub): return a-b
            if isinstance(node.op,ast.Mult): return a*b
            if isinstance(node.op,ast.Div): return a/b
            if isinstance(node.op,ast.Pow) and b.denominator==1 and abs(b.numerator)<=10000:
                return a**b.numerator
        if isinstance(node,ast.Call) and isinstance(node.func,ast.Name) and node.func.id=='abs' and len(node.args)==1:
            return abs(run(node.args[0]))
        raise ValueError('Unsupported expression')
    return run(tree)


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--pdf',type=Path,required=True)
    parser.add_argument('--output',type=Path,required=True)
    parser.add_argument('--count',type=int,default=100)
    parser.add_argument('--layout-profile',choices=['arithmetic','mixed'],default='arithmetic')
    args=parser.parse_args()
    doc=pymupdf.open(args.pdf)
    sections,boundary,_=index_document(doc,args.count,math_layout=True)
    report=[]
    for i in range(args.count):
        question='\n'.join(plain_arithmetic_page(doc[pi],r,mixed=args.layout_profile=='mixed')[0] for pi,r in region_list(sections[0][i],sections[0][i+1] if i+1<args.count else boundary,doc,wide=True))
        end=sections[1][i+1] if i+1<args.count else {'page':len(doc)-1,'bbox':[0,780,0,780]}
        answer='\n'.join(plain_arithmetic_page(doc[pi],r,mixed=args.layout_profile=='mixed')[0] for pi,r in region_list(sections[1][i],end,doc,wide=True))
        answer=re.split(r'【|\n(?:(?:解|原式)\s*[：:])?[\(（]1[\)）]|\n解[：:]',answer)[0]
        item=dict(number=i+1,question=question,answer_head=answer)
        try:
            qp,ap=parts(question),parts(answer)
            if len(qp)!=len(ap): raise ValueError('Subquestion counts differ')
            actual,expected=[calculate(p) for p in qp],[calculate(p) for p in ap]
            item.update(status='verified' if actual==expected else 'mismatch',
                        calculated=list(map(str,actual)),expected=list(map(str,expected)))
        except (ValueError,SyntaxError,ZeroDivisionError) as exc:
            item.update(status='review',reason=type(exc).__name__+': '+str(exc)[:100])
        report.append(item)
    args.output.parent.mkdir(parents=True,exist_ok=True)
    args.output.write_text(json.dumps(report,ensure_ascii=False,indent=2),encoding='utf-8')
    print(json.dumps(dict(Counter(r['status'] for r in report)),ensure_ascii=False))
    for item in report:
        if item['status']!='verified': print(json.dumps(item,ensure_ascii=False))


if __name__=='__main__': main()
