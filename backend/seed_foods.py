"""Copies app/data/foods.csv into the food_items table. Run it again after every change of the file (NFR-14).

    cd backend
    .venv\\Scripts\\python.exe seed_foods.py

Uses DATABASE_URL from backend/.env. A food is recognised by its English name: known foods are updated, new ones added.
Nothing is deleted, because saved meals point to the foods.
"""
from __future__ import annotations

import psycopg

from app.services.foods import read_table


def seed(url: str) -> int:
    rows = read_table()
    with psycopg.connect(url) as c:  # one transaction: all rows or none
        for r in rows:
            r = r | {"source": r["source"] or None, "reviewed_by": r["reviewed_by"] or None}
            done = c.execute("""update food_items set name_ar=%(name_ar)s, standard_portion=%(portion)s, carbs_g_per_portion=%(carbs_g)s,
                                  reference_source=%(source)s, reviewed_by=%(reviewed_by)s, updated_at=now() where name_en=%(name_en)s""", r)
            if not done.rowcount:
                c.execute("""insert into food_items (name_ar, name_en, standard_portion, carbs_g_per_portion, reference_source, reviewed_by)
                             values (%(name_ar)s,%(name_en)s,%(portion)s,%(carbs_g)s,%(source)s,%(reviewed_by)s)""", r)
    return len(rows)


if __name__ == "__main__":
    from app.deps import get_settings
    print(seed(get_settings().database_url), "foods saved")
