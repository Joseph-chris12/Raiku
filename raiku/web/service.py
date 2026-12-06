"""Shared state behind the web app.

One engine, one gallery and one pipeline live for the process lifetime. The
engine takes seconds to load and holds hundreds of megabytes, so it is built
once and lazily — importing the app must not pay for it.

Everything that touches the pipeline runs under a single lock. Recognition is
CPU-bound and serialised anyway, and it keeps the shared SQLite connection and
the tracker's state safe from FastAPI's threadpool.
"""

from __future__ import annotations

import base64
import binascii
import logging
import threading
from datetime import datetime

import cv2
import numpy as np

from raiku.config import CameraConfig, Settings
from raiku.db import Database
from raiku.enroll import rebuild_gallery
from raiku.gallery import Gallery
from raiku.pipeline import AttendancePipeline, FrameResult
from raiku.recognition.base import FaceDetection, FaceEngine

logger = logging.getLogger(__name__)


class ImageError(ValueError):
    """The browser sent something that is not a usable image."""


def decode_image(payload: str, max_bytes: int) -> np.ndarray:
    """Decode a data URL or bare base64 string into a BGR frame."""
    if not payload:
        raise ImageError("Tidak ada gambar yang dikirim.")

    if payload.startswith("data:"):
        _, _, payload = payload.partition(",")

    # Base64 inflates by 4/3; check before allocating the decoded buffer.
    if len(payload) > max_bytes * 4 // 3:
        raise ImageError("Gambar terlalu besar.")

    try:
        raw = base64.b64decode(payload, validate=True)
    except (binascii.Error, ValueError) as exc:
        raise ImageError("Gambar bukan base64 yang valid.") from exc

    if len(raw) > max_bytes:
        raise ImageError("Gambar terlalu besar.")

    frame = cv2.imdecode(np.frombuffer(raw, dtype=np.uint8), cv2.IMREAD_COLOR)
    if frame is None:
        raise ImageError("Gambar tidak bisa dibaca.")
    return frame


class RecognitionService:
    """Owns the engine, the gallery and the live pipeline."""

    def __init__(self, settings: Settings, engine: FaceEngine | None = None) -> None:
        self.settings = settings
        self.lock = threading.RLock()
        self._engine = engine
        # Shared across the threadpool; every use is under self.lock.
        self.db = Database(settings.storage.db_path, check_same_thread=False)
        self.gallery = Gallery.load(settings.storage.gallery_path)
        self.camera = CameraConfig(
            name=settings.web.camera_name,
            location=settings.web.location,
            frame_stride=1,
            resize_long_edge=settings.web.resize_long_edge,
        )
        self._pipeline: AttendancePipeline | None = None

    @property
    def engine(self) -> FaceEngine:
        """Build the face engine on first use."""
        if self._engine is None:
            from raiku.recognition import build_engine

            logger.info("Loading face engine (%s)...", self.settings.detection.backend)
            self._engine = build_engine(self.settings.detection)
        return self._engine

    @property
    def pipeline(self) -> AttendancePipeline:
        if self._pipeline is None:
            self._pipeline = AttendancePipeline(
                self.settings, self.camera, self.engine, self.gallery, self.db
            )
        return self._pipeline

    def close(self) -> None:
        self.db.close()

    # ----- operations ------------------------------------------------------

    def detect_single_face(self, frame: np.ndarray) -> FaceDetection:
        """Find exactly one usable face, or explain what is wrong.

        Enrolling the wrong face poisons every future match for that person,
        so anything ambiguous is refused rather than guessed at.
        """
        faces = self.engine.detect(frame)
        if not faces:
            raise ImageError(
                "Wajah tidak ditemukan. Cari tempat yang lebih terang "
                "dan dekatkan wajah sampai memenuhi bingkai."
            )
        if len(faces) > 1:
            raise ImageError(
                f"Ada {len(faces)} wajah di kamera. Pastikan hanya kamu yang terlihat."
            )
        return faces[0]

    def capture_template(self, employee_id: int, frame: np.ndarray, label: str) -> dict:
        """Validate a registration shot and store it as a face template."""
        with self.lock:
            face = self.detect_single_face(frame)
            self.db.add_template(employee_id, face.embedding, source_image=label)
            count = self.db.template_counts().get(employee_id, 0)
        return {
            "bbox": list(face.bbox),
            "score": round(face.score, 3),
            "size_px": face.size_px,
            "width": frame.shape[1],
            "height": frame.shape[0],
            "templates": count,
        }

    def reload_gallery(self) -> Gallery:
        """Rebuild the gallery from the database and swap it into the pipeline."""
        with self.lock:
            self.gallery = rebuild_gallery(self.db, self.settings.storage.gallery_path)
            if self._pipeline is not None:
                self._pipeline.gallery = self.gallery
                # Identities change meaning after a rebuild; drop stale tracks
                # so nobody is confirmed against the previous gallery.
                self._pipeline.tracker.tracks.clear()
                self._pipeline._employee_cache.clear()
        return self.gallery

    def recognise(self, frame: np.ndarray, now: datetime | None = None) -> FrameResult:
        with self.lock:
            return self.pipeline.process_frame(frame, now=now)
