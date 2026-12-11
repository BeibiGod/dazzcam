"""
Example Usage - Integration Guide for Framed AI Camera System.

This file demonstrates how to integrate the Framed AI Camera components
into your existing application (iOS, Android, Web, Desktop, etc.).
"""

import cv2
import numpy as np
from pathlib import Path
import sys

# Add project root to path
sys.path.insert(0, str(Path(__file__).parent))

from config.settings import (
    AppConfig, FilmPreset, FilmPresetConfig,
    CompositionConfig, TrackingConfig, AutoFrameConfig,
    LightAnalysisConfig, FilmProcessorConfig
)
from core.composition_analyzer import CompositionAnalyzer
from core.subject_tracker import SubjectTracker
from core.light_analyzer import LightAnalyzer
from core.auto_framer import AutoFramer
from core.film_processor import FilmProcessor, ProcessingParams, ProcessingMode
from utils.camera import create_camera, CameraBackend, Frame
from utils.image_utils import ensure_color


def example_basic_usage():
    """Basic usage: analyze a single image."""
    print("=== Basic Usage Example ===")

    # Load an image (replace with your image source)
    # image = cv2.imread("your_photo.jpg")
    # For demo, create a synthetic image
    image = np.zeros((1080, 1920, 3), dtype=np.uint8)
    cv2.rectangle(image, (100, 100), (500, 500), (255, 200, 100), -1)
    cv2.circle(image, (1400, 300), 150, (100, 200, 255), -1)
    cv2.putText(image, "Test Scene", (100, 600),
                cv2.FONT_HERSHEY_SIMPLEX, 2, (255, 255, 255), 3)

    # Create components with default config
    config = AppConfig()
    composition_analyzer = CompositionAnalyzer(config.composition)
    subject_tracker = SubjectTracker(config.tracking)
    light_analyzer = LightAnalyzer(config.light_analysis)
    auto_framer = AutoFramer(config.auto_frame, composition_analyzer)
    film_processor = FilmProcessor(config.film_processor)

    # Run analysis
    print("Analyzing composition...")
    composition = composition_analyzer.analyze(image)
    print(f"  Overall score: {composition.overall_score:.2f}")
    for rule, score in composition.rule_scores.items():
        print(f"  {rule.value}: {score.score:.2f}")

    print("Tracking subjects...")
    tracks = subject_tracker.update(image)
    print(f"  Found {len(tracks)} tracks")
    for track in tracks:
        print(f"    ID:{track.id} {track.track_type.value} conf:{track.confidence:.2f}")

    print("Analyzing light...")
    subject_boxes = [(t.bbox.x, t.bbox.y, t.bbox.width, t.bbox.height) for t in tracks]
    light = light_analyzer.analyze(image, subject_boxes)
    print(f"  Quality: {light.quality.value}")
    print(f"  Temp: {light.color_temperature:.0f}K")
    print(f"  Exposure: {light.exposure_score:.2f}")
    print(f"  Scene: {light.scene_category}")

    print("Getting auto-frame suggestions...")
    suggestions = auto_framer.suggest_frame(image, tracks, composition)
    for i, s in enumerate(suggestions[:3]):
        print(f"  {i+1}. {s.aspect_ratio[0]}:{s.aspect_ratio[1]} "
              f"conf={s.confidence:.2f} strategy={s.strategy.value}")

    print("Applying film look...")
    params = ProcessingParams(preset=FilmPreset.PORTRA_400, strength=1.0)
    processed = film_processor.process(image, params)
    print(f"  Applied {params.preset.value} preset")

    # Save results
    cv2.imwrite("example_original.jpg", image)
    cv2.imwrite("example_processed.jpg", processed)
    print("Saved example_original.jpg and example_processed.jpg")


