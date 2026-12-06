"""Prepare category-only updates while retaining stable IDs and question content."""
import argparse
from collections import Counter
import copy
import json
from pathlib import Path


def load_categories(path):
    plan = json.loads(Path(path).read_text(encoding="utf-8"))
    categories = {}
    names = set()
    for group in plan["groups"]:
        name = group["category"]
        if not name or name in names or not group["source_numbers"]:
            raise ValueError("Empty or duplicate category group")
        names.add(name)
        for number in group["source_numbers"]:
            if type(number) is not int or number in categories:
                raise ValueError("Invalid or duplicate source number")
            categories[number] = name
    if set(categories) != set(range(1, plan["count"] + 1)) or plan["first_id"] < 1:
        raise ValueError("Category plan must cover every source number exactly once")
    return plan, categories


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--input", type=Path, required=True)
    parser.add_argument("--categories", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    plan, categories = load_categories(args.categories)
    before = json.loads(args.input.read_text(encoding="utf-8"))
    if len({q["id"] for q in before}) != len(before):
        raise ValueError("Duplicate question IDs")
    existing = {q["id"]: q for q in before}
    ids = [plan["first_id"] + n - 1 for n in categories]
    if any(id not in existing for id in ids):
        raise ValueError("The category plan references missing question IDs")
    after = copy.deepcopy(before)
    changed, selected = [], []
    for q in after:
        number = q["id"] - plan["first_id"] + 1
        if number in categories:
            old = q["category"]
            q["category"] = categories[number]
            selected.append(q)
            if old != q["category"]:
                changed.append({"id": q["id"], "before": old, "after": q["category"]})
        # Reject any accidental mutation beyond the single permitted field.
        assert {k: v for k, v in q.items() if k != "category"} == {
            k: v for k, v in existing[q["id"]].items() if k != "category"}
    args.output.mkdir(parents=True, exist_ok=True)
    for name, value in [("questions.json", selected), ("combined-questions.json", after),
                        ("category-updates.json", changed)]:
        (args.output / name).write_text(json.dumps(value, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
    print(json.dumps({"questions": len(after), "category_changes": len(changed),
                      "new_collection": dict(Counter(q["category"] for q in selected))}, ensure_ascii=False))


if __name__ == "__main__":
    main()
