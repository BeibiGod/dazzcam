// Types.swift
// Framed AI Camera - Core Data Types for iOS
// Copy this to your Xcode project

import Foundation
import CoreGraphics
import simd

// MARK: - Geometry

/// Rectángulo normalizado 0-1 (independiente de resolución)
public struct NormalizedRect: Codable, Equatable, Sendable {
    public var x: Float       // 0-1
    public var y: Float       // 0-1
    public var width: Float   // 0-1
    public var height: Float  // 0-1

    public init(x: Float = 0, y: Float = 0, width: Float = 0, height: Float = 0) {
        self.x = x; self.y = y; self.width = width; self.height = height
    }

    public var center: CGPoint {
        CGPoint(x: CGFloat(x + width/2), y: CGFloat(y + height/2))
    }

    public var cgRect: CGRect {
        CGRect(x: CGFloat(x), y: CGFloat(y), width: CGFloat(width), height: CGFloat(height))
    }

    public func intersection(with other: NormalizedRect) -> NormalizedRect? {
        let left = max(x, other.x)
        let top = max(y, other.y)
        let right = min(x + width, other.x + other.width)
        let bottom = min(y + height, other.y + other.height)

        guard left < right && top < bottom else { return nil }
        return NormalizedRect(x: left, y: top, width: right - left, height: bottom - top)
    }

    public func iou(with other: NormalizedRect) -> Float {
        guard let inter = intersection(with: other) else { return 0 }
        let interArea = inter.width * inter.height
        let unionArea = width * height + other.width * other.height - interArea
        return unionArea > 0 ? interArea / unionArea : 0
    }
}

/// Punto clave con confianza
public struct Keypoint: Codable, Equatable, Sendable {
    public var x: Float
    public var y: Float
    public var confidence: Float
    public var name: String

    public init(x: Float, y: Float, confidence: Float, name: String = "") {
        self.x = x; self.y = y; self.confidence = confidence; self.name = name
    }

    public var point: CGPoint { CGPoint(x: CGFloat(x), y: CGFloat(y)) }
}

// MARK: - Tracking

public enum TrackType: String, Codable, CaseIterable, Sendable {
    case face, pose, hand, object
}

public enum TrackState: String, Codable, CaseIterable, Sendable {
    case new, tracked, lost, removed
}

/// Track de un sujeto con ID persistente
public struct SubjectTrack: Codable, Identifiable, Sendable {
    public let id: Int
    public var type: TrackType
    public var bbox: NormalizedRect
    public var keypoints: [Keypoint]
    public var confidence: Float
    public var state: TrackState
    public var age: Int
    public var lostFrames: Int
    public var label: String
    public var metadata: [String: String]

    public init(id: Int, type: TrackType, bbox: NormalizedRect, keypoints: [Keypoint] = [],
                confidence: Float, state: TrackState = .new, age: Int = 0,
                lostFrames: Int = 0, label: String = "", metadata: [String: String] = [:]) {
        self.id = id; self.type = type; self.bbox = bbox; self.keypoints = keypoints
        self.confidence = confidence; self.state = state; self.age = age
        self.lostFrames = lostFrames; self.label = label; self.metadata = metadata
    }
}

// MARK: - Composition

public enum CompositionRule: String, Codable, CaseIterable, Sendable {
    case ruleOfThirds = "rule_of_thirds"
    case leadingLines = "leading_lines"
    case visualBalance = "visual_balance"
    case subjectPosition = "subject_position"
}

public enum CropStrategy: String, Codable, CaseIterable, Sendable {
    case subjectCentered, ruleOfThirds, goldenRatio, balanced, cinematic, portrait, landscape, square, story
}

public enum AspectRatio: String, Codable, CaseIterable, Sendable {
    case portrait3x4 = "3:4"
    case landscape4x3 = "4:3"
    case square = "1:1"
    case story9x16 = "9:16"
    case video16x9 = "16:9"

