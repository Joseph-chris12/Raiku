"""Integration checks against the real InsightFace model.

Skipped by default: these download ~300MB of weights on first run. Enable with

    RAIKU_REAL_MODEL=1 pytest tests/test_real_model.py -v

They exist because the dummy engine cannot tell you whether the *threshold* is
sane. These use the sample faces bundled with insightface to confirm that a
genuine match scores far above the threshold and strangers fall far below it.
"""

from __future__ import annotations

import os
from datetime import date, datetime
from pathlib import Path

import cv2
import pytest

pytestmark = pytest.mark.skipif(
    os.environ.get("RAIKU_REAL_MODEL") != "1",
    reason="set RAIKU_REAL_MODEL=1 to run (downloads model weights)",
)

SAMPLES = Path(cv2.__file__).parent.parent / "insightface" / "data" / "images"


def _require_samples() -> Path:
    if not SAMPLES.is_dir():
        pytest.skip(f"insightface sample images not found at {SAMPLES}")
    return SAMPLES


@pytest.fixture(scope="module")
def real_engine():
    from raiku.config import DetectionConfig
    from raiku.recognition import build_engine

    # CPU here so the test is runnable anywhere; production uses CUDA.
    return build_engine(
        DetectionConfig(backend="insightface", providers=["CPUExecutionProvider"])
    )


@pytest.fixture(scope="module")
def portrait():
    """A single face, framed with margin the way an enrolment photo should be."""
    img = cv2.imread(str(_require_samples() / "Tom_Hanks_54745.png"))
    # The bundled file is a tight 112px crop; SCRFD needs context around a face,
    # so pad it into something resembling a real photograph.
    pad = int(max(img.shape[:2]) * 0.6)
    return cv2.copyMakeBorder(img, pad, pad, pad, pad, cv2.BORDER_REPLICATE)


@pytest.fixture(scope="module")
def group_photo():
    return cv2.imread(str(_require_samples() / "t1.jpg"))


def test_detects_every_face_in_a_group(real_engine, group_photo):
    faces = real_engine.detect(group_photo)
    assert len(faces) >= 5
    # Largest first, so the nearest person is handled before distant ones.
    assert [f.size_px for f in faces] == sorted(
        (f.size_px for f in faces), reverse=True
    )


def test_embeddings_are_unit_length(real_engine, portrait):
    import numpy as np

    face = real_engine.detect(portrait)[0]
    assert np.linalg.norm(face.embedding) == pytest.approx(1.0, abs=1e-4)


def test_tight_crop_without_margin_is_not_detected(real_engine):
    """Documents why enrolment photos need margin around the face."""
    tight = cv2.imread(str(_require_samples() / "Tom_Hanks_54745.png"))
    assert real_engine.detect(tight) == []


def test_same_face_matches_itself_strongly(real_engine, portrait, tmp_path):
    from raiku.db import Database
    from raiku.enroll import enrol_images, rebuild_gallery

    photos = tmp_path / "photos"
    photos.mkdir()
    cv2.imwrite(str(photos / "front.jpg"), portrait)

    with Database(tmp_path / "db.sqlite3") as db:
        db.add_employee("E001", "Sample Person")
        assert enrol_images(db, real_engine, "E001", photos).accepted == 1
        gallery = rebuild_gallery(db, tmp_path / "gallery.npz")

    probe = real_engine.detect(portrait)[0].embedding
    result = gallery.match(probe, threshold=0.38, margin=0.05)
    assert result.matched
    # A genuine match should be nowhere near the threshold.
    assert result.similarity > 0.9


def test_strangers_score_far_below_the_threshold(
    real_engine, portrait, group_photo, tmp_path
):
    """The configured threshold must leave a wide gap, not a hair's breadth."""
    from raiku.db import Database
    from raiku.enroll import rebuild_gallery

    with Database(tmp_path / "db.sqlite3") as db:
        employee = db.add_employee("E001", "Sample Person")
        db.add_template(employee.id, real_engine.detect(portrait)[0].embedding)
        gallery = rebuild_gallery(db, tmp_path / "gallery.npz")

    scores = [
        gallery.match(f.embedding, threshold=0.38, margin=0.05)
        for f in real_engine.detect(group_photo)
    ]
    assert scores, "no faces found in the group photo"
    assert not any(s.matched for s in scores)
    assert max(s.similarity for s in scores) < 0.3


def test_end_to_end_records_attendance(real_engine, portrait, tmp_path):
    """Enrol a real face, play a real video, get a real attendance row."""
    from raiku.config import CameraConfig, DetectionConfig, Settings
    from raiku.db import Database
    from raiku.enroll import rebuild_gallery
    from raiku.pipeline import AttendancePipeline
    from raiku.video import VideoSource

    settings = Settings(detection=DetectionConfig(backend="insightface"))
    settings.attendance.snapshot_dir = tmp_path / "snapshots"

    clip = tmp_path / "gate.mp4"
    height, width = portrait.shape[:2]
    writer = cv2.VideoWriter(
        str(clip), cv2.VideoWriter_fourcc(*"mp4v"), 10, (width, height)
    )
    for _ in range(12):
        writer.write(portrait)
    writer.release()

    with Database(tmp_path / "db.sqlite3") as db:
        employee = db.add_employee("E001", "Sample Person")
        db.add_employee("E002", "Absent Person")
        db.add_template(employee.id, real_engine.detect(portrait)[0].embedding)
        gallery = rebuild_gallery(db, tmp_path / "gallery.npz")

        camera = CameraConfig(name="gate", frame_stride=1, resize_long_edge=0)
        pipeline = AttendancePipeline(settings, camera, real_engine, gallery, db)
        arrival = datetime(2026, 9, 14, 8, 30)
        with VideoSource(str(clip)) as source:
            for frame in source.frames():
                pipeline.process_frame(frame, now=arrival)

        assert pipeline.stats.recorded == 1
        rows = {r.employee_code: r for r in db.attendance_for_date(date(2026, 9, 14))}

    assert rows["E001"].first_seen == arrival
    assert str(rows["E002"].status) == "absent"