def example_realtime_processing():
    """Real-time processing loop (for integration into existing camera app)."""
    print("\n=== Real-time Processing Example ===")

    config = AppConfig()
    composition_analyzer = CompositionAnalyzer(config.composition)
    subject_tracker = SubjectTracker(config.tracking)
    light_analyzer = LightAnalyzer(config.light_analysis)
    auto_framer = AutoFramer(config.auto_frame, composition_analyzer)
    film_processor = FilmProcessor(config.film_processor)

    # Simulate camera frames (replace with your camera feed)
    # camera = create_camera(CameraBackend.OPENCV, config)
    # camera.open(0, (1920, 1080), 30)

    frame_count = 0
    # For demo, process 10 synthetic frames
    for i in range(10):
        # Create test frame with moving objects
        frame = np.zeros((1080, 1920, 3), dtype=np.uint8)

        # Moving subject
        x = int(960 + 400 * np.sin(i * 0.3))
        y = int(540 + 200 * np.cos(i * 0.2))
        cv2.circle(frame, (x, y), 80, (200, 150, 100), -1)

        # Background elements
        cv2.rectangle(frame, (0, 800), (1920, 1080), (50, 100, 50), -1)  # Ground
        for j in range(5):
            cx = (j * 400 + i * 10) % 1920
            cv2.rectangle(frame, (cx, 600), (cx + 100, 800), (100, 150, 200), -1)

        # Process frame
        tracks = subject_tracker.update(frame)
        composition = composition_analyzer.analyze(frame, [t.bbox for t in tracks])
        light = light_analyzer.analyze(frame, [(t.bbox.x, t.bbox.y, t.bbox.width, t.bbox.height) for t in tracks])

        # Get framing suggestion for 3:4 portrait
        suggestions = auto_framer.suggest_frame(frame, tracks, composition)
        best_crop = suggestions[0] if suggestions else None

        # Apply film processing
        params = ProcessingParams(
            preset=FilmPreset.KODAK_GOLD_200,
            strength=0.8,
            mode=ProcessingMode.FAST  # Fast mode for real-time
        )
        processed = film_processor.process(frame, params)

        # In your app, you would:
        # 1. Display processed frame
        # 2. Overlay composition grid / tracking boxes
        # 3. Show auto-frame suggestion
        # 4. Display light info

        frame_count += 1

        if frame_count % 30 == 0:
            print(f"Processed {frame_count} frames...")

    print(f"Completed real-time processing demo ({frame_count} frames)")


def example_custom_preset():
    """Create and use a custom film preset."""
    print("\n=== Custom Preset Example ===")

    config = AppConfig()

    # Define custom preset
    custom_preset = FilmPresetConfig(
        name="My Custom Look",
        # Warm, slightly desaturated, strong grain
        color_matrix=[
            [1.05, -0.01, -0.02],
            [-0.01, 1.02, -0.01],
            [0.02, 0.01, 0.95]
        ],
        color_offset=[0.01, 0.005, -0.005],
        tone_curve=[
            (0.0, 0.02), (0.1, 0.1), (0.25, 0.25),
            (0.5, 0.5), (0.75, 0.75), (0.9, 0.9), (1.0, 0.96)
        ],
        grain_strength=0.25,
        grain_size=1.5,
        grain_iso=1600,
        halation_strength=0.15,
        halation_threshold=0.8,
        halation_radius=20,
        light_leak_strength=0.1,
        light_leak_type="vintage",
        vignette_strength=0.2,
        saturation=0.85,
        contrast=1.1,
        temperature_shift=200,
        tint_shift=-15,
        add_date_stamp=True,
        date_format="%Y/%m/%d",
        stamp_position="bottom_right",
    )

    # Add to config
    config.film_processor.presets[FilmPreset.CUSTOM] = custom_preset
    config.film_processor.default_preset = FilmPreset.CUSTOM

    film_processor = FilmProcessor(config.film_processor)

    # Test image
    image = np.zeros((1080, 1920, 3), dtype=np.uint8)
    cv2.rectangle(image, (400, 200), (1500, 800), (180, 120, 80), -1)
    cv2.putText(image, "Custom Preset Test", (500, 500),
                cv2.FONT_HERSHEY_SIMPLEX, 1.5, (255, 255, 255), 2)

    params = ProcessingParams(preset=FilmPreset.CUSTOM, strength=1.0)
    processed = film_processor.process(image, params)

    cv2.imwrite("example_custom_preset.jpg", processed)
    print("Saved example_custom_preset.jpg with custom film look")


