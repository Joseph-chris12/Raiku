"""Track faces across frames and only trust an identity once it repeats.

A single frame is never enough. A face at an angle, half-lit or motion-blurred
can match the wrong person; the same face over several frames almost never
does. Each track therefore collects votes, and an identity is emitted once —
when it first reaches ``votes_required``.
"""

from __future__ import annotations

import itertools
import logging
from collections import Counter
from dataclasses import dataclass, field

from raiku.gallery import MatchResult

logger = logging.getLogger(__name__)

BBox = tuple[int, int, int, int]


def iou(a: BBox, b: BBox) -> float:
    """Intersection over union of two boxes."""
    ax1, ay1, ax2, ay2 = a
    bx1, by1, bx2, by2 = b

    ix1, iy1 = max(ax1, bx1), max(ay1, by1)
    ix2, iy2 = min(ax2, bx2), min(ay2, by2)
    iw, ih = max(0, ix2 - ix1), max(0, iy2 - iy1)
    intersection = iw * ih
    if intersection == 0:
        return 0.0

    area_a = max(0, ax2 - ax1) * max(0, ay2 - ay1)
    area_b = max(0, bx2 - bx1) * max(0, by2 - by1)
    union = area_a + area_b - intersection
    return intersection / union if union > 0 else 0.0


@dataclass
class ConfirmedIdentity:
    """A track has seen enough of one person to be believed."""

    track_id: int
    employee_id: int
    similarity: float
    bbox: BBox
    timestamp: float


@dataclass
class Track:
    """One face followed through time."""

    track_id: int
    bbox: BBox
    last_seen: float
    votes: Counter[int] = field(default_factory=Counter)
    # Best similarity seen for each candidate, so the emitted record carries
    # the strongest evidence rather than whichever frame crossed the line.
    best_similarity: dict[int, float] = field(default_factory=dict)
    # Set once this track has reported someone; stops one person standing in
    # view from producing a row per frame.
    confirmed_employee_id: int | None = None

    def record_vote(self, match: MatchResult) -> None:
        if match.employee_id is None:
            return
        self.votes[match.employee_id] += 1
        prev = self.best_similarity.get(match.employee_id, 0.0)
        self.best_similarity[match.employee_id] = max(prev, match.similarity)

    def leader(self) -> tuple[int, int] | None:
        """The most-voted employee and their vote count."""
        if not self.votes:
            return None
        employee_id, count = self.votes.most_common(1)[0]
        return employee_id, count


class FaceTracker:
    """Associates detections with tracks by IoU and aggregates their votes."""

    def __init__(
        self,
        iou_threshold: float = 0.3,
        votes_required: int = 3,
        ttl_seconds: float = 3.0,
    ) -> None:
        self.iou_threshold = iou_threshold
        self.votes_required = votes_required
        self.ttl_seconds = ttl_seconds
        self.tracks: dict[int, Track] = {}
        self._ids = itertools.count(1)

    def _new_track(self, bbox: BBox, now: float) -> Track:
        track = Track(track_id=next(self._ids), bbox=bbox, last_seen=now)
        self.tracks[track.track_id] = track
        return track

    def _assign(self, bbox: BBox, now: float) -> Track:
        """Continue the best-overlapping live track, or start a new one."""
        best_track, best_iou = None, 0.0
        for track in self.tracks.values():
            score = iou(track.bbox, bbox)
            if score > best_iou:
                best_track, best_iou = track, score

        if best_track is not None and best_iou >= self.iou_threshold:
            best_track.bbox = bbox
            best_track.last_seen = now
            return best_track
        return self._new_track(bbox, now)

    def track_for_bbox(self, bbox: BBox) -> Track | None:
        """The track currently sitting on ``bbox``.

        ``_assign`` writes the detection's box onto the track it continues, so
        an exact match identifies it. Used to surface vote progress in the UI.
        """
        for track in self.tracks.values():
            if track.bbox == bbox:
                return track
        return None

    def expire(self, now: float) -> None:
        """Forget tracks not seen for ``ttl_seconds``."""
        stale = [
            tid for tid, t in self.tracks.items() if now - t.last_seen > self.ttl_seconds
        ]
        for tid in stale:
            del self.tracks[tid]

    def update(
        self, detections: list[tuple[BBox, MatchResult]], now: float
    ) -> list[ConfirmedIdentity]:
        """Feed one frame's matches in; get back any newly confirmed people."""
        self.expire(now)

        confirmed: list[ConfirmedIdentity] = []
        for bbox, match in detections:
            track = self._assign(bbox, now)
            track.record_vote(match)

            if track.confirmed_employee_id is not None:
                continue

            leader = track.leader()
            if leader is None:
                continue
            employee_id, votes = leader
            if votes < self.votes_required:
                continue

            track.confirmed_employee_id = employee_id
            confirmed.append(
                ConfirmedIdentity(
                    track_id=track.track_id,
                    employee_id=employee_id,
                    similarity=track.best_similarity.get(employee_id, 0.0),
                    bbox=bbox,
                    timestamp=now,
                )
            )
            logger.debug(
                "Track %d confirmed employee %d after %d votes",
                track.track_id,
                employee_id,
                votes,
            )
        return confirmed
