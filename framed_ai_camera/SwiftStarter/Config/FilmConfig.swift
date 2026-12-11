// FilmConfig.swift
// Framed AI Camera - Film Processor Configuration & Presets
// Copy to your Xcode project: Config/FilmConfig.swift

import Foundation
import simd

// MARK: - Film Configuration Protocol

public protocol FilmProcessorConfigurable {
    var defaultPreset: FilmPreset { get set }
    var processInLinearSpace: Bool { get set }
    var preserveHighlights: Bool { get set }
    var preserveShadows: Bool { get set }
    var useMetalShaders: Bool { get set }
    func presetConfig(for preset: FilmPreset) -> FilmPresetConfig?
    var customPresets: [FilmPreset: FilmPresetConfig] { get set }
}

// MARK: - Default Film Configuration

public final class FilmConfig: FilmProcessorConfigurable, @unchecked Sendable {
    public var defaultPreset: FilmPreset = .portra400
    public var processInLinearSpace: Bool = true
    public var preserveHighlights: Bool = true
    public var preserveShadows: Bool = true
    public var useMetalShaders: Bool = true
    public var customPresets: [FilmPreset: FilmPresetConfig] = [:]

    public init() {}

    public func presetConfig(for preset: FilmPreset) -> FilmPresetConfig? {
        if let custom = customPresets[preset] {
            return custom
        }
        return FilmPresetConfig.builtInPresets[preset]
    }

    public func registerCustomPreset(_ preset: FilmPresetConfig, for key: FilmPreset) {
        customPresets[key] = preset
    }
}

// MARK: - Built-in Presets (Exact Values from Framed App)

