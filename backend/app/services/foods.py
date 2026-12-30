"""The Palestinian food carbohydrate table (FR-07). The rows are kept in app/data/foods.csv, see docs/food-table.md."""
from __future__ import annotations

import csv
import re
from pathlib import Path

from ..repo import Food

CSV = Path(__file__).parents[1] / "data" / "foods.csv"
_LETTERS = str.maketrans({"أ": "ا", "إ": "ا", "آ": "ا", "ة": "ه", "ى": "ي", "ـ": None})


def read_table(path: Path = CSV) -> list[dict]:
    with path.open(encoding="utf-8-sig", newline="") as f:
        return list(csv.DictReader(f))


def simple(text: str) -> str:
    """The same word however it is typed: without vowel marks, hamza or the Arabic article."""
    text = re.sub("[\u064b-\u0652]", "", text).translate(_LETTERS).lower()
    return " ".join(w[2:] if w.startswith("ال") and len(w) > 4 else w for w in re.findall(r"\w+", text))


def search(foods: list[Food], q: str) -> list[Food]:
    """Every word of the question must be in the Arabic or the English name; names that begin with it come first."""
    words = simple(q).split()
    found = [f for f in foods if all(w in simple(f.name_ar) or w in simple(f.name_en) for w in words)]
    start = " ".join(words)
    return sorted(found, key=lambda f: not (simple(f.name_ar).startswith(start) or simple(f.name_en).startswith(start)))
