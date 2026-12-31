# ICR / ISF suggestions: rules for the partner physicians

Insulink can suggest a new ICR or ISF to the physician (SRS FR-19). **It is switched off until a partner physician has checked
the method below, filled in every number and signed.** The team does not choose these numbers.

A suggestion is calculated with fixed rules, not by AI. It is never a dose. Nothing changes and the patient sees nothing until
the patient's own physician approves it, edits it, or rejects it.

## The method: please correct anything you do not agree with

**ICR.** One case = a meal with known carbohydrates, rapid insulin that matches the current ICR (within the margin), and a
reading marked "after a meal" inside the checking time. An extra dose taken at that reading is not counted, because it had no time to act.
- Reading above the patient's limit = the insulin did too little. Reading below the low limit = too much.

**ISF.** One case = a reading above the high limit, one rapid dose at most 30 minutes later, no food from 4 hours before the dose
until the next reading, and that next reading inside the checking time.
- The glucose fell less than the current ISF predicts (beyond the margin) = too little. It fell more = too much.

**Both**
- Cases with exercise in the 12 hours before the reading, or a note about illness or stress in the 24 hours before it, do not count.
- Enough cases did too little, none did too much, and there were few low readings: suggest a **lower** value (more insulin).
- Enough cases did too much and none did too little: suggest a **higher** value (less insulin).
- Mixed results: no suggestion.
- Only readings since the current value started count, and only readings after the last rejection.

## The numbers

| Question | Name in the file | ICR | ISF |
|---|---|---|---|
| Lowest value the system may accept | `min_value` | | |
| Highest value the system may accept | `max_value` | | |
| How many past days to look at (1–60) | `days` | | |
| Fewest cases needed | `min_cases` | | |
| Earliest time for the check, in hours after the meal or dose | `check_from_hours` | | |
| Latest time for the check, in hours | `check_to_hours` | | |
| Allowed difference in % (ICR: dose against carbohydrates; ISF: real fall against expected) | `margin_percent` | | |
| Share of cases that must show the same problem, in % (more than 50) | `share_percent` | | |
| Most low readings in the period that still allow **more** insulin | `max_lows` | | |
| Size of one change, in % | `step_percent` | | |

Physician: ______________________  Date: ______________  Signature: ______________________

## For the team

Copy the signed numbers into `backend/app/therapy_rules.json`, with the physician's name in `approved_by` and the date
(`YYYY-MM-DD`) in `approved_on`. If a number is missing or impossible, suggestions stay off and the server log says why.
Keep the signed page with the project documents.
