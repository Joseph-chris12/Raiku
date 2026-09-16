"""Frame sources: webcam, RTSP camera, or video file.

The important detail here is the reader thread. OpenCV buffers frames
internally, so on a live RTSP stream a slow consumer falls further and
further behind — you end up recognising faces from a minute ago. The reader
drains the camera continuously and keeps only the newest frame, so analysis
always works on what the camera can see *now*, dropping whatever it missed.

Video files use the opposite policy: no frame is dropped, because for a
recording every frame matters and there is no real-time to fall behind.
"""

from __future__ import annotations

import logging
import threading
import time
from collections.abc import Iterator
from typing import Any

import cv2
import numpy as np

logger = logging.getLogger(__name__)


def resize_long_edge(frame: np.ndarray, target: int) -> np.ndarray:
    """Scale so the longest edge is ``target`` px (no-op if target <= 0)."""
    if target <= 0:
        return frame
    h, w = frame.shape[:2]
    longest = max(h, w)
    if longest <= target:
        return frame
    scale = target / longest
    return cv2.resize(frame, (int(w * scale), int(h * scale)), interpolation=cv2.INTER_AREA)


class VideoSource:
    """A frame source that survives a flaky network camera.

    Usage::

        with VideoSource("rtsp://...") as src:
            for frame in src.frames():
                ...
    """

    def __init__(
        self,
        url: str | int,
        reconnect: bool = True,
        max_reconnect_delay: float = 30.0,
        read_timeout: float = 10.0,
    ) -> None:
        self.url = url
        # A file has an end; reconnecting to it would loop forever.
        self.is_stream = not isinstance(url, str) or "://" in url or url.isdigit()
        self.reconnect = reconnect and self.is_stream
        self.max_reconnect_delay = max_reconnect_delay
        self.read_timeout = read_timeout

        self._cap: cv2.VideoCapture | None = None
        self._latest: np.ndarray | None = None
        self._latest_at: float = 0.0
        self._lock = threading.Lock()
        self._stop = threading.Event()
        self._thread: threading.Thread | None = None

    # ----- lifecycle -------------------------------------------------------

    def open(self) -> None:
        self._cap = cv2.VideoCapture(self.url)
        if not self._cap.isOpened():
            raise ConnectionError(f"cannot open video source: {self.url!r}")
        if self.is_stream:
            # Keep OpenCV's own buffer as short as the backend allows.
            self._cap.set(cv2.CAP_PROP_BUFFERSIZE, 1)
            self._thread = threading.Thread(
                target=self._pump, name="raiku-reader", daemon=True
            )
            self._thread.start()
        logger.info("Opened video source %r", self.url)

    def close(self) -> None:
        self._stop.set()
        if self._thread is not None:
            self._thread.join(timeout=2.0)
            self._thread = None
        if self._cap is not None:
            self._cap.release()
            self._cap = None

    def __enter__(self) -> VideoSource:
        self.open()
        return self

    def __exit__(self, *exc: object) -> None:
        self.close()

    # ----- reading ---------------------------------------------------------

    def _pump(self) -> None:
        """Drain the camera, keeping only the most recent frame."""
        delay = 1.0
        while not self._stop.is_set():
            if self._cap is None or not self._cap.isOpened():
                if not self.reconnect:
                    return
                logger.warning("Stream %r down; reconnecting in %.0fs", self.url, delay)
                # Wait on the stop event so shutdown isn't blocked by a sleep.
                if self._stop.wait(delay):
                    return
                delay = min(delay * 2, self.max_reconnect_delay)
                try:
                    self._cap = cv2.VideoCapture(self.url)
                except Exception:
                    logger.exception("Reconnect to %r failed", self.url)
                continue

            ok, frame = self._cap.read()
            if not ok:
                self._cap.release()
                self._cap = None
                continue

            delay = 1.0  # a good read resets the backoff
            with self._lock:
                self._latest = frame
                self._latest_at = time.monotonic()

    def read(self) -> np.ndarray | None:
        """The newest frame, or None if the source is exhausted or stalled."""
        if self.is_stream:
            with self._lock:
                return None if self._latest is None else self._latest.copy()
        if self._cap is None:
            return None
        ok, frame = self._cap.read()
        return frame if ok else None

    def frames(self, stride: int = 1) -> Iterator[np.ndarray]:
        """Yield frames, keeping one in every ``stride``.

        Ends when a file runs out, or when a stream produces nothing for
        ``read_timeout`` seconds.
        """
        if self._cap is None:
            self.open()

        index = 0
        last_frame_at = time.monotonic()
        last_yielded: Any = None

        while not self._stop.is_set():
            frame = self.read()

            if frame is None:
                if not self.is_stream:
                    return  # file finished
                if time.monotonic() - last_frame_at > self.read_timeout:
                    logger.error("No frames from %r for %.0fs", self.url, self.read_timeout)
                    return
                time.sleep(0.01)
                continue

            if self.is_stream:
                # The pump republishes the same frame until a new one lands;
                # skip repeats so a stalled camera doesn't inflate the counter.
                if last_yielded is frame or (
                    last_yielded is not None and frame is last_yielded
                ):
                    time.sleep(0.005)
                    continue
                last_yielded = frame

            last_frame_at = time.monotonic()
            index += 1
            if stride > 1 and index % stride != 0:
                continue
            yield frame


class SyntheticSource:
    """An in-memory frame source, for tests and ``raiku selftest``.

    Mirrors ``VideoSource``'s interface so the pipeline cannot tell them
    apart, which is what lets the whole system be exercised with no camera.
    """

    def __init__(self, frames: list[np.ndarray]) -> None:
        self._frames = frames
        self.is_stream = False

    def open(self) -> None:  # pragma: no cover - nothing to do
        pass

    def close(self) -> None:  # pragma: no cover - nothing to do
        pass

    def __enter__(self) -> SyntheticSource:
        return self

    def __exit__(self, *exc: object) -> None:
        pass

    def frames(self, stride: int = 1) -> Iterator[np.ndarray]:
        for i, frame in enumerate(self._frames, start=1):
            if stride > 1 and i % stride != 0:
                continue
            yield frame
