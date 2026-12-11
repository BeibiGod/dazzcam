"""
Mathematical utilities for the Framed AI Camera System.

Provides helper functions for geometry, interpolation, smoothing, etc.
"""

import math
import numpy as np
from typing import Tuple, List, Optional, Union
from dataclasses import dataclass


@dataclass
class Point2D:
    """2D point with float coordinates."""
    x: float
    y: float

    def to_tuple(self) -> Tuple[float, float]:
        return (self.x, self.y)

    def to_int_tuple(self) -> Tuple[int, int]:
        return (int(self.x), int(self.y))

    def distance_to(self, other: "Point2D") -> float:
        return math.hypot(self.x - other.x, self.y - other.y)

    def __add__(self, other: "Point2D") -> "Point2D":
        return Point2D(self.x + other.x, self.y + other.y)

    def __sub__(self, other: "Point2D") -> "Point2D":
        return Point2D(self.x - other.x, self.y - other.y)

    def __mul__(self, scalar: float) -> "Point2D":
        return Point2D(self.x * scalar, self.y * scalar)

    def __truediv__(self, scalar: float) -> "Point2D":
        return Point2D(self.x / scalar, self.y / scalar)


@dataclass
class Rect:
    """Rectangle with float coordinates (x, y, width, height)."""
    x: float
    y: float
    width: float
    height: float

    @property
    def left(self) -> float:
        return self.x

    @property
    def top(self) -> float:
        return self.y

    @property
    def right(self) -> float:
        return self.x + self.width

    @property
    def bottom(self) -> float:
        return self.y + self.height

    @property
    def center(self) -> Point2D:
        return Point2D(self.x + self.width / 2, self.y + self.height / 2)

    @property
    def area(self) -> float:
        return self.width * self.height

    def to_tuple(self) -> Tuple[float, float, float, float]:
        return (self.x, self.y, self.width, self.height)

    def to_int_tuple(self) -> Tuple[int, int, int, int]:
        return (int(self.x), int(self.y), int(self.width), int(self.height))

    def contains_point(self, point: Point2D) -> bool:
        return (self.x <= point.x <= self.x + self.width and
                self.y <= point.y <= self.y + self.height)

    def intersection(self, other: "Rect") -> Optional["Rect"]:
        """Compute intersection with another rectangle."""
        left = max(self.x, other.x)
        top = max(self.y, other.y)
        right = min(self.x + self.width, other.x + other.width)
        bottom = min(self.y + self.height, other.y + other.height)

        if left < right and top < bottom:
            return Rect(left, top, right - left, bottom - top)
        return None

    def union(self, other: "Rect") -> "Rect":
        """Compute union with another rectangle."""
        left = min(self.x, other.x)
        top = min(self.y, other.y)
        right = max(self.x + self.width, other.x + other.width)
        bottom = max(self.y + self.height, other.y + other.height)
        return Rect(left, top, right - left, bottom - top)

    def iou(self, other: "Rect") -> float:
        """Compute Intersection over Union with another rectangle."""
        inter = self.intersection(other)
        if inter is None:
            return 0.0
        inter_area = inter.area
        union_area = self.area + other.area - inter_area
        return inter_area / union_area if union_area > 0 else 0.0

    def scale(self, factor: float, center: Optional[Point2D] = None) -> "Rect":
        """Scale rectangle by factor around center point."""
        if center is None:
            center = self.center
        new_width = self.width * factor
        new_height = self.height * factor
        new_x = center.x - new_width / 2
        new_y = center.y - new_height / 2
        return Rect(new_x, new_y, new_width, new_height)

    def clip_to(self, bounds: "Rect") -> "Rect":
        """Clip rectangle to bounds."""
        x = max(bounds.x, min(self.x, bounds.right - self.width))
        y = max(bounds.y, min(self.y, bounds.bottom - self.height))
        w = min(self.width, bounds.width)
        h = min(self.height, bounds.height)
        return Rect(x, y, w, h)


def lerp(a: float, b: float, t: float) -> float:
    """Linear interpolation between a and b."""
    return a + (b - a) * t


def lerp_point(a: Point2D, b: Point2D, t: float) -> Point2D:
    """Linear interpolation between two points."""
    return Point2D(lerp(a.x, b.x, t), lerp(a.y, b.y, t))


def lerp_rect(a: Rect, b: Rect, t: float) -> Rect:
    """Linear interpolation between two rectangles."""
    return Rect(
        lerp(a.x, b.x, t),
        lerp(a.y, b.y, t),
        lerp(a.width, b.width, t),
        lerp(a.height, b.height, t)
    )


def smooth_step(t: float) -> float:
    """Smooth step function (ease in/out)."""
    return t * t * (3.0 - 2.0 * t)


def smoother_step(t: float) -> float:
    """Smoother step function."""
    return t * t * t * (t * (t * 6.0 - 15.0) + 10.0)


def clamp(value: float, min_val: float, max_val: float) -> float:
    """Clamp value to range [min_val, max_val]."""
    return max(min_val, min(max_val, value))


def clamp_point(point: Point2D, bounds: Rect) -> Point2D:
    """Clamp point to rectangle bounds."""
    return Point2D(
        clamp(point.x, bounds.x, bounds.right),
        clamp(point.y, bounds.y, bounds.bottom)
    )


def angle_between(p1: Point2D, p2: Point2D) -> float:
    """Angle in radians from p1 to p2."""
    return math.atan2(p2.y - p1.y, p2.x - p1.x)


