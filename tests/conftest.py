"""Shared fixtures.

Every test runs against the dummy engine and a temporary SQLite file, so the
suite needs no GPU, no camera and no model download.
"""

from __future__ import annotations

from datetime import date, datetime
from pathlib import Path

import pytest

from raiku.config import CameraConfig, DetectionConfig, Settings, ShiftConfig
from raiku.db import Database
from raiku.recognition.dummy import DummyEngine

# A Monday, so the default weekday shift applies.
MONDAY = date(2026, 9, 14)
SATURDAY = date(2026, 9, 19)


def at(hour: int, minute: int = 0, second: int = 0, day: date = MONDAY) -> datetime:
    return datetime.combine(day, datetime.min.time()).replace(
        hour=hour, minute=minute, second=second
    )


@pytest.fixture
def settings(tmp_path: Path) -> Settings:
    s = Settings(detection=DetectionConfig(backend="dummy"))
    s.storage.db_path = tmp_path / "db" / "test.sqlite3"
    s.storage.gallery_path = tmp_path / "gallery.npz"
    s.storage.enroll_dir = tmp_path / "enroll"
    s.attendance.snapshot_dir = tmp_path / "snapshots"
    s.attendance.save_snapshots = False
    return s


@pytest.fixture
def db(settings: Settings) -> Database:
    with Database(settings.storage.db_path) as database:
        yield database


@pytest.fixture
def engine() -> DummyEngine:
    return DummyEngine()


@pytest.fixture
def camera() -> CameraConfig:
    # No striding or resizing, so tests control exactly what the pipeline sees.
    return CameraConfig(name="test-gate", frame_stride=1, resize_long_edge=0)


@pytest.fixture
def shift() -> ShiftConfig:
    return ShiftConfig()
