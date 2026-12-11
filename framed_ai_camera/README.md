# Framed AI Camera System

An AI-powered camera system inspired by the iOS app "Framed" - real-time composition analysis, subject tracking, auto-framing, and film-style post-processing.

## Features

### Core AI Capabilities
1. **Real-time Composition Detection** - Analyzes live camera feed for optimal framing
   - Rule of thirds analysis
   - Leading lines detection
   - Visual balance scoring
   - Subject positioning guidance

2. **Live Subject Tracking** - Tracks subjects (faces, people, objects) in real-time
   - MediaPipe-based face/pose detection
   - Smooth tracking with Kalman filtering
   - Multi-subject support

3. **Auto-Frame** - One-tap scene analysis for optimal crop/composition
   - Computes best crop region based on composition rules
   - Returns suggested framing with confidence score

4. **Light & Scene Analysis** - "Reads the light, the subject and the composition"
   - Lighting quality assessment (harsh/soft, direction, color temperature)
   - Dynamic range analysis
   - Contrast and exposure evaluation
   - Scene classification (portrait, landscape, street, etc.)

5. **Film-Style Post-Processing** - Authentic film looks
   - Film grain (configurable ISO-based)
   - Halation (highlight bloom)
   - Light leaks (vintage film artifacts)
   - Color grading presets (Portra 400, Kodak Gold, Cinestill 800T, B&W, etc.)
   - Vignetting
   - Date stamp with camera specs overlay

## Architecture

```
framed_ai_camera/
├── core/
│   ├── composition_analyzer.py    # Composition analysis & scoring
│   ├── subject_tracker.py         # Real-time subject tracking
│   ├── light_analyzer.py          # Lighting & scene analysis
│   ├── auto_framer.py             # Auto-framing logic
│   └── film_processor.py          # Film-style post-processing
├── models/
│   └── composition_model.py       # ML model for composition scoring (optional)
├── ui/
│   ├── camera_view.py             # Camera feed with overlays
│   ├── composition_overlay.py     # Rule of thirds, guides
│   └── tracking_overlay.py        # Subject tracking visualization
├── config/
│   └── settings.py                # Configuration management
├── utils/
│   ├── camera.py                  # Camera abstraction
│   ├── image_utils.py             # Image processing helpers
│   └── math_utils.py              # Math helpers
├── main.py                        # Main application entry point
├── requirements.txt               # Dependencies
└── example_usage.py               # Integration example
```

## Quick Start

```bash
pip install -r requirements.txt
python main.py
```

## Integration Guide

This system is designed to be easily integrated into existing apps:

### For iOS/Swift Apps
- Core logic in Python can be wrapped via PythonKit or run as a local server
- Or port the algorithms to Swift using Vision/CoreML

### For React Native/Expo
- Run Python backend as local service
- Communicate via WebSocket/HTTP

### For Web Apps
- Use Pyodide to run in browser
- Or run as WebAssembly via wasm

### For Android/Kotlin
- Use Chaquopy for Python integration
- Or port to Kotlin with OpenCV/Android Vision

## Configuration

All settings in `config/settings.py`:
- Camera resolution/fps
- Composition analysis sensitivity
- Tracking parameters
- Film preset definitions
- UI overlay colors/styles

## API Reference

### CompositionAnalyzer
```python
analyzer = CompositionAnalyzer(config)
score, details = analyzer.analyze(frame)
# score: 0-1 composition quality
# details: dict with rule_of_thirds, leading_lines, balance, subject_position
```

### SubjectTracker
```python
tracker = SubjectTracker(config)
tracks = tracker.update(frame)
# tracks: list of Track objects with bbox, keypoints, confidence, id
```

### AutoFramer
```python
framer = AutoFramer(config)
crop_rect, confidence = framer.suggest_frame(frame, tracks)
# crop_rect: (x, y, w, h) normalized 0-1
```

### LightAnalyzer
```python
analyzer = LightAnalyzer(config)
light_info = analyzer.analyze(frame)
# light_info: dict with quality, direction, color_temp, contrast, dr_score
```

### FilmProcessor
```python
processor = FilmProcessor(config)
styled_frame = processor.apply(frame, preset="portra400")
# Returns frame with film look applied
```

## Requirements

- Python 3.9+
- OpenCV 4.8+
- MediaPipe 0.10+
- NumPy 1.24+
- Optional: PyTorch 2.0+ (for advanced ML models)

## License

MIT License - Feel free to use in your projects.