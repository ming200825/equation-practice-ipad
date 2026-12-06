"""Build password-locked practice cards from a numbered PDF with an answer section.

PDF glyphs, fractions, diagrams and tables are rendered together, avoiding OCR
substitution. Answer images use a transparent SVG wrapper so the existing iPad
foreground layer keeps printed solution glyphs above handwriting. No assets
require a network request after the JSON question cache has been downloaded.
"""
import argparse
import base64
from collections import Counter
import hashlib
import html
import io
import json
import os
from pathlib import Path
import re

import pymupdf as fitz
from PIL import Image
from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from classify_questions import load_categories

SYMBOLS = str.maketrans({"\uf028": "(", "\uf029": ")", "\uf02d": "−", "\uf03c": "<",
                          "\uf02b": "+", "\uf03d": "=", "\uf0b4": "×", "\uf0b8": "÷",
                          "\uf0a3": "≤", "\uf0b3": "≥"})


def index_document(doc, count, math_layout=False):
    lines = []
    boundary = None
    for pi, page in enumerate(doc):
        for block in page.get_text("dict")["blocks"]:
            for line in block.get("lines", []):
                text = "".join(span["text"] for span in line["spans"])
                item = {"page": pi, "bbox": list(line["bbox"]), "text": text}
                lines.append(item)
                if "参考答案" in text:
                    if boundary is not None:
                        raise ValueError("More than one answer-section boundary")
                    boundary = item
    if boundary is None:
        raise ValueError("No answer-section boundary")
    lines.sort(key=lambda item: (item["page"], item["bbox"][1], item["bbox"][0]))
    sections = [[], []]
    for line in lines:
        section = int((line["page"], line["bbox"][1]) > (boundary["page"], boundary["bbox"][1]))
        # A source typo joins the previous question's 点拨 label to answer 73.
        match = re.match(r"^\s*(?:【点拨】)?(\d{1,3})．", line["text"])
        if not match or line["bbox"][0] >= 110:
            continue
        number = int(match[1])
        if number == len(sections[section]) + 1:
            sections[section].append({**line, "number": number})
    if any([entry["number"] for entry in section] != list(range(1, count + 1)) for section in sections):
        raise ValueError(f"Incomplete number sequences: {[len(section) for section in sections]}")
    if math_layout:
        # Fraction numerators and tall delimiters can start above the numbered
        # heading. Include that row in this card, rather than the previous one.
        by_page = {}
        for line in lines:
            by_page.setdefault(line["page"], []).append(line)
        for section in sections:
            for entry in section:
                top, bottom = entry["bbox"][1], entry["bbox"][3]
                row = [line["bbox"][1] for line in by_page[entry["page"]]
                       if top - 18 <= line["bbox"][1] < bottom and line["bbox"][3] > top]
                entry["bbox"] = [entry["bbox"][0], min(row), *entry["bbox"][2:]]
    return sections, boundary, lines


def region_list(start, end, doc, wide=False):
    regions = []
    for pi in range(start["page"], end["page"] + 1):
        padding = 4 if wide else 2
        top = start["bbox"][1] - padding if pi == start["page"] else (48 if wide else 60)
        bottom = end["bbox"][1] - padding if pi == end["page"] else min(780, doc[pi].rect.height)
        if bottom > top:
            # Tables can extend left of the text margin (notably source #72).
            regions.append((pi, fitz.Rect(48 if wide else 80, top, 560 if wide else 514, bottom)))
    return regions