    public var size: CGSize {
        switch self {
        case .portrait3x4: return CGSize(width: 3, height: 4)
        case .landscape4x3: return CGSize(width: 4, height: 3)
        case .square: return CGSize(width: 1, height: 1)
        case .story9x16: return CGSize(width: 9, height: 16)
        case .video16x9: return CGSize(width: 16, height: 9)
        }
    }
}

/// Sugerencia de crop automático
public struct CropSuggestion: Codable, Sendable {
    public var rect: NormalizedRect
    public var aspectRatio: AspectRatio
    public var strategy: CropStrategy
    public var confidence: Float
    public var scoreBreakdown: [String: Float]
    public var metadata: [String: String]

    public init(rect: NormalizedRect, aspectRatio: AspectRatio, strategy: CropStrategy,
                confidence: Float, scoreBreakdown: [String: Float] = [:], metadata: [String: String] = [:]) {
        self.rect = rect; self.aspectRatio = aspectRatio; self.strategy = strategy
        self.confidence = confidence; self.scoreBreakdown = scoreBreakdown; self.metadata = metadata
    }
}

/// Grid overlay para visualización
public struct GridOverlay: Codable, Sendable {
    public var verticalLines: [Float]   // x positions 0-1
    public var horizontalLines: [Float] // y positions 0-1
    public var powerPoints: [CGPoint]   // intersections
    public var color: GridColor
    public var alpha: Float
    public var lineWidth: Float

    public enum GridColor: String, Codable, Sendable {
        case white, yellow, green, custom
    }
}

/// Resultado completo de análisis de composición
public struct CompositionAnalysis: Codable, Sendable {
    public var overallScore: Float                    // 0-1
    public var ruleScores: [CompositionRule: Float]   // 0-1 cada uno
    public var suggestedCrops: [CropSuggestion]
    public var gridOverlay: GridOverlay?
    public var metadata: [String: String]

    public init(overallScore: Float = 0, ruleScores: [CompositionRule: Float] = [:],
                suggestedCrops: [CropSuggestion] = [], gridOverlay: GridOverlay? = nil,
                metadata: [String: String] = [:]) {
        self.overallScore = overallScore; self.ruleScores = ruleScores
        self.suggestedCrops = suggestedCrops; self.gridOverlay = gridOverlay; self.metadata = metadata
    }
}

// MARK: - Light Analysis

public enum LightQuality: String, Codable, CaseIterable, Sendable {
    case harsh, soft, mixed, lowKey, highKey, backlit, flat, unknown
}

public enum LightDirection: String, Codable, CaseIterable, Sendable {
    case front, side, back, top, bottom, ambient, unknown
}

/// Info completa de iluminación
public struct LightInfo: Codable, Sendable {
    public var quality: LightQuality
    public var qualityScore: Float
    public var direction: LightDirection
    public var directionConfidence: Float
    public var colorTemperature: Float        // Kelvin
    public var tempConfidence: Float
    public var tint: Float                    // -1 a 1 (green-magenta)
    public var meanBrightness: Float          // 0-1
    public var exposureScore: Float           // 0-1
    public var isOverexposed: Bool
    public var isUnderexposed: Bool
    public var highlightClipping: Float
    public var shadowClipping: Float
    public var contrast: Float                // RMS 0-1
    public var dynamicRange: Float            // stops
    public var sceneCategory: String
    public var sceneConfidence: Float
    public var subjectBrightness: Float?
    public var backgroundBrightness: Float?
    public var lightRatio: Float?             // subject/background
    public var dominantColors: [DominantColor]
    public var colorCast: String?
    public var metadata: [String: String]

