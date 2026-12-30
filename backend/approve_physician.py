"""Approves physicians, so that patients can find them in the app. Only for the Insulink team.

First make sure that the person really is this physician, for example by calling the clinic or checking the licence.

    cd backend
    .venv\\Scripts\\python.exe approve_physician.py                     shows who is waiting
    .venv\\Scripts\\python.exe approve_physician.py doctor@example.com   approves
    .venv\\Scripts\\python.exe approve_physician.py --remove doctor@example.com

Uses DATABASE_URL from backend/.env.
"""
from __future__ import annotations

import sys

from app.pg_repo import PostgresRepo


def waiting(repo: PostgresRepo) -> list[dict]:
    return repo._all("""select u.email, d.full_name, d.specialty, l.workplace, l.governorate from physician_listings l
                        join physicians d on d.user_id = l.physician_id join users u on u.id = l.physician_id
                        where l.approved_at is null order by l.updated_at""")


def decide(repo: PostgresRepo, email: str, approved: bool) -> bool:
    """False if no physician with this email has filled in their page."""
    r = repo._one("select l.physician_id from physician_listings l join users u on u.id = l.physician_id where lower(u.email) = lower(%s)", (email,))
    if r is None:
        return False
    repo.approve_listing(r["physician_id"], approved)
    repo.audit(None, "listing.approve" if approved else "listing.remove", "physician_listings", str(r["physician_id"]), {})
    if approved:
        repo.notify(r["physician_id"], "listing_approved", {})
    return True


if __name__ == "__main__":
    from app.deps import get_settings
    repo, args = PostgresRepo(get_settings().database_url), sys.argv[1:]
    if not args:
        rows = waiting(repo)
        for row in rows:
            print(" | ".join(str(v or "") for v in row.values()))
        print(len(rows), "waiting")
    else:
        ok = decide(repo, args[-1], "--remove" not in args)
        print("Done." if ok else "No physician with this email has filled in their page.")