def plain_page(page, region):
    chars = []
    for block in page.get_text("rawdict")["blocks"]:
        for line in block.get("lines", []):
            for span in line["spans"]:
                for char in span["chars"]:
                    box = fitz.Rect(char["bbox"])
                    if region.contains(((box.x0 + box.x1) / 2, (box.y0 + box.y1) / 2)):
                        chars.append({"text": char["c"].translate(SYMBOLS), "x": (box.x0 + box.x1) / 2,
                                      "y": (box.y0 + box.y1) / 2})
    fractions = []
    for drawing in page.get_drawings():
        for item in drawing["items"]:
            if item[0] != "l":
                continue
            p1, p2 = item[1:3]
            left, right = sorted([p1.x, p2.x])
            if abs(p1.y - p2.y) > 0.1 or not 3 <= right - left <= 90 or not region.contains((left, p1.y)):
                continue
            above = [c for c in chars if left - .2 <= c["x"] <= right + .2 and -13 <= c["y"] - p1.y < -2]
            below = [c for c in chars if left - .2 <= c["x"] <= right + .2 and 2 < c["y"] - p1.y <= 13]
            numerator = "".join(c["text"] for c in sorted(above, key=lambda c: c["x"])).strip()
            denominator = "".join(c["text"] for c in sorted(below, key=lambda c: c["x"])).strip()
            if not numerator or not denominator or re.search(r"[\u4e00-\u9fff]", numerator + denominator):
                continue
            for char in above + below:
                if char in chars:
                    chars.remove(char)
            chars.append({"text": f"({numerator})/({denominator})", "x": (left + right) / 2, "y": p1.y})
            fractions.append({"numerator": numerator, "denominator": denominator})
    rows = []
    for char in sorted(chars, key=lambda c: (c["y"], c["x"])):
        row = next((row for row in rows if abs(row["y"] - char["y"]) < 4.5), None)
        if row is None:
            row = {"y": char["y"], "chars": []}
            rows.append(row)
        row["chars"].append(char)
    text = "\n".join("".join(c["text"] for c in sorted(row["chars"], key=lambda c: c["x"])).strip()
                     for row in sorted(rows, key=lambda row: row["y"]))
    if re.search(r"[\ue000-\uf8ff\ufffd]", text):
        raise ValueError("Unmapped glyph in copyable question text")
    return text, fractions


def render_region(page, rect, scale, output):
    pix = page.get_pixmap(matrix=fitz.Matrix(scale, scale), clip=rect, alpha=True)
    image = Image.frombytes("RGBA", (pix.width, pix.height), pix.samples)
    bbox = image.getchannel("A").getbbox()
    if bbox is None:
        return None
    top, bottom = max(0, bbox[1] - 4), min(image.height, bbox[3] + 4)
    image = image.crop((0, top, image.width, bottom))
    paletted = image.quantize(colors=8, dither=Image.Dither.NONE)
    data = io.BytesIO()
    paletted.save(data, format="PNG", optimize=True)
    output.write_bytes(data.getvalue())
    return {"width": image.width, "height": image.height, "png": data.getvalue(),
            "page": page.number + 1, "rect": list(rect), "trim_top": top / scale,
            "trim_bottom": (pix.height - bottom) / scale}


def make_html(parts, answer=False):
    fragments = []
    for part in parts:
        uri = "data:image/png;base64," + base64.b64encode(part["png"]).decode()
        width, height = part["width"], part["height"]
        if answer:
            fragments.append(f'<svg xmlns="http://www.w3.org/2000/svg" width="100%" viewBox="0 0 {width} {height}" '
                             'style="display:block;width:100%;height:auto;margin:0 0 6px" role="img" aria-label="原卷解析">'
                             f'<image href="{uri}" width="{width}" height="{height}"/></svg>')
        else:
            fragments.append(f'<img src="{uri}" width="{width}" height="{height}" alt="原卷题目" '
                             'style="display:block;width:100%;height:auto;max-height:none;margin:0 0 6px"/>')
    return "".join(fragments)


