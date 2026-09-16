"""Gallery matching: the decision that assigns a face to a person."""

from __future__ import annotations

import numpy as np
import pytest

from raiku.gallery import Gallery
from raiku.recognition.base import EMBEDDING_DIM
from raiku.recognition.dummy import _embedding_for_identity as embedding_for

THRESHOLD = 0.38
MARGIN = 0.05


def test_empty_gallery_never_matches():
    result = Gallery().match(embedding_for(1), THRESHOLD, MARGIN)
    assert not result.matched
    assert result.similarity == 0.0


def test_matches_enrolled_employee():
    gallery = Gallery.from_templates([(7, embedding_for(1)), (8, embedding_for(2))])
    result = gallery.match(embedding_for(1), THRESHOLD, MARGIN)
    assert result.employee_id == 7
    assert result.similarity == pytest.approx(1.0, abs=1e-5)


def test_rejects_unenrolled_stranger():
    gallery = Gallery.from_templates([(7, embedding_for(1))])
    assert not gallery.match(embedding_for(999), THRESHOLD, MARGIN).matched


def test_rejects_when_below_threshold():
    """A weak best match is no match, however far ahead of the runner-up."""
    gallery = Gallery.from_templates([(7, embedding_for(1))])
    probe = embedding_for(1) * 0.5 + embedding_for(42) * 0.5
    result = gallery.match(probe, threshold=0.95, margin=0.0)
    assert not result.matched


def test_rejects_ambiguous_match_on_margin():
    """Two employees enrolled with the same face must not be guessed between."""
    shared = embedding_for(3)
    gallery = Gallery.from_templates([(1, shared), (2, shared)])
    result = gallery.match(shared, THRESHOLD, margin=0.05)
    assert not result.matched
    assert result.margin == pytest.approx(0.0, abs=1e-5)
    # With the margin check disabled it would have matched, so the margin is
    # what rejected it rather than a weak score.
    assert gallery.match(shared, THRESHOLD, margin=0.0).matched


def test_multiple_templates_use_best_angle():
    """Enrolling several angles should help, never hurt."""
    gallery = Gallery.from_templates(
        [(5, embedding_for(1)), (5, embedding_for(2)), (6, embedding_for(3))]
    )
    for face in (embedding_for(1), embedding_for(2)):
        assert gallery.match(face, THRESHOLD, MARGIN).employee_id == 5


def test_runner_up_ignores_other_templates_of_same_person():
    """A second template of the same person is not a competing identity."""
    gallery = Gallery.from_templates([(5, embedding_for(1)), (5, embedding_for(1))])
    result = gallery.match(embedding_for(1), THRESHOLD, MARGIN)
    assert result.employee_id == 5
    assert result.runner_up == 0.0


def test_save_and_load_round_trip(tmp_path):
    gallery = Gallery.from_templates([(1, embedding_for(1)), (2, embedding_for(2))])
    path = tmp_path / "nested" / "gallery.npz"
    gallery.save(path)

    loaded = Gallery.load(path)
    assert len(loaded) == 2
    assert loaded.enrolled_employee_ids == [1, 2]
    assert loaded.match(embedding_for(2), THRESHOLD, MARGIN).employee_id == 2


def test_load_missing_file_gives_empty_gallery(tmp_path):
    assert Gallery.load(tmp_path / "nope.npz").is_empty


def test_mismatched_lengths_rejected():
    with pytest.raises(ValueError, match="embeddings but"):
        Gallery(np.zeros((2, EMBEDDING_DIM), np.float32), np.array([1]))