    public init(quality: LightQuality = .unknown, qualityScore: Float = 0.5,
                direction: LightDirection = .unknown, directionConfidence: Float = 0,
                colorTemperature: Float = 5500, tempConfidence: Float = 0, tint: Float = 0,
                meanBrightness: Float = 0.5, exposureScore: Float = 0.5,
                isOverexposed: Bool = false, isUnderexposed: Bool = false,
                highlightClipping: Float = 0, shadowClipping: Float = 0,
                contrast: Float = 0.5, dynamicRange: Float = 0,
                sceneCategory: String = "unknown", sceneConfidence: Float = 0,
                subjectBrightness: Float? = nil, backgroundBrightness: Float? = nil,
                lightRatio: Float? = nil, dominantColors: [DominantColor] = [],
                colorCast: String? = nil, metadata: [String: String] = [:]) {
        self.quality = quality; self.qualityScore = qualityScore
        self.direction = direction; self.directionConfidence = directionConfidence
        self.colorTemperature = colorTemperature; self.tempConfidence = tempConfidence; self.tint = tint
        self.meanBrightness = meanBrightness; self.exposureScore = exposureScore
        self.isOverexposed = isOverexposed; self.isUnderexposed = isUnderexposed
        self.highlightClipping = highlightClipping; self.shadowClipping = shadowClipping
        self.contrast = contrast; self.dynamicRange = dynamicRange
        self.sceneCategory = sceneCategory; self.sceneConfidence = sceneConfidence
        self.subjectBrightness = subjectBrightness; self.backgroundBrightness = backgroundBrightness
        self.lightRatio = lightRatio; self.dominantColors = dominantColors
        self.colorCast = colorCast; self.metadata = metadata
    }
}

public struct DominantColor: Codable, Sendable {
    public var color: SIMD3<Float>  // RGB 0-1
    public var weight: Float
    public var name: String?
}

// MARK: - Film Processing

public enum FilmPreset: String, Codable, CaseIterable, Sendable {
    case portra400, kodakGold200, cinestill800t, ilfordHP5
    case fujiPro400h, kodakTriX400, cinestill50d, ektar100
    case blackAndWhite, custom

    public var displayName: String {
        switch self {
        case .portra400: return "Portra 400"
        case .kodakGold200: return "Kodak Gold 200"
        case .cinestill800t: return "Cinestill 800T"
        case .ilfordHP5: return "Ilford HP5"
        case .fujiPro400h: return "Fujifilm Pro 400H"
        case .kodakTriX400: return "Kodak Tri-X 400"
        case .cinestill50d: return "Cinestill 50D"
        case .ektar100: return "Ektar 100"
        case .blackAndWhite: return "Black & White"
        case .custom: return "Custom"
        }
    }
}

public enum ProcessingMode: String, Codable, CaseIterable, Sendable {
    case fast, balanced, high
}

public enum LightLeakType: String, Codable, CaseIterable, Sendable {
    case none, subtle, vintage, dramatic
}

public struct FilmParams: Codable, Sendable {
    public var preset: FilmPreset
    public var strength: Float                // 0-1
    public var grainOverride: Float?
    public var halationOverride: Float?
    public var vignetteOverride: Float?
    public var lightLeakOverride: Float?
    public var customWhiteBalance: SIMD3<Float>?
    public var exposureCompensation: Float    // EV
    public var mode: ProcessingMode
    public var seed: UInt32?

    public init(preset: FilmPreset = .portra400, strength: Float = 1.0,
                grainOverride: Float? = nil, halationOverride: Float? = nil,
                vignetteOverride: Float? = nil, lightLeakOverride: Float? = nil,
                customWhiteBalance: SIMD3<Float>? = nil, exposureCompensation: Float = 0,
                mode: ProcessingMode = .balanced, seed: UInt32? = nil) {
        self.preset = preset; self.strength = strength
        self.grainOverride = grainOverride; self.halationOverride = halationOverride
        self.vignetteOverride = vignetteOverride; self.lightLeakOverride = lightLeakOverride
        self.customWhiteBalance = customWhiteBalance; self.exposureCompensation = exposureCompensation
        self.mode = mode; self.seed = seed
    }
}

