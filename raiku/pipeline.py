"""The recognition loop: frames in, attendance rows out.

    frames -> detect+embed -> gallery match -> track votes -> attendance

Everything the loop needs is injected, so the same code runs against a live
RTSP camera and against synthetic frames in a test.
"""

from __future__ import annotations

import logging
import signal
import time
from dataclasses import dataclass, field
from datetime import datetime
from pathlib import Path
from types import FrameType

import cv2
import numpy as np

from raiku.attendance import Status, grade_arrival, is_within_cooldown, resolve_shift
from raiku.config import CameraConfig, Settings
from raiku.db import Database
from raiku.gallery import Gallery
from raiku.recognition.base import FaceEngine
from raiku.tracker import FaceTracker
from raiku.video import resize_long_edge

logger = logging.getLogger(__name__)


@dataclass
class FaceOutcome:
    """What happened to one face in one frame — enough to render it."""

    bbox: tuple[int, int, int, int]
    similarity: float
    employee_id: int | None = None
    employee_code: str | None = None
    employee_name: str | None = None
    # Votes this face's track has gathered, and how many it needs. Surfacing
    # this is what makes the "why hasn't it logged me yet" question answerable.
    votes: int = 0
    votes_required: int = 0
    # The track reached the vote threshold on this frame.
    confirmed: bool = False
    # An attendance row was actually written (not suppressed by cooldown).
    recorded: bool = False

    @property
    def known(self) -> bool:
        return self.employee_id is not None


@dataclass
class FrameResult:
    """Everything one frame produced."""

    # Dimensions of the frame that was analysed, after any resize. Bounding
    # boxes are in these coordinates, so a client can scale them to its canvas.
    width: int
    height: int
    faces: list[FaceOutcome] = field(default_factory=list)
    recorded: int = 0


@dataclass
class PipelineStats:
    frames: int = 0
    faces: int = 0
    matches: int = 0
    confirmations: int = 0
    recorded: int = 0
    suppressed_by_cooldown: int = 0
    started_at: float = field(default_factory=time.monotonic)

    @property
    def elapsed(self) -> float:
        return time.monotonic() - self.started_at

    @property
    def fps(self) -> float:
        return self.frames / self.elapsed if self.elapsed > 0 else 0.0

    def summary(self) -> str:
        return (
            f"{self.frames} frames in {self.elapsed:.1f}s ({self.fps:.1f} fps) | "
            f"faces={self.faces} matches={self.matches} "
            f"confirmed={self.confirmations} recorded={self.recorded} "
            f"cooldown-suppressed={self.suppressed_by_cooldown}"
        )


