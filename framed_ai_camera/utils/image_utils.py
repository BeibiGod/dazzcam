"""
Image processing utilities for the Framed AI Camera System.

Provides helper functions for color space conversion, filtering, enhancement, etc.
"""

import cv2
import numpy as np
from typing import Tuple, List, Optional, Union
from pathlib import Path


def ensure_color(image: np.ndarray) -> np.ndarray:
    """Ensure image is 3-channel color (BGR)."""
    if len(image.shape) == 2:
        return cv2.cvtColor(image, cv2.COLOR_GRAY2BGR)
    elif image.shape[2] == 4:
        return cv2.cvtColor(image, cv2.COLOR_BGRA2BGR)
    return image


def ensure_gray(image: np.ndarray) -> np.ndarray:
    """Ensure image is single-channel grayscale."""
    if len(image.shape) == 3:
        if image.shape[2] == 4:
            return cv2.cvtColor(image, cv2.COLOR_BGRA2GRAY)
        return cv2.cvtColor(image, cv2.COLOR_BGR2GRAY)
    return image


def to_linear(image: np.ndarray) -> np.ndarray:
    """Convert sRGB image to linear color space."""
    # Normalize to 0-1
    img = image.astype(np.float32) / 255.0
    # Apply inverse gamma correction (sRGB to linear)
    linear = np.where(img <= 0.04045,
                      img / 12.92,
                      np.power((img + 0.055) / 1.055, 2.4))
    return linear


def to_srgb(image: np.ndarray) -> np.ndarray:
    """Convert linear image to sRGB color space."""
    # Apply gamma correction (linear to sRGB)
    srgb = np.where(image <= 0.0031308,
                    image * 12.92,
                    1.055 * np.power(image, 1.0/2.4) - 0.055)
    # Clip and convert to 8-bit
    srgb = np.clip(srgb, 0.0, 1.0)
    return (srgb * 255).astype(np.uint8)


def apply_color_matrix(image: np.ndarray,
                       matrix: np.ndarray,
                       offset: Optional[np.ndarray] = None) -> np.ndarray:
    """Apply 3x3 color matrix and optional offset."""
    linear = to_linear(image)
    h, w, c = linear.shape

    # Reshape for matrix multiplication
    pixels = linear.reshape(-1, 3)

    # Apply matrix
    transformed = pixels @ matrix.T

    # Apply offset
    if offset is not None:
        transformed += offset

    # Reshape back
    transformed = transformed.reshape(h, w, 3)

    return to_srgb(transformed)


def apply_tone_curve(image: np.ndarray,
                     curve_points: List[Tuple[float, float]]) -> np.ndarray:
    """Apply tone curve to image."""
    # Create lookup table
    lut = np.zeros(256, dtype=np.uint8)

    # Sort curve points by input value
    sorted_points = sorted(curve_points, key=lambda p: p[0])
    x_vals = [p[0] for p in sorted_points]
    y_vals = [p[1] for p in sorted_points]

    # Interpolate
    for i in range(256):
        x = i / 255.0
        # Find interval
        for j in range(len(x_vals) - 1):
            if x_vals[j] <= x <= x_vals[j + 1]:
                t = (x - x_vals[j]) / (x_vals[j + 1] - x_vals[j])
                y = y_vals[j] + t * (y_vals[j + 1] - y_vals[j])
                lut[i] = int(clamp(y * 255, 0, 255))
                break
        else:
            # Outside range
            if x < x_vals[0]:
                lut[i] = int(clamp(y_vals[0] * 255, 0, 255))
            else:
                lut[i] = int(clamp(y_vals[-1] * 255, 0, 255))

    # Apply LUT
    if len(image.shape) == 3:
        return cv2.LUT(image, lut)
    return cv2.LUT(image, lut)


def clamp(value: float, min_val: float, max_val: float) -> float:
    """Clamp value to range."""
    return max(min_val, min(max_val, value))


