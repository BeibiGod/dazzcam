"""
Subject Tracker for Framed AI Camera System.

Real-time tracking of faces, poses, hands, and objects using MediaPipe.
Includes Kalman filtering for smooth tracking.
"""

import cv2
import numpy as np
import logging
from typing import List, Dict, Optional, Tuple, Any
from dataclasses import dataclass, field
from enum import Enum
from collections import deque
import time

try:
    import mediapipe as mp
    MEDIAPIPE_AVAILABLE = True
except ImportError:
    MEDIAPIPE_AVAILABLE = False
    mp = None

from ..config.settings import TrackingConfig, AppConfig
from ..utils.math_utils import Point2D, Rect, lerp_point, lerp_rect, clamp
from ..utils.image_utils import ensure_color

logger = logging.getLogger(__name__)


class TrackType(Enum):
    """Types of tracks."""
    FACE = "face"
    POSE = "pose"
    HAND = "hand"
    OBJECT = "object"


class TrackState(Enum):
    """Track state."""
    NEW = "new"
    TRACKED = "tracked"
    LOST = "lost"
    REMOVED = "removed"


@dataclass
class Keypoint:
    """Single keypoint with confidence."""
    x: float
    y: float
    confidence: float
    name: str = ""

    def to_point(self) -> Point2D:
        return Point2D(self.x, self.y)

    def to_tuple(self) -> Tuple[float, float, float]:
        return (self.x, self.y, self.confidence)


@dataclass
class Track:
    """Tracking result for a single subject."""
    id: int
    track_type: TrackType
    bbox: Rect  # Normalized 0-1
    keypoints: List[Keypoint] = field(default_factory=list)
    confidence: float = 0.0
    state: TrackState = TrackState.NEW
    age: int = 0  # Frames since creation
    lost_frames: int = 0  # Frames since last detection
    label: str = ""
    metadata: Dict[str, Any] = field(default_factory=dict)

    def center(self) -> Point2D:
        return self.bbox.center

    def to_dict(self) -> dict:
        return {
            "id": self.id,
            "type": self.track_type.value,
            "bbox": self.bbox.to_tuple(),
            "keypoints": [kp.to_tuple() for kp in self.keypoints],
            "confidence": self.confidence,
            "state": self.state.value,
            "age": self.age,
            "label": self.label,
        }


class KalmanFilter2D:
    """Simple 2D Kalman filter for position smoothing."""

    def __init__(self, process_noise: float = 0.01, measurement_noise: float = 0.1):
        # State: [x, y, vx, vy]
        self.state = np.zeros(4, dtype=np.float32)
        self.covariance = np.eye(4, dtype=np.float32) * 1000

        # Process noise
        self.Q = np.eye(4, dtype=np.float32) * process_noise
        self.Q[2, 2] = process_noise * 10  # Velocity noise
        self.Q[3, 3] = process_noise * 10

        # Measurement noise
        self.R = np.eye(2, dtype=np.float32) * measurement_noise

        # Transition matrix (constant velocity)
        self.F = np.array([
            [1, 0, 1, 0],
            [0, 1, 0, 1],
            [0, 0, 1, 0],
            [0, 0, 0, 1]
        ], dtype=np.float32)

        # Measurement matrix (observe position only)
        self.H = np.array([
            [1, 0, 0, 0],
            [0, 1, 0, 0]
        ], dtype=np.float32)

        self.initialized = False

    def predict(self) -> Point2D:
        """Predict next state."""
        if not self.initialized:
            return Point2D(0, 0)

        self.state = self.F @ self.state
        self.covariance = self.F @ self.covariance @ self.F.T + self.Q
        return Point2D(self.state[0], self.state[1])

    def update(self, measurement: Point2D) -> Point2D:
        """Update with measurement."""
        z = np.array([measurement.x, measurement.y], dtype=np.float32)

        if not self.initialized:
            self.state[0] = z[0]
            self.state[1] = z[1]
            self.state[2] = 0
            self.state[3] = 0
            self.initialized = True
            return measurement

        # Innovation
        y = z - self.H @ self.state
        S = self.H @ self.covariance @ self.H.T + self.R
        K = self.covariance @ self.H.T @ np.linalg.inv(S)

        # Update
        self.state = self.state + K @ y
        self.covariance = (np.eye(4) - K @ self.H) @ self.covariance

        return Point2D(self.state[0], self.state[1])

    def get_position(self) -> Point2D:
        return Point2D(self.state[0], self.state[1])

    def get_velocity(self) -> Point2D:
        return Point2D(self.state[2], self.state[3])


