"""
Film Processor for Framed AI Camera System.

Applies authentic film simulations including:
- Film grain (ISO-accurate)
- Halation (highlight bloom)
- Light leaks
- Color grading (film presets)
- Vignetting
- Date stamps with camera specs
"""

import cv2
import numpy as np
import logging
import math
import random
from typing import Dict, List, Tuple, Optional, Any
from dataclasses import dataclass, field
from datetime import datetime
from enum import Enum

from ..config.settings import (
    FilmProcessorConfig, FilmPresetConfig, FilmPreset,
    AppConfig
)
from ..utils.image_utils import (
    to_linear, to_srgb, apply_color_matrix, apply_tone_curve,
    apply_film_grain, apply_halation, apply_light_leak,
    apply_vignette, add_date_stamp, add_camera_specs_stamp,
    ensure_color
)

logger = logging.getLogger(__name__)


class ProcessingMode(Enum):
    """Processing quality mode."""
    FAST = "fast"          # Reduced quality for real-time
    BALANCED = "balanced"  # Good quality/performance
    HIGH = "high"          # Best quality


@dataclass
class ProcessingParams:
    """Runtime processing parameters."""
    preset: FilmPreset = FilmPreset.PORTRA_400
    strength: float = 1.0  # Global effect strength 0-1
    grain_override: Optional[float] = None
    halation_override: Optional[float] = None
    vignette_override: Optional[float] = None
    light_leak_override: Optional[float] = None
    custom_white_balance: Optional[Tuple[float, float, float]] = None
    custom_exposure: float = 0.0  # EV adjustment
    mode: ProcessingMode = ProcessingMode.BALANCED
    seed: Optional[int] = None  # For reproducible grain/leaks


