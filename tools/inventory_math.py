"""Inventory local teaching materials without modifying or executing source files.

Classification and text matches are review candidates, never approval to publish.
Keep all output (paths, extracted text, SQLite and reports) outside public Git.
"""
import argparse
from collections import Counter, defaultdict
import csv
import hashlib
import json
from pathlib import Path
import re
import sqlite3
import unicodedata
import zipfile
import xml.etree.ElementTree as ET

import pymupdf

pymupdf.TOOLS.mupdf_display_errors(False)
pymupdf.TOOLS.mupdf_display_warnings(False)

TOPICS = {
    '数与式': ['有理数', '实数', '整式', '因式分解', '分式化简', '二次根式', '代数式', '科学记数法'],
    '方程与不等式': ['一元一次方程', '二元一次方程', '分式方程', '一元二次方程', '不等式'],
    '函数': ['一次函数', '反比例函数', '二次函数', '平面直角坐标系', '函数图象'],
    '图形与几何': ['线段', '角平分线', '相交线', '平行线', '三角形', '全等', '勾股', '相似',
                 '四边形', '正方形', '矩形', '菱形', '圆', '旋转', '轴对称', '投影', '视图'],
    '统计与概率': ['统计', '概率', '方差', '中位数', '众数', '数据分析'],
}


def candidate_tags(relative):
    title = relative.stem
    topics = [(domain, topic) for domain, words in TOPICS.items() for topic in words if topic in title]
    grade = next((g for g in ['七年级', '八年级', '九年级', '中考复习'] if g in relative.parts), '')
    kind = ('knowledge' if re.search('知识清单|知识点总结|公式大全|思维导图|教材全解', title)
            else 'answers' if re.search('解析版|答案版|参考答案|含答案', title)
            else 'questions' if re.search('原卷版|无答案|学生版', title) else 'unreviewed')
    version = 'answers' if re.search('解析版|答案版|教师版', title) else 'questions' if re.search('原卷版|学生版', title) else ''
    level = next((x for x in ['基础', '巩固', '提升', '提高', '培优', '拓展', '综合'] if x in title), '')
    return {'grade_candidate': grade, 'kind_candidate': kind, 'version_candidate': version,
            'difficulty_candidate': level, 'topics_candidate': topics}


def family_key(relative):
    text = unicodedata.normalize('NFKC', relative.stem)
    text = re.sub(r'\((?:原卷版|解析版|答案版|教师版|学生版|含答案|无答案)\)', '', text)
    text = re.sub(r'原卷版|解析版|答案版|教师版|学生版', '', text)
    # Download suffixes are candidates only; differently numbered topics remain distinct.
    text = re.sub(r'\s*\(\d+\)\s*$', '', text)
    return re.sub(r'[\s_—\-]+', '', text).lower()


def digest_file(path):
    h = hashlib.sha256()
    with path.open('rb') as f:
        for block in iter(lambda: f.read(1024 * 1024), b''):
            h.update(block)
    return h.hexdigest()


