# Framed AI Camera - iOS Integration Guide for OpenCode

> **Para OpenCode**: Este documento contiene toda la especificación técnica para integrar el sistema de IA tipo "Framed" en tu app iOS existente. Lee esto completo antes de escribir código.

---

## 🎯 Objetivo

Integrar estas 5 capacidades de IA en tu app de cámara iOS:

| Capacidad | Descripción | Prioridad |
|-----------|-------------|-----------|
| **1. Análisis de Composición** | Rule of thirds, leading lines, balance visual, posición sujeto | 🔴 Crítica |
| **2. Tracking de Sujetos** | Caras, poses, manos con IDs persistentes + smoothing Kalman | 🔴 Crítica |
| **3. Auto-Frame** | Sugerencias de crop óptimo para múltiples aspect ratios | 🟡 Alta |
| **4. Análisis de Luz/Escena** | Temperatura color, exposición, dirección luz, clasificación escena | 🟡 Alta |
| **5. Film Processing** | 9 presets (Portra 400, Cinestill 800T, etc.) con grain, halation, light leaks | 🟢 Media |

---

## 📱 Opciones de Integración

### Opción A: Swift Nativo (Recomendado para producción)
Portar toda la lógica a Swift usando:
- **Vision Framework** → Face/Body/Hand detection
- **Core Image + Metal** → Film processing, composition analysis
- **Core ML** → Modelos personalizados si necesitas

### Opción B: PythonKit (Prototipado rápido)
Mantener Python corriendo en el dispositivo:
```swift
// Requiere PythonKit + Python 3.11+ embebido
let python = PythonKit.Python.shared
let processor = python.import("framed_ai_camera.core.film_processor")
```

### Opción C: Backend Local (WebSocket)
Servidor Python local en el dispositivo (no recomendado para iOS por sandbox)

---

## 📦 Estructura de Datos para Swift

Copia estos `structs` exactos a tu proyecto Swift:

```swift
// MARK: - Core Types

/// Rectángulo normalizado 0-1 (resolution-independent)
struct NormalizedRect: Codable, Equatable {
    var x: Float      // 0-1
    var y: Float      // 0-1
    var width: Float  // 0-1
    var height: Float // 0-1
    
    var center: CGPoint { CGPoint(x: x + width/2, y: y + height/2) }
    var cgRect: CGRect { CGRect(x: CGFloat(x), y: CGFloat(y), width: CGFloat(width), height: CGFloat(height)) }
}

/// Punto clave con confianza
struct Keypoint: Codable, Equatable {
    var x: Float
    var y: Float
    var confidence: Float
    var name: String
}

/// Track de un sujeto
struct SubjectTrack: Codable, Identifiable {
    let id: Int
    var type: TrackType
    var bbox: NormalizedRect
    var keypoints: [Keypoint]
    var confidence: Float
    var state: TrackState
    var age: Int
    var label: String
    
    enum TrackType: String, Codable { case face, pose, hand, object }
    enum TrackState: String, Codable { case new, tracked, lost, removed }
}

/// Resultado de análisis de composición
struct CompositionAnalysis: Codable {
    var overallScore: Float                    // 0-1
    var ruleScores: [CompositionRule: Float]   // 0-1 cada uno
    var suggestedCrops: [CropSuggestion]
    var gridOverlay: GridOverlay?
    
    enum CompositionRule: String, Codable, CaseIterable {
        case ruleOfThirds = "rule_of_thirds"
        case leadingLines = "leading_lines"
        case visualBalance = "visual_balance"
        case subjectPosition = "subject_position"
    }
}

/// Sugerencia de crop
struct CropSuggestion: Codable {
    var rect: NormalizedRect
    var aspectRatio: AspectRatio
    var strategy: CropStrategy
    var confidence: Float
    var scoreBreakdown: [String: Float]
    
    enum AspectRatio: String, Codable, CaseIterable {
        case portrait3x4 = "3:4"
        case landscape4x3 = "4:3"
        case square = "1:1"
        case story9x16 = "9:16"
        case video16x9 = "16:9"
    }
    
    enum CropStrategy: String, Codable {
        case subjectCentered, ruleOfThirds, goldenRatio, balanced, cinematic, portrait, landscape, square, story
    }
}

/// Info de luz
struct LightInfo: Codable {
    var quality: LightQuality
    var qualityScore: Float
    var direction: LightDirection
    var directionConfidence: Float
    var colorTemperature: Float        // Kelvin
    var tempConfidence: Float
    var tint: Float                    // -1 a 1 (green-magenta)
    var meanBrightness: Float          // 0-1
    var exposureScore: Float           // 0-1
    var isOverexposed: Bool
    var isUnderexposed: Bool
    var contrast: Float                // RMS 0-1
    var dynamicRange: Float            // stops
    var sceneCategory: String
    var sceneConfidence: Float
    var subjectBrightness: Float?
    var backgroundBrightness: Float?
    var lightRatio: Float?             // subject/background
    
    enum LightQuality: String, Codable {
        case harsh, soft, mixed, lowKey, highKey, backlit, flat, unknown
    }
    
    enum LightDirection: String, Codable {
        case front, side, back, top, bottom, ambient, unknown
    }
}

/// Parámetros de film processing
struct FilmParams: Codable {
    var preset: FilmPreset
    var strength: Float                // 0-1
    var grainOverride: Float?
    var halationOverride: Float?
    var vignetteOverride: Float?
    var lightLeakOverride: Float?
    var customWhiteBalance: SIMD3<Float>?
    var exposureCompensation: Float    // EV
    var mode: ProcessingMode
    var seed: UInt32?
    
    enum FilmPreset: String, Codable, CaseIterable {
        case portra400, kodakGold200, cinestill800t, ilfordHP5
        case fujiPro400h, kodakTriX400, cinestill50d, ektar100, blackAndWhite, custom
    }
    
    enum ProcessingMode: String, Codable {
        case fast, balanced, high
    }
}

/// Preset de film personalizable
struct FilmPresetConfig: Codable {
    var name: String
    var colorMatrix: [[Float]]         // 3x3
    var colorOffset: [Float]           // 3
    var toneCurve: [(Float, Float)]    // puntos (in, out) 0-1
    var grainStrength: Float
    var grainSize: Float
    var grainISO: Int
    var halationStrength: Float
    var halationThreshold: Float
    var halationRadius: Int
    var lightLeakStrength: Float
    var lightLeakType: String          // "none", "subtle", "vintage", "dramatic"
    var vignetteStrength: Float
    var vignetteRadius: Float
    var saturation: Float
    var contrast: Float
    var temperatureShift: Float
    var tintShift: Float
    var addDateStamp: Bool
    var dateFormat: String
    var stampPosition: String
}
```

---

## 🔌 Protocolos Principales (para Dependency Injection)

```swift
// MARK: - Protocols

protocol CompositionAnalyzer {
    func analyze(frame: CVPixelBuffer, subjects: [NormalizedRect]?) async -> CompositionAnalysis
}

protocol SubjectTracker {
    func update(frame: CVPixelBuffer) async -> [SubjectTrack]
    func reset()
}

protocol LightAnalyzer {
    func analyze(frame: CVPixelBuffer, subjects: [NormalizedRect]?) async -> LightInfo
    func exposureRecommendations(for light: LightInfo) -> ExposureRecommendations
}

protocol AutoFramer {
    func suggestFrame(frame: CVPixelBuffer, 
                      tracks: [SubjectTrack],
                      composition: CompositionAnalysis?) async -> [CropSuggestion]
    func bestCrop(for aspectRatio: CropSuggestion.AspectRatio) -> CropSuggestion?
}

protocol FilmProcessor {
    func process(frame: CVPixelBuffer, params: FilmParams) async -> CVPixelBuffer
    func processBatch(frames: [CVPixelBuffer], params: FilmParams) async -> [CVPixelBuffer]
    func availablePresets() -> [FilmPresetConfig]
}
```

---

## 🧠 Implementación Swift Nativa - Guía para OpenCode

### 1. CompositionAnalyzer (Vision + Core Image)

