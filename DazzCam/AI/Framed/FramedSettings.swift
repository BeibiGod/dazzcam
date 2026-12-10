import Foundation

// MARK: - config/settings (port de settings.py)

extension FramedAI {

    enum CameraResolution {
        case hd, fullHD, fourK

        var size: (Int, Int) {
            switch self {
            case .hd: return (1280, 720)
            case .fullHD: return (1920, 1080)
            case .fourK: return (3840, 2160)
            }
        }
    }

    struct CameraConfig {
        var resolution: CameraResolution = .fullHD
        var fps: Int = 30
        var deviceIndex: Int = 0
        var autoExposure: Bool = true
    }

    struct CompositionConfig {
        var ruleOfThirdsWeight: Double = 0.3
        var leadingLinesWeight: Double = 0.2
        var visualBalanceWeight: Double = 0.25
        var subjectPositionWeight: Double = 0.25

        var minCompositionScore: Double = 0.3
        var goodCompositionScore: Double = 0.6
        var excellentCompositionScore: Double = 0.8

        var analysisROI: RectF = RectF(0, 0, 1, 1)

        var enableLeadingLines: Bool = true
        var minLineLength: Int = 50
        var maxLineGap: Int = 10
        var cannyLowThreshold: Double = 50
        var cannyHighThreshold: Double = 150

        var enableBalanceAnalysis: Bool = true
        var balanceGridDivisions: Int = 4

        var showGrid: Bool = false
        var gridColor: (Double, Double, Double) = (255, 255, 255)
        var gridAlpha: Double = 0.4
        var gridLineThickness: Int = 1
    }

    struct TrackingConfig {
        var modelComplexity: Int = 1
        var minDetectionConfidence: Double = 0.5
        var minTrackingConfidence: Double = 0.5
        var maxNumFaces: Int = 5
        var maxNumPoses: Int = 2
        var maxNumHands: Int = 2

        var enableFaceTracking: Bool = true
        var enablePoseTracking: Bool = true
        var enableHandTracking: Bool = false
        var enableObjectTracking: Bool = false

        var useKalmanSmoothing: Bool = true
        var kalmanProcessNoise: Double = 0.01
        var kalmanMeasurementNoise: Double = 0.1

        var maxLostFrames: Int = 30
        var minTrackLength: Int = 5
        var iouThreshold: Double = 0.3

        var showTrackingBoxes: Bool = true
        var showKeypoints: Bool = true
        var showTrackIds: Bool = true
        var boxColor: (Double, Double, Double) = (0, 255, 0)
        var keypointColor: (Double, Double, Double) = (255, 0, 0)
        var boxThickness: Double = 2
        var keypointRadius: Double = 3
    }

    struct AutoFrameConfig {
        var aspectRatios: [(Int, Int)] = [(3, 4), (4, 3), (1, 1), (9, 16), (16, 9)]
        var subjectWeight: Double = 0.5
        var compositionWeight: Double = 0.3
        var balanceWeight: Double = 0.2
        var minCropRatio: Double = 0.3
        var maxCropRatio: Double = 1.0
        var edgeMargin: Double = 0.05
        var groupSubjects: Bool = true
        var groupDistanceThreshold: Double = 0.3
        var returnNormalized: Bool = true
        var includeConfidence: Bool = true
    }

    struct LightAnalysisConfig {
        var analyzeFullFrame: Bool = true
        var analyzeSubjectRegion: Bool = true
        var harshLightContrastThreshold: Double = 0.7
        var softLightContrastThreshold: Double = 0.3
        var goodExposureRange: (Double, Double) = (0.2, 0.8)
        var estimateColorTemp: Bool = true
        var wbReferenceGray: (Int, Int, Int) = (128, 128, 128)
        var drPercentiles: (Double, Double) = (1.0, 99.0)
        var enableSceneClassification: Bool = true
        var sceneCategories: [String] = [
            "portrait", "landscape", "street", "architecture",
            "nature", "indoor", "night", "action", "macro"
        ]
    }