class FilmProcessor:
    """
    Film-style post-processor.

    Applies authentic film looks with grain, halation, color grading,
    and vintage effects. Designed to match the "Framed" app aesthetic.
    """

    def __init__(self, config: Optional[FilmProcessorConfig] = None):
        self.config = config or FilmProcessorConfig()
        self._preset_cache: Dict[FilmPreset, FilmPresetConfig] = {}
        self._lut_cache: Dict[str, np.ndarray] = {}
        self._last_params: Optional[ProcessingParams] = None

    def process(self, frame: np.ndarray,
                params: Optional[ProcessingParams] = None) -> np.ndarray:
        """
        Apply film processing to frame.

        Args:
            frame: Input image (BGR, uint8)
            params: Processing parameters (uses defaults if None)

        Returns:
            Processed image (BGR, uint8)
        """
        if params is None:
            params = ProcessingParams(preset=self.config.default_preset)

        self._last_params = params
        preset_config = self.config.presets.get(params.preset)

        if preset_config is None:
            logger.warning(f"Preset {params.preset} not found, using default")
            preset_config = self.config.presets[self.config.default_preset]

        # Set seed for reproducibility
        if params.seed is not None:
            np.random.seed(params.seed)
            random.seed(params.seed)

        # Ensure color image
        frame = ensure_color(frame)

        # Convert to linear for processing
        if self.config.process_in_linear:
            linear = to_linear(frame)
        else:
            linear = frame.astype(np.float32) / 255.0

        # Apply exposure compensation
        if params.custom_exposure != 0:
            linear = linear * (2 ** params.custom_exposure)

        # Apply white balance
        if params.custom_white_balance is not None:
            linear = self._apply_white_balance(linear, params.custom_white_balance)

        # Apply color matrix
        strength = params.strength
        color_matrix = np.array(preset_config.color_matrix, dtype=np.float32)
        color_offset = np.array(preset_config.color_offset, dtype=np.float32)

        # Blend with identity based on strength
        identity_matrix = np.eye(3, dtype=np.float32)
        blended_matrix = lerp_matrix(identity_matrix, color_matrix, strength)
        blended_offset = color_offset * strength

        linear = apply_color_matrix(
            to_srgb(linear).astype(np.float32) / 255.0 if not self.config.process_in_linear else linear,
            blended_matrix, blended_offset
        )

        # Apply tone curve
        if params.mode != ProcessingMode.FAST:
            linear = self._apply_tone_curve(linear, preset_config.tone_curve, strength)

        # Convert back to uint8 for effects
        working = to_srgb(linear)

        # Apply film grain
        grain_strength = params.grain_override if params.grain_override is not None else preset_config.grain_strength
        grain_strength *= strength
        if grain_strength > 0:
            working = apply_film_grain(
                working,
                strength=grain_strength,
                size=preset_config.grain_size,
                iso=preset_config.grain_iso,
                seed=params.seed
            )

        # Apply halation
        halation_strength = params.halation_override if params.halation_override is not None else preset_config.halation_strength
        halation_strength *= strength
        if halation_strength > 0 and params.mode != ProcessingMode.FAST:
            working = apply_halation(
                working,
                strength=halation_strength,
                threshold=preset_config.halation_threshold,
                radius=preset_config.halation_radius
            )

        # Apply light leaks
        leak_strength = params.light_leak_override if params.light_leak_override is not None else preset_config.light_leak_strength
        leak_strength *= strength
        if leak_strength > 0 and preset_config.light_leak_type != "none" and params.mode == ProcessingMode.HIGH:
            working = apply_light_leak(
                working,
                leak_type=preset_config.light_leak_type,
                strength=leak_strength,
                seed=params.seed
            )

        # Apply vignette
        vignette_strength = params.vignette_override if params.vignette_override is not None else preset_config.vignette_strength
        vignette_strength *= strength
        if vignette_strength > 0:
            working = apply_vignette(
                working,
                strength=vignette_strength,
                radius=preset_config.vignette_radius
            )

        # Apply saturation/contrast adjustments
        working = self._apply_saturation_contrast(
            working,
            preset_config.saturation,
            preset_config.contrast,
            strength
        )

        # Apply temperature/tint shift
        if preset_config.temperature_shift != 0 or preset_config.tint_shift != 0:
            working = self._apply_temp_tint(
                working,
                preset_config.temperature_shift * strength,
                preset_config.tint_shift * strength
            )

        # Add film border if enabled
        if preset_config.add_film_border:
            working = self._add_film_border(
                working,
                preset_config.border_color,
                preset_config.border_width
            )

        # Add date stamp if enabled
        if preset_config.add_date_stamp:
            date_str = datetime.now().strftime(preset_config.date_format)
            working = add_date_stamp(
                working,
                date_str,
                position=preset_config.stamp_position,
                font_scale=preset_config.stamp_font_scale,
                color=preset_config.stamp_color,
                bg_color=preset_config.stamp_bg_color,
                bg_alpha=preset_config.stamp_bg_alpha
            )

        return working

    def _apply_white_balance(self, linear: np.ndarray,
                              wb_gains: Tuple[float, float, float]) -> np.ndarray:
        """Apply white balance gains in linear space."""
        result = linear.copy()
        result[:, :, 0] *= wb_gains[0]  # B
        result[:, :, 1] *= wb_gains[1]  # G
        result[:, :, 2] *= wb_gains[2]  # R
        return np.clip(result, 0, None)

    def _apply_tone_curve(self, linear: np.ndarray,
                           curve_points: List[Tuple[float, float]],
                           strength: float) -> np.ndarray:
        """Apply tone curve in linear space."""
        # Create LUT for linear -> linear mapping
        lut = np.zeros(256, dtype=np.float32)

        sorted_points = sorted(curve_points, key=lambda p: p[0])
        x_vals = [p[0] for p in sorted_points]
        y_vals = [p[1] for p in sorted_points]

        for i in range(256):
            x = i / 255.0
            # Linear interpolation
            y = np.interp(x, x_vals, y_vals)
            # Blend with identity
            lut[i] = lerp(x, y, strength)

        # Apply LUT
        h, w = linear.shape[:2]
        if len(linear.shape) == 3:
            # Apply to each channel
            for c in range(3):
                linear[:, :, c] = lut[(linear[:, :, c] * 255).astype(np.uint8)]
        else:
            linear = lut[(linear * 255).astype(np.uint8)]

        return np.clip(linear, 0, 1)

    def _apply_saturation_contrast(self, image: np.ndarray,
                                    saturation: float, contrast: float,
                                    strength: float) -> np.ndarray:
        """Apply saturation and contrast adjustments."""
        if saturation == 1.0 and contrast == 1.0:
            return image

        # Convert to HSV for saturation
        hsv = cv2.cvtColor(image, cv2.COLOR_BGR2HSV).astype(np.float32)

        # Blend saturation
        sat_factor = lerp(1.0, saturation, strength)
        hsv[:, :, 1] = np.clip(hsv[:, :, 1] * sat_factor, 0, 255)

        # Convert back
        result = cv2.cvtColor(hsv.astype(np.uint8), cv2.COLOR_HSV2BGR)

        # Contrast (in linear space)
        if contrast != 1.0:
            linear = to_linear(result)
            cont_factor = lerp(1.0, contrast, strength)
            # Contrast around middle gray (0.18 in linear ~ 0.5 in sRGB)
            linear = (linear - 0.18) * cont_factor + 0.18
            result = to_srgb(np.clip(linear, 0, 1))

        return result

    def _apply_temp_tint(self, image: np.ndarray,
                          temp_shift: float, tint_shift: float) -> np.ndarray:
        """Apply temperature and tint shifts."""
        # Simple RGB channel scaling
        result = image.astype(np.float32) / 255.0

        # Temperature: blue-yellow (affects B and R channels)
        if temp_shift > 0:  # Warmer
            result[:, :, 2] *= 1 + temp_shift / 1000  # More red
            result[:, :, 0] *= 1 - temp_shift / 2000  # Less blue
        elif temp_shift < 0:  # Cooler
            result[:, :, 0] *= 1 - temp_shift / 1000  # More blue
            result[:, :, 2] *= 1 + temp_shift / 2000  # Less red

        # Tint: green-magenta (affects G channel)
        if tint_shift > 0:  # Magenta
            result[:, :, 1] *= 1 - tint_shift / 1000
        elif tint_shift < 0:  # Green
            result[:, :, 1] *= 1 + tint_shift / 1000

        result = np.clip(result, 0, 1)
        return (result * 255).astype(np.uint8)

    def _add_film_border(self, image: np.ndarray,
                         color: Tuple[int, int, int],
                         width: int) -> np.ndarray:
        """Add film-style border."""
        h, w = image.shape[:2]
        bordered = cv2.copyMakeBorder(
            image, width, width, width, width,
            cv2.BORDER_CONSTANT, value=color
        )
        return bordered

    def process_batch(self, frames: List[np.ndarray],
                      params: Optional[ProcessingParams] = None) -> List[np.ndarray]:
        """Process multiple frames with consistent parameters."""
        if params is None:
            params = ProcessingParams(preset=self.config.default_preset)

        # Use same seed for consistency
        if params.seed is None:
            params.seed = random.randint(0, 2**32 - 1)

        results = []
        for i, frame in enumerate(frames):
            # Vary seed slightly per frame for grain variation
            frame_params = ProcessingParams(
                preset=params.preset,
                strength=params.strength,
                grain_override=params.grain_override,
                halation_override=params.halation_override,
                vignette_override=params.vignette_override,
                light_leak_override=params.light_leak_override,
                custom_white_balance=params.custom_white_balance,
                custom_exposure=params.custom_exposure,
                mode=params.mode,
                seed=params.seed + i
            )
            results.append(self.process(frame, frame_params))

        return results

    def create_preset_preview(self, frame: np.ndarray,
                              preset: FilmPreset,
                              size: Tuple[int, int] = (300, 300)) -> np.ndarray:
        """Create a preview of a preset on a frame."""
        params = ProcessingParams(preset=preset, mode=ProcessingMode.HIGH)
        processed = self.process(frame, params)
        return cv2.resize(processed, size, interpolation=cv2.INTER_AREA)

    def get_preset_info(self, preset: FilmPreset) -> Dict[str, Any]:
        """Get information about a preset."""
        config = self.config.presets.get(preset)
        if not config:
            return {}

        return {
            "name": config.name,
            "grain_iso": config.grain_iso,
            "grain_strength": config.grain_strength,
            "halation_strength": config.halation_strength,
            "vignette_strength": config.vignette_strength,
            "saturation": config.saturation,
            "contrast": config.contrast,
            "temperature_shift": config.temperature_shift,
            "tint_shift": config.tint_shift,
            "light_leak_type": config.light_leak_type,
            "add_date_stamp": config.add_date_stamp,
            "add_film_border": config.add_film_border,
        }

    def list_presets(self) -> List[Dict[str, Any]]:
        """List all available presets with info."""
        return [
            {"preset": preset, **self.get_preset_info(preset)}
            for preset in FilmPreset
            if preset != FilmPreset.CUSTOM
        ]


def lerp_matrix(a: np.ndarray, b: np.ndarray, t: float) -> np.ndarray:
    """Linear interpolation between two matrices."""
    return a + (b - a) * t


def lerp(a: float, b: float, t: float) -> float:
    return a + (b - a) * t


# Convenience function for quick processing
def quick_film_process(frame: np.ndarray,
                       preset: FilmPreset = FilmPreset.PORTRA_400,
                       strength: float = 1.0) -> np.ndarray:
    """Quick film processing with default config."""
    config = FilmProcessorConfig(default_preset=preset)
    processor = FilmProcessor(config)
    params = ProcessingParams(preset=preset, strength=strength)
    return processor.process(frame, params)