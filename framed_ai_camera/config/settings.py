"""
Configuration management for Framed AI Camera System.

All settings are centralized here for easy customization.
"""

from dataclasses import dataclass, field
from typing import Dict, List, Tuple, Optional
from enum import Enum
import json
from pathlib import Path


class CameraResolution(Enum):
    """Standard camera resolutions."""
    HD = (1280, 720)
    FULL_HD = (1920, 1080)
    FOUR_K = (3840, 2160)


class FilmPreset(Enum):
    """Available film simulation presets."""
    PORTRA_400 = "portra400"
    KODAK_GOLD_200 = "kodak_gold_200"
    CINESTILL_800T = "cinestill_800t"
    ILFORD_HP5 = "ilford_hp5"
    FUJI_PRO_400H = "fuji_pro_400h"
    KODAK_TRI_X_400 = "kodak_tri_x_400"
    CINESTILL_50D = "cinestill_50d"
    EKTAR_100 = "ektar_100"
    BLACK_AND_WHITE = "bw"
    CUSTOM = "custom"


@dataclass
class CameraConfig:
    """Camera hardware configuration."""
    resolution: CameraResolution = CameraResolution.FULL_HD
    fps: int = 30
    device_index: int = 0
    auto_exposure: bool = True
    auto_white_balance: bool = True
    exposure_compensation: float = 0.0  # EV steps
    focus_mode: str = "continuous"  # "continuous", "locked", "manual"


@dataclass
class CompositionConfig:
    """Composition analysis configuration."""
    # Rule of thirds grid
    show_grid: bool = True
    grid_color: Tuple[int, int, int] = (255, 255, 255)
    grid_alpha: float = 0.5
    grid_line_thickness: int = 1

    # Analysis weights (must sum to 1.0)
    rule_of_thirds_weight: float = 0.3
    leading_lines_weight: float = 0.2
    visual_balance_weight: float = 0.25
    subject_position_weight: float = 0.25

    # Thresholds
    min_composition_score: float = 0.3  # Below this = poor composition
    good_composition_score: float = 0.6  # Above this = good composition
    excellent_composition_score: float = 0.8  # Above this = excellent

    # Region of interest for analysis (normalized 0-1)
    analysis_roi: Tuple[float, float, float, float] = (0.0, 0.0, 1.0, 1.0)

    # Leading lines detection
    enable_leading_lines: bool = True
    min_line_length: int = 50
    max_line_gap: int = 10
    canny_low_threshold: int = 50
    canny_high_threshold: int = 150

    # Visual balance
    enable_balance_analysis: bool = True
    balance_grid_divisions: int = 4


@dataclass
class TrackingConfig:
    """Subject tracking configuration."""
    # MediaPipe settings
    model_complexity: int = 1  # 0=lite, 1=full, 2=heavy
    min_detection_confidence: float = 0.5
    min_tracking_confidence: float = 0.5
    max_num_faces: int = 5
    max_num_poses: int = 2
    max_num_hands: int = 2

    # Tracking features
    enable_face_tracking: bool = True
    enable_pose_tracking: bool = True
    enable_hand_tracking: bool = False
    enable_object_tracking: bool = False

    # Kalman filter for smoothing
    use_kalman_smoothing: bool = True
    kalman_process_noise: float = 0.01
    kalman_measurement_noise: float = 0.1

    # Track management
    max_lost_frames: int = 30  # Frames before track is deleted
    min_track_length: int = 5  # Frames before track is confirmed
    iou_threshold: float = 0.3  # For track association

    # Visualization
    show_tracking_boxes: bool = True
    show_keypoints: bool = True
    show_track_ids: bool = True
    box_color: Tuple[int, int, int] = (0, 255, 0)
    keypoint_color: Tuple[int, int, int] = (255, 0, 0)
    box_thickness: int = 2
    keypoint_radius: int = 3


