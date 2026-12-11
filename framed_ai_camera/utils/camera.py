"""
Camera abstraction for the Framed AI Camera System.

Provides a unified interface for different camera backends (OpenCV, PiCamera, etc.)
"""

import cv2
import numpy as np
import threading
import time
import logging
from typing import Optional, Tuple, Callable, Generator, Any
from dataclasses import dataclass
from enum import Enum
from contextlib import contextmanager
from pathlib import Path


logger = logging.getLogger(__name__)


class CameraBackend(Enum):
    """Supported camera backends."""
    OPENCV = "opencv"
    PICAMERA = "picamera"
    PICAMERA2 = "picamera2"
    V4L2 = "v4l2"
    MOCK = "mock"  # For testing


@dataclass
class CameraInfo:
    """Camera device information."""
    index: int
    name: str
    backend: CameraBackend
    max_resolution: Tuple[int, int]
    max_fps: float
    supported_formats: list


@dataclass
class Frame:
    """Camera frame with metadata."""
    image: np.ndarray
    timestamp: float
    frame_number: int
    exposure: Optional[float] = None
    gain: Optional[float] = None
    focus: Optional[float] = None
    white_balance: Optional[Tuple[float, float]] = None
    metadata: dict = None

    def __post_init__(self):
        if self.metadata is None:
            self.metadata = {}


class Camera:
    """Abstract camera interface."""

    def __init__(self, config: Any = None):
        self.config = config
        self._cap = None
        self._running = False
        self._frame_callback: Optional[Callable[[Frame], None]] = None
        self._capture_thread: Optional[threading.Thread] = None
        self._frame_count = 0
        self._last_frame: Optional[Frame] = None
        self._lock = threading.Lock()

    def open(self, device_index: int = 0,
             resolution: Tuple[int, int] = (1920, 1080),
             fps: int = 30) -> bool:
        """Open camera device."""
        raise NotImplementedError

    def close(self) -> None:
        """Close camera device."""
        self.stop_capture()
        raise NotImplementedError

    def read(self) -> Optional[Frame]:
        """Read a single frame (blocking)."""
        raise NotImplementedError

    def start_capture(self, callback: Callable[[Frame], None]) -> None:
        """Start asynchronous frame capture with callback."""
        if self._running:
            return
        self._frame_callback = callback
        self._running = True
        self._capture_thread = threading.Thread(target=self._capture_loop, daemon=True)
        self._capture_thread.start()

    def stop_capture(self) -> None:
        """Stop asynchronous frame capture."""
        self._running = False
        if self._capture_thread:
            self._capture_thread.join(timeout=2.0)
            self._capture_thread = None
        self._frame_callback = None

    def _capture_loop(self) -> None:
        """Background capture loop."""
        while self._running:
            frame = self.read()
            if frame and self._frame_callback:
                self._frame_callback(frame)
            else:
                time.sleep(0.001)  # Small sleep to prevent busy loop

    def get_last_frame(self) -> Optional[Frame]:
        """Get the most recent frame (non-blocking)."""
        with self._lock:
            return self._last_frame

    def set_property(self, prop_id: int, value: float) -> bool:
        """Set camera property."""
        raise NotImplementedError

    def get_property(self, prop_id: int) -> float:
        """Get camera property."""
        raise NotImplementedError

    @property
    def is_open(self) -> bool:
        """Check if camera is open."""
        raise NotImplementedError

    @property
    def resolution(self) -> Tuple[int, int]:
        """Get current resolution."""
        raise NotImplementedError

    @property
    def fps(self) -> float:
        """Get current FPS."""
        raise NotImplementedError


class OpenCVCamera(Camera):
    """OpenCV camera implementation."""

    def __init__(self, config: Any = None):
        super().__init__(config)
        self._device_index = 0
        self._requested_resolution = (1920, 1080)
        self._requested_fps = 30

    def open(self, device_index: int = 0,
             resolution: Tuple[int, int] = (1920, 1080),
             fps: int = 30) -> bool:
        """Open camera using OpenCV."""
        self._device_index = device_index
        self._requested_resolution = resolution
        self._requested_fps = fps

        # Try different backends
        backends = [cv2.CAP_DSHOW, cv2.CAP_V4L2, cv2.CAP_ANY]

        for backend in backends:
            try:
                self._cap = cv2.VideoCapture(device_index, backend)
                if self._cap.isOpened():
                    break
            except Exception as e:
                logger.warning(f"Backend {backend} failed: {e}")

        if self._cap is None or not self._cap.isOpened():
            logger.error(f"Failed to open camera {device_index}")
            return False

        # Set properties
        self._cap.set(cv2.CAP_PROP_FRAME_WIDTH, resolution[0])
        self._cap.set(cv2.CAP_PROP_FRAME_HEIGHT, resolution[1])
        self._cap.set(cv2.CAP_PROP_FPS, fps)

        # Verify actual settings
        actual_w = int(self._cap.get(cv2.CAP_PROP_FRAME_WIDTH))
        actual_h = int(self._cap.get(cv2.CAP_PROP_FRAME_HEIGHT))
        actual_fps = self._cap.get(cv2.CAP_PROP_FPS)

        logger.info(f"Camera opened: {actual_w}x{actual_h} @ {actual_fps:.1f}fps")

        return True

    def close(self) -> None:
        """Close camera."""
        self.stop_capture()
        if self._cap:
            self._cap.release()
            self._cap = None

    def read(self) -> Optional[Frame]:
        """Read a frame."""
        if not self._cap or not self._cap.isOpened():
            return None

        ret, frame = self._cap.read()
        if not ret:
            return None

        self._frame_count += 1
        timestamp = time.time()

        frame_obj = Frame(
            image=frame,
            timestamp=timestamp,
            frame_number=self._frame_count,
        )

        with self._lock:
            self._last_frame = frame_obj

        return frame_obj

    def set_property(self, prop_id: int, value: float) -> bool:
        """Set camera property."""
        if self._cap:
            return self._cap.set(prop_id, value)
        return False

    def get_property(self, prop_id: int) -> float:
        """Get camera property."""
        if self._cap:
            return self._cap.get(prop_id)
        return 0.0

    @property
    def is_open(self) -> bool:
        return self._cap is not None and self._cap.isOpened()

    @property
    def resolution(self) -> Tuple[int, int]:
        if self._cap:
            w = int(self._cap.get(cv2.CAP_PROP_FRAME_WIDTH))
            h = int(self._cap.get(cv2.CAP_PROP_FRAME_HEIGHT))
            return (w, h)
        return self._requested_resolution

    @property
    def fps(self) -> float:
        if self._cap:
            return self._cap.get(cv2.CAP_PROP_FPS)
        return self._requested_fps