```swift
// CompositionAnalyzerImpl.swift
import Vision
import CoreImage
import CoreImage.CIFilterBuiltins

final class CompositionAnalyzerImpl: CompositionAnalyzer {
    private let context = CIContext()
    private let config: CompositionConfig
    
    struct CompositionConfig {
        var ruleOfThirdsWeight: Float = 0.3
        var leadingLinesWeight: Float = 0.2
        var visualBalanceWeight: Float = 0.25
        var subjectPositionWeight: Float = 0.25
        var minLineLength: Float = 50
        var cannyLow: Float = 50
        var cannyHigh: Float = 150
    }
    
    func analyze(frame: CVPixelBuffer, subjects: [NormalizedRect]?) async -> CompositionAnalysis {
        let ciImage = CIImage(cvPixelBuffer: frame)
        let width = Float(ciImage.extent.width)
        let height = Float(ciImage.extent.height)
        
        // Paralelizar análisis
        async let rotScore = analyzeRuleOfThirds(ciImage, subjects, width, height)
        async let llScore = analyzeLeadingLines(ciImage, width, height)
        async let vbScore = analyzeVisualBalance(ciImage, subjects, width, height)
        async let spScore = analyzeSubjectPosition(subjects, width, height)
        
        let (rot, ll, vb, sp) = await (rotScore, llScore, vbScore, spScore)
        
        let overall = (rot.score * config.ruleOfThirdsWeight +
                      ll.score * config.leadingLinesWeight +
                      vb.score * config.visualBalanceWeight +
                      sp.score * config.subjectPositionWeight)
        
        return CompositionAnalysis(
            overallScore: overall,
            ruleScores: [
                .ruleOfThirds: rot.score,
                .leadingLines: ll.score,
                .visualBalance: vb.score,
                .subjectPosition: sp.score
            ],
            suggestedCrops: generateCrops(rot, ll, vb, sp, width, height),
            gridOverlay: createGridOverlay(width, height)
        )
    }
    
    private func analyzeRuleOfThirds(_ image: CIImage, _ subjects: [NormalizedRect]?, _ w: Float, _ h: Float) async -> RuleScore {
        let thirdsW = w / 3, thirdsH = h / 3
        let powerPoints = [
            CGPoint(x: CGFloat(thirdsW), y: CGFloat(thirdsH)),
            CGPoint(x: CGFloat(2*thirdsW), y: CGFloat(thirdsH)),
            CGPoint(x: CGFloat(thirdsW), y: CGFloat(2*thirdsH)),
            CGPoint(x: CGFloat(2*thirdsW), y: CGFloat(2*thirdsH))
        ]
        
        if let subjects = subjects, !subjects.isEmpty {
            var aligned = 0
            for subject in subjects {
                let center = subject.center
                let minDist = powerPoints.map { hypot(center.x - $0.x, center.y - $0.y) }.min()!
                let maxDist = hypot(w, h) / 6
                let score = 1.0 - min(minDist / maxDist, 1.0)
                if score > 0.5 { aligned += 1 }
            }
            return RuleScore(score: min(1.0, Float(aligned) / Float(subjects.count) * 1.2), details: [:])
        } else {
            // Saliency-based (usar VNGenerateAttentionBasedSaliencyImageRequest)
            return await analyzeSaliencyThirds(image, powerPoints, w, h)
        }
    }
    
    private func analyzeLeadingLines(_ image: CIImage, _ w: Float, _ h: Float) async -> RuleScore {
        // 1. Convert to grayscale CIImage
        // 2. Apply CIEdges (Canny) or custom Metal kernel
        // 3. Hough Lines via VNDetectHorizonRequest or custom implementation
        // 4. Score convergence + directional consistency
        // Ver: https://developer.apple.com/documentation/vision/vndetecthorizonrequest
        return RuleScore(score: 0.5, details: [:]) // Placeholder
    }
    
    private func analyzeVisualBalance(_ image: CIImage, _ subjects: [NormalizedRect]?, _ w: Float, _ h: Float) async -> RuleScore {
        // Dividir en grid 4x4, calcular peso por celda (saliency + subjects)
        // Comparar left/right, top/bottom, cuadrantes
        return RuleScore(score: 0.5, details: [:])
    }
    
    private func analyzeSubjectPosition(_ subjects: [NormalizedRect]?, _ w: Float, _ h: Float) -> RuleScore {
        guard let subjects = subjects, !subjects.isEmpty else { return RuleScore(score: 0.5, details: [:]) }
        let thirdsW = w / 3, thirdsH = h / 3
        let powerPoints = [CGPoint(x: CGFloat(thirdsW), y: CGFloat(thirdsH)), ...]
        let scores = subjects.map { subject in
            let minDist = powerPoints.map { hypot(subject.center.x - $0.x, subject.center.y - $0.y) }.min()!
            return 1.0 - min(minDist / (hypot(w, h) / 3), 1.0)
        }
        return RuleScore(score: scores.reduce(0, +) / Float(scores.count), details: [:])
    }
    
    // Helper types
    private struct RuleScore { var score: Float; var details: [String: Float] }
}
```

