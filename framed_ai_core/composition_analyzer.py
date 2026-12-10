"""
Composition Analyzer for Framed AI Camera System.

Analyzes photographic composition in real-time using:
- Rule of thirds
- Leading lines detection
- Visual balance
- Subject positioning
"""

import cv2
import numpy as np
import logging
from typing import Dict, List, Tuple, Optional, Any
from dataclasses import dataclass, field
from enum import Enum

from ..config.settings import CompositionConfig, AppConfig
from ..utils.math_utils import Point2D, Rect, lerp
from ..utils.image_utils import ensure_gray

logger = logging.getLogger(__name__)


class CompositionRule(Enum):
    """Composition analysis rules."""
    RULE_OF_THIRDS = "rule_of_thirds"
    LEADING_LINES = "leading_lines"
    VISUAL_BALANCE = "visual_balance"
    SUBJECT_POSITION = "subject_position"
    SYMMETRY = "symmetry"
    FRAMING = "framing"
    NEGATIVE_SPACE = "negative_space"


@dataclass
class CompositionScore:
    """Score for a single composition rule."""
    rule: CompositionRule
    score: float  # 0-1
    details: Dict[str, Any] = field(default_factory=dict)
    regions: List[Rect] = field(default_factory=list)  # Relevant image regions


@dataclass
class CompositionAnalysis:
    """Complete composition analysis result."""
    overall_score: float  # 0-1
    rule_scores: Dict[CompositionRule, CompositionScore] = field(default_factory=dict)
    suggested_crops: List[Tuple[Rect, float]] = field(default_factory=list)  # (crop, confidence)
    grid_overlay: Optional[np.ndarray] = None  # Visualization
    metadata: Dict[str, Any] = field(default_factory=dict)


