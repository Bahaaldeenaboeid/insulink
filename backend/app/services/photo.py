"""Prepares a meter photo before it is sent to the AI service (FR-06).

The photo is made smaller and saved again without its hidden data (EXIF), because phones
store the GPS position and device details there (FR-AIX-004).
"""
from __future__ import annotations

from datetime import datetime
from io import BytesIO
from typing import Optional

from PIL import Image, ImageOps

MAX_SIDE = 1600
MAX_PIXELS = 25_000_000  # keeps memory low on the 512 MB server


class BadPhoto(ValueError):
    pass


def _taken_at(img: Image.Image) -> Optional[datetime]:
    """When the photo was taken, from the camera's own data (tag 36867 = DateTimeOriginal)."""
    try:
        return datetime.strptime(str(img.getexif().get_ifd(34665).get(36867)), "%Y:%m:%d %H:%M:%S")
    except Exception:
        return None


def prepare(data: bytes) -> tuple[bytes, Optional[datetime]]:
    try:
        with Image.open(BytesIO(data), formats=("JPEG", "PNG")) as img:
            taken = _taken_at(img)
            img.draft("RGB", (MAX_SIDE, MAX_SIDE))  # large JPEGs are read at a smaller size
            if img.width * img.height > MAX_PIXELS:
                raise BadPhoto("too many pixels")
            clean = ImageOps.exif_transpose(img).convert("RGB")
            clean.thumbnail((MAX_SIDE, MAX_SIDE))
            clean.info.clear()
            out = BytesIO()
            clean.save(out, "JPEG", quality=88)
            return out.getvalue(), taken
    except BadPhoto:
        raise
    except Exception as e:  # damaged file or another format
        raise BadPhoto(str(e)) from None
