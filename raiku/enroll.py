"""Enrolment: turn photographs of a person into searchable face templates.

Layout expected under the enrol directory::

    data/enroll/
      E001/           <- the employee_code
        front.jpg
        left.jpg
        right.jpg

Enrol 3-5 images per person covering the angles and lighting the camera
actually sees. One straight-on studio portrait generalises badly to a camera
mounted above a doorway.
"""

from __future__ import annotations

import logging
from dataclasses import dataclass, field
from pathlib import Path

import cv2

from raiku.db import Database
from raiku.gallery import Gallery
from raiku.recognition.base import FaceEngine

logger = logging.getLogger(__name__)

IMAGE_SUFFIXES = {".jpg", ".jpeg", ".png", ".bmp", ".webp"}


@dataclass
class EnrolmentResult:
    employee_code: str
    accepted: int = 0
    skipped: list[tuple[str, str]] = field(default_factory=list)

    @property
    def ok(self) -> bool:
        return self.accepted > 0


def enrol_images(
    db: Database,
    engine: FaceEngine,
    employee_code: str,
    image_dir: Path,
    replace: bool = True,
) -> EnrolmentResult:
    """Build templates for one employee from every image in ``image_dir``."""
    employee = db.get_employee(employee_code)
    if employee is None:
        raise ValueError(
            f"no employee with code {employee_code!r} — add them first "
            f"(raiku employee add --code {employee_code} --name ...)"
        )

    result = EnrolmentResult(employee_code=employee_code)
    images = sorted(
        p for p in image_dir.iterdir() if p.suffix.lower() in IMAGE_SUFFIXES
    ) if image_dir.is_dir() else []

    if not images:
        result.skipped.append((str(image_dir), "no images found"))
        return result

    if replace:
        removed = db.clear_templates(employee.id)
        if removed:
            logger.info("Replaced %d existing template(s) for %s", removed, employee_code)

    for path in images:
        frame = cv2.imread(str(path))
        if frame is None:
            result.skipped.append((path.name, "unreadable image"))
            continue

        faces = engine.detect(frame)
        if not faces:
            result.skipped.append((path.name, "no face detected"))
            continue
        if len(faces) > 1:
            # Ambiguous: enrolling the wrong face here poisons every future
            # match for this person, so refuse rather than guess.
            result.skipped.append((path.name, f"{len(faces)} faces — use a solo photo"))
            continue

        db.add_template(employee.id, faces[0].embedding, source_image=path.name)
        result.accepted += 1

    logger.info(
        "Enrolled %s: %d accepted, %d skipped",
        employee_code,
        result.accepted,
        len(result.skipped),
    )
    return result


def rebuild_gallery(db: Database, gallery_path: Path) -> Gallery:
    """Rebuild the gallery file from every active employee's templates."""
    gallery = Gallery.from_templates(db.load_templates(active_only=True))
    gallery.save(gallery_path)
    return gallery