class MockCamera(Camera):
    """Mock camera for testing (generates synthetic frames)."""

    def __init__(self, config: Any = None):
        super().__init__(config)
        self._width = 1920
        self._height = 1080
        self._fps = 30
        self._frame_gen = self._generate_frames()

    def _generate_frames(self) -> Generator[np.ndarray, None, None]:
        """Generate synthetic test frames."""
        frame_num = 0
        while True:
            # Create a test pattern
            frame = np.zeros((self._height, self._width, 3), dtype=np.uint8)

            # Gradient background
            for y in range(self._height):
                for x in range(self._width):
                    frame[y, x] = [
                        int((x / self._width) * 255),
                        int((y / self._height) * 255),
                        int(((x + y) / (self._width + self._height)) * 255)
                    ]

            # Moving circle
            cx = int(self._width / 2 + self._width / 4 *
                     np.sin(frame_num * 0.05))
            cy = int(self._height / 2 + self._height / 4 *
                     np.cos(frame_num * 0.03))
            cv2.circle(frame, (cx, cy), 50, (255, 255, 255), -1)

            # Frame number
            cv2.putText(frame, f"Frame {frame_num}", (50, 50),
                        cv2.FONT_HERSHEY_SIMPLEX, 1, (255, 255, 255), 2)

            yield frame
            frame_num += 1

    def open(self, device_index: int = 0,
             resolution: Tuple[int, int] = (1920, 1080),
             fps: int = 30) -> bool:
        self._width, self._height = resolution
        self._fps = fps
        return True

    def close(self) -> None:
        self.stop_capture()

    def read(self) -> Optional[Frame]:
        frame = next(self._frame_gen)
        self._frame_count += 1
        timestamp = time.time()

        frame_obj = Frame(
            image=frame,
            timestamp=timestamp,
            frame_number=self._frame_count,
        )

        with self._lock:
            self._last_frame = frame_obj

        return frame_obj

    def set_property(self, prop_id: int, value: float) -> bool:
        return True

    def get_property(self, prop_id: int) -> float:
        return 0.0

    @property
    def is_open(self) -> bool:
        return True

    @property
    def resolution(self) -> Tuple[int, int]:
        return (self._width, self._height)

    @property
    def fps(self) -> float:
        return self._fps


def list_cameras(backend: CameraBackend = CameraBackend.OPENCV,
                 max_index: int = 10) -> list:
    """List available camera devices."""
    cameras = []

    if backend == CameraBackend.OPENCV:
        for i in range(max_index):
            cap = cv2.VideoCapture(i)
            if cap.isOpened():
                w = int(cap.get(cv2.CAP_PROP_FRAME_WIDTH))
                h = int(cap.get(cv2.CAP_PROP_FRAME_HEIGHT))
                fps = cap.get(cv2.CAP_PROP_FPS)
                name = f"Camera {i} ({w}x{h} @ {fps:.1f}fps)"
                cameras.append(CameraInfo(
                    index=i,
                    name=name,
                    backend=CameraBackend.OPENCV,
                    max_resolution=(w, h),
                    max_fps=fps,
                    supported_formats=[]
                ))
                cap.release()
            else:
                cap.release()

    return cameras


def create_camera(backend: CameraBackend = CameraBackend.OPENCV,
                  config: Any = None) -> Camera:
    """Factory function to create camera instance."""
    if backend == CameraBackend.OPENCV:
        return OpenCVCamera(config)
    elif backend == CameraBackend.MOCK:
        return MockCamera(config)
    else:
        raise ValueError(f"Unsupported camera backend: {backend}")


@contextmanager
def camera_context(backend: CameraBackend = CameraBackend.OPENCV,
                   device_index: int = 0,
                   resolution: Tuple[int, int] = (1920, 1080),
                   fps: int = 30,
                   config: Any = None) -> Generator[Camera, None, None]:
    """Context manager for camera lifecycle."""
    cam = create_camera(backend, config)
    try:
        if cam.open(device_index, resolution, fps):
            yield cam
        else:
            raise RuntimeError(f"Failed to open camera {device_index}")
    finally:
        cam.close()