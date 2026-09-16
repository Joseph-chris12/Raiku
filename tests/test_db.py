"""Storage: roster, templates, and the clock-in/clock-out row."""

from __future__ import annotations

import numpy as np
import pytest

from raiku.attendance import Status
from raiku.db import Database
from raiku.recognition.dummy import _embedding_for_identity as embedding_for
from tests.conftest import MONDAY, at


def test_add_and_fetch_employee(db):
    added = db.add_employee("E001", "Ada Lovelace", "Engineering")
    fetched = db.get_employee("E001")
    assert fetched == added
    assert fetched.active is True


def test_duplicate_code_rejected(db):
    db.add_employee("E001", "Ada Lovelace")
    with pytest.raises(ValueError, match="already exists"):
        db.add_employee("E001", "Someone Else")


def test_unknown_employee_is_none(db):
    assert db.get_employee("NOPE") is None


def test_active_only_filter(db):
    db.add_employee("E001", "Ada")
    db.add_employee("E002", "Alan")
    db.set_employee_active("E002", False)

    assert [e.employee_code for e in db.list_employees()] == ["E001", "E002"]
    assert [e.employee_code for e in db.list_employees(active_only=True)] == ["E001"]


def test_set_active_on_unknown_employee_reports_failure(db):
    assert db.set_employee_active("NOPE", False) is False


def test_template_round_trip_preserves_embedding(db):
    employee = db.add_employee("E001", "Ada")
    original = embedding_for(4)
    db.add_template(employee.id, original, source_image="front.jpg")

    (_, stored), = db.load_templates()
    np.testing.assert_allclose(stored, original, rtol=1e-6)


def test_inactive_employees_leave_the_gallery(db):
    """Someone who has left must stop being recognised."""
    employee = db.add_employee("E001", "Ada")
    db.add_template(employee.id, embedding_for(1))
    assert len(db.load_templates(active_only=True)) == 1

    db.set_employee_active("E001", False)
    assert db.load_templates(active_only=True) == []
    # ...but their history is retained for reporting.
    assert len(db.load_templates(active_only=False)) == 1


def test_clear_templates_allows_re_enrolment(db):
    employee = db.add_employee("E001", "Ada")
    db.add_template(employee.id, embedding_for(1))
    db.add_template(employee.id, embedding_for(2))

    assert db.clear_templates(employee.id) == 2
    assert db.load_templates() == []


def test_last_sighting_tracks_the_most_recent(db):
    employee = db.add_employee("E001", "Ada")
    assert db.last_sighting_at(employee.id) is None

    db.add_sighting(employee.id, "gate", "door", at(8, 30), 0.9)
    db.add_sighting(employee.id, "gate", "door", at(17, 0), 0.9)
    assert db.last_sighting_at(employee.id) == at(17, 0)


def test_first_sighting_creates_the_day(db):
    employee = db.add_employee("E001", "Ada")
    db.upsert_attendance_day(employee.id, at(8, 30), "day", Status.PRESENT)

    (row,) = db.attendance_for_date(MONDAY)
    assert row.status is Status.PRESENT
    assert row.first_seen == at(8, 30)


def test_later_sightings_extend_clock_out(db):
    employee = db.add_employee("E001", "Ada")
    for moment in (at(8, 30), at(12, 0), at(17, 15)):
        db.upsert_attendance_day(employee.id, moment, "day", Status.PRESENT)

    (row,) = db.attendance_for_date(MONDAY)
    assert row.first_seen == at(8, 30)
    assert row.last_seen == at(17, 15)
    assert row.work_seconds == 8 * 3600 + 45 * 60


def test_lateness_is_decided_at_arrival_and_never_rewritten(db):
    """An afternoon sighting must not launder a late arrival into 'present'."""
    employee = db.add_employee("E001", "Ada")
    db.upsert_attendance_day(employee.id, at(9, 40), "day", Status.LATE)
    db.upsert_attendance_day(employee.id, at(17, 0), "day", Status.PRESENT)

    (row,) = db.attendance_for_date(MONDAY)
    assert row.status is Status.LATE


def test_out_of_order_sighting_does_not_rewind_clock_out(db):
    employee = db.add_employee("E001", "Ada")
    db.upsert_attendance_day(employee.id, at(8, 0), "day", Status.PRESENT)
    db.upsert_attendance_day(employee.id, at(17, 0), "day", Status.PRESENT)
    db.upsert_attendance_day(employee.id, at(12, 0), "day", Status.PRESENT)

    (row,) = db.attendance_for_date(MONDAY)
    assert row.last_seen == at(17, 0)


def test_unseen_employee_is_absent(db):
    db.add_employee("E001", "Ada")
    (row,) = db.attendance_for_date(MONDAY)
    assert row.status is Status.ABSENT
    assert row.first_seen is None
    assert row.work_seconds == 0


def test_absence_is_derived_so_new_hires_do_not_backfill(db):
    """Enrolling someone today must not mark them absent for last week."""
    ada = db.add_employee("E001", "Ada")
    db.upsert_attendance_day(ada.id, at(8, 30), "day", Status.PRESENT)

    before = db.attendance_for_date(MONDAY)
    assert len(before) == 1

    db.add_employee("E002", "Alan")  # hired later
    after = {r.employee_code: r.status for r in db.attendance_for_date(MONDAY)}
    assert after == {"E001": Status.PRESENT, "E002": Status.ABSENT}


def test_inactive_employees_are_left_out_of_reports(db):
    db.add_employee("E001", "Ada")
    db.add_employee("E002", "Alan")
    db.set_employee_active("E002", False)

    assert [r.employee_code for r in db.attendance_for_date(MONDAY)] == ["E001"]


def test_short_visit_reported_as_incomplete(db):
    employee = db.add_employee("E001", "Ada")
    db.upsert_attendance_day(employee.id, at(8, 30), "day", Status.PRESENT)
    db.upsert_attendance_day(employee.id, at(8, 31), "day", Status.PRESENT)

    (row,) = db.attendance_for_date(MONDAY, min_session_minutes=5)
    assert row.status is Status.INCOMPLETE


def test_days_do_not_bleed_into_each_other(db):
    employee = db.add_employee("E001", "Ada")
    db.upsert_attendance_day(employee.id, at(8, 30), "day", Status.PRESENT)
    db.upsert_attendance_day(employee.id, at(8, 30, day=MONDAY.replace(day=15)), "day", Status.LATE)

    assert db.attendance_for_date(MONDAY)[0].status is Status.PRESENT
    assert db.attendance_for_date(MONDAY.replace(day=15))[0].status is Status.LATE


def test_attendance_between_covers_inclusive_range(db):
    db.add_employee("E001", "Ada")
    days = db.attendance_between(MONDAY, MONDAY.replace(day=16))
    assert sorted(days) == [MONDAY, MONDAY.replace(day=15), MONDAY.replace(day=16)]


def test_schema_survives_reopening(settings, db):
    employee = db.add_employee("E001", "Ada")
    db.upsert_attendance_day(employee.id, at(8, 30), "day", Status.PRESENT)
    db.close()

    with Database(settings.storage.db_path) as reopened:
        assert reopened.get_employee("E001") is not None
        assert reopened.attendance_for_date(MONDAY)[0].status is Status.PRESENT