extension FilmPresetConfig {
    /// All 9 built-in film presets with exact color science values
    public static let builtInPresets: [FilmPreset: FilmPresetConfig] = [
        // MARK: - Portra 400 (Natural skin tones, subtle warmth)
        .portra400: FilmPresetConfig(
            name: "Portra 400",
            colorMatrix: [
                [1.02, -0.01, -0.01],
                [-0.01, 1.01, -0.01],
                [0.01, 0.01, 0.98]
            ],
            colorOffset: [0.005, 0.002, -0.003],
            toneCurve: [
                (0.00, 0.02), (0.10, 0.12), (0.25, 0.28),
                (0.50, 0.52), (0.75, 0.78), (0.90, 0.92), (1.00, 0.98)
            ],
            grainStrength: 0.12, grainSize: 1.2, grainISO: 400,
            halationStrength: 0.08, halationThreshold: 0.88, halationRadius: 12,
            lightLeakStrength: 0.03, lightLeakType: .subtle,
            vignetteStrength: 0.12, vignetteRadius: 0.8,
            saturation: 1.05, contrast: 0.98,
            temperatureShift: 150, tintShift: -5,
            addDateStamp: false, dateFormat: "%Y-%m-%d",
            stampPosition: "bottom_right", stampFontScale: 0.5,
            stampColor: SIMD3<Float>(0.8, 0.8, 0.8),
            stampBGColor: SIMD3<Float>(0, 0, 0), stampBGAlpha: 0.5
        ),

        // MARK: - Kodak Gold 200 (Warm, vibrant, fine grain)
        .kodakGold200: FilmPresetConfig(
            name: "Kodak Gold 200",
            colorMatrix: [
                [1.05, -0.02, -0.01],
                [-0.01, 1.02, -0.01],
                [0.02, 0.01, 0.95]
            ],
            colorOffset: [0.01, 0.005, -0.005],
            toneCurve: [
                (0.00, 0.01), (0.10, 0.11), (0.25, 0.27),
                (0.50, 0.51), (0.75, 0.77), (0.90, 0.91), (1.00, 0.97)
            ],
            grainStrength: 0.10, grainSize: 1.0, grainISO: 200,
            halationStrength: 0.06, halationThreshold: 0.90, halationRadius: 10,
            lightLeakStrength: 0.02, lightLeakType: .subtle,
            vignetteStrength: 0.10, vignetteRadius: 0.8,
            saturation: 1.10, contrast: 1.02,
            temperatureShift: 200, tintShift: -10,
            addDateStamp: false, dateFormat: "%Y-%m-%d",
            stampPosition: "bottom_right", stampFontScale: 0.5,
            stampColor: SIMD3<Float>(0.8, 0.8, 0.8),
            stampBGColor: SIMD3<Float>(0, 0, 0), stampBGAlpha: 0.5
        ),

        // MARK: - Cinestill 800T (Tungsten, STRONG HALATION - signature look)
        .cinestill800t: FilmPresetConfig(
            name: "Cinestill 800T",
            colorMatrix: [
                [0.98, 0.01, 0.02],
                [-0.01, 1.00, 0.01],
                [0.03, -0.01, 1.05]
            ],
            colorOffset: [-0.005, 0.000, 0.010],
            toneCurve: [
                (0.00, 0.03), (0.10, 0.13), (0.25, 0.30),
                (0.50, 0.55), (0.75, 0.80), (0.90, 0.93), (1.00, 0.98)
            ],
            grainStrength: 0.18, grainSize: 1.5, grainISO: 800,
            halationStrength: 0.25, halationThreshold: 0.80, halationRadius: 20,  // ★ KEY: STRONG HALATION
            lightLeakStrength: 0.08, lightLeakType: .vintage,
            vignetteStrength: 0.15, vignetteRadius: 0.8,
            saturation: 0.95, contrast: 1.05,
            temperatureShift: -100, tintShift: 10,  // ★ TUNGSTEN BALANCED = COOLER
            addDateStamp: false, dateFormat: "%Y-%m-%d",
            stampPosition: "bottom_right", stampFontScale: 0.5,
            stampColor: SIMD3<Float>(0.8, 0.8, 0.8),
            stampBGColor: SIMD3<Float>(0, 0, 0), stampBGAlpha: 0.5
        ),

        // MARK: - Ilford HP5 Plus 400 (Classic B&W, high contrast)
        .ilfordHP5: FilmPresetConfig(
            name: "Ilford HP5 Plus 400",
            colorMatrix: [
                [0.33, 0.33, 0.33],
                [0.33, 0.33, 0.33],
                [0.33, 0.33, 0.33]
            ],
            colorOffset: [0.0, 0.0, 0.0],
            toneCurve: [
                (0.00, 0.02), (0.10, 0.10), (0.25, 0.25),
                (0.50, 0.50), (0.75, 0.75), (0.90, 0.90), (1.00, 0.98)
            ],
            grainStrength: 0.22, grainSize: 1.3, grainISO: 400,
            halationStrength: 0.15, halationThreshold: 0.85, halationRadius: 15,
            lightLeakStrength: 0.04, lightLeakType: .subtle,
            vignetteStrength: 0.18, vignetteRadius: 0.8,
            saturation: 0.0, contrast: 1.15,  // ★ B&W
            temperatureShift: 0, tintShift: 0,
            addDateStamp: false, dateFormat: "%Y-%m-%d",
            stampPosition: "bottom_right", stampFontScale: 0.5,
            stampColor: SIMD3<Float>(0.8, 0.8, 0.8),
            stampBGColor: SIMD3<Float>(0, 0, 0), stampBGAlpha: 0.5
        ),

        // MARK: - Fujifilm Pro 400H (Pastel, cool, magenta tint - signature Fuji)
        .fujiPro400h: FilmPresetConfig(
            name: "Fujifilm Pro 400H",
            colorMatrix: [
                [1.00, -0.01, 0.00],
                [-0.01, 1.02, -0.01],
                [0.01, -0.02, 1.05]
            ],
            colorOffset: [0.000, 0.005, 0.010],
            toneCurve: [
                (0.00, 0.01), (0.10, 0.10), (0.25, 0.26),
                (0.50, 0.50), (0.75, 0.76), (0.90, 0.90), (1.00, 0.97)
            ],
            grainStrength: 0.08, grainSize: 0.9, grainISO: 400,
            halationStrength: 0.05, halationThreshold: 0.92, halationRadius: 8,
            lightLeakStrength: 0.01, lightLeakType: .none,
            vignetteStrength: 0.08, vignetteRadius: 0.8,
            saturation: 0.95, contrast: 0.95,
            temperatureShift: -50, tintShift: 15,  // ★ MAGENTA SHIFT (Fuji signature)
            addDateStamp: false, dateFormat: "%Y-%m-%d",
            stampPosition: "bottom_right", stampFontScale: 0.5,
            stampColor: SIMD3<Float>(0.8, 0.8, 0.8),
            stampBGColor: SIMD3<Float>(0, 0, 0), stampBGAlpha: 0.5
        ),

        // MARK: - Kodak Tri-X 400 (Classic B&W, high contrast, pronounced grain)
        .kodakTriX400: FilmPresetConfig(
            name: "Kodak Tri-X 400",
            colorMatrix: [
                [0.33, 0.33, 0.33],
                [0.33, 0.33, 0.33],
                [0.33, 0.33, 0.33]
            ],
            colorOffset: [0.0, 0.0, 0.0],
            toneCurve: [
                (0.00, 0.03), (0.10, 0.12), (0.25, 0.28),
                (0.50, 0.52), (0.75, 0.78), (0.90, 0.92), (1.00, 0.97)
            ],
            grainStrength: 0.25, grainSize: 1.4, grainISO: 400,
            halationStrength: 0.20, halationThreshold: 0.80, halationRadius: 18,
            lightLeakStrength: 0.05, lightLeakType: .vintage,
            vignetteStrength: 0.20, vignetteRadius: 0.8,
            saturation: 0.0, contrast: 1.20,  // ★ B&W HIGH CONTRAST
            temperatureShift: 0, tintShift: 0,
            addDateStamp: false, dateFormat: "%Y-%m-%d",
            stampPosition: "bottom_right", stampFontScale: 0.5,
            stampColor: SIMD3<Float>(0.8, 0.8, 0.8),
            stampBGColor: SIMD3<Float>(0, 0, 0), stampBGAlpha: 0.5
        ),

        // MARK: - Cinestill 50D (Daylight, fine grain, still has halation)
        .cinestill50d: FilmPresetConfig(
            name: "Cinestill 50D",
            colorMatrix: [
                [1.03, -0.01, -0.01],
                [-0.01, 1.01, -0.01],
                [-0.01, 0.00, 1.02]
            ],
            colorOffset: [0.005, 0.002, 0.003],
            toneCurve: [
                (0.00, 0.00), (0.10, 0.09), (0.25, 0.24),
                (0.50, 0.49), (0.75, 0.74), (0.90, 0.89), (1.00, 0.96)
            ],
            grainStrength: 0.04, grainSize: 0.7, grainISO: 50,
            halationStrength: 0.15, halationThreshold: 0.88, halationRadius: 12,
            lightLeakStrength: 0.02, lightLeakType: .subtle,
            vignetteStrength: 0.10, vignetteRadius: 0.8,
            saturation: 1.15, contrast: 1.00,
            temperatureShift: 100, tintShift: -5,
            addDateStamp: false, dateFormat: "%Y-%m-%d",
            stampPosition: "bottom_right", stampFontScale: 0.5,
            stampColor: SIMD3<Float>(0.8, 0.8, 0.8),
            stampBGColor: SIMD3<Float>(0, 0, 0), stampBGAlpha: 0.5
        ),

        // MARK: - Ektar 100 (Ultra-saturated, vivid, finest grain)
        .ektar100: FilmPresetConfig(
            name: "Ektar 100",
            colorMatrix: [
                [1.05, -0.02, -0.01],
                [-0.01, 1.03, -0.01],
                [0.01, 0.00, 0.98]
            ],
            colorOffset: [0.010, 0.005, -0.002],
            toneCurve: [
                (0.00, 0.00), (0.10, 0.09), (0.25, 0.24),
                (0.50, 0.49), (0.75, 0.74), (0.90, 0.89), (1.00, 0.96)
            ],
            grainStrength: 0.03, grainSize: 0.6, grainISO: 100,
            halationStrength: 0.03, halationThreshold: 0.93, halationRadius: 6,
            lightLeakStrength: 0.01, lightLeakType: .none,
            vignetteStrength: 0.05, vignetteRadius: 0.8,
            saturation: 1.25, contrast: 1.05,  // ★ ULTRA SATURATED
            temperatureShift: 150, tintShift: -10,
            addDateStamp: false, dateFormat: "%Y-%m-%d",
            stampPosition: "bottom_right", stampFontScale: 0.5,
            stampColor: SIMD3<Float>(0.8, 0.8, 0.8),
            stampBGColor: SIMD3<Float>(0, 0, 0), stampBGAlpha: 0.5
        ),

        // MARK: - Black & White (Custom B&W)
        .blackAndWhite: FilmPresetConfig(
            name: "Black & White",
            colorMatrix: [
                [0.299, 0.587, 0.114],
                [0.299, 0.587, 0.114],
                [0.299, 0.587, 0.114]
            ],
            colorOffset: [0.0, 0.0, 0.0],
            toneCurve: [
                (0.00, 0.02), (0.10, 0.10), (0.25, 0.25),
                (0.50, 0.50), (0.75, 0.75), (0.90, 0.90), (1.00, 0.98)
            ],
            grainStrength: 0.15, grainSize: 1.1, grainISO: 400,
            halationStrength: 0.10, halationThreshold: 0.88, halationRadius: 12,
            lightLeakStrength: 0.03, lightLeakType: .subtle,
            vignetteStrength: 0.15, vignetteRadius: 0.8,
            saturation: 0.0, contrast: 1.10,
            temperatureShift: 0, tintShift: 0,
            addDateStamp: false, dateFormat: "%Y-%m-%d",
            stampPosition: "bottom_right", stampFontScale: 0.5,
            stampColor: SIMD3<Float>(0.8, 0.8, 0.8),
            stampBGColor: SIMD3<Float>(0, 0, 0), stampBGAlpha: 0.5
        ),
    ]

