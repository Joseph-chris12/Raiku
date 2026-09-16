"""Shift rules: when someone counts as present, late, or not at work."""

from __future__ import annotations

from datetime import time

import pytest

from raiku.attendance import (
    Status,
    final_status,
    format_hours,
    grade_arrival,
    is_within_cooldown,
    resolve_shift,
    work_seconds,
)
from raiku.config import ShiftConfig
from tests.conftest import SATURDAY, at


def test_shift_resolves_inside_window(shift):
    assert resolve_shift([shift], at(8, 30)) is shift


@pytest.mark.parametrize("moment", [at(6, 59), at(19, 1), at(3, 0)])
def test_no_shift_outside_window(shift, moment):
    assert resolve_shift([shift], moment) is None


def test_no_shift_on_a_non_working_day(shift):
    """Weekend sightings must not be graded against a weekday shift."""
    assert resolve_shift([shift], at(8, 30, day=SATURDAY)) is None


def test_picks_the_matching_shift_of_several():
    morning = ShiftConfig(name="morning", start=time(6), end=time(14), late_after=time(6, 30))
    evening = ShiftConfig(name="evening", start=time(14), end=time(22), late_after=time(14, 30))
    assert resolve_shift([morning, evening], at(9)).name == "morning"
    assert resolve_shift([morning, evening], at(17)).name == "evening"


@pytest.mark.parametrize(
    "moment, expected",
    [
        (at(7, 0), Status.PRESENT),    # dead on opening
        (at(9, 15), Status.PRESENT),   # exactly the cutoff is still on time
        (at(9, 16), Status.LATE),      # one minute past
        (at(11, 0), Status.LATE),
    ],
)
def test_lateness_boundary(shift, moment, expected):
    assert grade_arrival(shift, moment) is expected


def test_work_seconds_and_hours():
    assert work_seconds(at(8, 30), at(17, 15)) == 8 * 3600 + 45 * 60
    assert format_hours(work_seconds(at(8, 30), at(17, 15))) == "8:45"
    assert format_hours(0) == "0:00"


def test_work_seconds_never_negative():
    """Clocks can jump; hours must never go backwards."""
    assert work_seconds(at(17, 0), at(8, 0)) == 0


def test_short_visit_is_flagged_incomplete():
    """Walking past the camera is not a day's work."""
    assert final_status("present", at(8, 30), at(8, 32), min_session_minutes=5) is Status.INCOMPLETE


def test_full_day_keeps_its_status():
    assert final_status("late", at(9, 30), at(17, 0), min_session_minutes=5) is Status.LATE


def test_min_session_of_zero_accepts_anything():
    assert final_status("present", at(8, 30), at(8, 30), min_session_minutes=0) is Status.PRESENT


@pytest.mark.parametrize(
    "last, now, expected",
    [
        (None, at(8, 30), False),          # never seen before
        (at(8, 30), at(8, 31), True),      # one minute later, still cooling down
        (at(8, 30), at(8, 35), False),     # exactly the cooldown has elapsed
        (at(8, 30), at(12, 0), False),     # hours later
    ],
)
def test_cooldown(last, now, expected):
    assert is_within_cooldown(last, now, cooldown_seconds=300) is expected


def test_shift_rejects_backwards_window():
    with pytest.raises(ValueError, match="must be before end"):
        ShiftConfig(name="bad", start=time(18), end=time(9))


def test_shift_rejects_late_after_outside_window():
    with pytest.raises(ValueError, match="late_after"):
        ShiftConfig(name="bad", start=time(9), end=time(17), late_after=time(20))


def test_shift_rejects_invalid_weekday():
    with pytest.raises(ValueError, match="weekdays must be 1-7"):
        ShiftConfig(name="bad", weekdays=[0, 8])
