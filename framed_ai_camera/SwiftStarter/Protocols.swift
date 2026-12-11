// Protocols.swift
// Framed AI Camera - Protocol Definitions for Dependency Injection
// Copy this to your Xcode project

import Foundation
import CoreVideo
import CoreImage
import CoreGraphics

// MARK: - Configuration Protocols

public protocol CompositionConfigurable {
    var ruleOfThirdsWeight: Float { get set }
    var leadingLinesWeight: Float { get set }
    var visualBalanceWeight: Float { get set }
    var subjectPositionWeight: Float { get set }
    var minLineLength: Float { get set }
    var cannyLowThreshold: Float { get set }
    var cannyHighThreshold: Float { get set }
    var balanceGridDivisions: Int { get set }
}

public protocol TrackingConfigurable {
    var maxFaces: Int { get set }
    var maxPoses: Int { get set }
    var maxHands: Int { get set }
    var minDetectionConfidence: Float { get set }
    var minTrackingConfidence: Float { get set }
    var maxLostFrames: Int { get set }
    var iouThreshold: Float { get set }
    var useKalmanSmoothing: Bool { get set }
    var kalmanProcessNoise: Float { get set }
    var kalmanMeasurementNoise: Float { get set }
}

public protocol AutoFrameConfigurable {
    var aspectRatios: [CropSuggestion.AspectRatio] { get set }
    var subjectWeight: Float { get set }
    var compositionWeight: Float { get set }
    var balanceWeight: Float { get set }
    var minCropRatio: Float { get set }
    var maxCropRatio: Float { get set }
    var edgeMargin: Float { get set }
}

public protocol LightAnalysisConfigurable {
    var analyzeFullFrame: Bool { get set }
    var analyzeSubjectRegion: Bool { get set }
    var harshLightContrastThreshold: Float { get set }
    var softLightContrastThreshold: Float { get set }
    var goodExposureRange: ClosedRange<Float> { get set }
    var drPercentiles: (Float, Float) { get set }
    var enableSceneClassification: Bool { get set }
}

public protocol FilmProcessorConfigurable {
    var defaultPreset: FilmPreset { get set }
    var processInLinearSpace: Bool { get set }
    var preserveHighlights: Bool { get set }
    var preserveShadows: Bool { get set }
    var useMetalShaders: Bool { get set }
}

// MARK: - Core Analyzer Protocols

/// Analizador de composición en tiempo real
public protocol CompositionAnalyzer: Actor {
    /// Analiza un frame y devuelve puntuaciones de composición
    /// - Parameters:
    ///   - frame: Pixel buffer del frame (format: kCVPixelFormatType_32BGRA)
    ///   - subjects: Rectángulos de sujetos detectados (opcional)
    /// - Returns: Análisis completo con scores y sugerencias
    func analyze(frame: CVPixelBuffer, subjects: [NormalizedRect]?) async -> CompositionAnalysis

    /// Dibuja overlay de grid en imagen para preview
    func drawGridOverlay(on image: CIImage, analysis: CompositionAnalysis) -> CIImage
}

/// Tracker multi-sujeto con IDs persistentes
public protocol SubjectTracker: Actor {
    /// Actualiza tracker con nuevo frame
    /// - Parameter frame: Pixel buffer del frame
    /// - Returns: Array de tracks activos (tracked + new)
    func update(frame: CVPixelBuffer) async -> [SubjectTrack]

    /// Obtiene track por ID
    func getTrack(id: Int) -> SubjectTrack?

    /// Filtra tracks por tipo
    func tracks(ofType type: TrackType) -> [SubjectTrack]

    /// Reinicia tracker (limpia todos los tracks)
    func reset()

    /// Dibuja bounding boxes y keypoints en imagen
    func drawTracks(on image: CIImage, tracks: [SubjectTrack],
                    showKeypoints: Bool, showIDs: Bool) -> CIImage
}

/// Analizador de luz y escena
public protocol LightAnalyzer: Actor {
    /// Analiza condiciones de iluminación
    /// - Parameters:
    ///   - frame: Pixel buffer del frame
    ///   - subjects: Rectángulos de sujetos para análisis regional
    /// - Returns: Info completa de luz
    func analyze(frame: CVPixelBuffer, subjects: [NormalizedRect]?) async -> LightInfo

    /// Recomendaciones de exposición basadas en análisis
    func exposureRecommendations(for light: LightInfo) -> ExposureRecommendations

    /// Dibuja info de luz en imagen (debug)
    func drawLightInfo(on image: CIImage, light: LightInfo) -> CIImage
}

/// Generador de sugerencias de auto-frame
public protocol AutoFramer: Actor {
    /// Sugiere crops óptimos para múltiples aspect ratios
    /// - Parameters:
    ///   - frame: Pixel buffer del frame
    ///   - tracks: Tracks de sujetos detectados
    ///   - composition: Análisis de composición previo (opcional)
    /// - Returns: Array de sugerencias ordenado por confianza
    func suggestFrame(frame: CVPixelBuffer, tracks: [SubjectTrack],
                      composition: CompositionAnalysis?) async -> [CropSuggestion]

