"""
Light Analyzer for Framed AI Camera System.

Analyzes lighting conditions, color temperature, exposure, dynamic range,
and classifies scenes for optimal camera settings and film simulation.
"""

import cv2
import numpy as np
import logging
import math
from typing import Dict, List, Tuple, Optional, Any
from dataclasses import dataclass, field
from enum import Enum

from ..config.settings import LightAnalysisConfig, AppConfig
from ..utils.image_utils import ensure_gray, ensure_color, to_linear, to_srgb
from ..utils.math_utils import clamp

logger = logging.getLogger(__name__)


class LightQuality(Enum):
    """Lighting quality classification."""
    HARSH = "harsh"          # High contrast, hard shadows
    SOFT = "soft"            # Low contrast, diffused
    MIXED = "mixed"          # Combination
    LOW_KEY = "low_key"      # Mostly dark
    HIGH_KEY = "high_key"    # Mostly bright
    BACKLIT = "backlit"      # Strong backlight
    FLAT = "flat"            # Very low contrast


class LightDirection(Enum):
    """Light direction relative to camera."""
    FRONT = "front"
    SIDE = "side"
    BACK = "back"
    TOP = "top"
    BOTTOM = "bottom"
    AMBIENT = "ambient"      # No clear direction
    UNKNOWN = "unknown"


@dataclass
class LightInfo:
    """Complete light analysis result."""
    # Quality
    quality: LightQuality = LightQuality.UNKNOWN
    quality_score: float = 0.5  # 0-1

    # Direction
    direction: LightDirection = LightDirection.UNKNOWN
    direction_confidence: float = 0.0

    # Color temperature (Kelvin)
    color_temperature: float = 5500.0
    temp_confidence: float = 0.0
    tint: float = 0.0  # Green-Magenta shift

    # Exposure
    mean_brightness: float = 0.5  # 0-1
    exposure_score: float = 0.5   # 0-1 (1 = well exposed)
    is_overexposed: bool = False
    is_underexposed: bool = False
    highlight_clipping: float = 0.0  # Fraction of clipped highlights
    shadow_clipping: float = 0.0     # Fraction of clipped shadows

    # Contrast & Dynamic Range
    contrast: float = 0.5  # RMS contrast 0-1
    dynamic_range: float = 0.0  # Stops (approximate)
    dr_percentiles: Tuple[float, float] = (1.0, 99.0)

    # Color
    dominant_colors: List[Tuple[np.ndarray, float]] = field(default_factory=list)  # (color, weight)
    color_cast: Optional[str] = None  # "warm", "cool", "green", "magenta"

    # Scene
    scene_category: str = "unknown"
    scene_confidence: float = 0.0

    # Regions
    subject_brightness: Optional[float] = None
    background_brightness: Optional[float] = None
    light_ratio: Optional[float] = None  # Subject/background ratio

    # Metadata
    metadata: Dict[str, Any] = field(default_factory=dict)


