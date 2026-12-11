#!/usr/bin/env python3
"""
Framed AI Camera System - Main Application.

An AI-powered camera app inspired by the iOS "Framed" app featuring:
- Real-time composition analysis
- Live subject tracking
- Auto-framing suggestions
- Light/scene analysis
- Film-style post-processing

Usage:
    python main.py                    # Run interactive camera app
    python main.py --device 0         # Use specific camera device
    python main.py --mock             # Run with mock camera (no hardware needed)
    python main.py --help             # Show all options
"""

import argparse
import logging
import sys
import time
import cv2
import numpy as np
from pathlib import Path
from typing import Optional

# Add project root to path
sys.path.insert(0, str(Path(__file__).parent))

from config.settings import AppConfig, CameraBackend, FilmPreset, ProcessingMode
from ui.camera_view import CameraView, ViewMode
from utils.camera import create_camera, CameraBackend as CamBackend


# Configure logging
logging.basicConfig(
    level=logging.INFO,
    format='%(asctime)s - %(name)s - %(levelname)s - %(message)s'
)
logger = logging.getLogger(__name__)


class FramedApp:
    """Main application class."""

    def __init__(self, config: AppConfig, use_mock: bool = False):
        self.config = config
        self.use_mock = use_mock
        self.view: Optional[CameraView] = None
        self.running = False
        self.window_name = "Framed AI Camera"

    def initialize(self, device_index: int = 0) -> bool:
        """Initialize the application."""
        # Create camera view
        self.view = CameraView(self.config)

        # Set up callbacks
        self.view.on_frame = self._on_frame
        self.view.on_capture = self._on_capture
        self.view.on_mode_change = self._on_mode_change

        # Initialize camera
        if self.use_mock:
            logger.info("Using mock camera")
            self.view.camera = create_camera(CamBackend.MOCK, self.config)
            return self.view.camera.open(device_index, self.config.camera.resolution.value, self.config.camera.fps)
        else:
            logger.info(f"Opening camera device {device_index}")
            return self.view.initialize(device_index)

    def _on_frame(self, frame: np.ndarray):
        """Callback for new frame to display."""
        cv2.imshow(self.window_name, frame)

    def _on_capture(self, image: np.ndarray):
        """Callback for captured image."""
        # Save with timestamp
        timestamp = time.strftime("%Y%m%d_%H%M%S")
        filename = f"framed_{timestamp}.jpg"
        cv2.imwrite(filename, image)
        logger.info(f"Captured: {filename}")

        # Show flash effect
        flash = np.full_like(image, 255)
        cv2.imshow(self.window_name, flash)
        cv2.waitKey(50)
        cv2.imshow(self.window_name, image)

    def _on_mode_change(self, mode: ViewMode):
        """Callback for mode change."""
        logger.info(f"Mode changed to: {mode.value}")

    def run(self):
        """Main application loop."""
        if not self.view:
            logger.error("View not initialized")
            return

        self.view.start()
        self.running = True

        logger.info("Framed AI Camera started. Press 'h' for help, 'q' to quit.")

        # Create window
        cv2.namedWindow(self.window_name, cv2.WINDOW_NORMAL)
        cv2.resizeWindow(self.window_name, 1280, 720)

        try:
            while self.running:
                key = cv2.waitKey(1) & 0xFF

                if key == ord('q') or key == 27:  # ESC
                    break
                elif key == ord('h'):
                    self._show_help()
                elif key == ord(' '):  # Space - capture
                    self.view.capture()
                elif key == ord('p'):
                    self.view.toggle_pause()
                elif key == ord('g'):
                    self.view.toggle_grid()
                elif key == ord('t'):
                    self.view.toggle_tracking()
                elif key == ord('l'):
                    self.view.toggle_light()
                elif key == ord('a'):
                    self.view.toggle_auto_frame()
                elif key == ord('f'):
                    self.view.toggle_film_preview()
                elif key == ord('s'):
                    self.view.set_mode(ViewMode.SPLIT)
                elif key == ord('1'):
                    self.view.set_mode(ViewMode.LIVE)
                elif key == ord('2'):
                    self.view.set_mode(ViewMode.COMPOSITION)
                elif key == ord('3'):
                    self.view.set_mode(ViewMode.TRACKING)
                elif key == ord('4'):
                    self.view.set_mode(ViewMode.LIGHT)
                elif key == ord('5'):
                    self.view.set_mode(ViewMode.AUTO_FRAME)
                elif key == ord('6'):
                    self.view.set_mode(ViewMode.FILM_PREVIEW)
                elif key == ord('7'):
                    self.view.set_mode(ViewMode.SPLIT)
                elif key == ord('n') or key == ord(']'):
                    self.view.next_preset()
                elif key == ord('b') or key == ord('['):
                    self.view.prev_preset()
                elif key == ord('=') or key == ord('+'):
                    self.view.adjust_strength(0.1)
                elif key == ord('-') or key == ord('_'):
                    self.view.adjust_strength(-0.1)
                elif key == ord('r'):  # Reset
                    self.view.state.film_strength = 1.0
                    self.view.state.selected_preset = FilmPreset.PORTRA_400
                    self.view._last_processed = None
                elif key == ord('c'):  # Reconnect camera
                    self._reconnect_camera()

                # Small sleep to reduce CPU usage when paused
                if self.view.state.paused:
                    time.sleep(0.1)

        except KeyboardInterrupt:
            pass
        finally:
            self.cleanup()

    def _reconnect_camera(self):
        """Reconnect camera (useful if camera was disconnected)."""
        logger.info("Reconnecting camera...")
        self.view.cleanup()
        self.view = CameraView(self.config)
        self.view.on_frame = self._on_frame
        self.view.on_capture = self._on_capture
        self.view.on_mode_change = self._on_mode_change

        if self.use_mock:
            self.view.camera = create_camera(CamBackend.MOCK, self.config)
            self.view.camera.open(0, self.config.camera.resolution.value, self.config.camera.fps)
        else:
            self.view.initialize(0)
        self.view.start()

    def _show_help(self):
        """Show help overlay."""
        help_text = """
╔══════════════════════════════════════════════════════════════╗
║                  FRAMED AI CAMERA - HELP                       ║
╠══════════════════════════════════════════════════════════════╣
║  VIEW MODES:                                                   ║
║    1 - Live View          5 - Auto Frame Suggestions          ║
║    2 - Composition        6 - Film Preview                    ║
║    3 - Subject Tracking   7 - Split View (Live + Film)        ║
║    4 - Light Analysis                                           ║
╠══════════════════════════════════════════════════════════════╣
║  TOGGLES:                                                      ║
║    G - Composition Grid    L - Light Analysis                 ║
║    T - Subject Tracking    A - Auto Frame                     ║
║    F - Film Preview        S - Split View                     ║
║    P - Pause/Resume                                              ║
╠══════════════════════════════════════════════════════════════╣
║  FILM CONTROLS:                                                ║
║    N / ] - Next Preset      B / [ - Previous Preset          ║
║    + / = - Increase Strength  - / _ - Decrease Strength       ║
║    R - Reset to Default (Portra 400, 100%)                    ║
╠══════════════════════════════════════════════════════════════╣
║  CAPTURE:                                                      ║
║    SPACE - Capture Photo    C - Reconnect Camera              ║
║    Q / ESC - Quit                                                ║
╚══════════════════════════════════════════════════════════════╝
        """
        print(help_text)

        # Also show as overlay
        help_img = np.zeros((600, 800, 3), dtype=np.uint8)
        y = 30
        for line in help_text.strip().split('\n'):
            cv2.putText(help_img, line, (20, y),
                        cv2.FONT_HERSHEY_SIMPLEX, 0.45, (200, 200, 200), 1)
            y += 18
        cv2.imshow("Framed Help", help_img)
        cv2.waitKey(0)
        cv2.destroyWindow("Framed Help")

    def cleanup(self):
        """Clean up resources."""
        self.running = False
        if self.view:
            self.view.cleanup()
        cv2.destroyAllWindows()
        logger.info("Application closed")