    /// Obtiene mejor crop para aspect ratio específico
    func bestCrop(for aspectRatio: CropSuggestion.AspectRatio,
                  from suggestions: [CropSuggestion]) -> CropSuggestion?

    /// Aplica crop a imagen
    func applyCrop(_ suggestion: CropSuggestion, to image: CIImage) -> CIImage

    /// Dibuja sugerencias en imagen
    func drawSuggestions(on image: CIImage, suggestions: [CropSuggestion],
                         maxDraw: Int) -> CIImage
}

/// Procesador de film simulation
public protocol FilmProcessor: Actor {
    /// Aplica look de film a frame
    /// - Parameters:
    ///   - frame: Pixel buffer de entrada
    ///   - params: Parámetros de procesamiento
    /// - Returns: Pixel buffer procesado
    func process(frame: CVPixelBuffer, params: FilmParams) async -> CVPixelBuffer

    /// Procesa lote de frames con parámetros consistentes
    func processBatch(frames: [CVPixelBuffer], params: FilmParams) async -> [CVPixelBuffer]

    /// Genera preview de preset en imagen
    func createPresetPreview(frame: CVPixelBuffer, preset: FilmPreset,
                             size: CGSize) async -> CVPixelBuffer

    /// Lista presets disponibles con info
    func availablePresets() -> [FilmPresetConfig]

    /// Obtiene configuración de preset específico
    func presetConfig(for preset: FilmPreset) -> FilmPresetConfig?
}

// MARK: - Pipeline Protocol

/// Orquestador principal del pipeline de IA
@MainActor
public protocol FramePipeline: AnyObject {
    /// Configuración actual
    var compositionConfig: any CompositionConfigurable { get }
    var trackingConfig: any TrackingConfigurable { get }
    var autoFrameConfig: any AutoFrameConfigurable { get }
    var lightConfig: any LightAnalysisConfigurable { get }
    var filmConfig: any FilmProcessorConfigurable { get }

    /// Componentes del pipeline
    var compositionAnalyzer: any CompositionAnalyzer { get }
    var subjectTracker: any SubjectTracker { get }
    var lightAnalyzer: any LightAnalyzer { get }
    var autoFramer: any AutoFramer { get }
    var filmProcessor: any FilmProcessor { get }

    /// Procesa un frame completo
    /// - Parameter frame: Frame de entrada
    /// - Returns: Resultado con todos los análisis + frame procesado
    func processFrame(_ frame: CVPixelBuffer) async -> PipelineResult

    /// Captura frame actual con film look aplicado
    func captureCurrentFrame() async -> CVPixelBuffer?

    /// Cambia preset de film
    func setFilmPreset(_ preset: FilmPreset)

    /// Ajusta fuerza de film (0-1)
    func setFilmStrength(_ strength: Float)
}

/// Resultado completo del pipeline
public struct PipelineResult: Sendable {
    public let originalFrame: CVPixelBuffer
    public let processedFrame: CVPixelBuffer?
    public let composition: CompositionAnalysis
    public let tracks: [SubjectTrack]
    public let light: LightInfo
    public let autoFrameSuggestions: [CropSuggestion]
    public let timestamp: TimeInterval
    public let processingTime: TimeInterval

    public init(originalFrame: CVPixelBuffer, processedFrame: CVPixelBuffer?,
                composition: CompositionAnalysis, tracks: [SubjectTrack],
                light: LightInfo, autoFrameSuggestions: [CropSuggestion],
                timestamp: TimeInterval, processingTime: TimeInterval) {
        self.originalFrame = originalFrame
        self.processedFrame = processedFrame
        self.composition = composition
        self.tracks = tracks
        self.light = light
        self.autoFrameSuggestions = autoFrameSuggestions
        self.timestamp = timestamp
        self.processingTime = processingTime
    }
}

// MARK: - Camera Protocol

/// Wrapper de cámara que alimenta el pipeline
public protocol CameraProvider: AnyObject {
    var isRunning: Bool { get }
    var currentFormat: CMFormatDescription? { get }
    var previewSize: CGSize { get }

    func start() async throws
    func stop()
    func capturePhoto() async -> CVPixelBuffer?

    /// Callback para cada frame (llamado en background queue)
    var onFrame: (@Sendable (CVPixelBuffer) async -> Void)? { get set }

    /// Callback para errores
    var onError: (@Sendable (Error) -> Void)? { get set }
}

// MARK: - Preview Protocol

/// Vista de preview que muestra frames procesados
public protocol PreviewView: AnyObject {
    var bounds: CGRect { get }

    func display(_ pixelBuffer: CVPixelBuffer)
    func display(_ image: CIImage)
    func drawOverlay(_ overlay: OverlayLayer)
    func clearOverlays()
}

public struct OverlayLayer: Sendable {
    public let type: OverlayType
    public let data: Data  // JSON-encoded overlay data
    public let transform: CGAffineTransform
    public let alpha: Float

    public enum OverlayType: String, Sendable {
        case compositionGrid, subjectTracks, lightInfo, autoFrameSuggestions, custom
    }
}