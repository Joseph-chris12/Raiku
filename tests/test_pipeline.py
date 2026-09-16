"""End-to-end: synthetic frames in, attendance rows out."""

from __future__ import annotations

import numpy as np
import pytest

from raiku.attendance import Status
from raiku.enroll import rebuild_gallery
from raiku.gallery import Gallery
from raiku.pipeline import AttendancePipeline
from raiku.recognition.dummy import synthetic_frame
from raiku.video import SyntheticSource
from tests.conftest import MONDAY, SATURDAY, at

ALICE_FACE = 11
BOB_FACE = 22
STRANGER_FACE = 99


@pytest.fixture
def enrolled(db, engine, settings):
    """Alice and Bob on the roster; only Alice has been enrolled."""
    alice = db.add_employee("E001", "Alice", "Engineering")
    db.add_employee("E002", "Bob", "Engineering")
    db.add_template(alice.id, engine.detect(synthetic_frame(ALICE_FACE))[0].embedding)
    return rebuild_gallery(db, settings.storage.gallery_path)


def make_pipeline(settings, camera, engine, gallery, db):
    return AttendancePipeline(settings, camera, engine, gallery, db)


def feed(pipeline, face_id, count, moment):
    source = SyntheticSource([synthetic_frame(face_id) for _ in range(count)])
    for frame in source.frames():
        pipeline.process_frame(frame, now=moment)


def test_enrolled_person_is_clocked_in(settings, camera, engine, enrolled, db):
    pipeline = make_pipeline(settings, camera, engine, enrolled, db)
    feed(pipeline, ALICE_FACE, count=8, moment=at(8, 30))

    rows = {r.employee_code: r for r in db.attendance_for_date(MONDAY)}
    assert rows["E001"].status is Status.PRESENT
    assert rows["E001"].first_seen == at(8, 30)


def test_unenrolled_colleague_stays_absent(settings, camera, engine, enrolled, db):
    """Bob is on the roster but never enrolled, so he cannot be recognised."""
    pipeline = make_pipeline(settings, camera, engine, enrolled, db)
    feed(pipeline, BOB_FACE, count=8, moment=at(8, 30))

    rows = {r.employee_code: r for r in db.attendance_for_date(MONDAY)}
    assert rows["E002"].status is Status.ABSENT
    assert pipeline.stats.recorded == 0


def test_stranger_is_never_recorded(settings, camera, engine, enrolled, db):
    pipeline = make_pipeline(settings, camera, engine, enrolled, db)
    feed(pipeline, STRANGER_FACE, count=10, moment=at(8, 30))

    assert pipeline.stats.faces == 10
    assert pipeline.stats.matches == 0
    assert pipeline.stats.recorded == 0


def test_late_arrival_graded_late(settings, camera, engine, enrolled, db):
    pipeline = make_pipeline(settings, camera, engine, enrolled, db)
    feed(pipeline, ALICE_FACE, count=8, moment=at(9, 45))

    assert db.attendance_for_date(MONDAY)[0].status is Status.LATE


def test_one_row_despite_many_frames(settings, camera, engine, enrolled, db):
    """Standing in front of the camera writes one row, not one per frame."""
    pipeline = make_pipeline(settings, camera, engine, enrolled, db)
    feed(pipeline, ALICE_FACE, count=50, moment=at(8, 30))

    assert pipeline.stats.confirmations == 1
    assert pipeline.stats.recorded == 1


def test_cooldown_suppresses_a_quick_return(settings, camera, engine, enrolled, db):
    settings.attendance.cooldown_seconds = 300
    pipeline = make_pipeline(settings, camera, engine, enrolled, db)

    feed(pipeline, ALICE_FACE, count=5, moment=at(8, 30))
    pipeline.tracker.expire(now=1e12)  # she walks away, the track dies
    feed(pipeline, ALICE_FACE, count=5, moment=at(8, 32))  # back 2 minutes later

    assert pipeline.stats.confirmations == 2
    assert pipeline.stats.recorded == 1
    assert pipeline.stats.suppressed_by_cooldown == 1


def test_clock_out_extends_after_cooldown(settings, camera, engine, enrolled, db):
    """The evening sighting should become clock-out, not a second day."""
    settings.attendance.cooldown_seconds = 300
    pipeline = make_pipeline(settings, camera, engine, enrolled, db)

    feed(pipeline, ALICE_FACE, count=5, moment=at(8, 30))
    pipeline.tracker.expire(now=1e12)
    feed(pipeline, ALICE_FACE, count=5, moment=at(17, 15))

    row = next(r for r in db.attendance_for_date(MONDAY) if r.employee_code == "E001")
    assert row.first_seen == at(8, 30)
    assert row.last_seen == at(17, 15)
    assert row.work_seconds == 8 * 3600 + 45 * 60