def example_integration_ios():
    """
    Example: Integration with iOS/Swift app.

    For iOS, you have several options:

    1. Python Backend + WebSocket:
       Run this Python code as a local server, communicate via WebSocket

    2. CoreML Conversion:
       Export models to CoreML format for on-device inference

    3. PythonKit:
       Embed Python interpreter in iOS app (limited)

    4. Port to Swift:
       Reimplement algorithms using Vision framework + Core Image
    """
    print("""
=== iOS Integration Guide ===

Option 1: Local Python Server (Recommended for prototyping)
-----------------------------------------------------------
1. Run this as a FastAPI/Flask server on device or local network
2. iOS app sends frames via WebSocket/HTTP
3. Python returns analysis results + processed frames

Option 2: CoreML Models
-----------------------
- Export MediaPipe models to CoreML using coremltools
- Use Vision framework for face/pose detection
- Implement composition analysis in Swift/Metal

Option 3: Swift Port (Best for production)
------------------------------------------
Key components to port:
1. CompositionAnalyzer -> Vision + custom Metal shaders
2. SubjectTracker -> Vision VNDetectFaceRectanglesRequest,
                     VNDetectHumanBodyPoseRequest
3. LightAnalyzer -> Core Image + custom kernels
4. AutoFramer -> Custom logic using Vision results
5. FilmProcessor -> Core Image filters + CIColorCube

Example Swift structure:
```swift
class FramedCameraManager {
    let compositionAnalyzer = CompositionAnalyzer()
    let subjectTracker = SubjectTracker()
    let lightAnalyzer = LightAnalyzer()
    let autoFramer = AutoFramer()
    let filmProcessor = FilmProcessor()

    func processFrame(_ pixelBuffer: CVPixelBuffer) -> ProcessedFrame {
        // Run analysis
        let composition = compositionAnalyzer.analyze(pixelBuffer)
        let tracks = subjectTracker.update(pixelBuffer)
        let light = lightAnalyzer.analyze(pixelBuffer, tracks)
        let suggestions = autoFramer.suggestFrame(pixelBuffer, tracks, composition)

        // Apply film look
        let processed = filmProcessor.apply(pixelBuffer, preset: .portra400)

        return ProcessedFrame(
            original: pixelBuffer,
            processed: processed,
            composition: composition,
            tracks: tracks,
            light: light,
            suggestions: suggestions
        )
    }
}
```
""")


def example_integration_android():
    """
    Example: Integration with Android/Kotlin app.
    """
    print("""
=== Android Integration Guide ===

Option 1: Chaquopy (Python on Android)
--------------------------------------
1. Add Chaquopy to build.gradle
2. Place Python code in src/main/python
3. Call from Kotlin:
```kotlin
val python = Python.getInstance()
val module = python.getModule("framed_ai_camera.core.film_processor")
val processor = module.getAttr("FilmProcessor").call(config)
val result = processor.callAttr("process", frameBitmap, params)
```

Option 2: TensorFlow Lite / MediaPipe
-------------------------------------
- Use MediaPipe Tasks for face/pose detection
- Implement composition analysis in Kotlin
- Use RenderScript or OpenGL ES for film effects

Option 3: Native Kotlin Implementation
--------------------------------------
- OpenCV Android SDK for image processing
- CameraX for camera access
- Custom shaders for film effects
""")


