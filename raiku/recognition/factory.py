"""Builds the face engine named in config."""

from __future__ import annotations

from raiku.config import DetectionConfig
from raiku.recognition.base import FaceEngine


def build_engine(cfg: DetectionConfig) -> FaceEngine:
    if cfg.backend == "dummy":
        from raiku.recognition.dummy import DummyEngine

        return DummyEngine(min_face_px=cfg.min_face_px)

    if cfg.backend == "insightface":
        from raiku.recognition.insight import InsightFaceEngine

        return InsightFaceEngine(
            model_pack=cfg.model_pack,
            det_size=cfg.det_size,
            det_threshold=cfg.det_threshold,
            min_face_px=cfg.min_face_px,
            providers=cfg.providers,
        )

    raise ValueError(f"unknown detection backend: {cfg.backend!r}")