def generate_film_grain(shape: Tuple[int, int],
                        strength: float = 0.1,
                        size: float = 1.0,
                        iso: int = 400,
                        seed: Optional[int] = None) -> np.ndarray:
    """Generate film grain pattern."""
    if seed is not None:
        np.random.seed(seed)

    h, w = shape[:2]

    # Base grain size scales with ISO
    base_size = max(1, int(size * math.sqrt(iso / 100)))

    # Generate noise at reduced resolution then upscale
    small_h = max(1, h // base_size)
    small_w = max(1, w // base_size)
    noise = np.random.normal(0, strength, (small_h, small_w)).astype(np.float32)

    # Upscale with interpolation
    grain = cv2.resize(noise, (w, h), interpolation=cv2.INTER_LINEAR)

    # Add some structure - multiple octaves
    for octave in range(1, 3):
        octave_size = base_size * (2 ** octave)
        small_h = max(1, h // octave_size)
        small_w = max(1, w // octave_size)
        octave_noise = np.random.normal(0, strength * 0.5 ** octave,
                                        (small_h, small_w)).astype(np.float32)
        octave_grain = cv2.resize(octave_noise, (w, h),
                                  interpolation=cv2.INTER_LINEAR)
        grain += octave_grain

    return grain


def apply_film_grain(image: np.ndarray,
                     strength: float = 0.1,
                     size: float = 1.0,
                     iso: int = 400,
                     seed: Optional[int] = None) -> np.ndarray:
    """Apply film grain to image."""
    grain = generate_film_grain(image.shape, strength, size, iso, seed)

    # Convert to linear for proper grain addition
    linear = to_linear(image)

    # Add grain (in linear space)
    if len(linear.shape) == 3:
        grain_3d = np.stack([grain] * 3, axis=2)
    else:
        grain_3d = grain

    grained = linear + grain_3d

    return to_srgb(grained)


def generate_halation_mask(image: np.ndarray,
                           threshold: float = 0.85,
                           radius: int = 15) -> np.ndarray:
    """Generate halation (highlight bloom) mask."""
    # Convert to luminance
    if len(image.shape) == 3:
        gray = cv2.cvtColor(image, cv2.COLOR_BGR2GRAY)
    else:
        gray = image

    # Normalize
    normalized = gray.astype(np.float32) / 255.0

    # Threshold to get highlights
    highlights = (normalized > threshold).astype(np.float32)

    # Blur to create bloom
    kernel_size = radius * 2 + 1
    bloom = cv2.GaussianBlur(highlights, (kernel_size, kernel_size), radius / 3.0)

    # Normalize bloom
    if bloom.max() > 0:
        bloom = bloom / bloom.max()

    return bloom


def apply_halation(image: np.ndarray,
                   strength: float = 0.1,
                   threshold: float = 0.85,
                   radius: int = 15,
                   color: Tuple[float, float, float] = (1.0, 0.9, 0.7)) -> np.ndarray:
    """Apply halation (highlight bloom) effect."""
    # Generate bloom mask
    bloom_mask = generate_halation_mask(image, threshold, radius)

    # Convert to linear
    linear = to_linear(image)

    # Apply colored bloom
    if len(linear.shape) == 3:
        for c in range(3):
            linear[:, :, c] += bloom_mask * strength * color[c]
    else:
        linear += bloom_mask * strength

    return to_srgb(linear)


def generate_light_leak(shape: Tuple[int, int],
                        leak_type: str = "subtle",
                        strength: float = 0.05,
                        seed: Optional[int] = None) -> np.ndarray:
    """Generate light leak overlay."""
    if seed is not None:
        np.random.seed(seed)

    h, w = shape[:2]

    # Create base gradient
    leak = np.zeros((h, w, 3), dtype=np.float32)

    # Random edge for leak origin
    edge = np.random.randint(0, 4)  # 0=top, 1=right, 2=bottom, 3=left

    if leak_type == "subtle":
        # Simple gradient from edge
        if edge == 0:  # Top
            for y in range(h):
                factor = 1.0 - (y / h) ** 0.5
                leak[y, :, :] = factor * strength
        elif edge == 1:  # Right
            for x in range(w):
                factor = 1.0 - ((w - x) / w) ** 0.5
                leak[:, x, :] = factor * strength
        elif edge == 2:  # Bottom
            for y in range(h):
                factor = 1.0 - ((h - y) / h) ** 0.5
                leak[y, :, :] = factor * strength
        else:  # Left
            for x in range(w):
                factor = 1.0 - (x / w) ** 0.5
                leak[:, x, :] = factor * strength

        # Add color tint (warm/orange for vintage look)
        leak[:, :, 0] *= 0.3  # Blue
        leak[:, :, 1] *= 0.6  # Green
        leak[:, :, 2] *= 1.0  # Red

    elif leak_type == "vintage":
        # Multiple gradient streaks
        num_streaks = np.random.randint(2, 5)
        for _ in range(num_streaks):
            edge = np.random.randint(0, 4)
            streak_strength = strength * np.random.uniform(0.5, 1.5)
            streak_width = np.random.randint(h // 10, h // 3)

            if edge == 0:  # Top
                y_start = 0
                y_end = streak_width
                for y in range(y_start, min(y_end, h)):
                    factor = 1.0 - (y / streak_width)
                    leak[y, :, :] += factor * streak_strength
            elif edge == 2:  # Bottom
                y_start = h - streak_width
                y_end = h
                for y in range(max(0, y_start), y_end):
                    factor = 1.0 - ((h - y) / streak_width)
                    leak[y, :, :] += factor * streak_strength

        # Vintage color palette
        leak[:, :, 0] *= 0.2
        leak[:, :, 1] *= 0.5
        leak[:, :, 2] *= 1.0

    elif leak_type == "dramatic":
        # Strong, colorful leaks
        num_leaks = np.random.randint(3, 7)
        for _ in range(num_leaks):
            edge = np.random.randint(0, 4)
            leak_strength = strength * np.random.uniform(1.0, 3.0)
            leak_size = np.random.randint(h // 8, h // 2)

            # Random color
            hue = np.random.uniform(0, 60)  # Warm tones
            color = hsv_to_rgb(hue, 0.8, 1.0)

            if edge == 0:  # Top
                for y in range(min(leak_size, h)):
                    factor = (1.0 - y / leak_size) ** 2
                    leak[y, :, :] += factor * leak_strength * color
            elif edge == 1:  # Right
                for x in range(w - leak_size, w):
                    factor = (1.0 - (w - x) / leak_size) ** 2
                    leak[:, x, :] += factor * leak_strength * color

    # Normalize
    leak = np.clip(leak, 0, 1)
    return leak


def hsv_to_rgb(h: float, s: float, v: float) -> Tuple[float, float, float]:
    """Convert HSV to RGB (0-1 range)."""
    h = h / 60.0
    i = int(h)
    f = h - i
    p = v * (1 - s)
    q = v * (1 - s * f)
    t = v * (1 - s * (1 - f))

    if i == 0:
        return (v, t, p)
    elif i == 1:
        return (q, v, p)
    elif i == 2:
        return (p, v, t)
    elif i == 3:
        return (p, q, v)
    elif i == 4:
        return (t, p, v)
    else:
        return (v, p, q)


def apply_light_leak(image: np.ndarray,
                     leak_type: str = "subtle",
                     strength: float = 0.05,
                     seed: Optional[int] = None) -> np.ndarray:
    """Apply light leak overlay to image."""
    leak = generate_light_leak(image.shape, leak_type, strength, seed)

    # Convert to linear
    linear = to_linear(image)

    # Add leak (screen blend mode approximation)
    result = linear + leak - linear * leak

    return to_srgb(result)


def apply_vignette(image: np.ndarray,
                   strength: float = 0.15,
                   radius: float = 0.8,
                   shape: str = "circular") -> np.ndarray:
    """Apply vignette effect."""
    h, w = image.shape[:2]

    # Create vignette mask
    y, x = np.ogrid[:h, :w]
    center_x, center_y = w / 2, h / 2

    # Normalized distance from center
    dx = (x - center_x) / (w / 2)
    dy = (y - center_y) / (h / 2)
    dist = np.sqrt(dx * dx + dy * dy)

    if shape == "circular":
        # Circular vignette
        mask = 1.0 - strength * np.clip((dist - radius) / (1.0 - radius), 0, 1) ** 2
    elif shape == "elliptical":
        # Elliptical (follows image aspect)
        aspect = w / h
        dist_ell = np.sqrt((dx * aspect) ** 2 + dy ** 2)
        mask = 1.0 - strength * np.clip((dist_ell - radius) / (1.0 - radius), 0, 1) ** 2
    else:
        # Linear falloff
        mask = 1.0 - strength * np.clip(dist / radius, 0, 1)

    # Apply mask
    if len(image.shape) == 3:
        mask = mask[:, :, np.newaxis]

    result = image.astype(np.float32) * mask
    return np.clip(result, 0, 255).astype(np.uint8)


def add_date_stamp(image: np.ndarray,
                   text: str,
                   position: str = "bottom_right",
                   font_scale: float = 0.5,
                   color: Tuple[int, int, int] = (200, 200, 200),
                   bg_color: Tuple[int, int, int] = (0, 0, 0),
                   bg_alpha: float = 0.5,
                   margin: int = 10) -> np.ndarray:
    """Add date stamp to image."""
    h, w = image.shape[:2]
    font = cv2.FONT_HERSHEY_SIMPLEX
    thickness = 1

    # Get text size
    (text_w, text_h), baseline = cv2.getTextSize(text, font, font_scale, thickness)

    # Calculate position
    if position == "bottom_right":
        x = w - text_w - margin
        y = h - margin
    elif position == "bottom_left":
        x = margin
        y = h - margin
    elif position == "top_right":
        x = w - text_w - margin
        y = text_h + margin
    elif position == "top_left":
        x = margin
        y = text_h + margin
    else:
        x = w - text_w - margin
        y = h - margin

    # Draw background
    overlay = image.copy()
    cv2.rectangle(overlay,
                  (x - 4, y - text_h - 4),
                  (x + text_w + 4, y + baseline + 4),
                  bg_color, -1)
    cv2.addWeighted(overlay, bg_alpha, image, 1 - bg_alpha, 0, image)

    # Draw text
    cv2.putText(image, text, (x, y), font, font_scale, color, thickness, cv2.LINE_AA)

    return image


def add_camera_specs_stamp(image: np.ndarray,
                           specs: dict,
                           position: str = "bottom_right",
                           font_scale: float = 0.4,
                           color: Tuple[int, int, int] = (180, 180, 180),
                           bg_color: Tuple[int, int, int] = (0, 0, 0),
                           bg_alpha: float = 0.5,
                           margin: int = 10,
                           line_spacing: int = 4) -> np.ndarray:
    """Add camera specifications stamp (focal length, aperture, ISO, etc.)."""
    # Format specs text
    lines = []
    if "focal_length" in specs:
        lines.append(f"{specs['focal_length']}mm")
    if "aperture" in specs:
        lines.append(f"f/{specs['aperture']}")
    if "iso" in specs:
        lines.append(f"ISO {specs['iso']}")
    if "shutter_speed" in specs:
        lines.append(f"{specs['shutter_speed']}s")
    if "lens" in specs:
        lines.append(specs['lens'])

    if not lines:
        return image

    h, w = image.shape[:2]
    font = cv2.FONT_HERSHEY_SIMPLEX
    thickness = 1

    # Calculate total text block size
    max_w = 0
    total_h = 0
    for line in lines:
        (tw, th), _ = cv2.getTextSize(line, font, font_scale, thickness)
        max_w = max(max_w, tw)
        total_h += th + line_spacing
    total_h -= line_spacing  # Remove last spacing

    # Calculate position
    if position == "bottom_right":
        x = w - max_w - margin
        y = h - margin
    elif position == "bottom_left":
        x = margin
        y = h - margin
    else:
        x = w - max_w - margin
        y = h - margin

    # Draw background
    overlay = image.copy()
    cv2.rectangle(overlay,
                  (x - 6, y - total_h - 6),
                  (x + max_w + 6, y + 6),
                  bg_color, -1)
    cv2.addWeighted(overlay, bg_alpha, image, 1 - bg_alpha, 0, image)

    # Draw lines (bottom to top)
    current_y = y
    for line in reversed(lines):
        cv2.putText(image, line, (x, current_y), font, font_scale, color,
                    thickness, cv2.LINE_AA)
        (_, th), _ = cv2.getTextSize(line, font, font_scale, thickness)
        current_y -= th + line_spacing

    return image


def resize_with_aspect(image: np.ndarray,
                       target_size: Tuple[int, int],
                       keep_aspect: bool = True,
                       fill_color: Tuple[int, int, int] = (0, 0, 0)) -> np.ndarray:
    """Resize image maintaining aspect ratio."""
    h, w = image.shape[:2]
    target_w, target_h = target_size

    if not keep_aspect:
        return cv2.resize(image, target_size, interpolation=cv2.INTER_AREA)

    # Calculate scaling
    scale = min(target_w / w, target_h / h)
    new_w = int(w * scale)
    new_h = int(h * scale)

    # Resize
    resized = cv2.resize(image, (new_w, new_h), interpolation=cv2.INTER_AREA)

    # Create canvas
    if len(image.shape) == 3:
        canvas = np.full((target_h, target_w, 3), fill_color, dtype=np.uint8)
    else:
        canvas = np.full((target_h, target_w), fill_color, dtype=np.uint8)

    # Center the resized image
    y_offset = (target_h - new_h) // 2
    x_offset = (target_w - new_w) // 2
    canvas[y_offset:y_offset+new_h, x_offset:x_offset+new_w] = resized

    return canvas


def crop_to_aspect(image: np.ndarray,
                   aspect_ratio: Tuple[int, int],
                   anchor: str = "center") -> np.ndarray:
    """Crop image to specific aspect ratio."""
    h, w = image.shape[:2]
    target_w, target_h = aspect_ratio
    target_aspect = target_w / target_h
    current_aspect = w / h

    if abs(current_aspect - target_aspect) < 0.01:
        return image

    if current_aspect > target_aspect:
        # Image is wider - crop width
        new_w = int(h * target_aspect)
        new_h = h
        if anchor == "left":
            x_start = 0
        elif anchor == "right":
            x_start = w - new_w
        else:  # center
            x_start = (w - new_w) // 2
        y_start = 0
    else:
        # Image is taller - crop height
        new_w = w
        new_h = int(w / target_aspect)
        if anchor == "top":
            y_start = 0
        elif anchor == "bottom":
            y_start = h - new_h
        else:  # center
            y_start = (h - new_h) // 2
        x_start = 0

    return image[y_start:y_start+new_h, x_start:x_start+new_w]


def normalize_exposure(image: np.ndarray,
                       target_mean: float = 0.5,
                       method: str = "gamma") -> np.ndarray:
    """Normalize image exposure to target mean brightness."""
    gray = ensure_gray(image)
    current_mean = gray.mean() / 255.0

    if current_mean == 0:
        return image

    if method == "gamma":
        # Gamma correction
        gamma = math.log(target_mean) / math.log(current_mean)
        gamma = clamp(gamma, 0.2, 5.0)
        return adjust_gamma(image, gamma)
    elif method == "linear":
        # Linear scaling
        factor = target_mean / current_mean
        factor = clamp(factor, 0.2, 5.0)
        return cv2.convertScaleAbs(image, alpha=factor, beta=0)
    else:
        return image


def adjust_gamma(image: np.ndarray, gamma: float) -> np.ndarray:
    """Adjust image gamma."""
    inv_gamma = 1.0 / gamma
    table = np.array([((i / 255.0) ** inv_gamma) * 255
                      for i in range(256)]).astype("uint8")
    return cv2.LUT(image, table)


def auto_white_balance(image: np.ndarray,
                       method: str = "gray_world") -> np.ndarray:
    """Apply automatic white balance."""
    if method == "gray_world":
        # Gray world assumption
        avg_b = image[:, :, 0].mean()
        avg_g = image[:, :, 1].mean()
        avg_r = image[:, :, 2].mean()

        avg_gray = (avg_b + avg_g + avg_r) / 3

        scale_b = avg_gray / avg_b if avg_b > 0 else 1.0
        scale_g = avg_gray / avg_g if avg_g > 0 else 1.0
        scale_r = avg_gray / avg_r if avg_r > 0 else 1.0

        # Clamp scales
        scale_b = clamp(scale_b, 0.5, 2.0)
        scale_g = clamp(scale_g, 0.5, 2.0)
        scale_r = clamp(scale_r, 0.5, 2.0)

        result = image.astype(np.float32)
        result[:, :, 0] *= scale_b
        result[:, :, 1] *= scale_g
        result[:, :, 2] *= scale_r
        return np.clip(result, 0, 255).astype(np.uint8)

    elif method == "white_patch":
        # White patch (brightest pixel)
        max_val = image.max(axis=(0, 1))
        scale = 255.0 / np.maximum(max_val, 1)
        scale = np.clip(scale, 0.5, 2.0)

        result = image.astype(np.float32)
        result[:, :, 0] *= scale[0]
        result[:, :, 1] *= scale[1]
        result[:, :, 2] *= scale[2]
        return np.clip(result, 0, 255).astype(np.uint8)

    return image


def enhance_contrast(image: np.ndarray,
                     clip_limit: float = 2.0,
                     tile_grid_size: Tuple[int, int] = (8, 8)) -> np.ndarray:
    """Enhance contrast using CLAHE."""
    lab = cv2.cvtColor(image, cv2.COLOR_BGR2LAB)
    l, a, b = cv2.split(lab)

    clahe = cv2.createCLAHE(clipLimit=clip_limit, tileGridSize=tile_grid_size)
    l = clahe.apply(l)

    lab = cv2.merge([l, a, b])
    return cv2.cvtColor(lab, cv2.COLOR_LAB2BGR)


def unsharp_mask(image: np.ndarray,
                 radius: float = 1.0,
                 amount: float = 1.0,
                 threshold: int = 0) -> np.ndarray:
    """Apply unsharp mask for sharpening."""
    blurred = cv2.GaussianBlur(image, (0, 0), radius)
    sharpened = cv2.addWeighted(image, 1.0 + amount, blurred, -amount, 0)

    if threshold > 0:
        # Low contrast areas - don't sharpen
        diff = cv2.absdiff(image, blurred)
        _, mask = cv2.threshold(diff, threshold, 255, cv2.THRESH_BINARY)
        mask = mask.astype(np.float32) / 255.0
        if len(image.shape) == 3:
            mask = cv2.merge([mask, mask, mask])
        sharpened = image * (1 - mask) + sharpened * mask
        sharpened = sharpened.astype(np.uint8)

    return sharpened


# Import math for clamp
import math