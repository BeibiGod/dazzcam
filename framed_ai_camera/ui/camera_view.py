"""
Camera View UI for Framed AI Camera System.

Provides real-time camera feed with overlays for composition guides,
subject tracking, light analysis, and film preview.
"""

import cv2
import numpy as np
import logging
import time
from typing import Optional, List, Dict, Any, Callable
from dataclasses import dataclass
from enum import Enum

from ..config.settings import UIConfig, AppConfig
from ..utils.math_utils import Point2D, Rect
from ..utils.camera import Camera, Frame, create_camera, CameraBackend
from ..core.composition_analyzer import CompositionAnalyzer, CompositionAnalysis
from ..core.subject_tracker import SubjectTracker, Track
from ..core.light_analyzer import LightAnalyzer, LightInfo
from ..core.auto_framer import AutoFramer, CropSuggestion
from ..core.film_processor import FilmProcessor, FilmPreset, ProcessingParams, ProcessingMode

logger = logging.getLogger(__name__)


class ViewMode(Enum):
    """Display view modes."""
    LIVE = "live"              # Live camera feed
    COMPOSITION = "composition"  # Composition analysis overlay
    TRACKING = "tracking"       # Subject tracking overlay
    LIGHT = "light"             # Light analysis overlay
    AUTO_FRAME = "auto_frame"   # Auto-frame suggestions
    FILM_PREVIEW = "film_preview"  # Film simulation preview
    SPLIT = "split"             # Split view (live + processed)


@dataclass
class UIState:
    """Current UI state."""
    mode: ViewMode = ViewMode.LIVE
    show_grid: bool = True
    show_tracking: bool = True
    show_light_info: bool = False
    show_auto_frame: bool = False
    show_film_preview: bool = False
    split_ratio: float = 0.5  # For split view
    selected_preset: FilmPreset = FilmPreset.PORTRA_400
    film_strength: float = 1.0
    paused: bool = False
    recording: bool = False
    fps: float = 0.0