def example_integration_web():
    """
    Example: Integration with Web app (React, Vue, etc.).
    """
    print("""
=== Web Integration Guide ===

Option 1: Pyodide (Python in Browser)
-------------------------------------
```html
<script src="https://cdn.jsdelivr.net/pyodide/v0.24.1/full/pyodide.js"></script>
<script>
async function init() {
    let pyodide = await loadPyodide();
    await pyodide.loadPackage(["opencv-python", "numpy", "mediapipe"]);
    // Run Python code in browser
}
</script>
```

Option 2: WebAssembly (OpenCV.js + MediaPipe)
----------------------------------------------
- OpenCV.js for image processing
- MediaPipe Web for face/pose detection
- WebGL shaders for film effects
- Web Workers for background processing

Option 3: Backend API
---------------------
- Run Python as FastAPI service
- Web app sends frames via WebRTC/WebSocket
- Receive processed frames + analysis JSON

Example API:
```python
# FastAPI endpoint
@app.post("/process-frame")
async def process_frame(frame: UploadFile, preset: str = "portra400"):
    image = cv2.imdecode(await frame.read())
    processed = film_processor.process(image, preset)
    return StreamingResponse(processed, media_type="image/jpeg")
```
""")


def example_batch_processing():
    """Batch process a folder of images."""
    print("\n=== Batch Processing Example ===")

    config = AppConfig()
    film_processor = FilmProcessor(config.film_processor)

    # Simulate batch of images
    images = []
    for i in range(5):
        img = np.zeros((1080, 1920, 3), dtype=np.uint8)
        cv2.rectangle(img, (100+i*50, 100), (500+i*50, 500), (200, 150, 100), -1)
        images.append(img)

    # Process all with same preset (consistent seed for grain)
    params = ProcessingParams(
        preset=FilmPreset.CINESTILL_800T,
        strength=1.0,
        mode=ProcessingMode.HIGH,
        seed=42  # Same seed for consistent look
    )

    processed = film_processor.process_batch(images, params)

    for i, img in enumerate(processed):
        cv2.imwrite(f"batch_processed_{i}.jpg", img)

    print(f"Processed {len(processed)} images with Cinestill 800T look")


def example_composition_guidance():
    """Get real-time composition guidance for UI overlay."""
    print("\n=== Composition Guidance Example ===")

    config = AppConfig()
    composition_analyzer = CompositionAnalyzer(config.composition)

    # Test image with subject off-center
    image = np.zeros((1080, 1920, 3), dtype=np.uint8)
    # Subject at left third (good composition)
    cv2.circle(image, (640, 540), 150, (200, 150, 100), -1)
    # Leading lines
    cv2.line(image, (0, 1080), (1920, 0), (100, 100, 100), 3)

    analysis = composition_analyzer.analyze(image)

    print(f"Overall composition score: {analysis.overall_score:.2f}")
    print("\nDetailed scores:")
    for rule, score in analysis.rule_scores.items():
        status = "✓" if score.score > 0.6 else "⚠" if score.score > 0.3 else "✗"
        print(f"  {status} {rule.value}: {score.score:.2f}")

    # Get specific guidance
    guidance = []
    if analysis.rule_scores.get(CompositionRule.RULE_OF_THIRDS, None):
        rot = analysis.rule_scores[CompositionRule.RULE_OF_THIRDS]
        if rot.score < 0.5:
            guidance.append("Move subject to intersect rule-of-thirds lines")

    if analysis.rule_scores.get(CompositionRule.LEADING_LINES, None):
        ll = analysis.rule_scores[CompositionRule.LEADING_LINES]
        if ll.score < 0.4:
            guidance.append("Look for leading lines to guide the eye")

    if analysis.rule_scores.get(CompositionRule.VISUAL_BALANCE, None):
        vb = analysis.rule_scores[CompositionRule.VISUAL_BALANCE]
        if vb.score < 0.5:
            guidance.append("Balance visual weight across the frame")

    print("\nGuidance for user:")
    for g in guidance:
        print(f"  • {g}")

    if not guidance:
        print("  • Great composition! 🎉")


if __name__ == "__main__":
    print("Framed AI Camera - Integration Examples\n")

    # Run examples
    example_basic_usage()
    example_realtime_processing()
    example_custom_preset()
    example_batch_processing()
    example_composition_guidance()

    # Print integration guides
    example_integration_ios()
    example_integration_android()
    example_integration_web()

    print("\n=== All examples completed ===")
    print("Check the generated example_*.jpg files for results.")