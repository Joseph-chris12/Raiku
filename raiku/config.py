"""Configuration loading.

Settings come from (lowest to highest precedence):
  1. the defaults below
  2. a YAML file (``config.yaml`` by default, override with ``RAIKU_CONFIG``)
  3. environment variables prefixed with ``RAIKU_``, nested with ``__``
     (e.g. ``RAIKU_DETECTION__DET_SIZE=800``)
"""

from __future__ import annotations

import os
from datetime import time
from pathlib import Path
from typing import Any, Literal

import yaml
from pydantic import BaseModel, Field, field_validator, model_validator
from pydantic_settings import BaseSettings, SettingsConfigDict

DEFAULT_CONFIG_PATH = Path(os.environ.get("RAIKU_CONFIG", "config.yaml"))


class CameraConfig(BaseModel):
    """A single feed: a webcam index, an RTSP URL, or a video file.

    The same code path serves all three, so a video file today becomes an
    ``rtsp://`` URL later with no change beyond this config.
    """

    name: str = "gate"
    url: str | int = 0
    location: str = "main entrance"
    # Analyse every Nth frame. CCTV runs at 25fps but people walk slowly;
    # skipping keeps the GPU free without missing anyone.
    frame_stride: int = 3
    # Downscale the long edge before detection (0 = leave alone). 960 is
    # plenty for a 1080p feed and roughly halves detection time.
    resize_long_edge: int = 960
    enabled: bool = True

    @field_validator("url")
    @classmethod
    def _coerce_url(cls, v: Any) -> str | int:
        # YAML hands us "0" as a string; a bare number means a webcam index.
        if isinstance(v, str) and v.isdigit():
            return int(v)
        return v


class DetectionConfig(BaseModel):
    """Face detection and embedding."""

    backend: Literal["insightface", "dummy"] = "insightface"
    model_pack: str = "buffalo_l"
    # SCRFD input size. Larger sees smaller faces, at a cost in speed.
    det_size: int = 640
    det_threshold: float = 0.5
    # Ignore faces smaller than this (longest box edge, pixels). Tiny faces
    # at the end of a corridor yield noisy embeddings and false matches.
    min_face_px: int = 48
    # CUDA first with a CPU fallback: ONNX Runtime silently drops to the next
    # provider when CUDA is unavailable, so one config works on both the GPU
    # box and a laptop.
    providers: list[str] = Field(
        default_factory=lambda: ["CUDAExecutionProvider", "CPUExecutionProvider"]
    )


class RecognitionConfig(BaseModel):
    """Matching an embedding against the enrolled gallery."""

    # Cosine similarity above which a face counts as a match. ArcFace
    # embeddings from buffalo_l separate cleanly around 0.35-0.45: raise this
    # if strangers get matched, lower it if staff go unrecognised.
    match_threshold: float = 0.38
    # The best match must beat the best score of a *different* employee by
    # this margin, else the frame is ambiguous and gets dropped. Protects
    # against lookalikes and siblings.
    margin: float = 0.05
    # Frames of agreement before a track is committed to the database. The
    # single biggest accuracy win on CCTV footage — never trust one frame.
    votes_required: int = 3
    # A track is forgotten after this long without a sighting.
    track_ttl_seconds: float = 3.0
    # IoU above which a detection continues an existing track.
    track_iou: float = 0.3


class ShiftConfig(BaseModel):
    """A working window. Arrivals are graded against it."""

    name: str = "day"
    start: time = time(7, 0)
    end: time = time(19, 0)
    # Arriving after this (but before ``end``) counts as late.
    late_after: time = time(9, 15)
    # ISO weekdays the shift runs: 1 = Monday ... 7 = Sunday.
    weekdays: list[int] = Field(default_factory=lambda: [1, 2, 3, 4, 5])

    @field_validator("weekdays")
    @classmethod
    def _check_weekdays(cls, v: list[int]) -> list[int]:
        bad = sorted({d for d in v if d < 1 or d > 7})
        if bad:
            raise ValueError(f"weekdays must be 1-7 (Mon-Sun), got {bad}")
        return v

    @model_validator(mode="after")
    def _check_window(self) -> ShiftConfig:
        if self.start >= self.end:
            raise ValueError(
                f"shift {self.name!r}: start ({self.start}) must be before end ({self.end}); "
                "overnight shifts are not supported yet"
            )
        if not (self.start <= self.late_after <= self.end):
            raise ValueError(
                f"shift {self.name!r}: late_after ({self.late_after}) must fall "
                f"between start ({self.start}) and end ({self.end})"
            )
        return self

    def covers(self, t: time) -> bool:
        return self.start <= t <= self.end


