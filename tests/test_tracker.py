"""Tracking and vote aggregation — the guard against single-frame mistakes."""

from __future__ import annotations

import pytest

from raiku.gallery import MatchResult
from raiku.tracker import FaceTracker, iou

BOX = (100, 100, 200, 200)
NUDGED = (105, 103, 205, 203)   # same person, one step later
FAR = (400, 400, 500, 500)      # someone else entirely


def match(employee_id: int | None, similarity: float = 0.8) -> MatchResult:
    return MatchResult(employee_id, similarity, 0.1)


@pytest.mark.parametrize(
    "a, b, expected",
    [
        (BOX, BOX, 1.0),
        (BOX, FAR, 0.0),
        ((0, 0, 10, 10), (5, 0, 15, 10), pytest.approx(1 / 3)),
        ((0, 0, 0, 0), (0, 0, 10, 10), 0.0),  # degenerate box, no divide-by-zero
    ],
)
def test_iou(a, b, expected):
    assert iou(a, b) == expected


def test_single_frame_never_confirms():
    """One frame is not evidence — this is the whole point of voting."""
    tracker = FaceTracker(votes_required=3)
    assert tracker.update([(BOX, match(1))], now=0.0) == []


def test_confirms_after_enough_votes():
    tracker = FaceTracker(votes_required=3)
    assert tracker.update([(BOX, match(1))], now=0.0) == []
    assert tracker.update([(NUDGED, match(1))], now=0.1) == []

    confirmed = tracker.update([(NUDGED, match(1))], now=0.2)
    assert [c.employee_id for c in confirmed] == [1]


def test_confirms_only_once_per_track():
    """Someone lingering in view must not produce a row per frame."""
    tracker = FaceTracker(votes_required=2)
    total = sum(
        len(tracker.update([(BOX, match(1))], now=i * 0.1)) for i in range(20)
    )
    assert total == 1


def test_unmatched_faces_never_confirm():
    """An unrecognised visitor accumulates no votes."""
    tracker = FaceTracker(votes_required=2)
    for i in range(10):
        assert tracker.update([(BOX, match(None))], now=i * 0.1) == []
    assert tracker.tracks[1].votes == {}


def test_majority_wins_over_occasional_misread():
    """A stray wrong match should not beat a consistent correct one."""
    tracker = FaceTracker(votes_required=3)
    sequence = [1, 2, 1, 1]  # frame 2 misreads
    confirmed = []
    for i, employee_id in enumerate(sequence):
        confirmed += tracker.update([(BOX, match(employee_id))], now=i * 0.1)
    assert [c.employee_id for c in confirmed] == [1]


def test_confirmation_reports_best_similarity_seen():
    tracker = FaceTracker(votes_required=3)
    for i, sim in enumerate([0.55, 0.91, 0.62]):
        confirmed = tracker.update([(BOX, match(1, sim))], now=i * 0.1)
    assert confirmed[0].similarity == pytest.approx(0.91)


def test_separate_people_get_separate_tracks():
    tracker = FaceTracker(votes_required=2)
    for i in range(2):
        confirmed = tracker.update(
            [(BOX, match(1)), (FAR, match(2))], now=i * 0.1
        )
    assert sorted(c.employee_id for c in confirmed) == [1, 2]
    assert len(tracker.tracks) == 2


def test_low_overlap_starts_a_new_track():
    tracker = FaceTracker(iou_threshold=0.5, votes_required=99)
    tracker.update([(BOX, match(1))], now=0.0)
    tracker.update([(FAR, match(1))], now=0.1)
    assert len(tracker.tracks) == 2


def test_tracks_expire_after_ttl():
    tracker = FaceTracker(votes_required=99, ttl_seconds=3.0)
    tracker.update([(BOX, match(1))], now=0.0)
    assert len(tracker.tracks) == 1

    tracker.expire(now=10.0)
    assert tracker.tracks == {}


def test_returning_after_expiry_is_a_fresh_track():
    """Leaving and coming back later should be able to clock in again."""
    tracker = FaceTracker(votes_required=1, ttl_seconds=3.0)
    first = tracker.update([(BOX, match(1))], now=0.0)
    second = tracker.update([(BOX, match(1))], now=100.0)
    assert len(first) == 1 and len(second) == 1
    assert first[0].track_id != second[0].track_id