    enum FilmPreset: String, CaseIterable {
        case portra400 = "portra400"
        case kodakGold200 = "kodak_gold_200"
        case cinestill800T = "cinestill_800t"
        case ilfordHP5 = "ilford_hp5"
        case fujiPro400H = "fuji_pro_400h"
        case kodakTriX400 = "kodak_tri_x_400"
        case cinestill50D = "cinestill_50d"
        case ektar100 = "ektar_100"
        case blackAndWhite = "bw"
        case custom = "custom"

        var displayName: String {
            switch self {
            case .portra400: return "Portra 400"
            case .kodakGold200: return "Kodak Gold 200"
            case .cinestill800T: return "Cinestill 800T"
            case .ilfordHP5: return "Ilford HP5 Plus 400"
            case .fujiPro400H: return "Fujifilm Pro 400H"
            case .kodakTriX400: return "Kodak Tri-X 400"
            case .cinestill50D: return "Cinestill 50D"
            case .ektar100: return "Ektar 100"
            case .blackAndWhite: return "Black & White"
            case .custom: return "Custom"
            }
        }
    }

    struct FilmPresetConfig {
        var name: String
        var colorMatrix: [[Double]] = [[1, 0, 0], [0, 1, 0], [0, 0, 1]]
        var colorOffset: [Double] = [0, 0, 0]
        var toneCurve: [(Double, Double)] = [(0, 0), (0.25, 0.25), (0.5, 0.5), (0.75, 0.75), (1, 1)]

        var grainStrength: Double = 0.15
        var grainSize: Double = 1.0
        var grainISO: Int = 400

        var halationStrength: Double = 0.1
        var halationThreshold: Double = 0.85
        var halationRadius: Double = 15

        var lightLeakStrength: Double = 0.05
        var lightLeakType: String = "none"

        var vignetteStrength: Double = 0.15
        var vignetteRadius: Double = 0.8

        var saturation: Double = 1.0
        var contrast: Double = 1.0
        var temperatureShift: Double = 0.0
        var tintShift: Double = 0.0

        var addFilmBorder: Bool = false
        var borderColor: (Double, Double, Double) = (20, 20, 20)
        var borderWidth: Int = 20

        var addDateStamp: Bool = false
        var dateFormat: String = "yyyy-MM-dd"
        var stampPosition: String = "bottom_right"
        var stampFontScale: Double = 0.5
        var stampColor: (Double, Double, Double) = (200, 200, 200)
        var stampBgColor: (Double, Double, Double) = (0, 0, 0)
        var stampBgAlpha: Double = 0.5
    }

    struct FilmProcessorConfig {
        var defaultPreset: FilmPreset = .portra400
        var presets: [FilmPreset: FilmPresetConfig] = [:]
        var processInLinear: Bool = true
        var preserveHighlights: Bool = true
        var preserveShadows: Bool = true
        var useGPU: Bool = false
        var tileSize: Int = 512

        init() {
            presets = FilmProcessorConfig.defaultPresets()
        }

