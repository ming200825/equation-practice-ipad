"""Build reviewed navigation tags; question bodies and encrypted answers stay untouched."""
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
plan = json.loads((ROOT / 'tools/fraction-applications-categories.json').read_text(encoding='utf-8'))
original = json.loads((ROOT / 'EquationPractice/Resources/questions.json').read_text(encoding='utf-8'))
categories = {q['id']: q['category'].split('：', 1)[-1] for q in original}
for group in plan['groups']:
    for n in group['source_numbers']:
        categories[81+n] = group['category'].split('：', 1)[-1]
entries = []
for id, model in sorted(categories.items()):
    topics = ['一元一次方程'] if id <= 81 else ['分式方程']
    if id == 36:
        topics = ['一元二次方程']
    if id == 110:  # source 29: staffing allocation, no fractional equation required
        topics = ['一元一次方程']
    if id in [4+81, 13+81, 37+81, 60+81, 71+81, 78+81, 86+81, 96+81]:
        models = [model]
        if id in [4+81, 78+81, 96+81]: models.append('工程问题')
        if id in [13+81, 37+81, 60+81]: models.append('利润问题')
    else:
        models = [model]
    if id in [17, 18, 19, 20, 21, 22, 23, 34]:
        models = list(dict.fromkeys(models + ['行程问题']))
    if id in [26, 28, 39]: models = list(dict.fromkeys(models + ['方案选择问题']))
    if id in range(76, 82): topics.append('数轴与动点')
    if id in range(1, 5): topics.append('几何中的数量关系')
    if id == 175: topics.append('一元二次方程')
    if id > 81:
        n = id-81
        if n in [2,7,8,10,11,12,13,15,16,19,21,24,27,28,31,32,33,36,37,38,39,44,45,47,49,51,52,53,54,55,56,58,60,61,64,67,69,70,71,73,74,75,76,80,86,88,90,98,99,100]:
            topics.append('不等式与方案约束')
    entries.append(dict(id=id, topics=topics, models=models,
        source='一元一次方程·常考应用题' if id <= 81 else '分式方程应用题100题',
        sourceNumber=id if id<=81 else id-81))
assert [q['id'] for q in entries] == list(range(1,182))
target=ROOT/'EquationPractice/Resources/library-metadata.json'
target.write_text(json.dumps(entries, ensure_ascii=False, indent=2)+'\n',encoding='utf-8')
print(f'Wrote {len(entries)} navigation records')