def create_default_config() -> AppConfig:
    """Create default application configuration."""
    return AppConfig()


def parse_args() -> argparse.Namespace:
    """Parse command line arguments."""
    parser = argparse.ArgumentParser(
        description="Framed AI Camera - AI-powered camera app",
        formatter_class=argparse.RawDescriptionHelpFormatter,
        epilog="""
Examples:
  python main.py                    # Run with default camera
  python main.py --device 1         # Use camera device 1
  python main.py --mock             # Run without camera (demo mode)
  python main.py --resolution 1920x1080 --fps 30
        """
    )

    parser.add_argument(
        '--device', '-d',
        type=int,
        default=0,
        help='Camera device index (default: 0)'
    )

    parser.add_argument(
        '--mock', '-m',
        action='store_true',
        help='Use mock camera (no hardware required)'
    )

    parser.add_argument(
        '--resolution', '-r',
        type=str,
        default='1920x1080',
        help='Camera resolution WxH (default: 1920x1080)'
    )

    parser.add_argument(
        '--fps',
        type=int,
        default=30,
        help='Camera FPS (default: 30)'
    )

    parser.add_argument(
        '--debug',
        action='store_true',
        help='Enable debug logging'
    )

    parser.add_argument(
        '--no-gui',
        action='store_true',
        help='Run without GUI (headless mode)'
    )

    parser.add_argument(
        '--duration',
        type=float,
        default=0,
        help='Run for N seconds then exit (0 = infinite)'
    )

    return parser.parse_args()


def main():
    """Main entry point."""
    args = parse_args()

    # Configure logging
    if args.debug:
        logging.getLogger().setLevel(logging.DEBUG)

    # Parse resolution
    try:
        w, h = map(int, args.resolution.lower().split('x'))
    except ValueError:
        logger.error(f"Invalid resolution format: {args.resolution}. Use WxH (e.g., 1920x1080)")
        return 1

    # Create config
    config = create_default_config()
    config.camera.resolution = type('obj', (object,), {'value': (w, h)})()
    config.camera.fps = args.fps
    config.camera.device_index = args.device
    config.debug_mode = args.debug

    # Create and run app
    app = FramedApp(config, use_mock=args.mock)

    if not app.initialize(args.device):
        logger.error("Failed to initialize camera")
        return 1

    # Handle headless mode
    if args.no_gui:
        logger.info("Running in headless mode...")
        app.view.start()
        start_time = time.time()
        try:
            while args.duration == 0 or (time.time() - start_time) < args.duration:
                time.sleep(1)
        except KeyboardInterrupt:
            pass
        finally:
            app.cleanup()
        return 0

    # Run GUI app
    app.run()
    return 0


if __name__ == '__main__':
    sys.exit(main())