### 2. SubjectTracker (Vision Framework)

```swift
// SubjectTrackerImpl.swift
import Vision
import CoreImage

final class SubjectTrackerImpl: SubjectTracker {
    private var faceRequests: [VNDetectFaceRectanglesRequest] = []
    private var poseRequests: [VNDetectHumanBodyPoseRequest] = []
    private var handRequests: [VNDetectHumanHandPoseRequest] = []
    private var tracks: [Int: SubjectTrack] = [:]
    private var nextID = 1
    private let config: TrackingConfig
    
    struct TrackingConfig {
        var maxFaces: Int = 5
        var maxPoses: Int = 2
        var maxHands: Int = 2
        var minConfidence: Float = 0.5
        var maxLostFrames: Int = 30
        var iouThreshold: Float = 0.3
        var useKalmanSmoothing: Bool = true
    }
    
    init(config: TrackingConfig = TrackingConfig()) {
        self.config = config
        setupRequests()
    }
    
    private func setupRequests() {
        // Face detection
        let faceRequest = VNDetectFaceRectanglesRequest()
        faceRequest.maximumObservations = config.maxFaces
        faceRequests = [faceRequest]
        
        // Body pose
        let poseRequest = VNDetectHumanBodyPoseRequest()
        poseRequest.maximumObservations = config.maxPoses
        poseRequests = [poseRequest]
        
        // Hand pose
        let handRequest = VNDetectHumanHandPoseRequest()
        handRequest.maximumObservations = config.maxHands
        handRequests = [handRequest]
    }
    
    func update(frame: CVPixelBuffer) async -> [SubjectTrack] {
        let handler = VNImageRequestHandler(cvPixelBuffer: frame, options: [:])
        
        // Ejecutar requests en paralelo
        async let faceResults = performFaceDetection(handler)
        async let poseResults = performPoseDetection(handler)
        async let handResults = performHandDetection(handler)
        
        let (faces, poses, hands) = await (faceResults, poseResults, handResults)
        
        // Convertir a detections unificadas
        var detections: [Detection] = []
        detections.append(contentsOf: faces)
        detections.append(contentsOf: poses)
        detections.append(contentsOf: hands)
        
        // Asociar con tracks existentes (IoU matching)
        associateDetections(detections)
        
        // Actualizar estados y limpiar
        updateTrackStates()
        
        return Array(tracks.values).filter { $0.state == .tracked || $0.state == .new }
    }
    
    private func performFaceDetection(_ handler: VNImageRequestHandler) async -> [Detection] {
        try? handler.perform(faceRequests)
        return faceRequests.first?.results?.compactMap { obs in
            guard let face = obs as? VNFaceObservation, face.confidence >= config.minConfidence else { return nil }
            let rect = NormalizedRect(x: face.boundingBox.origin.x,
                                      y: 1 - face.boundingBox.origin.y - face.boundingBox.height,
                                      width: face.boundingBox.width,
                                      height: face.boundingBox.height)
            let keypoints = extractFaceKeypoints(face)
            return Detection(type: .face, rect: rect, confidence: face.confidence, keypoints: keypoints)
        } ?? []
    }
    
    // ... pose, hand detection similar
    
    private func associateDetections(_ detections: [Detection]) {
        // Hungarian algorithm o greedy IoU matching
        // Ver implementación completa en Python para referencia
    }
}
```

### 3. FilmProcessor (Core Image + Metal)