        static func defaultPresets() -> [FilmPreset: FilmPresetConfig] {
            var out: [FilmPreset: FilmPresetConfig] = [:]

            out[.portra400] = FilmPresetConfig(
                name: "Portra 400",
                colorMatrix: [[1.02, -0.01, -0.01], [-0.01, 1.01, -0.01], [0.01, 0.01, 0.98]],
                colorOffset: [0.005, 0.002, -0.003],
                toneCurve: [(0, 0.02), (0.1, 0.12), (0.25, 0.28), (0.5, 0.52), (0.75, 0.78), (0.9, 0.92), (1, 0.98)],
                grainStrength: 0.12, grainSize: 1.2, grainISO: 400,
                halationStrength: 0.08, halationThreshold: 0.88, halationRadius: 12,
                lightLeakStrength: 0.03, lightLeakType: "subtle",
                vignetteStrength: 0.12, vignetteRadius: 0.8,
                saturation: 1.05, contrast: 0.98,
                temperatureShift: 150, tintShift: -5
            )

            out[.kodakGold200] = FilmPresetConfig(
                name: "Kodak Gold 200",
                colorMatrix: [[1.05, -0.02, -0.01], [-0.01, 1.02, -0.01], [0.02, 0.01, 0.95]],
                colorOffset: [0.01, 0.005, -0.005],
                toneCurve: [(0, 0.01), (0.1, 0.11), (0.25, 0.27), (0.5, 0.51), (0.75, 0.77), (0.9, 0.91), (1, 0.97)],
                grainStrength: 0.1, grainSize: 1.0, grainISO: 200,
                halationStrength: 0.06, halationThreshold: 0.9, halationRadius: 10,
                lightLeakStrength: 0.02, lightLeakType: "subtle",
                vignetteStrength: 0.1, vignetteRadius: 0.8,
                saturation: 1.1, contrast: 1.02,
                temperatureShift: 200, tintShift: -10
            )

            out[.cinestill800T] = FilmPresetConfig(
                name: "Cinestill 800T",
                colorMatrix: [[0.98, 0.01, 0.02], [-0.01, 1.0, 0.01], [0.03, -0.01, 1.05]],
                colorOffset: [-0.005, 0.0, 0.01],
                toneCurve: [(0, 0.03), (0.1, 0.13), (0.25, 0.3), (0.5, 0.55), (0.75, 0.8), (0.9, 0.93), (1, 0.98)],
                grainStrength: 0.18, grainSize: 1.5, grainISO: 800,
                halationStrength: 0.25, halationThreshold: 0.8, halationRadius: 20,
                lightLeakStrength: 0.08, lightLeakType: "vintage",
                vignetteStrength: 0.15, vignetteRadius: 0.8,
                saturation: 0.95, contrast: 1.05,
                temperatureShift: -100, tintShift: 10
            )

            out[.ilfordHP5] = FilmPresetConfig(
                name: "Ilford HP5 Plus 400",
                colorMatrix: [[0.33, 0.33, 0.33], [0.33, 0.33, 0.33], [0.33, 0.33, 0.33]],
                colorOffset: [0, 0, 0],
                toneCurve: [(0, 0.02), (0.1, 0.1), (0.25, 0.25), (0.5, 0.5), (0.75, 0.75), (0.9, 0.9), (1, 0.98)],
                grainStrength: 0.22, grainSize: 1.3, grainISO: 400,
                halationStrength: 0.15, halationThreshold: 0.85, halationRadius: 15,
                lightLeakStrength: 0.04, lightLeakType: "subtle",
                vignetteStrength: 0.18, vignetteRadius: 0.8,
                saturation: 0.0, contrast: 1.15,
                temperatureShift: 0, tintShift: 0
            )

            out[.fujiPro400H] = FilmPresetConfig(
                name: "Fujifilm Pro 400H",
                colorMatrix: [[1.0, -0.01, 0.0], [-0.01, 1.02, -0.01], [0.01, -0.02, 1.05]],
                colorOffset: [0.0, 0.005, 0.01],
                toneCurve: [(0, 0.01), (0.1, 0.1), (0.25, 0.26), (0.5, 0.5), (0.75, 0.76), (0.9, 0.9), (1, 0.97)],
                grainStrength: 0.08, grainSize: 0.9, grainISO: 400,
                halationStrength: 0.05, halationThreshold: 0.92, halationRadius: 8,
                lightLeakStrength: 0.01, lightLeakType: "none",
                vignetteStrength: 0.08, vignetteRadius: 0.8,
                saturation: 0.95, contrast: 0.95,
                temperatureShift: -50, tintShift: 15
            )

            out[.kodakTriX400] = FilmPresetConfig(
                name: "Kodak Tri-X 400",
                colorMatrix: [[0.33, 0.33, 0.33], [0.33, 0.33, 0.33], [0.33, 0.33, 0.33]],
                colorOffset: [0, 0, 0],
                toneCurve: [(0, 0.03), (0.1, 0.12), (0.25, 0.28), (0.5, 0.52), (0.75, 0.78), (0.9, 0.92), (1, 0.97)],
                grainStrength: 0.25, grainSize: 1.4, grainISO: 400,
                halationStrength: 0.2, halationThreshold: 0.8, halationRadius: 18,
                lightLeakStrength: 0.05, lightLeakType: "vintage",
                vignetteStrength: 0.2, vignetteRadius: 0.8,
                saturation: 0.0, contrast: 1.2,
                temperatureShift: 0, tintShift: 0
            )

            out[.cinestill50D] = FilmPresetConfig(
                name: "Cinestill 50D",
                colorMatrix: [[1.03, -0.01, -0.01], [-0.01, 1.01, -0.01], [-0.01, 0.0, 1.02]],
                colorOffset: [0.005, 0.002, 0.003],
                toneCurve: [(0, 0.0), (0.1, 0.09), (0.25, 0.24), (0.5, 0.49), (0.75, 0.74), (0.9, 0.89), (1, 0.96)],
                grainStrength: 0.04, grainSize: 0.7, grainISO: 50,
                halationStrength: 0.15, halationThreshold: 0.88, halationRadius: 12,
                lightLeakStrength: 0.02, lightLeakType: "subtle",
                vignetteStrength: 0.1, vignetteRadius: 0.8,
                saturation: 1.15, contrast: 1.0,
                temperatureShift: 100, tintShift: -5
            )

            out[.ektar100] = FilmPresetConfig(
                name: "Ektar 100",
                colorMatrix: [[1.05, -0.02, -0.01], [-0.01, 1.03, -0.01], [0.01, 0.0, 0.98]],
                colorOffset: [0.01, 0.005, -0.002],
                toneCurve: [(0, 0.0), (0.1, 0.09), (0.25, 0.24), (0.5, 0.49), (0.75, 0.74), (0.9, 0.89), (1, 0.96)],
                grainStrength: 0.03, grainSize: 0.6, grainISO: 100,
                halationStrength: 0.03, halationThreshold: 0.93, halationRadius: 6,
                lightLeakStrength: 0.01, lightLeakType: "none",
                vignetteStrength: 0.05, vignetteRadius: 0.8,
                saturation: 1.25, contrast: 1.05,
                temperatureShift: 150, tintShift: -10
            )

            out[.blackAndWhite] = FilmPresetConfig(
                name: "Black & White",
                colorMatrix: [[0.299, 0.587, 0.114], [0.299, 0.587, 0.114], [0.299, 0.587, 0.114]],
                colorOffset: [0, 0, 0],
                toneCurve: [(0, 0.02), (0.1, 0.1), (0.25, 0.25), (0.5, 0.5), (0.75, 0.75), (0.9, 0.9), (1, 0.98)],
                grainStrength: 0.15, grainSize: 1.1, grainISO: 400,
                halationStrength: 0.1, halationThreshold: 0.88, halationRadius: 12,
                lightLeakStrength: 0.03, lightLeakType: "subtle",
                vignetteStrength: 0.15, vignetteRadius: 0.8,
                saturation: 0.0, contrast: 1.1,
                temperatureShift: 0, tintShift: 0
            )

            return out
        }
    }