@dataclass
class AutoFrameConfig:
    """Auto-framing configuration."""
    # Aspect ratios to consider (width:height)
    aspect_ratios: List[Tuple[int, int]] = field(default_factory=lambda: [
        (3, 4),   # Portrait
        (4, 3),   # Landscape
        (1, 1),   # Square
        (9, 16),  # Story/Reel
        (16, 9),  # Video
    ])

    # Scoring
    subject_weight: float = 0.5
    composition_weight: float = 0.3
    balance_weight: float = 0.2

    # Constraints
    min_crop_ratio: float = 0.3  # Minimum crop as fraction of frame
    max_crop_ratio: float = 1.0  # Maximum crop (no crop)
    edge_margin: float = 0.05  # Margin from frame edges

    # Multi-subject handling
    group_subjects: bool = True
    group_distance_threshold: float = 0.3  # Normalized distance

    # Output
    return_normalized: bool = True  # Return 0-1 normalized coordinates
    include_confidence: bool = True


@dataclass
class LightAnalysisConfig:
    """Light and scene analysis configuration."""
    # Analysis regions
    analyze_full_frame: bool = True
    analyze_subject_region: bool = True

    # Lighting quality thresholds
    harsh_light_contrast_threshold: float = 0.7
    soft_light_contrast_threshold: float = 0.3
    good_exposure_range: Tuple[float, float] = (0.2, 0.8)  # Mean brightness range

    # Color temperature estimation
    estimate_color_temp: bool = True
    wb_reference_gray: Tuple[int, int, int] = (128, 128, 128)

    # Dynamic range
    dr_percentiles: Tuple[float, float] = (1.0, 99.0)  # Percentile range for DR

    # Scene classification
    enable_scene_classification: bool = True
    scene_categories: List[str] = field(default_factory=lambda: [
        "portrait", "landscape", "street", "architecture",
        "nature", "indoor", "night", "action", "macro"
    ])


@dataclass
class FilmPresetConfig:
    """Configuration for a single film preset."""
    name: str
    # Color grading (3x3 matrix + 3 offset)
    color_matrix: List[List[float]] = field(default_factory=lambda: [
        [1.0, 0.0, 0.0],
        [0.0, 1.0, 0.0],
        [0.0, 0.0, 1.0]
    ])
    color_offset: List[float] = field(default_factory=lambda: [0.0, 0.0, 0.0])

    # Tone curve (points: input, output in 0-1)
    tone_curve: List[Tuple[float, float]] = field(default_factory=lambda: [
        (0.0, 0.0), (0.25, 0.25), (0.5, 0.5), (0.75, 0.75), (1.0, 1.0)
    ])

    # Grain
    grain_strength: float = 0.15
    grain_size: float = 1.0
    grain_iso: int = 400

    # Halation (highlight bloom)
    halation_strength: float = 0.1
    halation_threshold: float = 0.85
    halation_radius: int = 15

    # Light leaks
    light_leak_strength: float = 0.05
    light_leak_type: str = "none"  # "none", "subtle", "vintage", "dramatic"

    # Vignetting
    vignette_strength: float = 0.15
    vignette_radius: float = 0.8

    # Color saturation/contrast
    saturation: float = 1.0
    contrast: float = 1.0
    temperature_shift: float = 0.0  # Negative = cooler, positive = warmer
    tint_shift: float = 0.0  # Negative = green, positive = magenta

    # Special effects
    add_film_border: bool = False
    border_color: Tuple[int, int, int] = (20, 20, 20)
    border_width: int = 20

    # Date stamp
    add_date_stamp: bool = False
    date_format: str = "%Y-%m-%d"
    stamp_position: str = "bottom_right"  # "bottom_right", "bottom_left", "top_right", "top_left"
    stamp_font_scale: float = 0.5
    stamp_color: Tuple[int, int, int] = (200, 200, 200)
    stamp_bg_color: Tuple[int, int, int] = (0, 0, 0)
    stamp_bg_alpha: float = 0.5


