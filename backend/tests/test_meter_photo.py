"""Meter photo (FR-06, UC-04, TC-03)."""
from datetime import datetime, timedelta
from io import BytesIO
from zoneinfo import ZoneInfo

import pytest
from PIL import Image

from app import deps
from app.services.ai_client import AIUnavailable
from app.services.extraction import MeterAnswer, NoValueFound, meter_result

from .fakes import FakeAI

URL = "/api/v1/ai/meter-photo"
TZ = ZoneInfo("Asia/Hebron")
NOW = datetime(2026, 12, 24, 12, 0, tzinfo=TZ)


def meter(value=None, unit="mg/dL", date=None, time=None, flag=None) -> dict:
    y, m, d = date or (None, None, None)
    h, mi = time or (None, None)
    return {"value": {"found": value is not None, "value": value}, "unit": {"found": unit is not None, "value": unit},
            "date": {"found": date is not None, "year": y, "month": m, "day": d},
            "time": {"found": time is not None, "hour": h, "minute": mi}, "range_flag": {"found": flag is not None, "value": flag}}


def result(taken=NOW, now=NOW, **kw):
    return meter_result(MeterAnswer.model_validate(meter(**kw)), taken, now, TZ)


def photo(fmt="JPEG", size=(400, 300), exif_time=None, gps=False) -> bytes:
    img, exif = Image.new("RGB", size, "white"), Image.Exif()
    if exif_time:
        exif.get_ifd(34665)[36867] = exif_time
    if gps:
        exif.get_ifd(34853)[1] = "N"
    buf = BytesIO()
    img.save(buf, fmt, exif=exif)
    return buf.getvalue()


def send(client, people, image=None, who="X", **data):
    return client.post(URL, files={"image": ("m.jpg", image or photo())}, data=data, headers=people["h"][who])


# ---------- which time is used
def test_time_shown_on_meter():
    r = result(value=126, date=(2026, 12, 24), time=(8, 15))
    assert r.measured_at == datetime(2026, 12, 24, 8, 15, tzinfo=TZ) and r.time_source == "meter"
    assert r.context.value == "fasting" and r.issues == []


def test_meter_without_year_or_date():
    january = datetime(2027, 1, 2, 9, 0, tzinfo=TZ)
    assert result(value=126, date=(None, 12, 31), time=(22, 0), taken=january, now=january).measured_at.year == 2026
    assert result(value=126, time=(23, 0)).measured_at == datetime(2026, 12, 23, 23, 0, tzinfo=TZ)  # 23:00 was yesterday


def test_photo_time_when_meter_shows_none():
    taken = NOW - timedelta(minutes=20)
    r = result(value=126, taken=taken)
    assert r.measured_at == taken and r.time_source == "photo" and r.issues == []


def test_wrong_meter_clock():
    for date in ((2019, 1, 1), (2027, 5, 1)):
        r = result(value=126, date=date, time=(8, 0))
        assert r.measured_at == NOW and r.time_source == "photo" and [i.code for i in r.issues] == ["meter_clock"]
    assert result(value=126, date=(2026, 13, 40), time=(8, 0)).time_source == "photo"


# ---------- value
def test_hi_lo_and_units():  # FR-06 criterion 3
    hi, lo = result(flag="HI"), result(flag="LO")
    assert (hi.meter_flag.value, hi.range_flag.value, hi.value) == ("HI", "above_range", None)
    assert lo.range_flag.value == "below_range"
    assert result(value=7.0, unit="mmol/L").issues == []
    assert [i.code for i in result(value=7.0, unit=None).issues] == ["check_unit", "confirm_extreme"]
    assert [i.code for i in result(value=650).issues] == ["confirm_extreme"]


def test_unclear_photo():
    for kw in ({}, {"value": 120, "flag": "HI"}):
        with pytest.raises(NoValueFound):
            result(**kw)


# ---------- endpoint
def test_photo_then_confirm_then_save(client, people, use_ai):  # FR-06 criterion 2
    use_ai(FakeAI(answers=[meter(flag="HI")]))
    r = send(client, people)
    assert r.status_code == 200, r.text
    d = r.json()
    entry = {"meter_flag": d["meter_flag"], "unit": d["unit"], "measured_at": d["measured_at"], "context": d["context"], "source": "photo"}
    save = lambda **kw: client.post("/api/v1/entries/readings", json={**entry, **kw}, headers=people["h"]["X"])
    assert save().json()["error"]["code"] == "confirm_required"
    ok = save(confirmed=True).json()
    assert ok["range_flag"] == "above_range" and ok["source"] == "photo" and ok["alerts"][0]["severity"] == "critical"


def test_hidden_photo_data_is_not_sent(client, people, use_ai):  # FR-AIX-004
    original = photo(size=(3000, 2000), exif_time="2026:12:24 08:00:00", gps=True)
    assert Image.open(BytesIO(original)).getexif().get_ifd(34853)
    fake = use_ai(FakeAI(answers=[meter(value=110)]))
    assert send(client, people, original).status_code == 200
    sent = Image.open(BytesIO(fake.extracts[0][3]))
    assert max(sent.size) <= 1600 and len(sent.getexif()) == 0 and not sent.getexif().get_ifd(34853)


def test_when_the_photo_was_taken(client, people, use_ai):
    tz = deps.get_settings().timezone
    taken = (datetime.now(tz) - timedelta(hours=2)).replace(microsecond=0)
    use_ai(FakeAI(answers=[meter(value=110)] * 2))
    from_camera = send(client, people, photo(exif_time=taken.strftime("%Y:%m:%d %H:%M:%S"))).json()
    from_app = send(client, people, taken_at=taken.isoformat()).json()
    assert datetime.fromisoformat(from_camera["measured_at"]) == datetime.fromisoformat(from_app["measured_at"]) == taken


def test_errors(client, people, use_ai):
    code = lambda r: (r.status_code, r.json()["error"]["code"])
    fake = use_ai(FakeAI(answers=[meter(), meter(value=120), "bad", "bad"]))
    assert code(send(client, people, b"not a photo")) == (400, "image_unreadable")
    assert code(send(client, people, photo("GIF"))) == (400, "image_unreadable")
    assert code(send(client, people, b"0" * (5 * 1024 * 1024 + 1))) == (413, "file_too_large")
    assert fake.calls == []
    assert code(send(client, people)) == (422, "no_value")                     # FR-06 criterion 4
    assert send(client, people, photo("PNG")).status_code == 200
    assert code(send(client, people)) == (503, "photo_unavailable")            # wrong answer twice
    use_ai(FakeAI(error=AIUnavailable("HTTP 429")))
    assert code(send(client, people)) == (503, "photo_unavailable")
    assert send(client, people, who="A").status_code == 403