    /// Quick access to all preset keys
    public static var allPresetKeys: [FilmPreset] {
        [.portra400, .kodakGold200, .cinestill800t, .ilfordHP5,
         .fujiPro400h, .kodakTriX400, .cinestill50d, .ektar100, .blackAndWhite]
    }
}

// MARK: - Helper Extensions

extension FilmPreset {
    /// Display name for UI
    public var displayName: String {
        FilmPresetConfig.builtInPresets[self]?.name ?? rawValue.capitalized
    }

    /// Short description for UI
    public var shortDescription: String {
        switch self {
        case .portra400: return "Natural skin tones, subtle warmth"
        case .kodakGold200: return "Warm, vibrant, fine grain"
        case .cinestill800t: return "Tungsten, strong halation (Cinestill signature)"
        case .ilfordHP5: return "Classic B&W, high contrast"
        case .fujiPro400h: return "Pastel, cool, magenta tint"
        case .kodakTriX400: return "Classic B&W, high contrast, grain"
        case .cinestill50d: return "Daylight, fine grain, halation"
        case .ektar100: return "Ultra-saturated, vivid"
        case .blackAndWhite: return "Custom B&W"
        case .custom: return "Custom preset"
        }
    }

    /// Whether this is a B&W preset
    public var isBlackAndWhite: Bool {
        self == .ilfordHP5 || self == .kodakTriX400 || self == .blackAndWhite
    }

    /// Whether this preset has strong halation
    public var hasStrongHalation: Bool {
        self == .cinestill800t || self == .cinestill50d || self == .kodakTriX400
    }
}