@dataclass
class FilmProcessorConfig:
    """Film processor configuration."""
    # Default preset
    default_preset: FilmPreset = FilmPreset.PORTRA_400

    # Preset definitions
    presets: Dict[FilmPreset, FilmPresetConfig] = field(default_factory=dict)

    # Processing options
    process_in_linear: bool = True  # Apply in linear color space
    preserve_highlights: bool = True
    preserve_shadows: bool = True

    # Performance
    use_gpu: bool = False
    tile_size: int = 512  # For large image processing

    def __post_init__(self):
        if not self.presets:
            self.presets = self._create_default_presets()

    def _create_default_presets(self) -> Dict[FilmPreset, FilmPresetConfig]:
        """Create default film presets."""
        return {
            FilmPreset.PORTRA_400: FilmPresetConfig(
                name="Portra 400",
                color_matrix=[
                    [1.02, -0.01, -0.01],
                    [-0.01, 1.01, -0.01],
                    [0.01, 0.01, 0.98]
                ],
                color_offset=[0.005, 0.002, -0.003],
                tone_curve=[
                    (0.0, 0.02), (0.1, 0.12), (0.25, 0.28),
                    (0.5, 0.52), (0.75, 0.78), (0.9, 0.92), (1.0, 0.98)
                ],
                grain_strength=0.12,
                grain_size=1.2,
                grain_iso=400,
                halation_strength=0.08,
                halation_threshold=0.88,
                halation_radius=12,
                light_leak_strength=0.03,
                light_leak_type="subtle",
                vignette_strength=0.12,
                saturation=1.05,
                contrast=0.98,
                temperature_shift=150,  # Slightly warm
                tint_shift=-5,
            ),
            FilmPreset.KODAK_GOLD_200: FilmPresetConfig(
                name="Kodak Gold 200",
                color_matrix=[
                    [1.05, -0.02, -0.01],
                    [-0.01, 1.02, -0.01],
                    [0.02, 0.01, 0.95]
                ],
                color_offset=[0.01, 0.005, -0.005],
                tone_curve=[
                    (0.0, 0.01), (0.1, 0.11), (0.25, 0.27),
                    (0.5, 0.51), (0.75, 0.77), (0.9, 0.91), (1.0, 0.97)
                ],
                grain_strength=0.1,
                grain_size=1.0,
                grain_iso=200,
                halation_strength=0.06,
                halation_threshold=0.9,
                halation_radius=10,
                light_leak_strength=0.02,
                light_leak_type="subtle",
                vignette_strength=0.1,
                saturation=1.1,
                contrast=1.02,
                temperature_shift=200,
                tint_shift=-10,
            ),
            FilmPreset.CINESTILL_800T: FilmPresetConfig(
                name="Cinestill 800T",
                color_matrix=[
                    [0.98, 0.01, 0.02],
                    [-0.01, 1.0, 0.01],
                    [0.03, -0.01, 1.05]
                ],
                color_offset=[-0.005, 0.0, 0.01],
                tone_curve=[
                    (0.0, 0.03), (0.1, 0.13), (0.25, 0.3),
                    (0.5, 0.55), (0.75, 0.8), (0.9, 0.93), (1.0, 0.98)
                ],
                grain_strength=0.18,
                grain_size=1.5,
                grain_iso=800,
                halation_strength=0.25,  # Strong halation - signature look
                halation_threshold=0.8,
                halation_radius=20,
                light_leak_strength=0.08,
                light_leak_type="vintage",
                vignette_strength=0.15,
                saturation=0.95,
                contrast=1.05,
                temperature_shift=-100,  # Tungsten balanced - cooler
                tint_shift=10,
            ),
            FilmPreset.ILFORD_HP5: FilmPresetConfig(
                name="Ilford HP5 Plus 400",
                color_matrix=[
                    [0.33, 0.33, 0.33],
                    [0.33, 0.33, 0.33],
                    [0.33, 0.33, 0.33]
                ],
                color_offset=[0.0, 0.0, 0.0],
                tone_curve=[
                    (0.0, 0.02), (0.1, 0.1), (0.25, 0.25),
                    (0.5, 0.5), (0.75, 0.75), (0.9, 0.9), (1.0, 0.98)
                ],
                grain_strength=0.22,
                grain_size=1.3,
                grain_iso=400,
                halation_strength=0.15,
                halation_threshold=0.85,
                halation_radius=15,
                light_leak_strength=0.04,
                light_leak_type="subtle",
                vignette_strength=0.18,
                saturation=0.0,  # B&W
                contrast=1.15,
                temperature_shift=0,
                tint_shift=0,
            ),
            FilmPreset.FUJI_PRO_400H: FilmPresetConfig(
                name="Fujifilm Pro 400H",
                color_matrix=[
                    [1.0, -0.01, 0.0],
                    [-0.01, 1.02, -0.01],
                    [0.01, -0.02, 1.05]
                ],
                color_offset=[0.0, 0.005, 0.01],
                tone_curve=[
                    (0.0, 0.01), (0.1, 0.1), (0.25, 0.26),
                    (0.5, 0.5), (0.75, 0.76), (0.9, 0.9), (1.0, 0.97)
                ],
                grain_strength=0.08,
                grain_size=0.9,
                grain_iso=400,
                halation_strength=0.05,
                halation_threshold=0.92,
                halation_radius=8,
                light_leak_strength=0.01,
                light_leak_type="none",
                vignette_strength=0.08,
                saturation=0.95,
                contrast=0.95,
                temperature_shift=-50,  # Cool, pastel look
                tint_shift=15,  # Magenta shift - signature Fujifilm look
            ),
            FilmPreset.KODAK_TRI_X_400: FilmPresetConfig(
                name="Kodak Tri-X 400",
                color_matrix=[
                    [0.33, 0.33, 0.33],
                    [0.33, 0.33, 0.33],
                    [0.33, 0.33, 0.33]
                ],
                color_offset=[0.0, 0.0, 0.0],
                tone_curve=[
                    (0.0, 0.03), (0.1, 0.12), (0.25, 0.28),
                    (0.5, 0.52), (0.75, 0.78), (0.9, 0.92), (1.0, 0.97)
                ],
                grain_strength=0.25,
                grain_size=1.4,
                grain_iso=400,
                halation_strength=0.2,
                halation_threshold=0.8,
                halation_radius=18,
                light_leak_strength=0.05,
                light_leak_type="vintage",
                vignette_strength=0.2,
                saturation=0.0,
                contrast=1.2,
                temperature_shift=0,
                tint_shift=0,
            ),
            FilmPreset.CINESTILL_50D: FilmPresetConfig(
                name="Cinestill 50D",
                color_matrix=[
                    [1.03, -0.01, -0.01],
                    [-0.01, 1.01, -0.01],
                    [-0.01, 0.0, 1.02]
                ],
                color_offset=[0.005, 0.002, 0.003],
                tone_curve=[
                    (0.0, 0.0), (0.1, 0.09), (0.25, 0.24),
                    (0.5, 0.49), (0.75, 0.74), (0.9, 0.89), (1.0, 0.96)
                ],
                grain_strength=0.04,
                grain_size=0.7,
                grain_iso=50,
                halation_strength=0.15,  # Still has halation
                halation_threshold=0.88,
                halation_radius=12,
                light_leak_strength=0.02,
                light_leak_type="subtle",
                vignette_strength=0.1,
                saturation=1.15,
                contrast=1.0,
                temperature_shift=100,
                tint_shift=-5,
            ),
            FilmPreset.EKTAR_100: FilmPresetConfig(
                name="Ektar 100",
                color_matrix=[
                    [1.05, -0.02, -0.01],
                    [-0.01, 1.03, -0.01],
                    [0.01, 0.0, 0.98]
                ],
                color_offset=[0.01, 0.005, -0.002],
                tone_curve=[
                    (0.0, 0.0), (0.1, 0.09), (0.25, 0.24),
                    (0.5, 0.49), (0.75, 0.74), (0.9, 0.89), (1.0, 0.96)
                ],
                grain_strength=0.03,
                grain_size=0.6,
                grain_iso=100,
                halation_strength=0.03,
                halation_threshold=0.93,
                halation_radius=6,
                light_leak_strength=0.01,
                light_leak_type="none",
                vignette_strength=0.05,
                saturation=1.25,  # Very saturated
                contrast=1.05,
                temperature_shift=150,
                tint_shift=-10,
            ),
            FilmPreset.BLACK_AND_WHITE: FilmPresetConfig(
                name="Black & White",
                color_matrix=[
                    [0.299, 0.587, 0.114],
                    [0.299, 0.587, 0.114],
                    [0.299, 0.587, 0.114]
                ],
                color_offset=[0.0, 0.0, 0.0],
                tone_curve=[
                    (0.0, 0.02), (0.1, 0.1), (0.25, 0.25),
                    (0.5, 0.5), (0.75, 0.75), (0.9, 0.9), (1.0, 0.98)
                ],
                grain_strength=0.15,
                grain_size=1.1,
                grain_iso=400,
                halation_strength=0.1,
                halation_threshold=0.88,
                halation_radius=12,
                light_leak_strength=0.03,
                light_leak_type="subtle",
                vignette_strength=0.15,
                saturation=0.0,
                contrast=1.1,
                temperature_shift=0,
                tint_shift=0,
            ),
        }


