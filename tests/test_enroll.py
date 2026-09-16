"""Enrolment: photographs on disk to searchable templates."""

from __future__ import annotations

import cv2
import numpy as np
import pytest

from raiku.enroll import enrol_images, rebuild_gallery
from raiku.recognition.dummy import synthetic_frame


@pytest.fixture
def enroll_dir(settings):
    path = settings.storage.enroll_dir / "E001"
    path.mkdir(parents=True)
    return path


def write_face(path, face_id):
    cv2.imwrite(str(path), synthetic_frame(face_id))


def test_enrols_every_photo(db, engine, enroll_dir):
    db.add_employee("E001", "Alice")
    for i, face in enumerate([11, 12, 13]):
        write_face(enroll_dir / f"angle{i}.jpg", face)

    result = enrol_images(db, engine, "E001", enroll_dir)
    assert result.accepted == 3
    assert result.ok
    assert len(db.load_templates()) == 3


def test_unknown_employee_is_rejected(db, engine, enroll_dir):
    with pytest.raises(ValueError, match="no employee with code"):
        enrol_images(db, engine, "E001", enroll_dir)


def test_empty_directory_reports_why(db, engine, enroll_dir):
    db.add_employee("E001", "Alice")
    result = enrol_images(db, engine, "E001", enroll_dir)
    assert not result.ok
    assert "no images found" in result.skipped[0][1]


def test_missing_directory_is_not_a_crash(db, engine, settings):
    db.add_employee("E001", "Alice")
    result = enrol_images(db, engine, "E001", settings.storage.enroll_dir / "nope")
    assert not result.ok


def test_photo_without_a_face_is_skipped(db, engine, enroll_dir):
    db.add_employee("E001", "Alice")
    write_face(enroll_dir / "good.jpg", 11)
    cv2.imwrite(str(enroll_dir / "blank.jpg"), np.zeros((480, 640, 3), np.uint8))

    result = enrol_images(db, engine, "E001", enroll_dir)
    assert result.accepted == 1
    assert result.skipped == [("blank.jpg", "no face detected")]


def test_unreadable_file_is_skipped(db, engine, enroll_dir):
    db.add_employee("E001", "Alice")
    (enroll_dir / "broken.jpg").write_text("this is not an image")

    result = enrol_images(db, engine, "E001", enroll_dir)
    assert result.skipped == [("broken.jpg", "unreadable image")]


def test_non_image_files_are_ignored(db, engine, enroll_dir):
    db.add_employee("E001", "Alice")
    write_face(enroll_dir / "face.jpg", 11)
    (enroll_dir / "notes.txt").write_text("ignore me")

    assert enrol_images(db, engine, "E001", enroll_dir).accepted == 1


def test_re_enrolment_replaces_old_templates(db, engine, enroll_dir):
    """Re-running enrolment should not stack duplicates."""
    db.add_employee("E001", "Alice")
    write_face(enroll_dir / "a.jpg", 11)

    enrol_images(db, engine, "E001", enroll_dir)
    enrol_images(db, engine, "E001", enroll_dir)
    assert len(db.load_templates()) == 1


def test_append_keeps_existing_templates(db, engine, enroll_dir):
    db.add_employee("E001", "Alice")
    write_face(enroll_dir / "a.jpg", 11)

    enrol_images(db, engine, "E001", enroll_dir)
    enrol_images(db, engine, "E001", enroll_dir, replace=False)
    assert len(db.load_templates()) == 2


def test_rebuild_gallery_round_trip(db, engine, enroll_dir, settings):
    db.add_employee("E001", "Alice")
    write_face(enroll_dir / "a.jpg", 11)
    enrol_images(db, engine, "E001", enroll_dir)

    gallery = rebuild_gallery(db, settings.storage.gallery_path)
    assert settings.storage.gallery_path.exists()

    probe = engine.detect(synthetic_frame(11))[0].embedding
    assert gallery.match(probe, 0.38, 0.05).employee_id == db.get_employee("E001").id


def test_enrolment_faces_are_distinct_identities(engine):
    """Guard against the synthetic identity range wrapping onto itself."""
    embeddings = [engine.detect(synthetic_frame(f))[0].embedding for f in (11, 12, 13)]
    for i, a in enumerate(embeddings):
        for b in embeddings[i + 1 :]:
            assert float(a @ b) < 0.3