class CompositionAnalyzer:
    """
    Real-time composition analyzer.

    Analyzes frames for photographic composition quality and provides
    scoring, suggestions, and visualizations.
    """

    def __init__(self, config: Optional[CompositionConfig] = None):
        self.config = config or CompositionConfig()
        self._cache = {}
        self._last_analysis: Optional[CompositionAnalysis] = None

    def analyze(self, frame: np.ndarray,
                subject_regions: Optional[List[Rect]] = None) -> CompositionAnalysis:
        """
        Analyze frame composition.

        Args:
            frame: Input image (BGR)
            subject_regions: Optional list of subject bounding boxes

        Returns:
            CompositionAnalysis with scores and suggestions
        """
        h, w = frame.shape[:2]
        gray = ensure_gray(frame)

        # Analyze each rule
        rule_scores = {}

        # Rule of Thirds
        if self.config.rule_of_thirds_weight > 0:
            rule_scores[CompositionRule.RULE_OF_THIRDS] = self._analyze_rule_of_thirds(
                gray, subject_regions, w, h
            )

        # Leading Lines
        if self.config.enable_leading_lines and self.config.leading_lines_weight > 0:
            rule_scores[CompositionRule.LEADING_LINES] = self._analyze_leading_lines(
                gray, w, h
            )

        # Visual Balance
        if self.config.enable_balance_analysis and self.config.visual_balance_weight > 0:
            rule_scores[CompositionRule.VISUAL_BALANCE] = self._analyze_visual_balance(
                gray, subject_regions, w, h
            )

        # Subject Position
        if self.config.subject_position_weight > 0 and subject_regions:
            rule_scores[CompositionRule.SUBJECT_POSITION] = self._analyze_subject_position(
                subject_regions, w, h
            )

        # Calculate overall score
        overall_score = self._calculate_overall_score(rule_scores)

        # Generate suggested crops
        suggested_crops = self._suggest_crops(frame, rule_scores, subject_regions, w, h)

        # Create grid overlay for visualization
        grid_overlay = self._create_grid_overlay(w, h) if self.config.show_grid else None

        analysis = CompositionAnalysis(
            overall_score=overall_score,
            rule_scores=rule_scores,
            suggested_crops=suggested_crops,
            grid_overlay=grid_overlay,
            metadata={
                "frame_size": (w, h),
                "num_subjects": len(subject_regions) if subject_regions else 0,
            }
        )

        self._last_analysis = analysis
        return analysis

    def _analyze_rule_of_thirds(self, gray: np.ndarray,
                                 subject_regions: Optional[List[Rect]],
                                 w: int, h: int) -> CompositionScore:
        """Analyze rule of thirds composition."""
        # Rule of thirds grid lines
        third_w = w / 3
        third_h = h / 3

        # Power points (intersections)
        power_points = [
            Point2D(third_w, third_h),
            Point2D(2 * third_w, third_h),
            Point2D(third_w, 2 * third_h),
            Point2D(2 * third_w, 2 * third_h),
        ]

        # Grid lines
        v_lines = [third_w, 2 * third_w]
        h_lines = [third_h, 2 * third_h]

        score = 0.0
        details = {"power_points": [], "aligned_subjects": 0}

        if subject_regions:
            # Check if subjects align with power points or lines
            aligned_count = 0
            for region in subject_regions:
                center = region.center
                # Distance to nearest power point
                min_dist = min(center.distance_to(pp) for pp in power_points)
                max_dist = math.hypot(w, h) / 6  # Normalize
                proximity_score = 1.0 - clamp(min_dist / max_dist, 0, 1)

                # Distance to nearest grid line
                v_dist = min(abs(center.x - vl) for vl in v_lines)
                h_dist = min(abs(center.y - hl) for hl in h_lines)
                line_score = 1.0 - clamp(min(v_dist, h_dist) / (max(w, h) / 6), 0, 1)

                subject_score = max(proximity_score, line_score * 0.7)
                details["power_points"].append({
                    "subject_center": (center.x, center.y),
                    "proximity_score": proximity_score,
                    "line_score": line_score,
                    "combined": subject_score
                })
                aligned_count += 1 if subject_score > 0.5 else 0

            details["aligned_subjects"] = aligned_count
            score = min(1.0, aligned_count / max(1, len(subject_regions)) * 1.2)

        else:
            # No subjects - analyze saliency/interest points
            score = self._analyze_saliency_thirds(gray, power_points, v_lines, h_lines)
            details["method"] = "saliency"

        return CompositionScore(
            rule=CompositionRule.RULE_OF_THIRDS,
            score=score,
            details=details,
            regions=[Rect(vl - 1, 0, 2, h) for vl in v_lines] +
                    [Rect(0, hl - 1, w, 2) for hl in h_lines]
        )

    def _analyze_saliency_thirds(self, gray: np.ndarray,
                                  power_points: List[Point2D],
                                  v_lines: List[float],
                                  h_lines: List[float]) -> float:
        """Analyze rule of thirds using saliency map."""
        # Compute saliency (simple gradient magnitude)
        grad_x = cv2.Sobel(gray, cv2.CV_32F, 1, 0, ksize=3)
        grad_y = cv2.Sobel(gray, cv2.CV_32F, 0, 1, ksize=3)
        magnitude = cv2.magnitude(grad_x, grad_y)

        # Normalize
        if magnitude.max() > 0:
            magnitude = magnitude / magnitude.max()

        # Sample saliency at power points and lines
        scores = []

        # Power points
        for pp in power_points:
            x, y = int(clamp(pp.x, 0, gray.shape[1]-1)), int(clamp(pp.y, 0, gray.shape[0]-1))
            scores.append(magnitude[y, x])

        # Grid lines (sample along lines)
        for vl in v_lines:
            x = int(clamp(vl, 0, gray.shape[1]-1))
            scores.append(magnitude[:, x].max())

        for hl in h_lines:
            y = int(clamp(hl, 0, gray.shape[0]-1))
            scores.append(magnitude[y, :].max())

        return float(np.mean(scores)) if scores else 0.0

    def _analyze_leading_lines(self, gray: np.ndarray,
                                w: int, h: int) -> CompositionScore:
        """Detect and analyze leading lines."""
        # Edge detection
        edges = cv2.Canny(gray,
                          self.config.canny_low_threshold,
                          self.config.canny_high_threshold)

        # Hough line detection
        lines = cv2.HoughLinesP(edges,
                                rho=1,
                                theta=np.pi/180,
                                threshold=50,
                                minLineLength=self.config.min_line_length,
                                maxLineGap=self.config.max_line_gap)

        score = 0.0
        details = {"num_lines": 0, "strong_lines": [], "convergence_point": None}

        if lines is not None:
            lines = lines.reshape(-1, 4)
            details["num_lines"] = len(lines)

            # Analyze line directions and convergence
            line_vectors = []
            line_strengths = []

            for x1, y1, x2, y2 in lines:
                dx = x2 - x1
                dy = y2 - y1
                length = math.hypot(dx, dy)
                if length > 0:
                    # Normalize
                    line_vectors.append((dx/length, dy/length))
                    line_strengths.append(length)

                    # Line midpoint
                    mx, my = (x1 + x2) / 2, (y1 + y2) / 2
                    details["strong_lines"].append({
                        "start": (x1, y1),
                        "end": (x2, y2),
                        "length": length,
                        "angle": math.atan2(dy, dx),
                        "midpoint": (mx, my)
                    })

            if line_vectors:
                # Check for convergence (perspective lines)
                convergence_score = self._check_line_convergence(
                    lines, line_vectors, w, h
                )

                # Check for directional consistency (strong leading lines)
                direction_score = self._check_directional_consistency(line_vectors)

                score = (convergence_score + direction_score) / 2
                details["convergence_score"] = convergence_score
                details["direction_score"] = direction_score

        return CompositionScore(
            rule=CompositionRule.LEADING_LINES,
            score=score,
            details=details,
            regions=[Rect(l[0], l[1], l[2]-l[0], l[3]-l[1])
                     for l in details["strong_lines"][:10]]
        )

    def _check_line_convergence(self, lines: np.ndarray,
                                 vectors: List[Tuple[float, float]],
                                 w: int, h: int) -> float:
        """Check if lines converge to a vanishing point."""
        if len(lines) < 2:
            return 0.0

        # Find intersection points of line pairs
        intersections = []
        for i in range(min(len(lines), 10)):
            for j in range(i+1, min(len(lines), 10)):
                x1, y1, x2, y2 = lines[i]
                x3, y3, x4, y4 = lines[j]

                # Line intersection
                denom = (x1-x2)*(y3-y4) - (y1-y2)*(x3-x4)
                if abs(denom) < 1e-6:
                    continue

                px = ((x1*y2 - y1*x2)*(x3-x4) - (x1-x2)*(x3*y4 - y3*x4)) / denom
                py = ((x1*y2 - y1*x2)*(y3-y4) - (y1-y2)*(x3*y4 - y3*x4)) / denom

                # Check if intersection is in reasonable range
                if -w < px < 2*w and -h < py < 2*h:
                    intersections.append((px, py))

        if not intersections:
            return 0.0

        # Check clustering of intersections
        # If many lines intersect near same point -> strong perspective
        clusters = []
        for pt in intersections:
            found = False
            for cluster in clusters:
                cx, cy = cluster["center"]
                if math.hypot(pt[0]-cx, pt[1]-cy) < max(w, h) * 0.1:
                    cluster["points"].append(pt)
                    found = True
                    break
            if not found:
                clusters.append({"center": pt, "points": [pt]})

        # Score based on largest cluster
        max_cluster_size = max(len(c["points"]) for c in clusters)
        return min(1.0, max_cluster_size / 5.0)

    def _check_directional_consistency(self, vectors: List[Tuple[float, float]]) -> float:
        """Check if lines have consistent direction (strong leading lines)."""
        if len(vectors) < 2:
            return 0.0

        # Compute dominant direction using vector averaging
        sum_x = sum(v[0] for v in vectors)
        sum_y = sum(v[1] for v in vectors)
        avg_len = math.hypot(sum_x, sum_y) / len(vectors)

        # High average length = consistent directions
        return min(1.0, avg_len * 2)

    def _analyze_visual_balance(self, gray: np.ndarray,
                                 subject_regions: Optional[List[Rect]],
                                 w: int, h: int) -> CompositionScore:
        """Analyze visual balance (left/right, top/bottom)."""
        # Divide image into grid
        divisions = self.config.balance_grid_divisions
        cell_w = w / divisions
        cell_h = h / divisions

        # Compute weight (saliency) for each cell
        weights = np.zeros((divisions, divisions))

        # Use gradient magnitude as saliency
        grad_x = cv2.Sobel(gray, cv2.CV_32F, 1, 0, ksize=3)
        grad_y = cv2.Sobel(gray, cv2.CV_32F, 0, 1, ksize=3)
        magnitude = cv2.magnitude(grad_x, grad_y)
        if magnitude.max() > 0:
            magnitude = magnitude / magnitude.max()

        for i in range(divisions):
            for j in range(divisions):
                x1, y1 = int(i * cell_w), int(j * cell_h)
                x2, y2 = int((i+1) * cell_w), int((j+1) * cell_h)
                weights[j, i] = magnitude[y1:y2, x1:x2].mean()

        # Add subject weights
        if subject_regions:
            for region in subject_regions:
                cx, cy = region.center.x, region.center.y
                ix = int(clamp(cx / cell_w, 0, divisions-1))
                iy = int(clamp(cy / cell_h, 0, divisions-1))
                weights[iy, ix] += 1.0

        # Normalize
        if weights.max() > 0:
            weights = weights / weights.max()

        # Calculate balance
        # Left vs Right
        left_weight = weights[:, :divisions//2].sum()
        right_weight = weights[:, divisions//2:].sum()
        lr_balance = 1.0 - abs(left_weight - right_weight) / max(left_weight + right_weight, 1e-6)

        # Top vs Bottom
        top_weight = weights[:divisions//2, :].sum()
        bottom_weight = weights[divisions//2:, :].sum()
        tb_balance = 1.0 - abs(top_weight - bottom_weight) / max(top_weight + bottom_weight, 1e-6)

        # Quadrant balance
        q1 = weights[:divisions//2, :divisions//2].sum()
        q2 = weights[:divisions//2, divisions//2:].sum()
        q3 = weights[divisions//2:, :divisions//2].sum()
        q4 = weights[divisions//2:, divisions//2:].sum()
        quad_weights = [q1, q2, q3, q4]
        quad_balance = 1.0 - (max(quad_weights) - min(quad_weights)) / max(sum(quad_weights), 1e-6)

        overall_balance = (lr_balance + tb_balance + quad_balance) / 3

        return CompositionScore(
            rule=CompositionRule.VISUAL_BALANCE,
            score=overall_balance,
            details={
                "left_right_balance": lr_balance,
                "top_bottom_balance": tb_balance,
                "quadrant_balance": quad_balance,
                "quadrant_weights": quad_weights,
                "weight_map": weights.tolist()
            },
            regions=[]
        )

    def _analyze_subject_position(self, subject_regions: List[Rect],
                                   w: int, h: int) -> CompositionScore:
        """Analyze subject positioning relative to composition rules."""
        if not subject_regions:
            return CompositionScore(
                rule=CompositionRule.SUBJECT_POSITION,
                score=0.5,
                details={"method": "no_subjects"}
            )

        # Power points for rule of thirds
        power_points = [
            Point2D(w/3, h/3),
            Point2D(2*w/3, h/3),
            Point2D(w/3, 2*h/3),
            Point2D(2*w/3, 2*h/3),
        ]

        scores = []
        for region in subject_regions:
            center = region.center
            # Best alignment with power points
            best_dist = min(center.distance_to(pp) for pp in power_points)
            max_dist = math.hypot(w, h) / 3
            score = 1.0 - clamp(best_dist / max_dist, 0, 1)
            scores.append(score)

        avg_score = np.mean(scores) if scores else 0.5

        return CompositionScore(
            rule=CompositionRule.SUBJECT_POSITION,
            score=avg_score,
            details={
                "subject_scores": scores,
                "num_subjects": len(subject_regions)
            },
            regions=subject_regions
        )

    def _calculate_overall_score(self, rule_scores: Dict[CompositionRule, CompositionScore]) -> float:
        """Calculate weighted overall composition score."""
        weights = {
            CompositionRule.RULE_OF_THIRDS: self.config.rule_of_thirds_weight,
            CompositionRule.LEADING_LINES: self.config.leading_lines_weight,
            CompositionRule.VISUAL_BALANCE: self.config.visual_balance_weight,
            CompositionRule.SUBJECT_POSITION: self.config.subject_position_weight,
        }

        total_weight = 0.0
        weighted_sum = 0.0

        for rule, score_obj in rule_scores.items():
            weight = weights.get(rule, 0.0)
            if weight > 0:
                weighted_sum += score_obj.score * weight
                total_weight += weight

        return weighted_sum / total_weight if total_weight > 0 else 0.5

    def _suggest_crops(self, frame: np.ndarray,
                       rule_scores: Dict[CompositionRule, CompositionScore],
                       subject_regions: Optional[List[Rect]],
                       w: int, h: int) -> List[Tuple[Rect, float]]:
        """Suggest optimal crops based on composition analysis."""
        from ..config.settings import AutoFrameConfig

        # This would typically be handled by AutoFramer
        # Here we provide basic suggestions based on rule of thirds
        suggestions = []

        if subject_regions:
            # Find bounding box of all subjects
            all_regions = Rect(
                min(r.x for r in subject_regions),
                min(r.y for r in subject_regions),
                max(r.right for r in subject_regions) - min(r.x for r in subject_regions),
                max(r.bottom for r in subject_regions) - min(r.y for r in subject_regions)
            )

            # Expand to include rule of thirds alignment
            center = all_regions.center
            third_w, third_h = w / 3, h / 3

            # Snap to nearest third
            snap_x = round(center.x / third_w) * third_w
            snap_y = round(center.y / third_h) * third_h

            # Create crop centered on snapped position
            crop_w = min(all_regions.width * 2, w * 0.8)
            crop_h = min(all_regions.height * 2, h * 0.8)

            crop = Rect(
                clamp(snap_x - crop_w/2, 0, w - crop_w),
                clamp(snap_y - crop_h/2, 0, h - crop_h),
                crop_w, crop_h
            )

            suggestions.append((crop, 0.8))

        # Add centered crop as fallback
        center_crop = Rect(w*0.1, h*0.1, w*0.8, h*0.8)
        suggestions.append((center_crop, 0.5))

        return suggestions

    def _create_grid_overlay(self, w: int, h: int) -> np.ndarray:
        """Create rule of thirds grid overlay."""
        overlay = np.zeros((h, w, 4), dtype=np.uint8)  # BGRA

        third_w = w / 3
        third_h = h / 3

        color = (*self.config.grid_color, int(255 * self.config.grid_alpha))
        thickness = self.config.grid_line_thickness

        # Vertical lines
        for x in [third_w, 2*third_w]:
            cv2.line(overlay, (int(x), 0), (int(x), h), color, thickness)

        # Horizontal lines
        for y in [third_h, 2*third_h]:
            cv2.line(overlay, (0, int(y)), (w, int(y)), color, thickness)

        # Power points (small circles)
        for px in [third_w, 2*third_w]:
            for py in [third_h, 2*third_h]:
                cv2.circle(overlay, (int(px), int(py)), 8, color, 2)

        return overlay

    def draw_analysis(self, frame: np.ndarray,
                      analysis: CompositionAnalysis) -> np.ndarray:
        """Draw composition analysis visualization on frame."""
        result = frame.copy()
        h, w = frame.shape[:2]

        # Draw grid overlay
        if analysis.grid_overlay is not None:
            # Blend overlay
            alpha = analysis.grid_overlay[:, :, 3:4] / 255.0
            result = (result * (1 - alpha) + analysis.grid_overlay[:, :, :3] * alpha).astype(np.uint8)

        # Draw subject regions with scores
        for rule, score_obj in analysis.rule_scores.items():
            if rule == CompositionRule.SUBJECT_POSITION:
                for i, region in enumerate(score_obj.regions):
                    color = (0, 255, 0) if score_obj.details.get("subject_scores", [0])[i] > 0.5 else (0, 100, 255)
                    cv2.rectangle(result, region.to_int_tuple()[:2],
                                 (region.to_int_tuple()[0]+region.to_int_tuple()[2],
                                  region.to_int_tuple()[1]+region.to_int_tuple()[3]),
                                 color, 2)

        # Draw leading lines
        if CompositionRule.LEADING_LINES in analysis.rule_scores:
            lines = analysis.rule_scores[CompositionRule.LEADING_LINES].details.get("strong_lines", [])
            for line in lines[:5]:
                cv2.line(result,
                         (int(line["start"][0]), int(line["start"][1])),
                         (int(line["end"][0]), int(line["end"][1])),
                         (255, 255, 0), 1)

        # Draw overall score
        score_text = f"Composition: {analysis.overall_score:.2f}"
        color = (0, 255, 0) if analysis.overall_score > 0.7 else (0, 255, 255) if analysis.overall_score > 0.4 else (0, 0, 255)
        cv2.putText(result, score_text, (10, 30),
                    cv2.FONT_HERSHEY_SIMPLEX, 0.7, color, 2)

        return result


# Import math for clamp
import math


def clamp(value: float, min_val: float, max_val: float) -> float:
    return max(min_val, min(max_val, value))