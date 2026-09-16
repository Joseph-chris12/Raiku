"""A deterministic stand-in for the real model.

Lets the whole pipeline — matching, tracking, attendance rules, storage — be
tested without a GPU, a camera, or a 300MB model download. A synthetic frame
carries an identity as a solid grey patch; the engine reads that value back
and turns it into a stable embedding, so the "same person" always embeds
identically.

The encoding survives a round trip through JPEG and MP4, which the tests do.
MP4 is the demanding one: encoding BGR to YUV420 clamps to limited range
(16-235), which shifts a flat patch down by a consistent 4-5 levels. So
identities are spaced ``_STEP`` = 16 apart and decoding snaps to the nearest
valid level — an offset of 5 cannot reach the halfway point of 8, so it always
decodes back to the identity that was encoded.
"""

from __future__ import annotations

import numpy as np

from raiku.recognition.base import EMBEDDING_DIM, FaceDetection, l2_normalise

# Below this, a pixel is background rather than face. Set under _BASE minus
# the worst codec shift, so the darkest patch is never mistaken for backdrop.
_NOISE_FLOOR = 24
# Darkest patch used, kept clear of the noise floor.
_BASE = 48
# Gap between neighbouring identities. Must exceed twice the worst codec
# shift (~5), so nearest-level decoding cannot pick the wrong neighbour.
_STEP = 16
# Identities wrap here to keep the brightest patch inside the 8-bit range.
_MAX_IDENTITIES = 13


def _level_for_identity(identity: int) -> int:
    return _BASE + (identity % _MAX_IDENTITIES) * _STEP


def _embedding_for_identity(identity: int) -> np.ndarray:
    """A stable, well-separated embedding for a synthetic identity."""
    rng = np.random.default_rng(seed=abs(int(identity)))
    return l2_normalise(rng.normal(size=EMBEDDING_DIM))


def synthetic_frame(
    identity: int,
    size: tuple[int, int] = (480, 640),
    bbox: tuple[int, int, int, int] = (200, 120, 360, 320),
) -> np.ndarray:
    """Build a frame containing one synthetic 'face' for ``identity``."""
    frame = np.zeros((size[0], size[1], 3), dtype=np.uint8)
    x1, y1, x2, y2 = bbox
    frame[y1:y2, x1:x2] = _level_for_identity(identity)
    return frame


class DummyEngine:
    """Finds the grey patch in a synthetic frame and recovers its identity."""

    def __init__(self, min_face_px: int = 0) -> None:
        self.min_face_px = min_face_px

    def detect(self, frame: np.ndarray) -> list[FaceDetection]:
        mask = frame.max(axis=2) > _NOISE_FLOOR
        if not mask.any():
            return []

        ys, xs = np.nonzero(mask)
        bbox = (int(xs.min()), int(ys.min()), int(xs.max()) + 1, int(ys.max()) + 1)

        # The median ignores the compression artefacts that collect at the
        # patch edges; the interior is flat and dominates.
        level = float(np.median(frame[mask][:, 0]))
        identity = int(round((level - _BASE) / _STEP)) % _MAX_IDENTITIES

        det = FaceDetection(
            bbox=bbox, score=0.99, embedding=_embedding_for_identity(identity)
        )
        if det.size_px < self.min_face_px:
            return []
        return [det]
