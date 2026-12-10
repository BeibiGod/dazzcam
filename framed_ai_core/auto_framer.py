"""
Auto Framer for Framed AI Camera System.

Automatically suggests optimal crop/framing based on composition analysis,
subject tracking, and photographic principles.
"""

import cv2
import numpy as np
import logging
import math
from typing import List, Tuple, Optional, Dict, Any
from dataclasses import dataclass, field
from enum import Enum

from ..config.settings import AutoFrameConfig, AppConfig
from ..utils.math_utils import Point2D, Rect, clamp, lerp
from ..core.composition_analyzer import CompositionAnalyzer, CompositionRule
from ..core.subject_tracker import Track, TrackType

logger = logging.getLogger(__name__)


class CropStrategy(Enum):
    """Cropping strategy."""
    SUBJECT_CENTERED = "subject_centered"
    RULE_OF_THIRDS = "rule_of_thirds"
    GOLDEN_RATIO = "golden_ratio"
    BALANCED = "balanced"
    CINEMATIC = "cinematic"
    PORTRAIT = "portrait"
    LANDSCAPE = "landscape"
    SQUARE = "square"
    STORY = "story"  # 9:16


@dataclass
class CropSuggestion:
    """Single crop suggestion."""
    rect: Rect  # Normalized 0-1
    aspect_ratio: Tuple[int, int]
    strategy: CropStrategy
    confidence: float
    score_breakdown: Dict[str, float] = field(default_factory=dict)
    metadata: Dict[str, Any] = field(default_factory=dict)