def lock_answer(markup, password):
    salt, nonce = os.urandom(16), os.urandom(12)
    iterations = 210000
    key = hashlib.pbkdf2_hmac("sha256", password.encode(), salt, iterations, 32)
    combined = nonce + AESGCM(key).encrypt(nonce, markup.encode(), None)
    assert AESGCM(key).decrypt(combined[:12], combined[12:], None).decode() == markup
    return {"salt": base64.b64encode(salt).decode(), "combined": base64.b64encode(combined).decode(), "iterations": iterations}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--pdf", type=Path, required=True)
    parser.add_argument("--base", type=Path, required=True, help="Current API snapshot; old IDs remain unchanged")
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--count", type=int, default=100)
    parser.add_argument("--category", default="分式方程应用题100题")
    parser.add_argument("--scale", type=float, default=3)
    parser.add_argument("--notes", type=Path, help="Optional JSON mapping source numbers to editorial errata")
    parser.add_argument("--question-notes", type=Path, help="Reviewed wording corrections shown with the question, without revealing its solution")
    parser.add_argument("--copy-supplements", type=Path, help="Verified text from figures or complex tables, keyed by source number")
    parser.add_argument("--copy-overrides", type=Path, help="Reviewed complete copy text for complex layouts, keyed by source number")
    parser.add_argument("--categories", type=Path, help="Reviewed per-question category mapping")
    parser.add_argument("--layout-profile", choices=["original", "arithmetic", "mixed", "application"], default="original")
    parser.add_argument("--per-card-cache", action="store_true", help="Allow a larger combined audit snapshot; requires the v2 catalog client")
    args = parser.parse_args()
    notes = json.loads(args.notes.read_text(encoding="utf-8")) if args.notes else {}
    question_notes = json.loads(args.question_notes.read_text(encoding="utf-8")) if args.question_notes else {}
    supplements = json.loads(args.copy_supplements.read_text(encoding="utf-8")) if args.copy_supplements else {}
    overrides = json.loads(args.copy_overrides.read_text(encoding="utf-8")) if args.copy_overrides else {}
    if any(key not in {str(n) for n in range(1, args.count + 1)} or not isinstance(value, str)
           for key, value in overrides.items()):
        raise ValueError("Invalid copy-text override")
    password = os.environ.get("EQUATION_ANSWER_PASSWORD")
    if not password:
        raise SystemExit("EQUATION_ANSWER_PASSWORD is required; do not commit it")
    original = json.loads(args.base.read_text(encoding="utf-8"))
    first = original[0]["answer"]
    first_key = hashlib.pbkdf2_hmac("sha256", password.encode(), base64.b64decode(first["salt"]), first["iterations"], 32)
    sealed = base64.b64decode(first["combined"])
    AESGCM(first_key).decrypt(sealed[:12], sealed[12:], None)  # Reject a different password before generating anything.
    first_id = max(q["id"] for q in original) + 1
    categories = {}
    if args.categories:
        plan, categories = load_categories(args.categories)
        if (plan["first_id"] != first_id or plan["count"] != args.count or
                plan["source_sha256"] != hashlib.sha256(args.pdf.read_bytes()).hexdigest()):
            raise ValueError("Category plan does not match PDF, count or allocated IDs")
    doc = fitz.open(args.pdf)
    sections, boundary, lines = index_document(doc, args.count, math_layout=args.layout_profile != "original")
    args.output.mkdir(parents=True, exist_ok=True)
    crops = args.output / "crops"
    crops.mkdir(exist_ok=True)
    questions, manifest = [], []
    answer_clear = {}
    for n in range(args.count):
        records, markup, plain, fractions = {}, {}, [], []
        for section_index, name in enumerate(["question", "answer"]):
            starts = sections[section_index]
            end = starts[n + 1] if n + 1 < args.count else (boundary if section_index == 0 else {"page": len(doc) - 1, "bbox": [0, 780, 0, 780]})
            regions = region_list(starts[n], end, doc, wide=args.layout_profile != "original")
            parts, source_regions = [], []
            for part_index, (pi, rect) in enumerate(regions):
                part = render_region(doc[pi], rect, args.scale, crops / f'{name}-{n+1:03d}-{part_index+1}.png')
                if part:
                    parts.append(part)
                    source_regions.append({k: v for k, v in part.items() if k != "png"})
                # A reviewed full transcription replaces extraction, including
                # glyphs embedded in a figure that the PDF text cannot decode.
                if section_index == 0 and str(n + 1) not in overrides:
                    if args.layout_profile in {"arithmetic", "mixed"}:
                        from arithmetic_layout import plain_arithmetic_page
                        text, found = plain_arithmetic_page(doc[pi], rect, mixed=args.layout_profile == "mixed")
                    else:
                        text, found = plain_page(doc[pi], rect)
                    plain.append(text)
                    fractions.extend(found)
            if not parts:
                raise ValueError(f"Empty {name} {n+1}")
            markup[name] = make_html(parts, answer=bool(section_index))
            records[name] = source_regions
        note = notes.get(str(n + 1))
        if note:
            markup["answer"] = ('<p style="font-size:15px;color:#8a381d">'
                                '<strong>原卷勘误：</strong>' + html.escape(note) + '</p>') + markup["answer"]
        body = overrides.get(str(n + 1), "\n".join(plain).strip())
        if re.search(r"[\ue000-\uf8ff\ufffd]", body):
            raise ValueError("Unmapped glyph in copy-text override")
        if not re.match(rf"^{n+1}．", body):
            raise ValueError(f"Unexpected copied question header {n+1}: {body[:30]}")
        if str(n + 1) in supplements:
            body += "\n配图／表格文字补充：\n" + supplements[str(n + 1)]
        question_note = question_notes.get(str(n + 1))
        if question_note:
            markup["question"] += ('<p style="font-size:15px;color:#8a381d">'
                                   '<strong>题干勘误：</strong>' + html.escape(question_note) + '</p>')
            body += "\n题干勘误：" + question_note
        record = {"id": first_id + n, "category": categories.get(n + 1, args.category), "html": markup["question"],
                  "plain": f"原卷第{n+1}题\n" + body, "answer": lock_answer(markup["answer"], password)}
        questions.append(record)
        answer_clear[record["id"]] = markup["answer"]
        manifest.append({"id": record["id"], "source_number": n + 1, "regions": records, "copy_fractions": fractions,
                         "question_sha256": hashlib.sha256(markup["question"].encode()).hexdigest(),
                         "answer_sha256": hashlib.sha256(markup["answer"].encode()).hexdigest(),
                         "editorial_note": note, "question_note": question_note,
                         "copy_override": str(n + 1) in overrides})
        print(f"Prepared {n+1}/{args.count}", flush=True) if (n + 1) % 20 == 0 else None
    data = json.dumps(questions, ensure_ascii=False, separators=(",", ":")).encode()
    combined = json.dumps(original + questions, ensure_ascii=False, separators=(",", ":")).encode()
    if len(combined) > 15 * 1024 * 1024 and not args.per_card_cache:
        raise ValueError(f"Result exceeds the existing iPad cache limit: {len(combined)} bytes")
    (args.output / "new-questions.json").write_bytes(data)
    (args.output / "combined-questions.json").write_bytes(combined)
    (args.output / "decrypted-answers.json").write_text(json.dumps(answer_clear, ensure_ascii=False), encoding="utf-8")
    report = {"source": args.pdf.name, "source_sha256": hashlib.sha256(args.pdf.read_bytes()).hexdigest(),
              "count": args.count, "first_id": first_id, "last_id": first_id + args.count - 1,
              "total_questions": len(original) + len(questions), "api_bytes": len(combined), "render_scale": args.scale,
              "categories": dict(Counter(q["category"] for q in questions)), "cards": manifest}
    (args.output / "manifest.json").write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8")
    print(json.dumps({k: v for k, v in report.items() if k != "cards"}, ensure_ascii=False))


if __name__ == "__main__":
    main()
