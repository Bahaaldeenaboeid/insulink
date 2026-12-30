"""Search in the Palestinian food table (FR-07, FR-LOG-005)."""
from __future__ import annotations

from fastapi import APIRouter, Depends, Query

from ..deps import current_user, get_repo
from ..models import FoodOut
from ..repo import Repo, User
from ..services.foods import search

router = APIRouter(prefix="/api/v1", tags=["foods"])


@router.get("/foods", response_model=list[FoodOut])
def foods(q: str = Query("", max_length=100), _: User = Depends(current_user), repo: Repo = Depends(get_repo)):
    """Without q: the whole table."""
    return [FoodOut(id=f.id, name_ar=f.name_ar, name_en=f.name_en, portion=f.portion, carbs_g=f.carbs_g)
            for f in search(repo.list_foods(), q)]