```swift
// FilmProcessorImpl.swift
import CoreImage
import CoreImage.CIFilterBuiltins
import Metal
import MetalPerformanceShaders

final class FilmProcessorImpl: FilmProcessor {
    private let context = CIContext(options: [.useSoftwareRenderer: false])
    private let metalDevice = MTLCreateSystemDefaultDevice()!
    private var presetCache: [FilmParams.FilmPreset: FilmPresetConfig] = [:]
    private var lutCache: [String: CIColorCube] = [:]
    
    func process(frame: CVPixelBuffer, params: FilmParams) async -> CVPixelBuffer {
        var ciImage = CIImage(cvPixelBuffer: frame)
        let preset = presetCache[params.preset] ?? defaultPreset(for: params.preset)
        
        // 1. Color Matrix + Offset
        ciImage = applyColorMatrix(ciImage, preset: preset, strength: params.strength)
        
        // 2. Tone Curve
        if params.mode != .fast {
            ciImage = applyToneCurve(ciImage, preset: preset, strength: params.strength)
        }
        
        // 3. Grain (Metal shader para performance)
        let grainStrength = params.grainOverride ?? preset.grainStrength * params.strength
        if grainStrength > 0 {
            ciImage = await applyFilmGrainMetal(ciImage, strength: grainStrength, size: preset.grainSize, iso: preset.grainISO, seed: params.seed)
        }
        
        // 4. Halation (Metal)
        let halationStrength = params.halationOverride ?? preset.halationStrength * params.strength
        if halationStrength > 0 && params.mode != .fast {
            ciImage = await applyHalationMetal(ciImage, strength: halationStrength, threshold: preset.halationThreshold, radius: preset.halationRadius)
        }
        
        // 5. Light Leaks
        if params.mode == .high {
            let leakStrength = params.lightLeakOverride ?? preset.lightLeakStrength * params.strength
            if leakStrength > 0 && preset.lightLeakType != "none" {
                ciImage = await applyLightLeaks(ciImage, type: preset.lightLeakType, strength: leakStrength, seed: params.seed)
            }
        }
        
        // 6. Vignette
        let vignetteStrength = params.vignetteOverride ?? preset.vignetteStrength * params.strength
        if vignetteStrength > 0 {
            ciImage = applyVignette(ciImage, strength: vignetteStrength, radius: preset.vignetteRadius)
        }
        
        // 7. Saturation/Contrast
        ciImage = applySaturationContrast(ciImage, preset: preset, strength: params.strength)
        
        // 8. Temp/Tint
        if preset.temperatureShift != 0 || preset.tintShift != 0 {
            ciImage = applyTempTint(ciImage, temp: preset.temperatureShift, tint: preset.tintShift, strength: params.strength)
        }
        
        // 9. Date Stamp
        if preset.addDateStamp {
            ciImage = addDateStamp(ciImage, preset: preset)
        }
        
        // Render to CVPixelBuffer
        return renderToPixelBuffer(ciImage, format: frame.formatDescription)
    }
    
    private func applyColorMatrix(_ image: CIImage, preset: FilmPresetConfig, strength: Float) -> CIImage {
        // Interpolar matriz identidad -> matriz preset
        let matrix = interpolateMatrix(identity: true, target: preset.colorMatrix, t: strength)
        let offset = preset.colorOffset.map { $0 * strength }
        
        let filter = CIFilter.colorMatrix()
        filter.inputImage = image
        filter.rVector = CIVector(x: CGFloat(matrix[0][0]), y: CGFloat(matrix[0][1]), z: CGFloat(matrix[0][2]), w: CGFloat(offset[0]))
        filter.gVector = CIVector(x: CGFloat(matrix[1][0]), y: CGFloat(matrix[1][1]), z: CGFloat(matrix[1][2]), w: CGFloat(offset[1]))
        filter.bVector = CIVector(x: CGFloat(matrix[2][0]), y: CGFloat(matrix[2][1]), z: CGFloat(matrix[2][2]), w: CGFloat(offset[2]))
        filter.aVector = CIVector(x: 0, y: 0, z: 0, w: 1)
        filter.biasVector = CIVector(x: 0, y: 0, z: 0, w: 0)
        
        return filter.outputImage ?? image
    }
    
    // Metal shaders para grain, halation, light leaks (ver archivos .metal)
}
```

---

## ⚡ Metal Shaders (para Film Processing performante)