def rotate_point(point: Point2D, center: Point2D, angle: float) -> Point2D:
    """Rotate point around center by angle (radians)."""
    cos_a = math.cos(angle)
    sin_a = math.sin(angle)
    dx = point.x - center.x
    dy = point.y - center.y
    return Point2D(
        center.x + dx * cos_a - dy * sin_a,
        center.y + dx * sin_a + dy * cos_a
    )


def point_line_distance(point: Point2D, line_start: Point2D, line_end: Point2D) -> float:
    """Distance from point to line segment."""
    # Line vector
    lx = line_end.x - line_start.x
    ly = line_end.y - line_start.y

    # Line length squared
    line_len_sq = lx * lx + ly * ly

    if line_len_sq == 0:
        return point.distance_to(line_start)

    # Projection parameter
    t = max(0.0, min(1.0,
        ((point.x - line_start.x) * lx + (point.y - line_start.y) * ly) / line_len_sq
    ))

    # Closest point on line
    closest_x = line_start.x + t * lx
    closest_y = line_start.y + t * ly

    return math.hypot(point.x - closest_x, point.y - closest_y)


def polynomial_fit(x: List[float], y: List[float], degree: int) -> np.ndarray:
    """Fit polynomial to data points."""
    return np.polyfit(x, y, degree)


def evaluate_polynomial(coeffs: np.ndarray, x: float) -> float:
    """Evaluate polynomial at x."""
    return np.polyval(coeffs, x)


def moving_average(values: List[float], window: int) -> List[float]:
    """Compute moving average."""
    if len(values) < window:
        return values
    result = []
    for i in range(len(values)):
        start = max(0, i - window + 1)
        result.append(sum(values[start:i+1]) / (i - start + 1))
    return result


def exponential_moving_average(values: List[float], alpha: float) -> List[float]:
    """Compute exponential moving average."""
    if not values:
        return []
    result = [values[0]]
    for v in values[1:]:
        result.append(alpha * v + (1 - alpha) * result[-1])
    return result


def normalize_angle(angle: float) -> float:
    """Normalize angle to [-pi, pi]."""
    while angle > math.pi:
        angle -= 2 * math.pi
    while angle < -math.pi:
        angle += 2 * math.pi
    return angle


def angle_diff(a1: float, a2: float) -> float:
    """Shortest angular difference between two angles."""
    diff = normalize_angle(a1 - a2)
    return diff


def safe_divide(a: float, b: float, default: float = 0.0) -> float:
    """Safe division with default for zero denominator."""
    return a / b if abs(b) > 1e-10 else default


def map_range(value: float, in_min: float, in_max: float,
              out_min: float, out_max: float, clamp_result: bool = True) -> float:
    """Map value from one range to another."""
    result = out_min + (value - in_min) * (out_max - out_min) / (in_max - in_min)
    if clamp_result:
        return clamp(result, min(out_min, out_max), max(out_min, out_max))
    return result


def gaussian_2d(x: float, y: float, sigma_x: float, sigma_y: float,
                center_x: float = 0.0, center_y: float = 0.0) -> float:
    """2D Gaussian function."""
    dx = x - center_x
    dy = y - center_y
    return math.exp(-(dx*dx/(2*sigma_x*sigma_x) + dy*dy/(2*sigma_y*sigma_y)))


def create_gaussian_kernel(size: int, sigma: float) -> np.ndarray:
    """Create 2D Gaussian kernel."""
    kernel = np.zeros((size, size), dtype=np.float32)
    center = size // 2
    for i in range(size):
        for j in range(size):
            kernel[i, j] = gaussian_2d(i, j, sigma, sigma, center, center)
    return kernel / kernel.sum()


def bilinear_interpolate(image: np.ndarray, x: float, y: float) -> np.ndarray:
    """Bilinear interpolation for sub-pixel sampling."""
    h, w = image.shape[:2]
    x = clamp(x, 0, w - 1 - 1e-6)
    y = clamp(y, 0, h - 1 - 1e-6)

    x0, y0 = int(x), int(y)
    x1, y1 = x0 + 1, y0 + 1

    dx = x - x0
    dy = y - y0

    if len(image.shape) == 3:
        c = image.shape[2]
        result = np.zeros(c, dtype=image.dtype)
        for i in range(c):
            result[i] = (
                image[y0, x0, i] * (1 - dx) * (1 - dy) +
                image[y0, x1, i] * dx * (1 - dy) +
                image[y1, x0, i] * (1 - dx) * dy +
                image[y1, x1, i] * dx * dy
            )
        return result
    else:
        return (
            image[y0, x0] * (1 - dx) * (1 - dy) +
            image[y0, x1] * dx * (1 - dy) +
            image[y1, x0] * (1 - dx) * dy +
            image[y1, x1] * dx * dy
        )


def perspective_transform_points(points: List[Point2D],
                                  matrix: np.ndarray) -> List[Point2D]:
    """Apply perspective transform to list of points."""
    if len(points) == 0:
        return []

    pts = np.array([[p.x, p.y] for p in points], dtype=np.float32)
    pts = pts.reshape(-1, 1, 2)
    transformed = cv2.perspectiveTransform(pts, matrix)
    return [Point2D(p[0][0], p[0][1]) for p in transformed]


# Import cv2 here to avoid circular imports
import cv2