class AttendancePipeline:
    """Recognises faces on one camera and writes attendance."""

    def __init__(
        self,
        settings: Settings,
        camera: CameraConfig,
        engine: FaceEngine,
        gallery: Gallery,
        db: Database,
    ) -> None:
        self.settings = settings
        self.camera = camera
        self.engine = engine
        self.gallery = gallery
        self.db = db
        self.tracker = FaceTracker(
            iou_threshold=settings.recognition.track_iou,
            votes_required=settings.recognition.votes_required,
            ttl_seconds=settings.recognition.track_ttl_seconds,
        )
        self.stats = PipelineStats()
        self._employee_cache: dict[int, object] = {}
        self._stop = False

    def request_stop(self, *_: object) -> None:
        """Finish the current frame and shut down cleanly."""
        logger.info("Stop requested — finishing current frame")
        self._stop = True

    # ----- per-frame work --------------------------------------------------

    def process_frame(
        self, frame: np.ndarray, now: datetime | None = None
    ) -> FrameResult:
        """Run one frame end to end and describe what happened to each face."""
        now = now or datetime.now()
        self.stats.frames += 1

        frame = resize_long_edge(frame, self.camera.resize_long_edge)
        height, width = frame.shape[:2]
        detections = self.engine.detect(frame)
        self.stats.faces += len(detections)

        rec = self.settings.recognition
        scored = []
        for det in detections:
            match = self.gallery.match(det.embedding, rec.match_threshold, rec.margin)
            if match.matched:
                self.stats.matches += 1
            scored.append((det.bbox, match))

        # Votes are keyed off wall-clock seconds so track TTL means what it says.
        confirmed = self.tracker.update(scored, now=now.timestamp())
        self.stats.confirmations += len(confirmed)
        confirmed_by_bbox = {c.bbox: c for c in confirmed}

        result = FrameResult(width=width, height=height)
        for det, (bbox, match) in zip(detections, scored, strict=True):
            outcome = FaceOutcome(
                bbox=bbox,
                similarity=match.similarity,
                votes_required=rec.votes_required,
            )

            track = self.tracker.track_for_bbox(bbox)
            leader = track.leader() if track else None
            if leader is not None:
                outcome.votes = leader[1]

            identity = confirmed_by_bbox.get(bbox)
            # A confirmed track is more authoritative than this single frame.
            employee_id = identity.employee_id if identity else match.employee_id
            if employee_id is not None:
                self._describe(outcome, employee_id)

            if identity is not None:
                outcome.confirmed = True
                outcome.recorded = self._record(
                    identity.employee_id, identity.similarity, now, det.crop(frame)
                )
                if outcome.recorded:
                    result.recorded += 1

            result.faces.append(outcome)
        return result

    def _describe(self, outcome: FaceOutcome, employee_id: int) -> None:
        """Attach the employee's identity to an outcome, via a small cache.

        Without the cache this is a database round trip per face per frame.
        """
        if employee_id not in self._employee_cache:
            self._employee_cache[employee_id] = self.db.get_employee_by_id(employee_id)
        employee = self._employee_cache[employee_id]
        outcome.employee_id = employee_id
        if employee is not None:
            outcome.employee_code = employee.employee_code
            outcome.employee_name = employee.name

    def _record(
        self,
        employee_id: int,
        similarity: float,
        now: datetime,
        crop: np.ndarray | None,
    ) -> bool:
        """Persist a confirmed sighting, unless it is inside the cooldown."""
        att = self.settings.attendance

        last = self.db.last_sighting_at(employee_id)
        if is_within_cooldown(last, now, att.cooldown_seconds):
            self.stats.suppressed_by_cooldown += 1
            logger.debug("Employee %d suppressed by cooldown", employee_id)
            return False

        shift = resolve_shift(att.shifts, now)
        if shift is None and not att.log_outside_shifts:
            logger.debug("Employee %d seen outside any shift — ignored", employee_id)
            return False

        snapshot = self._save_snapshot(employee_id, now, crop)
        self.db.add_sighting(
            employee_id=employee_id,
            camera=self.camera.name,
            location=self.camera.location,
            ts=now,
            similarity=similarity,
            snapshot_path=snapshot,
        )

        if shift is not None:
            self.db.upsert_attendance_day(
                employee_id, now, shift.name, grade_arrival(shift, now)
            )
        else:
            # Outside every shift: keep the audit trail, but do not grade the
            # day as present — that is a roster decision, not a camera one.
            self.db.upsert_attendance_day(employee_id, now, "", Status.PRESENT)

        self.stats.recorded += 1
        employee = self.db.get_employee_by_id(employee_id)
        logger.info(
            "Recorded %s (%s) at %s on %s [sim=%.3f]",
            employee.name if employee else f"id={employee_id}",
            employee.employee_code if employee else "?",
            now.strftime("%H:%M:%S"),
            self.camera.name,
            similarity,
        )
        return True

    def _save_snapshot(
        self, employee_id: int, now: datetime, crop: np.ndarray | None
    ) -> str:
        att = self.settings.attendance
        if not att.save_snapshots or crop is None or crop.size == 0:
            return ""
        day_dir = Path(att.snapshot_dir) / now.date().isoformat()
        day_dir.mkdir(parents=True, exist_ok=True)
        path = day_dir / f"{employee_id}_{now.strftime('%H%M%S')}.jpg"
        try:
            cv2.imwrite(str(path), crop)
        except Exception:
            # A snapshot is a nice-to-have; never lose an attendance row over it.
            logger.exception("Could not write snapshot %s", path)
            return ""
        return str(path)

    # ----- the loop --------------------------------------------------------

    def run(self, source, install_signal_handlers: bool = True) -> PipelineStats:
        """Consume ``source`` until it ends or a stop is requested."""
        if install_signal_handlers:
            self._install_signal_handlers()

        if self.gallery.is_empty:
            logger.warning(
                "Gallery is empty — nobody is enrolled, so nothing will be recognised"
            )

        logger.info(
            "Watching camera %r (%s) — %d enrolled template(s)",
            self.camera.name,
            self.camera.location,
            len(self.gallery),
        )
        try:
            for frame in source.frames(stride=self.camera.frame_stride):
                self.process_frame(frame)
                if self._stop:
                    break
        except KeyboardInterrupt:  # pragma: no cover - interactive only
            logger.info("Interrupted")
        logger.info("Stopped: %s", self.stats.summary())
        return self.stats

    def _install_signal_handlers(self) -> None:
        def handler(signum: int, _frame: FrameType | None) -> None:
            self.request_stop()

        for sig in (signal.SIGINT, signal.SIGTERM):
            try:
                signal.signal(sig, handler)
            except ValueError:  # pragma: no cover - not on the main thread
                logger.debug("Could not install handler for %s", sig)
