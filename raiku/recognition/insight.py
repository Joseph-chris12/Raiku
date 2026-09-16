"""InsightFace backend: SCRFD detection + ArcFace embeddings."""

from __future__ import annotations

import logging

import numpy as np

from raiku.recognition.base import FaceDetection, l2_normalise

logger = logging.getLogger(__name__)


class InsightFaceEngine:
    """Wraps ``insightface.app.FaceAnalysis``.

    The model pack (``buffalo_l`` by default) downloads to ``~/.insightface``
    on first use, so the first run needs network access. Providers come from
    config: with ``CUDAExecutionProvider`` first, ONNX Runtime uses the GPU
    when it can and silently falls back to CPU when it can't.
    """

    def __init__(
        self,
        model_pack: str = "buffalo_l",
        det_size: int = 640,
        det_threshold: float = 0.5,
        min_face_px: int = 48,
        providers: list[str] | None = None,
    ) -> None:
        # Imported lazily: the dummy backend must work on machines where
        # insightface and onnxruntime aren't installed at all.
        from insightface.app import FaceAnalysis

        self.min_face_px = min_face_px
        self.det_threshold = det_threshold
        providers = providers or ["CUDAExecutionProvider", "CPUExecutionProvider"]

        self._app = FaceAnalysis(name=model_pack, providers=providers)
        self._app.prepare(ctx_id=0, det_size=(det_size, det_size), det_thresh=det_threshold)
        logger.info(
            "InsightFace ready (pack=%s, det_size=%d, providers=%s)",
            model_pack,
            det_size,
            providers,
        )

    def detect(self, frame: np.ndarray) -> list[FaceDetection]:
        faces = self._app.get(frame)
        out: list[FaceDetection] = []
        for f in faces:
            x1, y1, x2, y2 = (int(v) for v in f.bbox)
            det = FaceDetection(
                bbox=(x1, y1, x2, y2),
                score=float(f.det_score),
                # normed_embedding is already unit length, but normalising
                # again costs nothing and guards against backend changes.
                embedding=l2_normalise(f.normed_embedding),
            )
            # Distant faces embed poorly and are the main source of false
            # matches, so drop them before they reach the gallery.
            if det.size_px < self.min_face_px:
                continue
            out.append(det)

        out.sort(key=lambda d: d.size_px, reverse=True)
        return out
