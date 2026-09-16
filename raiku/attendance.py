"""Attendance rules.

Deliberately pure functions over timestamps: shift resolution, lateness and
work-hour arithmetic are the parts most likely to be wrong, and keeping them
free of database and camera concerns makes them directly testable.
"""

from __future__ import annotations

from datetime import datetime, timedelta
from enum import StrEnum

from raiku.config import ShiftConfig


class Status(StrEnum):
    """How an employee's day is graded."""

    PRESENT = "present"
    LATE = "late"
    ABSENT = "absent"
    # Seen, but clock-out came too soon after clock-in to count as a workday
    # (a walk-past rather than an arrival). Flagged for a human to check.
    INCOMPLETE = "incomplete"


def resolve_shift(shifts: list[ShiftConfig], moment: datetime) -> ShiftConfig | None:
    """The shift covering ``moment``, or None if it falls outside them all."""
    weekday = moment.isoweekday()
    clock = moment.time()
    for shift in shifts:
        if weekday in shift.weekdays and shift.covers(clock):
            return shift
    return None


def grade_arrival(shift: ShiftConfig, arrival: datetime) -> Status:
    """Whether an arrival counts as on time or late."""
    return Status.LATE if arrival.time() > shift.late_after else Status.PRESENT


def work_seconds(first_seen: datetime, last_seen: datetime) -> int:
    """Seconds between clock-in and clock-out, never negative."""
    return max(0, int((last_seen - first_seen).total_seconds()))


def is_within_cooldown(
    last_sighting: datetime | None, now: datetime, cooldown_seconds: int
) -> bool:
    """True if ``now`` is too soon after the previous sighting to record.

    Without this, somebody standing and chatting in front of the camera writes
    a row every few seconds.
    """
    if last_sighting is None:
        return False
    return (now - last_sighting) < timedelta(seconds=cooldown_seconds)


def final_status(
    stored_status: str, first_seen: datetime, last_seen: datetime, min_session_minutes: int
) -> Status:
    """Grade a completed day, downgrading sessions that were too short."""
    if work_seconds(first_seen, last_seen) < min_session_minutes * 60:
        return Status.INCOMPLETE
    return Status(stored_status)


def format_hours(seconds: int) -> str:
    """Seconds as ``H:MM`` for reports."""
    hours, remainder = divmod(max(0, seconds), 3600)
    return f"{hours}:{remainder // 60:02d}"