class AutoFramer:
    """
    Automatic framing suggestion engine.

    Analyzes scene and suggests optimal crops for different aspect ratios
    based on composition rules and subject tracking.
    """

    def __init__(self, config: Optional[AutoFrameConfig] = None,
                 composition_analyzer: Optional[CompositionAnalyzer] = None):
        self.config = config or AutoFrameConfig()
        self.composition_analyzer = composition_analyzer or CompositionAnalyzer()

    def suggest_frame(self, frame: np.ndarray,
                      tracks: Optional[List[Track]] = None,
                      composition_analysis: Optional[Any] = None) -> List[CropSuggestion]:
        """
        Suggest optimal framing for the frame.

        Args:
            frame: Input image
            tracks: List of tracked subjects
            composition_analysis: Pre-computed composition analysis (optional)

        Returns:
            List of crop suggestions sorted by confidence
        """
        h, w = frame.shape[:2]

        # Get composition analysis if not provided
        if composition_analysis is None:
            subject_regions = [t.bbox for t in tracks] if tracks else None
            composition_analysis = self.composition_analyzer.analyze(frame, subject_regions)

        # Get subject regions
        subject_regions = []
        if tracks:
            for track in tracks:
                if track.state.value in ("tracked", "new"):
                    subject_regions.append(track.bbox)

        suggestions = []

        # Generate suggestions for each aspect ratio
        for aspect_w, aspect_h in self.config.aspect_ratios:
            strategy = self._infer_strategy(aspect_w, aspect_h)
            crop = self._compute_best_crop(
                frame, aspect_w, aspect_h, subject_regions,
                composition_analysis, strategy
            )
            if crop:
                suggestions.append(crop)

        # Sort by confidence
        suggestions.sort(key=lambda c: c.confidence, reverse=True)

        return suggestions

    def _infer_strategy(self, aspect_w: int, aspect_h: int) -> CropStrategy:
        """Infer cropping strategy from aspect ratio."""
        ratio = aspect_w / aspect_h

        if abs(ratio - 9/16) < 0.05:
            return CropStrategy.STORY
        elif abs(ratio - 16/9) < 0.05:
            return CropStrategy.CINEMATIC
        elif abs(ratio - 1.0) < 0.05:
            return CropStrategy.SQUARE
        elif abs(ratio - 3/4) < 0.05:
            return CropStrategy.PORTRAIT
        elif abs(ratio - 4/3) < 0.05:
            return CropStrategy.LANDSCAPE
        elif ratio > 1:
            return CropStrategy.LANDSCAPE
        else:
            return CropStrategy.PORTRAIT

    def _compute_best_crop(self, frame: np.ndarray,
                           aspect_w: int, aspect_h: int,
                           subject_regions: List[Rect],
                           composition_analysis: Any,
                           strategy: CropStrategy) -> Optional[CropSuggestion]:
        """Compute best crop for given aspect ratio and strategy."""
        h, w = frame.shape[:2]
        target_aspect = aspect_w / aspect_h
        current_aspect = w / h

        # Determine crop size
        if current_aspect > target_aspect:
            # Frame is wider - crop width
            crop_h = h
            crop_w = int(h * target_aspect)
        else:
            # Frame is taller - crop height
            crop_w = w
            crop_h = int(w / target_aspect)

        # Apply constraints
        min_w = int(w * self.config.min_crop_ratio)
        min_h = int(h * self.config.min_crop_ratio)
        max_w = int(w * self.config.max_crop_ratio)
        max_h = int(h * self.config.max_crop_ratio)

        crop_w = clamp(crop_w, min_w, max_w)
        crop_h = clamp(crop_h, min_h, max_h)

        # Generate candidate positions
        candidates = self._generate_crop_candidates(
            w, h, crop_w, crop_h, subject_regions, composition_analysis, strategy
        )

        if not candidates:
            return None

        # Score each candidate
        best_candidate = max(candidates, key=lambda c: c["score"])

        # Create suggestion
        rect = Rect(
            best_candidate["x"] / w,
            best_candidate["y"] / h,
            best_candidate["w"] / w,
            best_candidate["h"] / h
        )

        return CropSuggestion(
            rect=rect,
            aspect_ratio=(aspect_w, aspect_h),
            strategy=strategy,
            confidence=best_candidate["score"],
            score_breakdown=best_candidate["breakdown"],
            metadata={
                "method": strategy.value,
                "num_candidates": len(candidates),
            }
        )

    def _generate_crop_candidates(self, w: int, h: int,
                                   crop_w: int, crop_h: int,
                                   subject_regions: List[Rect],
                                   composition_analysis: Any,
                                   strategy: CropStrategy) -> List[Dict]:
        """Generate candidate crop positions."""
        candidates = []
        margin = int(min(w, h) * self.config.edge_margin)

        # Grid of candidate positions
        step_x = max(1, (w - crop_w) // 10)
        step_y = max(1, (h - crop_h) // 10)

        for y in range(margin, h - crop_h - margin + 1, step_y):
            for x in range(margin, w - crop_w - margin + 1, step_x):
                score, breakdown = self._score_crop(
                    x, y, crop_w, crop_h, w, h,
                    subject_regions, composition_analysis, strategy
                )
                candidates.append({
                    "x": x, "y": y, "w": crop_w, "h": crop_h,
                    "score": score, "breakdown": breakdown
                })

        return candidates

    def _score_crop(self, x: int, y: int, crop_w: int, crop_h: int,
                    w: int, h: int,
                    subject_regions: List[Rect],
                    composition_analysis: Any,
                    strategy: CropStrategy) -> Tuple[float, Dict[str, float]]:
        """Score a crop candidate."""
        crop_rect = Rect(x, y, crop_w, crop_h)
        crop_center = Point2D(x + crop_w/2, y + crop_h/2)

        breakdown = {}
        total_score = 0.0

        # Subject score
        subject_score = 0.0
        if subject_regions:
            # How well does crop include subjects?
            for region in subject_regions:
                # Convert to pixel coords
                subj_px = Rect(
                    region.x * w, region.y * h,
                    region.width * w, region.height * h
                )

                # Intersection over subject area
                inter = crop_rect.intersection(subj_px)
                if inter:
                    coverage = inter.area / subj_px.area
                else:
                    coverage = 0.0

                # Distance from crop center to subject center
                dist = crop_center.distance_to(subj_px.center)
                max_dist = math.hypot(crop_w, crop_h) / 2
                center_score = 1.0 - clamp(dist / max_dist, 0, 1)

                subject_score = max(subject_score, coverage * 0.7 + center_score * 0.3)

        breakdown["subject"] = subject_score
        total_score += subject_score * self.config.subject_weight

        # Composition score (rule of thirds alignment)
        comp_score = self._score_composition_alignment(crop_rect, w, h, composition_analysis)
        breakdown["composition"] = comp_score
        total_score += comp_score * self.config.composition_weight

        # Balance score
        balance_score = self._score_balance(crop_rect, w, h, composition_analysis)
        breakdown["balance"] = balance_score
        total_score += balance_score * self.config.balance_weight

        # Strategy-specific bonuses
        strategy_bonus = self._score_strategy(crop_rect, crop_center, w, h, strategy)
        breakdown["strategy"] = strategy_bonus
        total_score += strategy_bonus * 0.1  # Small bonus

        # Edge penalty (avoid crops too close to edge)
        edge_penalty = self._edge_penalty(x, y, crop_w, crop_h, w, h)
        breakdown["edge_penalty"] = -edge_penalty
        total_score -= edge_penalty * 0.1

        return clamp(total_score, 0, 1), breakdown

    def _score_composition_alignment(self, crop_rect: Rect, w: int, h: int,
                                      composition_analysis: Any) -> float:
        """Score how well crop aligns with composition guidelines."""
        if composition_analysis is None:
            return 0.5

        # Check rule of thirds alignment
        thirds_score = 0.0
        if CompositionRule.RULE_OF_THIRDS in composition_analysis.rule_scores:
            rot_score = composition_analysis.rule_scores[CompositionRule.RULE_OF_THIRDS]
            # Check if crop center aligns with power points
            crop_center = crop_rect.center
            power_points = [
                Point2D(w/3, h/3), Point2D(2*w/3, h/3),
                Point2D(w/3, 2*h/3), Point2D(2*w/3, 2*h/3)
            ]
            min_dist = min(crop_center.distance_to(pp) for pp in power_points)
            max_dist = math.hypot(w, h) / 3
            thirds_score = 1.0 - clamp(min_dist / max_dist, 0, 1)

        # Check subject position score
        subject_score = 0.0
        if CompositionRule.SUBJECT_POSITION in composition_analysis.rule_scores:
            subject_score = composition_analysis.rule_scores[CompositionRule.SUBJECT_POSITION].score

        return (thirds_score + subject_score) / 2

    def _score_balance(self, crop_rect: Rect, w: int, h: int,
                       composition_analysis: Any) -> float:
        """Score visual balance of crop."""
        if composition_analysis is None:
            return 0.5

        if CompositionRule.VISUAL_BALANCE in composition_analysis.rule_scores:
            return composition_analysis.rule_scores[CompositionRule.VISUAL_BALANCE].score

        return 0.5

    def _score_strategy(self, crop_rect: Rect, crop_center: Point2D,
                        w: int, h: int, strategy: CropStrategy) -> float:
        """Score based on cropping strategy."""
        score = 0.0

        if strategy == CropStrategy.RULE_OF_THIRDS:
            # Prefer crops where center is on third lines
            third_w, third_h = w / 3, h / 3
            v_dist = min(abs(crop_center.x - third_w), abs(crop_center.x - 2*third_w))
            h_dist = min(abs(crop_center.y - third_h), abs(crop_center.y - 2*third_h))
            score = 1.0 - clamp(min(v_dist, h_dist) / (max(w, h) / 6), 0, 1)

        elif strategy == CropStrategy.GOLDEN_RATIO:
            # Golden ratio points
            phi = 0.618
            gr_points = [
                Point2D(w * phi, h * phi),
                Point2D(w * (1-phi), h * phi),
                Point2D(w * phi, h * (1-phi)),
                Point2D(w * (1-phi), h * (1-phi)),
            ]
            min_dist = min(crop_center.distance_to(p) for p in gr_points)
            max_dist = math.hypot(w, h) / 2
            score = 1.0 - clamp(min_dist / max_dist, 0, 1)

        elif strategy == CropStrategy.CENTERED:
            # Prefer center
            dist = crop_center.distance_to(Point2D(w/2, h/2))
            max_dist = math.hypot(w, h) / 2
            score = 1.0 - clamp(dist / max_dist, 0, 1)

        elif strategy == CropStrategy.CINEMATIC:
            # Prefer slightly off-center (cinematic framing)
            # Center vertically, off-center horizontally
            target_x = w * 0.4 if crop_center.x < w/2 else w * 0.6
            target_y = h * 0.5
            dist = crop_center.distance_to(Point2D(target_x, target_y))
            max_dist = math.hypot(w, h) / 2
            score = 1.0 - clamp(dist / max_dist, 0, 1)

        elif strategy == CropStrategy.PORTRAIT:
            # Prefer upper portion (headroom)
            score = 1.0 - clamp(crop_center.y / (h * 0.6), 0, 1)

        return score

    def _edge_penalty(self, x: int, y: int, crop_w: int, crop_h: int,
                      w: int, h: int) -> float:
        """Penalty for crops too close to edges."""
        margin = min(w, h) * self.config.edge_margin

        penalties = []
        if x < margin:
            penalties.append((margin - x) / margin)
        if x + crop_w > w - margin:
            penalties.append((x + crop_w - (w - margin)) / margin)
        if y < margin:
            penalties.append((margin - y) / margin)
        if y + crop_h > h - margin:
            penalties.append((y + crop_h - (h - margin)) / margin)

        return max(penalties) if penalties else 0.0

    def get_best_crop(self, frame: np.ndarray,
                      tracks: Optional[List[Track]] = None,
                      aspect_ratio: Optional[Tuple[int, int]] = None) -> Optional[CropSuggestion]:
        """Get single best crop suggestion."""
        suggestions = self.suggest_frame(frame, tracks)
        if not suggestions:
            return None

        if aspect_ratio:
            for s in suggestions:
                if s.aspect_ratio == aspect_ratio:
                    return s

        return suggestions[0]

    def apply_crop(self, frame: np.ndarray, suggestion: CropSuggestion) -> np.ndarray:
        """Apply crop suggestion to frame."""
        h, w = frame.shape[:2]
        rect = suggestion.rect

        x1 = int(rect.x * w)
        y1 = int(rect.y * h)
        x2 = int((rect.x + rect.width) * w)
        y2 = int((rect.y + rect.height) * h)

        x1 = clamp(x1, 0, w - 1)
        y1 = clamp(y1, 0, h - 1)
        x2 = clamp(x2, x1 + 1, w)
        y2 = clamp(y2, y1 + 1, h)

        return frame[y1:y2, x1:x2]

    def draw_suggestions(self, frame: np.ndarray,
                         suggestions: List[CropSuggestion],
                         max_draw: int = 3) -> np.ndarray:
        """Draw crop suggestions on frame."""
        result = frame.copy()
        h, w = frame.shape[:2]

        colors = [
            (0, 255, 0),    # Best - green
            (0, 255, 255),  # Second - yellow
            (0, 165, 255),  # Third - orange
        ]

        for i, suggestion in enumerate(suggestions[:max_draw]):
            rect = suggestion.rect
            x1 = int(rect.x * w)
            y1 = int(rect.y * h)
            x2 = int((rect.x + rect.width) * w)
            y2 = int((rect.y + rect.height) * h)

            color = colors[i % len(colors)]
            thickness = 3 - i

            cv2.rectangle(result, (x1, y1), (x2, y2), color, thickness)

            # Label
            label = f"{suggestion.aspect_ratio[0]}:{suggestion.aspect_ratio[1]} {suggestion.confidence:.2f}"
            cv2.putText(result, label, (x1, y1 - 5),
                        cv2.FONT_HERSHEY_SIMPLEX, 0.5, color, 1)

        return result