@dataclass
class UIConfig:
    """UI/Overlay configuration."""
    # Colors (BGR format for OpenCV)
    primary_color: Tuple[int, int, int] = (0, 255, 255)  # Yellow/Gold
    secondary_color: Tuple[int, int, int] = (255, 255, 255)  # White
    accent_color: Tuple[int, int, int] = (0, 200, 255)  # Orange
    warning_color: Tuple[int, int, int] = (0, 100, 255)  # Orange-Red
    error_color: Tuple[int, int, int] = (0, 0, 255)  # Red
    success_color: Tuple[int, int, int] = (0, 255, 0)  # Green

    # Font
    font_face: int = 0  # cv2.FONT_HERSHEY_SIMPLEX
    font_scale: float = 0.6
    font_thickness: int = 1

    # Overlay opacity
    overlay_alpha: float = 0.7
    panel_bg_color: Tuple[int, int, int] = (0, 0, 0)
    panel_bg_alpha: float = 0.5

    # Animation
    enable_animations: bool = True
    animation_duration_ms: int = 300

    # Layout
    margin: int = 10
    panel_padding: int = 8
    line_spacing: int = 4


@dataclass
class AppConfig:
    """Main application configuration."""
    camera: CameraConfig = field(default_factory=CameraConfig)
    composition: CompositionConfig = field(default_factory=CompositionConfig)
    tracking: TrackingConfig = field(default_factory=TrackingConfig)
    auto_frame: AutoFrameConfig = field(default_factory=AutoFrameConfig)
    light_analysis: LightAnalysisConfig = field(default_factory=LightAnalysisConfig)
    film_processor: FilmProcessorConfig = field(default_factory=FilmProcessorConfig)
    ui: UIConfig = field(default_factory=UIConfig)

    # General
    debug_mode: bool = False
    log_level: str = "INFO"
    save_output: bool = False
    output_dir: str = "./output"

    def to_dict(self) -> dict:
        """Convert config to dictionary for serialization."""
        # This is a simplified version - in practice you'd want a proper serializer
        return {
            "camera": self.camera.__dict__,
            "composition": self.composition.__dict__,
            "tracking": self.tracking.__dict__,
            "auto_frame": self.auto_frame.__dict__,
            "light_analysis": self.light_analysis.__dict__,
            "film_processor": {
                "default_preset": self.film_processor.default_preset.value,
                # Presets are complex - skip for now
            },
            "ui": self.ui.__dict__,
            "debug_mode": self.debug_mode,
            "log_level": self.log_level,
        }

    @classmethod
    def from_file(cls, path: str) -> "AppConfig":
        """Load configuration from JSON file."""
        with open(path, 'r') as f:
            data = json.load(f)
        # In practice, you'd deserialize properly
        return cls()

    def save_to_file(self, path: str) -> None:
        """Save configuration to JSON file."""
        Path(path).parent.mkdir(parents=True, exist_ok=True)
        with open(path, 'w') as f:
            json.dump(self.to_dict(), f, indent=2)


# Default configuration instance
DEFAULT_CONFIG = AppConfig()


def get_config() -> AppConfig:
    """Get the default configuration."""
    return DEFAULT_CONFIG


def load_config(path: Optional[str] = None) -> AppConfig:
    """Load configuration from file or return default."""
    if path and Path(path).exists():
        return AppConfig.from_file(path)
    return DEFAULT_CONFIG