"""Audit/normalize the bundled math without changing HTML attributes or ink data.

Set EQUATION_ANSWER_PASSWORD and run with --apply to update questions.json.
Answers are decrypted only in memory; changed answers keep their KDF settings
and are sealed again with a fresh AES-GCM nonce.
"""
import argparse
import base64
import collections
import hashlib
import html
from html.parser import HTMLParser
import json
import os
from pathlib import Path
import re
import unicodedata
import zipfile

from cryptography.hazmat.primitives.ciphers.aead import AESGCM

OPERATORS = str.maketrans({"﹣": "−", "－": "−", "-": "−", "＝": "=", "＜": "<", "＞": ">"})
ERRATA = {
    (4, "answer"): [("DE＝DM＝x+2﹣2＝3x", "DE＝DM＝3x+2﹣2＝3x"),
                      ("DC+MC＝DC", "DM+MC＝DC")],
    (34, "answer"): [("•", "×")],
    (35, "html"): [("本金•利息", "本金+利息")],
    (35, "plain"): [("本金•利息", "本金+利息")],
    (36, "answer"): [("•", "×")],
    (73, "answer"): [("30×1600+20", "30×160+20")],
}


class Fragment(HTMLParser):
    def __init__(self, markup, normalize=False):
        super().__init__(convert_charrefs=False)
        self.parts, self.text, self.images = [], [], []
        self.structures = collections.Counter()
        self.normalize = normalize
        self.feed(markup)
        self.close()

    def handle_starttag(self, tag, attrs):
        self.parts.append(self.get_starttag_text())
        attrs = dict(attrs)
        if tag == "img":
            self.images.append(attrs.get("src", ""))
        if tag in ("sup", "sub", "table"):
            self.structures[tag] += 1
        if "frac" in attrs.get("class", "").split():
            self.structures["fraction"] += 1

    def handle_startendtag(self, tag, attrs):
        self.handle_starttag(tag, attrs)

    def handle_endtag(self, tag):
        self.parts.append(f"</{tag}>")

    def handle_data(self, value):
        self.text.append(value)
        self.parts.append(html.escape(value.translate(OPERATORS), quote=False) if self.normalize else value)

    def handle_entityref(self, name):
        self._entity(f"&{name};")

    def handle_charref(self, name):
        self._entity(f"&#{name};")

    def _entity(self, value):
        decoded = html.unescape(value)
        self.text.append(decoded)
        translated = decoded.translate(OPERATORS)
        self.parts.append(html.escape(translated, quote=False) if self.normalize and translated != decoded else value)

    def handle_comment(self, data):
        self.parts.append(f"<!--{data}-->")


def decrypt(locked, password):
    key = hashlib.pbkdf2_hmac("sha256", password.encode(), base64.b64decode(locked["salt"]), locked["iterations"], 32)
    sealed = base64.b64decode(locked["combined"])
    return AESGCM(key).decrypt(sealed[:12], sealed[12:], None).decode(), key