def test_weekend_sighting_is_logged_but_not_graded(settings, camera, engine, enrolled, db):
    """No shift runs on Saturday, so there is nothing to be present for."""
    pipeline = make_pipeline(settings, camera, engine, enrolled, db)
    feed(pipeline, ALICE_FACE, count=8, moment=at(8, 30, day=SATURDAY))

    assert pipeline.stats.recorded == 1
    alice = db.get_employee("E001")
    assert db.last_sighting_at(alice.id) == at(8, 30, day=SATURDAY)


def test_sighting_outside_shifts_can_be_dropped(settings, camera, engine, enrolled, db):
    settings.attendance.log_outside_shifts = False
    pipeline = make_pipeline(settings, camera, engine, enrolled, db)
    feed(pipeline, ALICE_FACE, count=8, moment=at(3, 0))  # middle of the night

    assert pipeline.stats.confirmations == 1
    assert pipeline.stats.recorded == 0


def test_empty_gallery_records_nothing(settings, camera, engine, db):
    db.add_employee("E001", "Alice")
    pipeline = make_pipeline(settings, camera, engine, Gallery(), db)
    feed(pipeline, ALICE_FACE, count=10, moment=at(8, 30))

    assert pipeline.stats.recorded == 0


def test_blank_frames_are_harmless(settings, camera, engine, enrolled, db):
    pipeline = make_pipeline(settings, camera, engine, enrolled, db)
    blanks = [np.zeros((480, 640, 3), np.uint8) for _ in range(5)]
    for frame in SyntheticSource(blanks).frames():
        pipeline.process_frame(frame, now=at(8, 30))

    assert pipeline.stats.frames == 5
    assert pipeline.stats.faces == 0


def test_snapshot_written_when_enabled(settings, camera, engine, enrolled, db):
    settings.attendance.save_snapshots = True
    pipeline = make_pipeline(settings, camera, engine, enrolled, db)
    feed(pipeline, ALICE_FACE, count=8, moment=at(8, 30))

    snapshots = list(settings.attendance.snapshot_dir.rglob("*.jpg"))
    assert len(snapshots) == 1


def test_run_consumes_a_source_and_reports_stats(settings, camera, engine, enrolled, db):
    pipeline = make_pipeline(settings, camera, engine, enrolled, db)
    source = SyntheticSource([synthetic_frame(ALICE_FACE) for _ in range(6)])

    stats = pipeline.run(source, install_signal_handlers=False)
    assert stats.frames == 6
    assert stats.recorded == 1
    assert "frames" in stats.summary()


def test_request_stop_halts_the_loop(settings, camera, engine, enrolled, db):
    pipeline = make_pipeline(settings, camera, engine, enrolled, db)
    pipeline.request_stop()
    stats = pipeline.run(
        SyntheticSource([synthetic_frame(ALICE_FACE) for _ in range(100)]),
        install_signal_handlers=False,
    )
    assert stats.frames == 1  # the in-flight frame finishes, then it stops


def test_frame_stride_skips_frames(settings, engine, enrolled, db):
    from raiku.config import CameraConfig

    camera = CameraConfig(name="strided", frame_stride=3, resize_long_edge=0)
    pipeline = make_pipeline(settings, camera, engine, enrolled, db)
    pipeline.run(
        SyntheticSource([synthetic_frame(ALICE_FACE) for _ in range(9)]),
        install_signal_handlers=False,
    )
    assert pipeline.stats.frames == 3


def test_test_faces_are_distinct_identities(engine):
    """Guard: synthetic identities wrap, so the faces used here must not collide.

    If someone adds a face constant that happens to be congruent to another
    modulo the identity range, the tests above would silently compare a person
    against themselves. Fail loudly here instead.
    """
    faces = [ALICE_FACE, BOB_FACE, STRANGER_FACE]
    embeddings = [engine.detect(synthetic_frame(f))[0].embedding for f in faces]
    for i, a in enumerate(embeddings):
        for b in embeddings[i + 1 :]:
            assert float(a @ b) < 0.3, "two test faces decode to the same identity"