def extract(path):
    if path.suffix.lower() == '.pdf':
        pymupdf.TOOLS.mupdf_warnings(reset=True)
        with pymupdf.open(path) as doc:
            texts = [p.get_text(sort=True) for p in doc]
            state = 'text' if sum(map(len, texts)) > len(doc) * 20 else 'ocr_required'
            if doc.is_repaired or pymupdf.TOOLS.mupdf_warnings(reset=True):
                state = 'pdf_repair_review'
            return '\n\f\n'.join(texts), len(doc), state
    if path.suffix.lower() == '.docx':
        with zipfile.ZipFile(path) as z:
            document = ET.fromstring(z.read('word/document.xml'))
            ns = {'w': 'http://schemas.openxmlformats.org/wordprocessingml/2006/main'}
            text = '\n'.join(''.join(t.text or '' for t in p.findall('.//w:t', ns)) for p in document.findall('.//w:p', ns))
            return text, None, 'text'
    return '', None, 'legacy_doc_pending'


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--root', type=Path, required=True)
    parser.add_argument('--output', type=Path, required=True)
    parser.add_argument('--rehash', action='store_true')
    parser.add_argument('--refresh-text', action='store_true', help='Repeat extraction and PDF repair diagnostics')
    parser.add_argument('--import-manifest', type=Path, action='append', default=[])
    args = parser.parse_args()
    root = args.root.resolve(strict=True)
    out = args.output.resolve()
    if out == root or root in out.parents:
        raise SystemExit('Output must be outside the source tree')
    out.mkdir(parents=True, exist_ok=True)
    text_dir = out / 'text'
    text_dir.mkdir(exist_ok=True)
    db = sqlite3.connect(out / 'inventory.sqlite')
    db.executescript('''
        CREATE TABLE IF NOT EXISTS sources (
            sha256 TEXT PRIMARY KEY, bytes INTEGER NOT NULL, pages INTEGER,
            extraction TEXT NOT NULL, text_sha256 TEXT, review_status TEXT NOT NULL DEFAULT 'pending',
            error TEXT, first_seen TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
        );
        CREATE TABLE IF NOT EXISTS files (
            path TEXT PRIMARY KEY, sha256 TEXT NOT NULL REFERENCES sources(sha256),
            mtime_ns INTEGER NOT NULL, bytes INTEGER NOT NULL, extension TEXT NOT NULL,
            family TEXT NOT NULL, candidates TEXT NOT NULL, seen_run TEXT NOT NULL
        );
        CREATE INDEX IF NOT EXISTS files_sha ON files(sha256);
        CREATE INDEX IF NOT EXISTS files_family ON files(family);
    ''')
    from datetime import datetime, timezone
    run = datetime.now(timezone.utc).isoformat()
    paths = sorted(p for p in root.rglob('*') if p.is_file())
    counts = Counter(p.suffix.lower() for p in paths)
    documents = [p for p in paths if p.suffix.lower() in {'.pdf', '.docx', '.doc'}]
    imported = {}
    for manifest in args.import_manifest:
        item = json.loads(manifest.read_text(encoding='utf-8'))
        imported[item['source_sha256']] = f"imported:{item['first_id']}-{item['last_id']}"
    for number, path in enumerate(documents, 1):
        relative = path.relative_to(root)
        stat = path.stat()
        old = db.execute('SELECT sha256,mtime_ns,bytes FROM files WHERE path=?', (str(relative),)).fetchone()
        sha = old[0] if old and old[1:] == (stat.st_mtime_ns, stat.st_size) and not args.rehash else digest_file(path)
        known = db.execute('SELECT sha256 FROM sources WHERE sha256=?', (sha,)).fetchone()
        if not known or args.refresh_text:
            text, pages, state, error = '', None, 'error', None
            try:
                text, pages, state = extract(path)
            except Exception as exc:
                error = type(exc).__name__
            after = path.stat()
            if (after.st_size, after.st_mtime_ns) != (stat.st_size, stat.st_mtime_ns):
                state, error = 'changed_during_scan', 'Rescan required'
            normalized = re.sub(r'\s+', '', unicodedata.normalize('NFKC', text))
            fingerprint = hashlib.sha256(normalized.encode()).hexdigest() if normalized else None
            if text:
                (text_dir / (sha + '.txt')).write_text(text, encoding='utf-8')
            db.execute('''INSERT INTO sources(sha256,bytes,pages,extraction,text_sha256,error) VALUES(?,?,?,?,?,?)
                ON CONFLICT(sha256) DO UPDATE SET bytes=excluded.bytes,pages=excluded.pages,
                extraction=excluded.extraction,text_sha256=excluded.text_sha256,error=excluded.error''',
                       (sha, stat.st_size, pages, state, fingerprint, error))
        if sha in imported:
            db.execute('UPDATE sources SET review_status=? WHERE sha256=?', (imported[sha], sha))
        db.execute('INSERT OR REPLACE INTO files VALUES(?,?,?,?,?,?,?,?)',
                   (str(relative), sha, stat.st_mtime_ns, stat.st_size, path.suffix.lower(), family_key(relative),
                    json.dumps(candidate_tags(relative), ensure_ascii=False), run))
        if number % 100 == 0:
            db.commit()
            print(f'Indexed {number}/{len(documents)} documents', flush=True)
    db.commit()
    rows = []
    for path, sha, size, ext, family, candidates, pages, extraction, fingerprint, review, error in db.execute('''
        SELECT f.path,f.sha256,f.bytes,f.extension,f.family,f.candidates,s.pages,s.extraction,s.text_sha256,s.review_status,s.error
        FROM files f JOIN sources s USING(sha256) WHERE f.seen_run=? ORDER BY f.path
    ''', (run,)):
        rows.append(dict(path=path, sha256=sha, bytes=size, extension=ext, family=family, pages=pages,
                         extraction=extraction, text_sha256=fingerprint, review_status=review, error=error,
                         **json.loads(candidates)))
    exact, families, texts = defaultdict(list), defaultdict(list), defaultdict(list)
    for row in rows:
        exact[row['sha256']].append(row['path'])
        families[row['family']].append(row['path'])
        if row['text_sha256']:
            texts[row['text_sha256']].append(row['path'])
    duplicates = {k: v for k, v in exact.items() if len(v) > 1}
    pairs = {k: v for k, v in families.items() if len(v) > 1}
    text_matches = {k: v for k, v in texts.items() if len(v) > 1 and len({r['sha256'] for r in rows if r['path'] in v}) > 1}
    summary = {'root': str(root), 'scanned_at': run, 'files': len(paths), 'documents': len(rows),
               'extensions': dict(counts), 'unique_document_files': len(exact),
               'exact_duplicate_groups': len(duplicates), 'redundant_exact_copies': sum(len(v)-1 for v in duplicates.values()),
               'family_candidate_groups': len(pairs), 'same_text_candidate_groups': len(text_matches),
               'extraction': dict(Counter(r['extraction'] for r in rows)),
               'top_directories': dict(Counter(Path(r['path']).parts[0] for r in rows)),
               'source_pages': sum(r['pages'] or 0 for r in rows),
               'note': 'Candidate tags and text matches need review; only byte-identical files are exact duplicates. No source file modified.'}
    for name, data in [('manifest', rows), ('summary', summary), ('exact-duplicates', duplicates),
                       ('family-candidates', pairs), ('same-text-candidates', text_matches)]:
        (out / (name + '.json')).write_text(json.dumps(data, ensure_ascii=False, indent=2), encoding='utf-8')
    with (out / 'materials.csv').open('w', encoding='utf-8-sig', newline='') as f:
        writer = csv.DictWriter(f, fieldnames=list(rows[0]) if rows else [])
        writer.writeheader()
        writer.writerows(rows)
    report = '# 数学资料整理进度\n\n' + '\n'.join(f'- {k}: {v}' for k, v in summary.items())
    report += '\n\n当前状态：文件清单和文本索引已建立；候选分类尚非逐题审校。旧 DOC 待转换，扫描 PDF 待 OCR。\n'
    (out / '整理进度.md').write_text(report, encoding='utf-8')
    print(json.dumps(summary, ensure_ascii=False), flush=True)


if __name__ == '__main__':
    main()