def compare_word(path, answers):
    from lxml import etree, html as dom
    ns = {"w": "http://schemas.openxmlformats.org/wordprocessingml/2006/main",
          "m": "http://schemas.openxmlformats.org/officeDocument/2006/math"}
    with zipfile.ZipFile(path) as archive:
        document = etree.fromstring(archive.read("word/document.xml"))
    blocks, current, in_answer = [], None, False
    for node in document.find("w:body", ns):
        text = "".join(node.xpath(".//w:t/text()|.//m:t/text()", namespaces=ns))
        if re.match(r"^\d+．", text):
            current = {"text": [], "fractions": []}
            blocks.append(current)
            in_answer = False
        if current is None or "【类型" in text:
            continue
        if any(mark in text for mark in ("【解题过程】", "【解题思路】")):
            in_answer = True
            text = text.replace("【解题过程】", "").replace("【解题思路】", "")
        if in_answer:
            current["text"].append(text)
            for fraction in node.findall(".//m:f", ns):
                current["fractions"].append(tuple("".join(fraction.xpath(f"m:{part}//m:t/text()|m:{part}//w:t/text()", namespaces=ns))
                                                  for part in ("num", "den")))
    assert len(blocks) == 81, "Word question count differs"
    def comparable(text):
        return re.sub(r"[\s{}]+", "", text.translate(OPERATORS))
    total_fractions = 0
    for question_id, block in enumerate(blocks, 1):
        expected = "".join(block["text"])
        for before, after in ERRATA.get((question_id, "answer"), []):
            expected = expected.replace(before, after)
        actual = answers[question_id]
        actual_text = "".join(Fragment(actual).text)
        if question_id == 33:
            # This solution also repeats the two methods supplied in the stem.
            assert comparable(actual_text).endswith(comparable(expected)), question_id
        else:
            assert comparable(actual_text) == comparable(expected), (question_id, "Source text mismatch")
        tree = dom.fragment_fromstring(actual, create_parent="div")
        fractions = tree.xpath('.//*[contains(concat(" ",normalize-space(@class)," ")," frac ")]')
        actual_pairs = [tuple(comparable(child.text_content()) for child in list(fraction)) for fraction in fractions]
        expected_pairs = [tuple(comparable(part) for part in pair) for pair in block["fractions"]]
        if question_id == 33 and expected_pairs:
            actual_pairs = actual_pairs[-len(expected_pairs):]
        assert actual_pairs == expected_pairs, (question_id, "Source fraction numerator/denominator mismatch")
        total_fractions += len(expected_pairs)
    return {"wordQuestions": 81, "answersCompared": 81, "sourceAnswerFractionsCompared": total_fractions,
            "sourceSha256": hashlib.sha256(Path(path).read_bytes()).hexdigest()}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--apply", action="store_true")
    parser.add_argument("--report", default="dist/math-audit.json")
    parser.add_argument("--source", type=Path, help="Original Word document for all-answer text and fraction checks")
    args = parser.parse_args()
    password = os.environ.get("EQUATION_ANSWER_PASSWORD")
    if not password:
        parser.error("Set EQUATION_ANSWER_PASSWORD first")
    root = Path(__file__).resolve().parents[1]
    path = root / "EquationPractice/Resources/questions.json"
    raw = path.read_bytes()
    questions = json.loads(raw)
    assert len(questions) == 81 and len({q["category"] for q in questions}) == 16
    report = {"sourceSha256": hashlib.sha256(raw).hexdigest(), "questionCount": 81,
              "changes": [], "structures": collections.Counter(), "invalidCharacters": [],
              "operatorReplacements": collections.Counter()}
    answer_after = {}
    for q in questions:
        answer, key = decrypt(q["answer"], password)
        for field in ("html", "plain", "answer"):
            original = answer if field == "answer" else q[field]
            value = original
            applied = []
            for before, after in ERRATA.get((q["id"], field), []):
                if before in value:
                    assert value.count(before) == 1
                    value = value.replace(before, after)
                    applied.append({"before": before, "after": after,
                                    "kind": "operator_variant" if q["id"] in (34, 36) else "source_erratum"})
                else:
                    # Both the original and already-normalized fixed form work.
                    actual = value.translate(OPERATORS) if field == "plain" else "".join(Fragment(value).text).translate(OPERATORS)
                    assert after.translate(OPERATORS) in actual, (q["id"], field, "Missing expected correction")
            if field == "plain":
                old_text = value
                value = value.translate(OPERATORS)
                final_text = value
            else:
                before_tree = Fragment(value)
                result = Fragment(value, normalize=True)
                value = "".join(result.parts)
                after_tree = Fragment(value)
                assert before_tree.images == after_tree.images, (q["id"], field, "Image changed")
                assert before_tree.structures == after_tree.structures, (q["id"], field, "Math structure changed")
                old_text, final_text = "".join(before_tree.text), "".join(after_tree.text)
                assert old_text.translate(OPERATORS) == final_text
                assert re.findall(r"\d+", old_text) == re.findall(r"\d+", final_text)
                report["structures"].update(after_tree.structures)
            for char, count in collections.Counter(old_text).items():
                if char.translate(OPERATORS) != char:
                    report["operatorReplacements"][f"U+{ord(char):04X}"] += count
            for char in final_text:
                if unicodedata.category(char) in ("Co", "Cs", "Cn") or char == "\ufffd" or (unicodedata.category(char) == "Cc" and char not in "\n\r\t"):
                    report["invalidCharacters"].append({"id": q["id"], "field": field, "codePoint": f"U+{ord(char):04X}"})
            if value != original:
                report["changes"].append({"id": q["id"], "field": field, "sourceErrata": applied})
            if field == "answer":
                answer_after[q["id"]] = value
                if args.apply and value != original:
                    nonce = os.urandom(12)
                    q["answer"]["combined"] = base64.b64encode(nonce + AESGCM(key).encrypt(nonce, value.encode(), None)).decode()
            else:
                q[field] = value
        if args.apply:
            assert decrypt(q["answer"], password)[0] == answer_after[q["id"]]
    assert not report["invalidCharacters"], report["invalidCharacters"]
    if args.source:
        report["wordComparison"] = compare_word(args.source, answer_after)
    if args.apply:
        path.write_text(json.dumps(questions, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
    report["applied"] = args.apply
    report["resultSha256"] = hashlib.sha256(path.read_bytes()).hexdigest()
    target = root / args.report
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_text(json.dumps(report, ensure_ascii=False, indent=2), encoding="utf-8")
    print(f"81 questions / 16 categories; changed fields: {len(report['changes'])}; invalid characters: 0")
    print("Preserved structures:", dict(report["structures"]))
    print("Operator replacements:", dict(report["operatorReplacements"]))
    print("Report:", target)


if __name__ == "__main__":
    main()