/// Configuración completa de un preset de film
public struct FilmPresetConfig: Codable, Sendable {
    public var name: String
    public var colorMatrix: [[Float]]         // 3x3
    public var colorOffset: [Float]           // 3
    public var toneCurve: [(Float, Float)]    // puntos (in, out) 0-1
    public var grainStrength: Float
    public var grainSize: Float
    public var grainISO: Int
    public var halationStrength: Float
    public var halationThreshold: Float
    public var halationRadius: Int
    public var lightLeakStrength: Float
    public var lightLeakType: LightLeakType
    public var vignetteStrength: Float
    public var vignetteRadius: Float
    public var saturation: Float
    public var contrast: Float
    public var temperatureShift: Float
    public var tintShift: Float
    public var addDateStamp: Bool
    public var dateFormat: String
    public var stampPosition: String
    public var stampFontScale: Float
    public var stampColor: SIMD3<Float>
    public var stampBGColor: SIMD3<Float>
    public var stampBGAlpha: Float

    public init(name: String = "Custom", colorMatrix: [[Float]] = [[1,0,0],[0,1,0],[0,0,1]],
                colorOffset: [Float] = [0,0,0], toneCurve: [(Float, Float)] = [(0,0),(1,1)],
                grainStrength: Float = 0.1, grainSize: Float = 1.0, grainISO: Int = 400,
                halationStrength: Float = 0.1, halationThreshold: Float = 0.85, halationRadius: Int = 15,
                lightLeakStrength: Float = 0.05, lightLeakType: LightLeakType = .subtle,
                vignetteStrength: Float = 0.15, vignetteRadius: Float = 0.8,
                saturation: Float = 1.0, contrast: Float = 1.0,
                temperatureShift: Float = 0, tintShift: Float = 0,
                addDateStamp: Bool = false, dateFormat: String = "%Y-%m-%d",
                stampPosition: String = "bottom_right", stampFontScale: Float = 0.5,
                stampColor: SIMD3<Float> = [0.8, 0.8, 0.8], stampBGColor: SIMD3<Float> = [0,0,0],
                stampBGAlpha: Float = 0.5) {
        self.name = name; self.colorMatrix = colorMatrix; self.colorOffset = colorOffset
        self.toneCurve = toneCurve; self.grainStrength = grainStrength; self.grainSize = grainSize
        self.grainISO = grainISO; self.halationStrength = halationStrength
        self.halationThreshold = halationThreshold; self.halationRadius = halationRadius
        self.lightLeakStrength = lightLeakStrength; self.lightLeakType = lightLeakType
        self.vignetteStrength = vignetteStrength; self.vignetteRadius = vignetteRadius
        self.saturation = saturation; self.contrast = contrast
        self.temperatureShift = temperatureShift; self.tintShift = tintShift
        self.addDateStamp = addDateStamp; self.dateFormat = dateFormat
        self.stampPosition = stampPosition; self.stampFontScale = stampFontScale
        self.stampColor = stampColor; self.stampBGColor = stampBGColor; self.stampBGAlpha = stampBGAlpha
    }
}

// MARK: - Exposure Recommendations

public struct ExposureRecommendations: Codable, Sendable {
    public var evCompensation: Float
    public var suggestedISO: Int
    public var suggestedShutter: Float
    public var suggestedAperture: Float
    public var whiteBalance: String
    public var notes: [String]

    public init(evCompensation: Float = 0, suggestedISO: Int = 100, suggestedShutter: Float = 1/125,
                suggestedAperture: Float = 2.8, whiteBalance: String = "auto", notes: [String] = []) {
        self.evCompensation = evCompensation; self.suggestedISO = suggestedISO
        self.suggestedShutter = suggestedShutter; self.suggestedAperture = suggestedAperture
        self.whiteBalance = whiteBalance; self.notes = notes
    }
}