class CameraView:
    """
    Main camera view with AI overlays.

    Combines camera capture, AI analysis, and visualization
    in a single cohesive interface.
    """

    def __init__(self, config: Optional[AppConfig] = None):
        self.config = config or AppConfig()
        self.ui_config = self.config.ui

        # Components
        self.camera: Optional[Camera] = None
        self.composition_analyzer = CompositionAnalyzer(self.config.composition)
        self.subject_tracker = SubjectTracker(self.config.tracking)
        self.light_analyzer = LightAnalyzer(self.config.light_analysis)
        self.auto_framer = AutoFramer(self.config.auto_frame, self.composition_analyzer)
        self.film_processor = FilmProcessor(self.config.film_processor)

        # State
        self.state = UIState()
        self._last_frame: Optional[Frame] = None
        self._last_composition: Optional[CompositionAnalysis] = None
        self._last_tracks: List[Track] = []
        self._last_light: Optional[LightInfo] = None
        self._last_auto_frame: List[CropSuggestion] = []
        self._last_processed: Optional[np.ndarray] = None

        # Performance
        self._frame_times: List[float] = []
        self._processing_time: float = 0.0

        # Callbacks
        self.on_frame: Optional[Callable[[np.ndarray], None]] = None
        self.on_capture: Optional[Callable[[np.ndarray], None]] = None
        self.on_mode_change: Optional[Callable[[ViewMode], None]] = None

    def initialize(self, device_index: int = 0) -> bool:
        """Initialize camera and components."""
        self.camera = create_camera(CameraBackend.OPENCV, self.config)
        return self.camera.open(
            device_index=device_index,
            resolution=self.config.camera.resolution.value,
            fps=self.config.camera.fps
        )

    def start(self):
        """Start camera capture."""
        if self.camera:
            self.camera.start_capture(self._on_camera_frame)

    def stop(self):
        """Stop camera capture."""
        if self.camera:
            self.camera.stop_capture()

    def _on_camera_frame(self, frame: Frame):
        """Callback for new camera frame."""
        self._last_frame = frame
        self._process_frame(frame)
        self._update_fps()

        # Call external callback
        if self.on_frame:
            display_frame = self.render()
            self.on_frame(display_frame)

    def _process_frame(self, frame: Frame):
        """Run AI analysis on frame."""
        start_time = time.time()

        image = frame.image

        # Composition analysis
        subject_regions = [t.bbox for t in self._last_tracks] if self._last_tracks else None
        self._last_composition = self.composition_analyzer.analyze(image, subject_regions)

        # Subject tracking
        self._last_tracks = self.subject_tracker.update(image)

        # Light analysis
        subject_boxes = [(t.bbox.x, t.bbox.y, t.bbox.width, t.bbox.height) for t in self._last_tracks]
        self._last_light = self.light_analyzer.analyze(image, subject_boxes)

        # Auto-frame suggestions
        if self.state.show_auto_frame:
            self._last_auto_frame = self.auto_framer.suggest_frame(image, self._last_tracks, self._last_composition)

        # Film preview
        if self.state.show_film_preview or self.state.mode == ViewMode.FILM_PREVIEW:
            params = ProcessingParams(
                preset=self.state.selected_preset,
                strength=self.state.film_strength,
                mode=ProcessingMode.BALANCED
            )
            self._last_processed = self.film_processor.process(image, params)

        self._processing_time = time.time() - start_time

    def _update_fps(self):
        """Update FPS calculation."""
        now = time.time()
        self._frame_times.append(now)
        # Keep last 30 frames
        self._frame_times = [t for t in self._frame_times if now - t < 1.0]
        self.state.fps = len(self._frame_times)

    def render(self) -> np.ndarray:
        """Render current view based on mode."""
        if self._last_frame is None:
            return self._create_placeholder()

        base_frame = self._last_frame.image.copy()

        if self.state.mode == ViewMode.LIVE:
            return self._render_live(base_frame)
        elif self.state.mode == ViewMode.COMPOSITION:
            return self._render_composition(base_frame)
        elif self.state.mode == ViewMode.TRACKING:
            return self._render_tracking(base_frame)
        elif self.state.mode == ViewMode.LIGHT:
            return self._render_light(base_frame)
        elif self.state.mode == ViewMode.AUTO_FRAME:
            return self._render_auto_frame(base_frame)
        elif self.state.mode == ViewMode.FILM_PREVIEW:
            return self._render_film_preview(base_frame)
        elif self.state.mode == ViewMode.SPLIT:
            return self._render_split(base_frame)
        else:
            return base_frame

    def _create_placeholder(self) -> np.ndarray:
        """Create placeholder when no camera."""
        h, w = self.config.camera.resolution.value
        placeholder = np.zeros((h, w, 3), dtype=np.uint8)
        cv2.putText(placeholder, "No Camera", (w//2 - 100, h//2),
                    cv2.FONT_HERSHEY_SIMPLEX, 1, (255, 255, 255), 2)
        cv2.putText(placeholder, "Press 'c' to connect", (w//2 - 150, h//2 + 40),
                    cv2.FONT_HERSHEY_SIMPLEX, 0.7, (200, 200, 200), 1)
        return placeholder

    def _render_live(self, frame: np.ndarray) -> np.ndarray:
        """Render live view with optional overlays."""
        result = frame.copy()

        # Composition grid
        if self.state.show_grid and self._last_composition:
            if self._last_composition.grid_overlay is not None:
                overlay = self._last_composition.grid_overlay
                alpha = overlay[:, :, 3:4] / 255.0 * self.ui_config.overlay_alpha
                result = (result * (1 - alpha) + overlay[:, :, :3] * alpha).astype(np.uint8)

        # Tracking boxes
        if self.state.show_tracking and self._last_tracks:
            result = self.subject_tracker.draw_tracks(
                result, self._last_tracks,
                show_keypoints=True, show_ids=True
            )

        # HUD
        result = self._draw_hud(result)

        return result

    def _render_composition(self, frame: np.ndarray) -> np.ndarray:
        """Render composition analysis view."""
        if self._last_composition is None:
            return frame

        return self.composition_analyzer.draw_analysis(frame, self._last_composition)

    def _render_tracking(self, frame: np.ndarray) -> np.ndarray:
        """Render tracking view."""
        if not self._last_tracks:
            cv2.putText(frame, "No subjects detected", (20, 50),
                        cv2.FONT_HERSHEY_SIMPLEX, 1, (0, 100, 255), 2)
            return frame

        return self.subject_tracker.draw_tracks(
            frame, self._last_tracks,
            show_keypoints=True, show_ids=True, show_bboxes=True
        )

    def _render_light(self, frame: np.ndarray) -> np.ndarray:
        """Render light analysis view."""
        if self._last_light is None:
            return frame

        return self.light_analyzer.draw_analysis(frame, self._last_light)

    def _render_auto_frame(self, frame: np.ndarray) -> np.ndarray:
        """Render auto-frame suggestions."""
        if not self._last_auto_frame:
            cv2.putText(frame, "Analyzing...", (20, 50),
                        cv2.FONT_HERSHEY_SIMPLEX, 1, (0, 255, 255), 2)
            return frame

        return self.auto_framer.draw_suggestions(frame, self._last_auto_frame)

    def _render_film_preview(self, frame: np.ndarray) -> np.ndarray:
        """Render film simulation preview."""
        if self._last_processed is not None:
            return self._last_processed

        # Generate on demand
        params = ProcessingParams(
            preset=self.state.selected_preset,
            strength=self.state.film_strength,
            mode=ProcessingMode.BALANCED
        )
        self._last_processed = self.film_processor.process(frame, params)
        return self._last_processed

    def _render_split(self, frame: np.ndarray) -> np.ndarray:
        """Render split view (live + processed)."""
        live_view = self._render_live(frame)

        if self._last_processed is not None:
            processed = self._last_processed
        else:
            params = ProcessingParams(
                preset=self.state.selected_preset,
                strength=self.state.film_strength,
                mode=ProcessingMode.BALANCED
            )
            processed = self.film_processor.process(frame, params)

        h, w = frame.shape[:2]
        split_x = int(w * self.state.split_ratio)

        # Combine side by side
        result = np.zeros_like(frame)
        result[:, :split_x] = live_view[:, :split_x]
        result[:, split_x:] = processed[:, split_x:]

        # Divider line
        cv2.line(result, (split_x, 0), (split_x, h), (255, 255, 255), 2)

        # Labels
        cv2.putText(result, "LIVE", (10, 30),
                    cv2.FONT_HERSHEY_SIMPLEX, 0.7, (0, 255, 0), 2)
        cv2.putText(result, f"{self.state.selected_preset.value.upper()}",
                    (split_x + 10, 30),
                    cv2.FONT_HERSHEY_SIMPLEX, 0.7, (0, 255, 255), 2)

        return result

    def _draw_hud(self, frame: np.ndarray) -> np.ndarray:
        """Draw heads-up display."""
        h, w = frame.shape[:2]
        margin = self.ui_config.margin
        line_h = 20
        y = margin

        # Mode indicator
        mode_colors = {
            ViewMode.LIVE: (0, 255, 0),
            ViewMode.COMPOSITION: (255, 255, 0),
            ViewMode.TRACKING: (0, 255, 255),
            ViewMode.LIGHT: (255, 0, 255),
            ViewMode.AUTO_FRAME: (255, 165, 0),
            ViewMode.FILM_PREVIEW: (255, 0, 0),
            ViewMode.SPLIT: (128, 128, 255),
        }
        color = mode_colors.get(self.state.mode, (255, 255, 255))

        cv2.putText(frame, f"MODE: {self.state.mode.value.upper()}",
                    (margin, y), cv2.FONT_HERSHEY_SIMPLEX,
                    0.6, color, 2)
        y += line_h + 5

        # FPS
        cv2.putText(frame, f"FPS: {self.state.fps:.1f} | Proc: {self._processing_time*1000:.1f}ms",
                    (margin, y), cv2.FONT_HERSHEY_SIMPLEX,
                    0.5, (200, 200, 200), 1)
        y += line_h

        # Composition score
        if self._last_composition:
            score = self._last_composition.overall_score
            score_color = (0, 255, 0) if score > 0.7 else (0, 255, 255) if score > 0.4 else (0, 0, 255)
            cv2.putText(frame, f"Composition: {score:.2f}",
                        (margin, y), cv2.FONT_HERSHEY_SIMPLEX,
                        0.5, score_color, 1)
            y += line_h

        # Light info
        if self._last_light:
            light = self._last_light
            cv2.putText(frame, f"Light: {light.quality.value} | {light.color_temperature:.0f}K | EV: {light.exposure_score:.2f}",
                        (margin, y), cv2.FONT_HERSHEY_SIMPLEX,
                        0.4, (200, 200, 200), 1)
            y += line_h

        # Tracking count
        tracked = len([t for t in self._last_tracks if t.state.value == "tracked"])
        cv2.putText(frame, f"Tracking: {tracked} subjects",
                    (margin, y), cv2.FONT_HERSHEY_SIMPLEX,
                    0.4, (0, 255, 255), 1)
        y += line_h

        # Film preset
        if self.state.show_film_preview:
            cv2.putText(frame, f"Film: {self.state.selected_preset.value} ({self.state.film_strength:.1f})",
                        (margin, y), cv2.FONT_HERSHEY_SIMPLEX,
                        0.4, (255, 0, 255), 1)

        # Help text at bottom
        help_y = h - 60
        cv2.putText(frame, "Keys: 1-7=Mode | G=Grid | T=Track | L=Light | A=AutoFrame | F=Film | S=Split | P=Preset | +/-=Strength | SPACE=Capture | Q=Quit",
                    (margin, help_y), cv2.FONT_HERSHEY_SIMPLEX,
                    0.35, (150, 150, 150), 1)

        return frame

    def capture(self) -> Optional[np.ndarray]:
        """Capture current frame with processing applied."""
        if self._last_frame is None:
            return None

        # Get processed version if in film mode
        if self.state.mode == ViewMode.FILM_PREVIEW and self._last_processed is not None:
            captured = self._last_processed.copy()
        elif self.state.mode == ViewMode.SPLIT:
            # Capture full processed frame
            params = ProcessingParams(
                preset=self.state.selected_preset,
                strength=self.state.film_strength,
                mode=ProcessingMode.HIGH
            )
            captured = self.film_processor.process(self._last_frame.image, params)
        else:
            captured = self._last_frame.image.copy()

        if self.on_capture:
            self.on_capture(captured)

        return captured

    def set_mode(self, mode: ViewMode):
        """Change view mode."""
        self.state.mode = mode
        if self.on_mode_change:
            self.on_mode_change(mode)

    def next_mode(self):
        """Cycle to next view mode."""
        modes = list(ViewMode)
        idx = modes.index(self.state.mode)
        self.set_mode(modes[(idx + 1) % len(modes)])

    def prev_mode(self):
        """Cycle to previous view mode."""
        modes = list(ViewMode)
        idx = modes.index(self.state.mode)
        self.set_mode(modes[(idx - 1) % len(modes)])

    def next_preset(self):
        """Cycle to next film preset."""
        presets = [p for p in FilmPreset if p != FilmPreset.CUSTOM]
        idx = presets.index(self.state.selected_preset)
        self.state.selected_preset = presets[(idx + 1) % len(presets)]
        self._last_processed = None  # Force re-render

    def prev_preset(self):
        """Cycle to previous film preset."""
        presets = [p for p in FilmPreset if p != FilmPreset.CUSTOM]
        idx = presets.index(self.state.selected_preset)
        self.state.selected_preset = presets[(idx - 1) % len(presets)]
        self._last_processed = None

    def adjust_strength(self, delta: float):
        """Adjust film strength."""
        self.state.film_strength = clamp(self.state.film_strength + delta, 0.0, 2.0)
        self._last_processed = None

    def toggle_grid(self):
        self.state.show_grid = not self.state.show_grid

    def toggle_tracking(self):
        self.state.show_tracking = not self.state.show_tracking

    def toggle_light(self):
        self.state.show_light_info = not self.state.show_light_info
        if self.state.show_light_info:
            self.set_mode(ViewMode.LIGHT)

    def toggle_auto_frame(self):
        self.state.show_auto_frame = not self.state.show_auto_frame
        if self.state.show_auto_frame:
            self.set_mode(ViewMode.AUTO_FRAME)

    def toggle_film_preview(self):
        self.state.show_film_preview = not self.state.show_film_preview
        if self.state.show_film_preview:
            self.set_mode(ViewMode.FILM_PREVIEW)

    def toggle_pause(self):
        self.state.paused = not self.state.paused

    def cleanup(self):
        """Clean up resources."""
        self.stop()
        if self.camera:
            self.camera.close()


def clamp(value: float, min_val: float, max_val: float) -> float:
    return max(min_val, min(max_val, value))