class LightAnalyzer:
    """
    Real-time light and scene analyzer.

    "Reads the light, the subject and the composition" - analyzes
    lighting conditions for optimal exposure and film simulation.
    """

    def __init__(self, config: Optional[LightAnalysisConfig] = None):
        self.config = config or LightAnalysisConfig()
        self._last_analysis: Optional[LightInfo] = None

    def analyze(self, frame: np.ndarray,
                subject_regions: Optional[List[Tuple[float, float, float, float]]] = None) -> LightInfo:
        """
        Analyze lighting in frame.

        Args:
            frame: Input image (BGR)
            subject_regions: Optional list of subject bboxes (x, y, w, h) normalized

        Returns:
            LightInfo with complete analysis
        """
        h, w = frame.shape[:2]

        # Convert to various color spaces
        gray = ensure_gray(frame).astype(np.float32) / 255.0
        rgb = ensure_color(frame).astype(np.float32) / 255.0
        lab = cv2.cvtColor(frame, cv2.COLOR_BGR2LAB).astype(np.float32)
        hsv = cv2.cvtColor(frame, cv2.COLOR_BGR2HSV).astype(np.float32)

        # Create mask for subject region if provided
        subject_mask = None
        if subject_regions:
            subject_mask = np.zeros((h, w), dtype=np.uint8)
            for x, y, bw, bh in subject_regions:
                x1, y1 = int(x * w), int(y * h)
                x2, y2 = int((x + bw) * w), int((y + bh) * h)
                subject_mask[y1:y2, x1:x2] = 255

        # Analyze components
        brightness_info = self._analyze_brightness(gray, subject_mask)
        contrast_info = self._analyze_contrast(gray, subject_mask)
        color_info = self._analyze_color(rgb, lab, hsv, subject_mask)
        direction_info = self._analyze_light_direction(gray, lab, subject_mask)
        dr_info = self._analyze_dynamic_range(gray)
        scene_info = self._classify_scene(rgb, gray, brightness_info, contrast_info)

        # Combine into LightInfo
        info = LightInfo(
            # Quality
            quality=brightness_info["quality"],
            quality_score=brightness_info["quality_score"],

            # Direction
            direction=direction_info["direction"],
            direction_confidence=direction_info["confidence"],

            # Color temperature
            color_temperature=color_info["temperature"],
            temp_confidence=color_info["temp_confidence"],
            tint=color_info["tint"],

            # Exposure
            mean_brightness=brightness_info["mean"],
            exposure_score=brightness_info["exposure_score"],
            is_overexposed=brightness_info["overexposed"],
            is_underexposed=brightness_info["underexposed"],
            highlight_clipping=brightness_info["highlight_clip"],
            shadow_clipping=brightness_info["shadow_clip"],

            # Contrast & DR
            contrast=contrast_info["rms_contrast"],
            dynamic_range=dr_info["stops"],
            dr_percentiles=self.config.dr_percentiles,

            # Color
            dominant_colors=color_info["dominant_colors"],
            color_cast=color_info["cast"],

            # Scene
            scene_category=scene_info["category"],
            scene_confidence=scene_info["confidence"],

            # Regions
            subject_brightness=brightness_info.get("subject_mean"),
            background_brightness=brightness_info.get("background_mean"),
            light_ratio=brightness_info.get("light_ratio"),

            metadata={
                "histogram": brightness_info["histogram"].tolist(),
                "contrast_details": contrast_info,
                "color_details": color_info,
            }
        )

        self._last_analysis = info
        return info

    def _analyze_brightness(self, gray: np.ndarray,
                            mask: Optional[np.ndarray] = None) -> Dict[str, Any]:
        """Analyze brightness and exposure."""
        # Overall statistics
        if mask is not None:
            masked_pixels = gray[mask > 0]
            if len(masked_pixels) > 0:
                subject_mean = float(masked_pixels.mean())
            else:
                subject_mean = float(gray.mean())
            background_pixels = gray[mask == 0]
            background_mean = float(background_pixels.mean()) if len(background_pixels) > 0 else subject_mean
        else:
            subject_mean = float(gray.mean())
            background_mean = subject_mean

        mean_brightness = float(gray.mean())

        # Histogram
        hist = cv2.calcHist([(gray * 255).astype(np.uint8)], [0], mask, [256], [0, 256])
        hist = hist.flatten() / hist.sum()

        # Clipping analysis
        highlight_clip = float(hist[250:].sum())  # Top 6 values
        shadow_clip = float(hist[:6].sum())       # Bottom 6 values

        # Exposure scoring
        # Ideal mean around 0.4-0.6 (18% gray ~ 0.45 in sRGB)
        if mean_brightness < 0.2:
            exposure_score = mean_brightness / 0.2 * 0.5
            underexposed = True
            overexposed = False
        elif mean_brightness > 0.8:
            exposure_score = (1.0 - mean_brightness) / 0.2 * 0.5
            underexposed = False
            overexposed = True
        else:
            # Peak around 0.45
            exposure_score = 1.0 - abs(mean_brightness - 0.45) / 0.45
            underexposed = False
            overexposed = False

        exposure_score = clamp(exposure_score, 0, 1)

        # Quality classification
        if highlight_clip > 0.1:
            quality = LightQuality.HIGH_KEY if mean_brightness > 0.7 else LightQuality.HARSH
        elif shadow_clip > 0.1:
            quality = LightQuality.LOW_KEY
        elif contrast_info := self._quick_contrast(gray) > 0.5:
            quality = LightQuality.HARSH
        elif contrast_info < 0.2:
            quality = LightQuality.SOFT
        else:
            quality = LightQuality.MIXED

        quality_score = 1.0 - (highlight_clip + shadow_clip)

        # Light ratio (subject vs background)
        light_ratio = subject_mean / max(background_mean, 0.001) if background_mean > 0 else 1.0

        return {
            "mean": mean_brightness,
            "subject_mean": subject_mean,
            "background_mean": background_mean,
            "light_ratio": light_ratio,
            "exposure_score": exposure_score,
            "overexposed": overexposed,
            "underexposed": underexposed,
            "highlight_clip": highlight_clip,
            "shadow_clip": shadow_clip,
            "quality": quality,
            "quality_score": quality_score,
            "histogram": hist,
        }

    def _quick_contrast(self, gray: np.ndarray) -> float:
        """Quick RMS contrast estimate."""
        return float(gray.std())

    def _analyze_contrast(self, gray: np.ndarray,
                          mask: Optional[np.ndarray] = None) -> Dict[str, Any]:
        """Analyze contrast characteristics."""
        if mask is not None:
            pixels = gray[mask > 0]
        else:
            pixels = gray.flatten()

        rms_contrast = float(pixels.std())
        michelson = float((pixels.max() - pixels.min()) / (pixels.max() + pixels.min() + 1e-6))

        # Local contrast (using Laplacian)
        laplacian = cv2.Laplacian((gray * 255).astype(np.uint8), cv2.CV_32F)
        local_contrast = float(np.abs(laplacian).mean() / 255.0)

        return {
            "rms_contrast": rms_contrast,
            "michelson_contrast": michelson,
            "local_contrast": local_contrast,
        }

    def _analyze_color(self, rgb: np.ndarray, lab: np.ndarray, hsv: np.ndarray,
                       mask: Optional[np.ndarray] = None) -> Dict[str, Any]:
        """Analyze color temperature, tint, and dominant colors."""
        h, w = rgb.shape[:2]

        if mask is not None:
            pixels = rgb[mask > 0]
            lab_pixels = lab[mask > 0]
            hsv_pixels = hsv[mask > 0]
        else:
            # Sample for performance
            step = max(1, (h * w) // 10000)
            pixels = rgb[::step, ::step].reshape(-1, 3)
            lab_pixels = lab[::step, ::step].reshape(-1, 3)
            hsv_pixels = hsv[::step, ::step].reshape(-1, 3)

        # Color temperature estimation using gray world / white patch
        temp, temp_conf = self._estimate_color_temperature(pixels, lab_pixels)

        # Tint (green-magenta) from Lab a* channel
        tint = float(lab_pixels[:, 1].mean())  # a* channel: -128 to +127, 0=neutral
        tint = tint / 127.0  # Normalize to -1 to 1

        # Dominant colors (k-means clustering)
        dominant_colors = self._get_dominant_colors(pixels, k=5)

        # Color cast detection
        cast = self._detect_color_cast(rgb, lab_pixels, hsv_pixels)

        return {
            "temperature": temp,
            "temp_confidence": temp_conf,
            "tint": tint,
            "dominant_colors": dominant_colors,
            "cast": cast,
        }

    def _estimate_color_temperature(self, rgb_pixels: np.ndarray,
                                     lab_pixels: np.ndarray) -> Tuple[float, float]:
        """Estimate color temperature in Kelvin."""
        # Method 1: Gray world assumption on RGB
        mean_r = rgb_pixels[:, 0].mean()
        mean_g = rgb_pixels[:, 1].mean()
        mean_b = rgb_pixels[:, 2].mean()

        # R/B ratio correlates with temperature
        if mean_b > 0:
            rb_ratio = mean_r / mean_b
            # Approximate mapping (very rough)
            # RB ratio ~ 1.0 at 5500K, higher = warmer, lower = cooler
            temp = 5500 * (rb_ratio ** 1.5)
        else:
            temp = 5500

        # Method 2: Lab blue-yellow axis (b*)
        mean_b_star = lab_pixels[:, 2].mean()  # b*: -128 to +127, + = yellow, - = blue
        temp2 = 5500 - mean_b_star * 100  # Rough calibration

        # Combine
        temp = (temp + temp2) / 2
        temp = clamp(temp, 1000, 20000)

        # Confidence based on color variation
        color_std = rgb_pixels.std(axis=0).mean()
        conf = clamp(1.0 - color_std * 2, 0, 1)

        return temp, conf

    def _get_dominant_colors(self, pixels: np.ndarray, k: int = 5) -> List[Tuple[np.ndarray, float]]:
        """Extract dominant colors using k-means."""
        if len(pixels) < k:
            return []

        # Sample for k-means
        sample_size = min(5000, len(pixels))
        indices = np.random.choice(len(pixels), sample_size, replace=False)
        sample = pixels[indices]

        # K-means
        criteria = (cv2.TERM_CRITERIA_EPS + cv2.TERM_CRITERIA_MAX_ITER, 10, 1.0)
        _, labels, centers = cv2.kmeans(
            sample.astype(np.float32), k, None, criteria, 3, cv2.KMEANS_RANDOM_CENTERS
        )

        # Count labels
        unique, counts = np.unique(labels, return_counts=True)
        weights = counts / counts.sum()

        # Sort by weight
        sorted_idx = np.argsort(weights)[::-1]

        results = []
        for idx in sorted_idx:
            color = centers[idx] * 255  # Back to 0-255
            results.append((color.astype(np.uint8), float(weights[idx])))

        return results

    def _detect_color_cast(self, rgb: np.ndarray,
                           lab_pixels: np.ndarray,
                           hsv_pixels: np.ndarray) -> Optional[str]:
        """Detect overall color cast."""
        # From Lab
        mean_a = lab_pixels[:, 1].mean()  # Green-Magenta
        mean_b = lab_pixels[:, 2].mean()  # Blue-Yellow

        # From HSV
        mean_h = hsv_pixels[:, 0].mean()
        mean_s = hsv_pixels[:, 1].mean()

        casts = []

        if mean_a > 10:
            casts.append("magenta")
        elif mean_a < -10:
            casts.append("green")

        if mean_b > 10:
            casts.append("warm")
        elif mean_b < -10:
            casts.append("cool")

        # Check saturation
        if mean_s < 30:
            return "neutral" if not casts else "+".join(casts) + " (desaturated)"

        return "+".join(casts) if casts else "neutral"

    def _analyze_light_direction(self, gray: np.ndarray, lab: np.ndarray,
                                  mask: Optional[np.ndarray] = None) -> Dict[str, Any]:
        """Estimate light direction from shading."""
        h, w = gray.shape

        # Compute gradients
        grad_x = cv2.Sobel(gray, cv2.CV_32F, 1, 0, ksize=3)
        grad_y = cv2.Sobel(gray, cv2.CV_32F, 0, 1, ksize=3)

        # Gradient magnitude and direction
        mag = cv2.magnitude(grad_x, grad_y)
        angle = cv2.phase(grad_x, grad_y, angleInDegrees=True)

        # Weight by magnitude (stronger edges = more reliable)
        if mask is not None:
            mag = mag * (mask / 255.0)

        # Histogram of gradient directions
        hist, bins = np.histogram(angle.flatten(), bins=36, range=(0, 360),
                                   weights=mag.flatten())

        # Find dominant gradient direction
        if hist.sum() > 0:
            dominant_bin = np.argmax(hist)
            dominant_angle = bins[dominant_bin]
            confidence = hist[dominant_bin] / hist.sum()
        else:
            dominant_angle = 0
            confidence = 0

        # Light direction is perpendicular to gradient (light comes from bright side)
        light_angle = (dominant_angle + 90) % 360

        # Classify direction
        if confidence < 0.15:
            direction = LightDirection.AMBIENT
        elif 315 <= light_angle < 45:
            direction = LightDirection.FRONT
        elif 45 <= light_angle < 135:
            direction = LightDirection.SIDE
        elif 135 <= light_angle < 225:
            direction = LightDirection.BACK
        elif 225 <= light_angle < 315:
            direction = LightDirection.SIDE
        else:
            direction = LightDirection.UNKNOWN

        # Also check top/bottom lighting from vertical gradient
        vert_grad = grad_y.mean()
        if abs(vert_grad) > mag.mean() * 0.3:
            if vert_grad > 0:
                direction = LightDirection.TOP
            else:
                direction = LightDirection.BOTTOM

        return {
            "direction": direction,
            "confidence": float(confidence),
            "dominant_angle": float(dominant_angle),
        }

    def _analyze_dynamic_range(self, gray: np.ndarray) -> Dict[str, Any]:
        """Estimate dynamic range in stops."""
        # Use percentiles
        low_p, high_p = self.config.dr_percentiles
        low_val = np.percentile(gray, low_p)
        high_val = np.percentile(gray, high_p)

        if low_val > 0:
            dr_stops = math.log2(high_val / low_val)
        else:
            dr_stops = 0

        return {
            "stops": float(dr_stops),
            "low_percentile": float(low_val),
            "high_percentile": float(high_val),
        }

    def _classify_scene(self, rgb: np.ndarray, gray: np.ndarray,
                        brightness_info: Dict, contrast_info: Dict) -> Dict[str, Any]:
        """Classify scene category."""
        scores = {}

        # Portrait: skin tones, face-like regions
        # (Would need face detection for better accuracy)
        hsv = cv2.cvtColor((rgb * 255).astype(np.uint8), cv2.COLOR_BGR2HSV)
        skin_mask = cv2.inRange(hsv, (0, 20, 50), (25, 255, 255))
        skin_ratio = skin_mask.sum() / (hsv.shape[0] * hsv.shape[1] * 255)
        scores["portrait"] = skin_ratio * 2

        # Landscape: wide, horizontal, distinct layers
        h, w = gray.shape
        if w > h * 1.2:
            scores["landscape"] = 0.5

        # Night: low brightness, high contrast in highlights
        if brightness_info["mean"] < 0.3:
            scores["night"] = 0.7

        # Indoor: warm tones, lower dynamic range
        # (simplified)
        scores["indoor"] = 0.3

        # Architecture: strong lines, geometric
        edges = cv2.Canny((gray * 255).astype(np.uint8), 50, 150)
        lines = cv2.HoughLinesP(edges, 1, np.pi/180, 50, minLineLength=50, maxLineGap=10)
        if lines is not None and len(lines) > 20:
            scores["architecture"] = min(1.0, len(lines) / 100)

        # Nature: green tones
        green_mask = cv2.inRange(hsv, (35, 30, 30), (85, 255, 255))
        green_ratio = green_mask.sum() / (hsv.shape[0] * hsv.shape[1] * 255)
        scores["nature"] = green_ratio * 2

        # Street: mixed, people, vertical elements
        scores["street"] = 0.2

        # Action: motion blur (would need temporal)
        scores["action"] = 0.1

        # Macro: shallow DOF (hard to detect from single frame)
        scores["macro"] = 0.1

        # Normalize and pick best
        total = sum(scores.values())
        if total > 0:
            for k in scores:
                scores[k] /= total

        best_category = max(scores, key=scores.get)
        confidence = scores[best_category]

        return {
            "category": best_category,
            "confidence": float(confidence),
            "all_scores": scores,
        }

    def get_exposure_recommendations(self, info: LightInfo) -> Dict[str, Any]:
        """Get exposure adjustment recommendations."""
        recommendations = {
            "ev_compensation": 0.0,
            "suggested_iso": 100,
            "suggested_shutter": 1/125,
            "suggested_aperture": 2.8,
            "white_balance": "auto",
            "notes": []
        }

        # EV compensation
        if info.is_underexposed:
            recommendations["ev_compensation"] = +1.0
            recommendations["notes"].append("Increase exposure")
        elif info.is_overexposed:
            recommendations["ev_compensation"] = -1.0
            recommendations["notes"].append("Decrease exposure")

        # ISO suggestion based on light level
        if info.mean_brightness < 0.2:
            recommendations["suggested_iso"] = 1600
        elif info.mean_brightness < 0.4:
            recommendations["suggested_iso"] = 400
        elif info.mean_brightness < 0.6:
            recommendations["suggested_iso"] = 200
        else:
            recommendations["suggested_iso"] = 100

        # White balance
        if info.color_temperature < 3500:
            recommendations["white_balance"] = "tungsten"
        elif info.color_temperature < 5000:
            recommendations["white_balance"] = "fluorescent"
        elif info.color_temperature < 6500:
            recommendations["white_balance"] = "daylight"
        elif info.color_temperature < 8000:
            recommendations["white_balance"] = "cloudy"
        else:
            recommendations["white_balance"] = "shade"

        # Dynamic range warning
        if info.dynamic_range > 12:
            recommendations["notes"].append("High dynamic range - consider HDR")

        return recommendations

    def draw_analysis(self, frame: np.ndarray, info: LightInfo) -> np.ndarray:
        """Draw light analysis visualization."""
        result = frame.copy()
        h, w = frame.shape[:2]

        # Info panel
        panel_x, panel_y = 10, 10
        line_h = 22
        y = panel_y

        texts = [
            f"Quality: {info.quality.value} ({info.quality_score:.2f})",
            f"Direction: {info.direction.value} ({info.direction_confidence:.2f})",
            f"Temp: {info.color_temperature:.0f}K ({info.temp_confidence:.2f})",
            f"Tint: {info.tint:+.2f}",
            f"Brightness: {info.mean_brightness:.2f}",
            f"Exposure: {info.exposure_score:.2f} {'OVER' if info.is_overexposed else 'UNDER' if info.is_underexposed else 'OK'}",
            f"Contrast: {info.contrast:.2f}",
            f"DR: {info.dynamic_range:.1f} stops",
            f"Scene: {info.scene_category} ({info.scene_confidence:.2f})",
            f"Cast: {info.color_cast}",
        ]

        if info.light_ratio:
            texts.append(f"Light Ratio: {info.light_ratio:.2f}")

        for text in texts:
            cv2.putText(result, text, (panel_x, y),
                        cv2.FONT_HERSHEY_SIMPLEX, 0.5, (0, 255, 255), 1)
            y += line_h

        return result