class AttendanceConfig(BaseModel):
    shifts: list[ShiftConfig] = Field(default_factory=lambda: [ShiftConfig()])
    # Ignore repeat sightings of the same person within this many seconds, so
    # someone chatting by the door doesn't fill the sightings table.
    cooldown_seconds: int = 300
    # A day is only counted as attended once clock-out is this far past
    # clock-in. Stops a walk-past from registering as a workday.
    min_session_minutes: int = 5
    # Record sightings that fall outside every shift window (audit trail).
    log_outside_shifts: bool = True
    # Save the cropped face alongside each record, for manual verification.
    save_snapshots: bool = True
    snapshot_dir: Path = Path("data/snapshots")

    @field_validator("shifts")
    @classmethod
    def _at_least_one(cls, v: list[ShiftConfig]) -> list[ShiftConfig]:
        if not v:
            raise ValueError("at least one shift must be configured")
        return v


class StorageConfig(BaseModel):
    db_path: Path = Path("data/db/raiku.sqlite3")
    gallery_path: Path = Path("data/gallery.npz")
    enroll_dir: Path = Path("data/enroll")


class WebConfig(BaseModel):
    """The browser-based enrolment and live-test app."""

    # Loopback by default. This app has no authentication and handles
    # biometric data, so it must not be exposed to a network as it stands.
    host: str = "127.0.0.1"
    port: int = 8000
    # The camera name recorded against sightings made through the browser.
    camera_name: str = "web"
    location: str = "web kiosk"
    # Frames are downscaled to this before detection. Smaller is faster, and
    # a webcam at arm's length has a big face in frame anyway.
    resize_long_edge: int = 640
    # Reject oversized uploads before decoding them.
    max_upload_bytes: int = 8 * 1024 * 1024
    # Poses the registration page walks the user through. More angles enrolled
    # means better recognition from a camera that is not at eye level.
    capture_poses: list[str] = Field(
        default_factory=lambda: [
            "Look straight at the camera",
            "Turn your head slightly left",
            "Turn your head slightly right",
            "Tilt your chin down a little",
        ]
    )


class Settings(BaseSettings):
    model_config = SettingsConfigDict(
        env_prefix="RAIKU_",
        env_nested_delimiter="__",
        extra="ignore",
    )

    cameras: list[CameraConfig] = Field(default_factory=lambda: [CameraConfig()])
    detection: DetectionConfig = Field(default_factory=DetectionConfig)
    recognition: RecognitionConfig = Field(default_factory=RecognitionConfig)
    attendance: AttendanceConfig = Field(default_factory=AttendanceConfig)
    storage: StorageConfig = Field(default_factory=StorageConfig)
    web: WebConfig = Field(default_factory=WebConfig)

    @property
    def enabled_cameras(self) -> list[CameraConfig]:
        return [c for c in self.cameras if c.enabled]

    def camera(self, name: str) -> CameraConfig:
        for cam in self.cameras:
            if cam.name == name:
                return cam
        known = ", ".join(c.name for c in self.cameras) or "none configured"
        raise KeyError(f"no camera named {name!r} (known cameras: {known})")


def load_settings(path: Path | None = None) -> Settings:
    """Load settings from ``path``, falling back to defaults if it is absent."""
    path = path or DEFAULT_CONFIG_PATH
    data: dict[str, Any] = {}
    if path.exists():
        data = yaml.safe_load(path.read_text()) or {}
    return Settings(**data)