class SubjectTracker:
    """
    Multi-subject tracker using MediaPipe.

    Tracks faces, poses, and hands with ID persistence and smoothing.
    """

    def __init__(self, config: Optional[TrackingConfig] = None):
        self.config = config or TrackingConfig()
        self._tracks: Dict[int, Track] = {}
        self._next_id = 1
        self._frame_count = 0

        # Kalman filters for each track
        self._kalman_filters: Dict[int, KalmanFilter2D] = {}

        # MediaPipe solutions
        self._mp_face_detection = None
        self._mp_face_mesh = None
        self._mp_pose = None
        self._mp_hands = None
        self._mp_object_detection = None

        self._init_mediapipe()

    def _init_mediapipe(self):
        """Initialize MediaPipe solutions."""
        if not MEDIAPIPE_AVAILABLE:
            logger.warning("MediaPipe not available - tracking disabled")
            return

        # Face detection (lightweight)
        if self.config.enable_face_tracking:
            self._mp_face_detection = mp.solutions.face_detection.FaceDetection(
                model_selection=0 if self.config.model_complexity == 0 else 1,
                min_detection_confidence=self.config.min_detection_confidence
            )

        # Face mesh (detailed landmarks)
        if self.config.enable_face_tracking and self.config.model_complexity >= 1:
            self._mp_face_mesh = mp.solutions.face_mesh.FaceMesh(
                static_image_mode=False,
                max_num_faces=self.config.max_num_faces,
                refine_landmarks=True,
                min_detection_confidence=self.config.min_detection_confidence,
                min_tracking_confidence=self.config.min_tracking_confidence
            )

        # Pose detection
        if self.config.enable_pose_tracking:
            self._mp_pose = mp.solutions.pose.Pose(
                static_image_mode=False,
                model_complexity=self.config.model_complexity,
                smooth_landmarks=True,
                enable_segmentation=False,
                min_detection_confidence=self.config.min_detection_confidence,
                min_tracking_confidence=self.config.min_tracking_confidence
            )

        # Hand detection
        if self.config.enable_hand_tracking:
            self._mp_hands = mp.solutions.hands.Hands(
                static_image_mode=False,
                max_num_hands=self.config.max_num_hands,
                min_detection_confidence=self.config.min_detection_confidence,
                min_tracking_confidence=self.config.min_tracking_confidence
            )

    def update(self, frame: np.ndarray) -> List[Track]:
        """
        Update tracker with new frame.

        Args:
            frame: Input image (BGR)

        Returns:
            List of active tracks
        """
        self._frame_count += 1
        h, w = frame.shape[:2]
        rgb = cv2.cvtColor(frame, cv2.COLOR_BGR2RGB)

        # Collect all detections
        detections = []

        # Face detection
        if self._mp_face_detection:
            face_results = self._mp_face_detection.process(rgb)
            if face_results.detections:
                for detection in face_results.detections:
                    bbox = detection.location_data.relative_bounding_box
                    detections.append({
                        "type": TrackType.FACE,
                        "bbox": Rect(bbox.xmin, bbox.ymin, bbox.width, bbox.height),
                        "confidence": detection.score[0] if detection.score else 0.5,
                        "keypoints": self._extract_face_keypoints(detection, w, h)
                    })

        # Face mesh (more detailed)
        if self._mp_face_mesh:
            mesh_results = self._mp_face_mesh.process(rgb)
            if mesh_results.multi_face_landmarks:
                for landmarks in mesh_results.multi_face_landmarks:
                    # Compute bbox from landmarks
                    xs = [lm.x for lm in landmarks.landmark]
                    ys = [lm.y for lm in landmarks.landmark]
                    xmin, xmax = min(xs), max(xs)
                    ymin, ymax = min(ys), max(ys)

                    keypoints = [
                        Keypoint(lm.x, lm.y, lm.visibility if hasattr(lm, 'visibility') else 1.0,
                                 mp.solutions.face_mesh.FaceMeshLandmark(i).name)
                        for i, lm in enumerate(landmarks.landmark)
                    ]

                    detections.append({
                        "type": TrackType.FACE,
                        "bbox": Rect(xmin, ymin, xmax - xmin, ymax - ymin),
                        "confidence": 0.9,  # Mesh is high confidence
                        "keypoints": keypoints
                    })

        # Pose detection
        if self._mp_pose:
            pose_results = self._mp_pose.process(rgb)
            if pose_results.pose_landmarks:
                landmarks = pose_results.pose_landmarks.landmark
                xs = [lm.x for lm in landmarks]
                ys = [lm.y for lm in landmarks]
                xmin, xmax = min(xs), max(xs)
                ymin, ymax = min(ys), max(ys)

                keypoints = [
                    Keypoint(lm.x, lm.y, lm.visibility,
                             mp.solutions.pose.PoseLandmark(i).name)
                    for i, lm in enumerate(landmarks)
                ]

                detections.append({
                    "type": TrackType.POSE,
                    "bbox": Rect(xmin, ymin, xmax - xmin, ymax - ymin),
                    "confidence": np.mean([lm.visibility for lm in landmarks]),
                    "keypoints": keypoints
                })

        # Hand detection
        if self._mp_hands:
            hand_results = self._mp_hands.process(rgb)
            if hand_results.multi_hand_landmarks:
                for hand_landmarks, handedness in zip(
                    hand_results.multi_hand_landmarks,
                    hand_results.multi_handedness
                ):
                    landmarks = hand_landmarks.landmark
                    xs = [lm.x for lm in landmarks]
                    ys = [lm.y for lm in landmarks]
                    xmin, xmax = min(xs), max(xs)
                    ymin, ymax = min(ys), max(ys)

                    keypoints = [
                        Keypoint(lm.x, lm.y, 1.0,
                                 mp.solutions.hands.HandLandmark(i).name)
                        for i, lm in enumerate(landmarks)
                    ]

                    label = handedness.classification[0].label if handedness.classification else "hand"

                    detections.append({
                        "type": TrackType.HAND,
                        "bbox": Rect(xmin, ymin, xmax - xmin, ymax - ymin),
                        "confidence": 0.8,
                        "keypoints": keypoints,
                        "label": label
                    })

        # Associate detections with existing tracks
        self._associate_detections(detections)

        # Update track states
        self._update_track_states()

        # Return active tracks
        active_tracks = [t for t in self._tracks.values()
                         if t.state in (TrackState.TRACKED, TrackState.NEW)]

        # Apply smoothing
        if self.config.use_kalman_smoothing:
            self._apply_kalman_smoothing(active_tracks)

        return active_tracks

    def _extract_face_keypoints(self, detection, w: int, h: int) -> List[Keypoint]:
        """Extract keypoints from face detection."""
        keypoints = []
        if hasattr(detection.location_data, 'relative_keypoints'):
            for i, kp in enumerate(detection.location_data.relative_keypoints):
                names = ["right_eye", "left_eye", "nose", "mouth_right", "mouth_left"]
                name = names[i] if i < len(names) else f"keypoint_{i}"
                keypoints.append(Keypoint(kp.x, kp.y, 1.0, name))
        return keypoints

    def _associate_detections(self, detections: List[dict]):
        """Associate detections with existing tracks using IoU."""
        # Convert tracks to list for matching
        track_list = list(self._tracks.values())

        # Compute IoU matrix
        iou_matrix = np.zeros((len(track_list), len(detections)))
        for i, track in enumerate(track_list):
            for j, det in enumerate(detections):
                iou_matrix[i, j] = track.bbox.iou(det["bbox"])

        # Greedy matching (highest IoU first)
        matched_tracks = set()
        matched_detections = set()

        # Sort by IoU descending
        matches = []
        for i in range(len(track_list)):
            for j in range(len(detections)):
                if iou_matrix[i, j] > self.config.iou_threshold:
                    matches.append((iou_matrix[i, j], i, j))

        matches.sort(reverse=True)

        for iou, i, j in matches:
            if i not in matched_tracks and j not in matched_detections:
                matched_tracks.add(i)
                matched_detections.add(j)
                self._update_track(track_list[i], detections[j])

        # Unmatched detections -> new tracks
        for j, det in enumerate(detections):
            if j not in matched_detections:
                self._create_track(det)

        # Unmatched tracks -> mark as lost
        for i, track in enumerate(track_list):
            if i not in matched_tracks:
                track.lost_frames += 1
                track.state = TrackState.LOST

    def _update_track(self, track: Track, detection: dict):
        """Update existing track with new detection."""
        # Smooth bbox
        alpha = 0.7
        track.bbox = Rect(
            lerp(track.bbox.x, detection["bbox"].x, alpha),
            lerp(track.bbox.y, detection["bbox"].y, alpha),
            lerp(track.bbox.width, detection["bbox"].width, alpha),
            lerp(track.bbox.height, detection["bbox"].height, alpha)
        )

        track.keypoints = detection["keypoints"]
        track.confidence = detection["confidence"]
        track.lost_frames = 0
        track.age += 1
        track.state = TrackState.TRACKED

        if "label" in detection:
            track.label = detection["label"]

        # Update Kalman filter
        if track.id in self._kalman_filters:
            kf = self._kalman_filters[track.id]
            kf.update(track.center())

    def _create_track(self, detection: dict):
        """Create new track from detection."""
        track = Track(
            id=self._next_id,
            track_type=detection["type"],
            bbox=detection["bbox"],
            keypoints=detection["keypoints"],
            confidence=detection["confidence"],
            state=TrackState.NEW,
            label=detection.get("label", "")
        )
        self._next_id += 1

        self._tracks[track.id] = track

        # Create Kalman filter
        if self.config.use_kalman_smoothing:
            self._kalman_filters[track.id] = KalmanFilter2D(
                self.config.kalman_process_noise,
                self.config.kalman_measurement_noise
            )
            self._kalman_filters[track.id].update(track.center())

    def _update_track_states(self):
        """Update track states and remove old tracks."""
        to_remove = []
        for track_id, track in self._tracks.items():
            if track.state == TrackState.LOST:
                if track.lost_frames >= self.config.max_lost_frames:
                    track.state = TrackState.REMOVED
                    to_remove.append(track_id)
            elif track.state == TrackState.NEW:
                if track.age >= self.config.min_track_length:
                    track.state = TrackState.TRACKED

        for track_id in to_remove:
            del self._tracks[track_id]
            if track_id in self._kalman_filters:
                del self._kalman_filters[track_id]

    def _apply_kalman_smoothing(self, tracks: List[Track]):
        """Apply Kalman filter smoothing to tracks."""
        for track in tracks:
            if track.id in self._kalman_filters:
                kf = self._kalman_filters[track.id]

                # Predict
                predicted = kf.predict()

                # Blend with current
                alpha = 0.3  # How much to trust prediction
                smoothed = Point2D(
                    track.bbox.center.x * (1 - alpha) + predicted.x * alpha,
                    track.bbox.center.y * (1 - alpha) + predicted.y * alpha
                )

                # Update bbox center
                dx = smoothed.x - track.bbox.center.x
                dy = smoothed.y - track.bbox.center.y
                track.bbox = Rect(
                    track.bbox.x + dx,
                    track.bbox.y + dy,
                    track.bbox.width,
                    track.bbox.height
                )

    def get_track(self, track_id: int) -> Optional[Track]:
        """Get track by ID."""
        return self._tracks.get(track_id)

    def get_tracks_by_type(self, track_type: TrackType) -> List[Track]:
        """Get all tracks of a specific type."""
        return [t for t in self._tracks.values() if t.track_type == track_type]

    def clear(self):
        """Clear all tracks."""
        self._tracks.clear()
        self._kalman_filters.clear()
        self._next_id = 1
        self._frame_count = 0

    def draw_tracks(self, frame: np.ndarray,
                    tracks: List[Track],
                    show_keypoints: bool = True,
                    show_ids: bool = True,
                    show_bboxes: bool = True) -> np.ndarray:
        """Draw tracking visualization on frame."""
        result = frame.copy()
        h, w = frame.shape[:2]

        for track in tracks:
            # Convert normalized bbox to pixel coordinates
            x1 = int(track.bbox.x * w)
            y1 = int(track.bbox.y * h)
            x2 = int((track.bbox.x + track.bbox.width) * w)
            y2 = int((track.bbox.y + track.bbox.height) * h)

            color = (0, 255, 0) if track.state == TrackState.TRACKED else (0, 255, 255)

            if show_bboxes:
                cv2.rectangle(result, (x1, y1), (x2, y2), color, 2)

            if show_ids:
                label = f"ID:{track.id} {track.track_type.value}"
                if track.label:
                    label += f" {track.label}"
                label += f" {track.confidence:.2f}"
                cv2.putText(result, label, (x1, y1 - 10),
                            cv2.FONT_HERSHEY_SIMPLEX, 0.5, color, 1)

            if show_keypoints and track.keypoints:
                for kp in track.keypoints:
                    if kp.confidence > 0.5:
                        px = int(kp.x * w)
                        py = int(kp.y * h)
                        cv2.circle(result, (px, py), 3, (255, 0, 0), -1)

        return result


def lerp(a: float, b: float, t: float) -> float:
    return a + (b - a) * t