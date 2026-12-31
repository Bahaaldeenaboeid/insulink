# Palestinian food table: for review by a dietitian or partner physician

**Not reviewed yet.** Use these numbers with invented data only until a dietitian or partner physician has checked them (SRS FR-07).

The table is [`backend/app/data/foods.csv`](../backend/app/data/foods.csv). It opens in Excel. Patients search it by name; the app
proposes the carbohydrates of one standard portion, and the patient can change the number.

## Where the numbers come from

| In the `source` column | Meaning |
|---|---|
| `CHW 2020` | The Children's Hospital at Westmead (Sydney), *Traditional Middle Eastern foods – Carbohydrate content*, April 2020, made for people who count carbohydrates for insulin: [NSW Multicultural Health](https://www.mhcs.health.nsw.gov.au/publications/traditional-middle-eastern-foods-carbohydrate-content) |
| `USDA FNDDS …` | U.S. Department of Agriculture food database, with the food code |
| `calculated from CHW 2020` | No published value was found. Calculated from one ingredient, as written in the row |

## Please check these first

1. **مقلوبة, مسخّن and منسف are calculated**, not measured. Only the rice or the bread is counted.
2. **مفتول** uses the value of pearl couscous.
3. **Portions:** are they the portions people really eat here? Cups are Australian (250 ml).
4. **Missing because no reliable value was found:** كعك القدس, خبز الطابون by the loaf, محاشي (كوسا, ملفوف), مقلي (بطاطا), قطايف.

## How to approve or change

Correct the number, then write your name and the date in `reviewed_by`. The team runs `python seed_foods.py` in `backend`
to copy the file to the database; the app does not need a new version.
