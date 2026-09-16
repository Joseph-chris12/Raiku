"""The enrolled-face gallery and the matcher that searches it.

Every enrolled template is one row of a normalised (N, 512) matrix, so
matching a face is a single matrix-vector product — fast enough that the
gallery is never the bottleneck, even with thousands of staff.
"""

from __future__ import annotations

import logging
from dataclasses import dataclass
from pathlib import Path

import numpy as np

from raiku.recognition.base import EMBEDDING_DIM, l2_normalise

logger = logging.getLogger(__name__)


@dataclass(frozen=True)
class MatchResult:
    """The outcome of searching the gallery for one embedding."""

    employee_id: int | None
    similarity: float
    # Best score achieved by a *different* employee. The gap between this and
    # ``similarity`` is what tells a confident match from a coin-flip between
    # two lookalikes.
    runner_up: float

    @property
    def matched(self) -> bool:
        return self.employee_id is not None

    @property
    def margin(self) -> float:
        return self.similarity - self.runner_up


class Gallery:
    """Enrolled embeddings, searchable by cosine similarity.

    An employee may have several templates (different angles and lighting);
    their score is the best any of those templates achieves, which is what
    makes multi-angle enrolment worth doing.
    """

    def __init__(
        self,
        embeddings: np.ndarray | None = None,
        employee_ids: np.ndarray | None = None,
    ) -> None:
        if embeddings is None or len(embeddings) == 0:
            self.embeddings = np.zeros((0, EMBEDDING_DIM), dtype=np.float32)
            self.employee_ids = np.zeros((0,), dtype=np.int64)
        else:
            self.embeddings = np.asarray(embeddings, dtype=np.float32)
            self.employee_ids = np.asarray(employee_ids, dtype=np.int64)
            if len(self.embeddings) != len(self.employee_ids):
                raise ValueError(
                    f"{len(self.embeddings)} embeddings but "
                    f"{len(self.employee_ids)} employee ids"
                )

    def __len__(self) -> int:
        return len(self.embeddings)

    @property
    def is_empty(self) -> bool:
        return len(self) == 0

    @property
    def enrolled_employee_ids(self) -> list[int]:
        return sorted({int(i) for i in self.employee_ids})

    def match(self, embedding: np.ndarray, threshold: float, margin: float) -> MatchResult:
        """Find the best-matching employee, or none if the evidence is weak.

        A match is returned only when it clears ``threshold`` *and* beats the
        best other employee by ``margin``.
        """
        if self.is_empty:
            return MatchResult(None, 0.0, 0.0)

        # Both sides are unit length, so this product is the cosine similarity.
        sims = self.embeddings @ l2_normalise(embedding)

        best_idx = int(np.argmax(sims))
        best_id = int(self.employee_ids[best_idx])
        best_sim = float(sims[best_idx])

        other = sims[self.employee_ids != best_id]
        runner_up = float(other.max()) if other.size else 0.0

        if best_sim < threshold or (best_sim - runner_up) < margin:
            return MatchResult(None, best_sim, runner_up)
        return MatchResult(best_id, best_sim, runner_up)

    def save(self, path: Path) -> None:
        path.parent.mkdir(parents=True, exist_ok=True)
        np.savez_compressed(
            path, embeddings=self.embeddings, employee_ids=self.employee_ids
        )
        logger.info(
            "Saved gallery: %d templates for %d employees -> %s",
            len(self),
            len(self.enrolled_employee_ids),
            path,
        )

    @classmethod
    def load(cls, path: Path) -> Gallery:
        """Load a saved gallery, or an empty one if nobody is enrolled yet."""
        if not path.exists():
            logger.warning("No gallery at %s — nobody is enrolled yet", path)
            return cls()
        data = np.load(path)
        return cls(data["embeddings"], data["employee_ids"])

    @classmethod
    def from_templates(cls, templates: list[tuple[int, np.ndarray]]) -> Gallery:
        """Build from ``(employee_id, embedding)`` pairs."""
        if not templates:
            return cls()
        ids = np.array([t[0] for t in templates], dtype=np.int64)
        vecs = np.stack([l2_normalise(t[1]) for t in templates]).astype(np.float32)
        return cls(vecs, ids)