### FilmGrain.metal
```metal
#include <metal_stdlib>
using namespace metal;

struct GrainParams {
    float strength;
    float size;
    int iso;
    uint seed;
};

fragment float4 filmGrainFragment(
    const GrainParams& params [[buffer(0)]],
    texture2d<float, access::sample> inputTexture [[texture(0)]],
    sampler inputSampler [[sampler(0)]],
    uint2 gid [[thread_position_in_grid]]
) {
    float2 uv = float2(gid) / float2(inputTexture.get_width(), inputTexture.get_height());
    float4 color = inputTexture.sample(inputSampler, uv);
    
    // Procedural grain con múltiples octavas
    float grain = 0.0;
    uint seed = params.seed + gid.x * 1000 + gid.y;
    
    for (int octave = 0; octave < 3; octave++) {
        float octaveSize = params.size * pow(2.0, octave);
        float2 uvScaled = uv * octaveSize * float(params.iso / 100.0);
        float noise = hash(uvScaled + float2(seed, seed * 7));
        grain += noise * params.strength * pow(0.5, octave);
    }
    
    // Grain en espacio lineal
    float3 linear = pow(color.rgb, float3(2.2));
    linear += grain;
    float3 srgb = pow(max(linear, 0.0), float3(1.0/2.2));
    
    return float4(srgb, color.a);
}

float hash(float2 p) {
    return fract(sin(dot(p, float2(127.1, 311.7))) * 43758.5453);
}
```

### Halation.metal
```metal
#include <metal_stdlib>
using namespace metal;

struct HalationParams {
    float strength;
    float threshold;
    int radius;
};

fragment float4 halationFragment(
    const HalationParams& params [[buffer(0)]],
    texture2d<float, access::sample> inputTexture [[texture(0)]],
    sampler inputSampler [[sampler(0)]],
    uint2 gid [[thread_position_in_grid]]
) {
    float2 uv = float2(gid) / float2(inputTexture.get_width(), inputTexture.get_height());
    float4 color = inputTexture.sample(inputSampler, uv);
    
    // Luminancia
    float lum = dot(color.rgb, float3(0.299, 0.587, 0.114));
    
    if (lum > params.threshold) {
        // Bloom gaussiano simplificado
        float bloom = (lum - params.threshold) / (1.0 - params.threshold);
        bloom = bloom * bloom * params.strength;
        
        // Color cálido para halation (Cinestill style)
        float3 halationColor = float3(1.0, 0.9, 0.7);
        color.rgb += halationColor * bloom;
    }
    
    return saturate(color);
}
```

---

## 📋 Checklist para OpenCode

Cuando pidas a OpenCode que implemente, dale este checklist:

- [ ] **Config.swift** - Structs de configuración (CompositionConfig, TrackingConfig, FilmConfig, etc.)
- [ ] **Types.swift** - NormalizedRect, Keypoint, SubjectTrack, CompositionAnalysis, LightInfo, CropSuggestion, FilmParams
- [ ] **Protocols.swift** - CompositionAnalyzer, SubjectTracker, LightAnalyzer, AutoFramer, FilmProcessor
- [ ] **CompositionAnalyzerImpl.swift** - Vision + Core Image (rule of thirds, leading lines via Hough, balance, subject position)
- [ ] **SubjectTrackerImpl.swift** - Vision VNDetectFaceRectanglesRequest, VNDetectHumanBodyPoseRequest, VNDetectHumanHandPoseRequest + IoU tracking + Kalman
- [ ] **LightAnalyzerImpl.swift** - Core Image para histogram, color temp (gray world), gradient direction, dynamic range
- [ ] **AutoFramerImpl.swift** - Genera crops candidatos, scorea por subject + composition + balance + strategy
- [ ] **FilmProcessorImpl.swift** - Core Image (color matrix, tone curve, vignette) + Metal (grain, halation, light leaks)
- [ ] **Metal Shaders** - FilmGrain.metal, Halation.metal, LightLeaks.metal
- [ ] **CameraManager.swift** - Wrapper AVCaptureSession que alimenta el pipeline
- [ ] **PreviewView.swift** - MTKView o GLKView para mostrar processed frames en tiempo real
- [ ] **Tests** - Unit tests para cada analyzer con imágenes de prueba

---

## 🎬 Presets de Film (Valores Exactos)

Dale a OpenCode estos valores exactos para `FilmPresetConfig`:

```swift
// En FilmProcessorImpl.swift - defaultPreset(for:)
static let presets: [FilmParams.FilmPreset: FilmPresetConfig] = [
    .portra400: FilmPresetConfig(
        name: "Portra 400",
        colorMatrix: [[1.02, -0.01, -0.01], [-0.01, 1.01, -0.01], [0.01, 0.01, 0.98]],
        colorOffset: [0.005, 0.002, -0.003],
        toneCurve: [(0, 0.02), (0.1, 0.12), (0.25, 0.28), (0.5, 0.52), (0.75, 0.78), (0.9, 0.92), (1, 0.98)],
        grainStrength: 0.12, grainSize: 1.2, grainISO: 400,
        halationStrength: 0.08, halationThreshold: 0.88, halationRadius: 12,
        lightLeakStrength: 0.03, lightLeakType: "subtle",
        vignetteStrength: 0.12, vignetteRadius: 0.8,
        saturation: 1.05, contrast: 0.98,
        temperatureShift: 150, tintShift: -5,
        addDateStamp: false, dateFormat: "%Y-%m-%d", stampPosition: "bottom_right"
    ),
    .cinestill800t: FilmPresetConfig(
        name: "Cinestill 800T",
        colorMatrix: [[0.98, 0.01, 0.02], [-0.01, 1.0, 0.01], [0.03, -0.01, 1.05]],
        colorOffset: [-0.005, 0.0, 0.01],
        toneCurve: [(0, 0.03), (0.1, 0.13), (0.25, 0.3), (0.5, 0.55), (0.75, 0.8), (0.9, 0.93), (1, 0.98)],
        grainStrength: 0.18, grainSize: 1.5, grainISO: 800,
        halationStrength: 0.25, halationThreshold: 0.8, halationRadius: 20,  // STRONG HALATION
        lightLeakStrength: 0.08, lightLeakType: "vintage",
        vignetteStrength: 0.15, vignetteRadius: 0.8,
        saturation: 0.95, contrast: 1.05,
        temperatureShift: -100, tintShift: 10,  // TUNGSTEN = COOLER
        addDateStamp: false, dateFormat: "%Y-%m-%d", stampPosition: "bottom_right"
    ),
    // ... resto de presets (kodakGold200, ilfordHP5, fujiPro400h, kodakTriX400, cinestill50d, ektar100, blackAndWhite)
]
```

---

## 📁 Estructura de Archivos Final para tu Xcode Project

```
TuApp/
├── FramedAI/
│   ├── Config.swift
│   ├── Types.swift
│   ├── Protocols.swift
│   ├── Analyzers/
│   │   ├── CompositionAnalyzerImpl.swift
│   │   ├── SubjectTrackerImpl.swift
│   │   ├── LightAnalyzerImpl.swift
│   │   └── AutoFramerImpl.swift
│   ├── Processing/
│   │   ├── FilmProcessorImpl.swift
│   │   ├── Presets.swift
│   │   └── Metal/
│   │       ├── FilmGrain.metal
│   │       ├── Halation.metal
│   │       └── LightLeaks.metal
│   ├── Camera/
│   │   ├── CameraManager.swift
│   │   └── PreviewView.swift
│   └── Pipeline/
│       └── FramePipeline.swift  // Orquesta todo
├── Resources/
│   └── Shaders.metallib
└── Tests/
    └── FramedAITests.swift
```

---

## 💡 Tips para OpenCode

1. **Dale este archivo completo** como contexto
2. **Pide que empiece por `Types.swift` y `Protocols.swift`** - define la interfaz primero
3. **Un analyzer a la vez** - CompositionAnalyzer → SubjectTracker → LightAnalyzer → AutoFramer → FilmProcessor
4. **Metal shaders al final** - Core Image fallback primero, luego optimiza con Metal
5. **Test con imágenes estáticas** antes de integrar cámara en vivo
6. **Performance target**: 30fps en iPhone 13+, 60fps en 15+ (film processing en .fast mode)

---

## 🔗 Referencias Apple Developer

- [Vision Framework](https://developer.apple.com/documentation/vision)
- [Core Image Filters](https://developer.apple.com/documentation/coreimage)
- [Metal Performance Shaders](https://developer.apple.com/metal/metal-performance-shaders/)
- [AVCaptureSession](https://developer.apple.com/documentation/avfoundation/avcapturesession)
- [VNRecognizeTextRequest](https://developer.apple.com/documentation/vision/vnrecognizetextrequest) - para saliency
- [VNDetectHorizonRequest](https://developer.apple.com/documentation/vision/vndetecthorizonrequest) - leading lines