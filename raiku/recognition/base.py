"""The contract every face backend implements."""

from __future__ import annotations

from dataclasses import dataclass
from typing import Protocol, runtime_checkable

import numpy as np

# ArcFace (buffalo_l) produces 512-d embeddings.
EMBEDDING_DIM = 512


@dataclass(frozen=True)
class FaceDetection:
    """One face found in one frame."""

    # (x1, y1, x2, y2) in pixels of the frame that was analysed.
    bbox: tuple[int, int, int, int]
    # Detector confidence, 0-1.
    score: float
    # L2-normalised embedding, so a dot product is the cosine similarity.
    embedding: np.ndarray

    @property
    def width(self) -> int:
        return self.bbox[2] - self.bbox[0]

    @property
    def height(self) -> int:
        return self.bbox[3] - self.bbox[1]

    @property
    def size_px(self) -> int:
        """Longest edge of the box — used to reject faces too far from the camera."""
        return max(self.width, self.height)

    def crop(self, frame: np.ndarray, pad: float = 0.2) -> np.ndarray:
        """Cut this face out of ``frame``, with ``pad`` fraction of margin."""
        h, w = frame.shape[:2]
        x1, y1, x2, y2 = self.bbox
        px, py = int(self.width * pad), int(self.height * pad)
        return frame[
            max(0, y1 - py) : min(h, y2 + py),
            max(0, x1 - px) : min(w, x2 + px),
        ]


@runtime_checkable
class FaceEngine(Protocol):
    """Detects faces and embeds them in one pass."""

    def detect(self, frame: np.ndarray) -> list[FaceDetection]:
        """Return every usable face in a BGR frame, largest first."""
        ...


def l2_normalise(vec: np.ndarray) -> np.ndarray:
    """Scale to unit length so dot products are cosine similarities."""
    vec = np.asarray(vec, dtype=np.float32).ravel()
    norm = float(np.linalg.norm(vec))
    if norm == 0.0:
        return vec
    return vec / norm