    struct UIConfig {
        var primaryColor: (Double, Double, Double) = (0, 255, 255)
        var secondaryColor: (Double, Double, Double) = (255, 255, 255)
        var accentColor: (Double, Double, Double) = (0, 200, 255)
        var warningColor: (Double, Double, Double) = (0, 100, 255)
        var errorColor: (Double, Double, Double) = (0, 0, 255)
        var successColor: (Double, Double, Double) = (0, 255, 0)

        var fontScale: Double = 0.6
        var fontThickness: Int = 1
        var overlayAlpha: Double = 0.7
        var panelBgColor: (Double, Double, Double) = (0, 0, 0)
        var panelBgAlpha: Double = 0.5
        var enableAnimations: Bool = true
        var animationDurationMS: Int = 300
        var margin: Int = 10
        var panelPadding: Int = 8
        var lineSpacing: Int = 4
    }

    struct AppConfig {
        var camera = CameraConfig()
        var composition = CompositionConfig()
        var tracking = TrackingConfig()
        var autoFrame = AutoFrameConfig()
        var lightAnalysis = LightAnalysisConfig()
        var filmProcessor = FilmProcessorConfig()
        var ui = UIConfig()

        var debugMode: Bool = false
        var logLevel: String = "INFO"
        var saveOutput: Bool = false
        var outputDir: String = "./output"
    }

    static func getConfig() -> AppConfig { defaultConfig }
}
