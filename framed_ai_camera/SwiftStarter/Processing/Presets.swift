// Presets.swift
// Framed AI Camera - Quick Preset Access
// Copy to your Xcode project: Processing/Presets.swift

import Foundation
import simd

// MARK: - Preset Registry

/// Central registry for film presets
public final class PresetRegistry {
    public static let shared = PresetRegistry()

    private var presets: [FilmPreset: FilmPresetConfig] = [:]
    private var customPresets: [FilmPreset: FilmPresetConfig] = [:]

    private init() {
        loadBuiltInPresets()
    }

    private func loadBuiltInPresets() {
        presets = FilmPresetConfig.builtInPresets
    }

    /// Get preset config (checks custom first, then built-in)
    public func config(for preset: FilmPreset) -> FilmPresetConfig? {
        if let custom = customPresets[preset] { return custom }
        return presets[preset]
    }

    /// Register or override a custom preset
    public func register(_ config: FilmPresetConfig, for preset: FilmPreset) {
        customPresets[preset] = config
    }

    /// Remove custom preset (falls back to built-in)
    public func unregisterCustom(for preset: FilmPreset) {
        customPresets.removeValue(forKey: preset)
    }

    /// All available presets
    public var allPresets: [FilmPreset] {
        FilmPreset.allCases.filter { $0 != .custom } + (customPresets[.custom] != nil ? [.custom] : [])
    }

    /// Built-in presets only
    public var builtInPresets: [FilmPreset] {
        FilmPreset.allCases.filter { $0 != .custom }
    }
}

// MARK: - Convenience Extensions

extension FilmParams {
    /// Create params with preset defaults
    public static func preset(_ preset: FilmPreset, strength: Float = 1.0) -> FilmParams {
        FilmParams(preset: preset, strength: strength)
    }

    /// Create params for quick preview
    public static func preview(_ preset: FilmPreset) -> FilmParams {
        FilmParams(preset: preset, strength: 1.0, mode: .fast)
    }

    /// Create params for high-quality export
    public static func export(_ preset: FilmPreset, strength: Float = 1.0) -> FilmParams {
        FilmParams(preset: preset, strength: strength, mode: .high)
    }
}

// MARK: - Preset Groups for UI

public enum PresetGroup: String, CaseIterable {
    case colorNegative = "Color Negative"
    case colorSlide = "Color Slide"
    case blackAndWhite = "Black & White"
    case cinestill = "Cinestill"
    case custom = "Custom"

    public var presets: [FilmPreset] {
        switch self {
        case .colorNegative:
            return [.portra400, .kodakGold200, .fujiPro400h, .ektar100]
        case .colorSlide:
            return [] // No slide films in current set
        case .blackAndWhite:
            return [.ilfordHP5, .kodakTriX400, .blackAndWhite]
        case .cinestill:
            return [.cinestill800t, .cinestill50d]
        case .custom:
            return [.custom]
        }
    }

    public var icon: String {
        switch self {
        case .colorNegative: return "film.fill"
        case .colorSlide: return "slide.fill"
        case .blackAndWhite: return "circle.lefthalf.filled"
        case .cinestill: return "sparkles"
        case .custom: return "slider.horizontal.3"
        }
    }
}

// MARK: - Preset Metadata for UI

public struct PresetMetadata {
    public let preset: FilmPreset
    public let group: PresetGroup
    public let isPopular: Bool
    public let tags: [String]

    public static let all: [PresetMetadata] = [
        PresetMetadata(preset: .portra400, group: .colorNegative, isPopular: true,
                       tags: ["portrait", "skin tones", "versatile", "popular"]),
        PresetMetadata(preset: .kodakGold200, group: .colorNegative, isPopular: true,
                       tags: ["warm", "golden hour", "vibrant", "everyday"]),
        PresetMetadata(preset: .fujiPro400h, group: .colorNegative, isPopular: false,
                       tags: ["pastel", "cool", "magenta", "fuji", "weddings"]),
        PresetMetadata(preset: .ektar100, group: .colorNegative, isPopular: false,
                       tags: ["saturated", "vivid", "landscape", "nature"]),
        PresetMetadata(preset: .cinestill800t, group: .cinestill, isPopular: true,
                       tags: ["tungsten", "night", "halation", "cinematic", "signature"]),
        PresetMetadata(preset: .cinestill50d, group: .cinestill, isPopular: false,
                       tags: ["daylight", "fine grain", "halation", "cinematic"]),
        PresetMetadata(preset: .ilfordHP5, group: .blackAndWhite, isPopular: true,
                       tags: ["b&w", "classic", "high contrast", "street", "documentary"]),
        PresetMetadata(preset: .kodakTriX400, group: .blackAndWhite, isPopular: true,
                       tags: ["b&w", "classic", "grainy", "high contrast", "street"]),
        PresetMetadata(preset: .blackAndWhite, group: .blackAndWhite, isPopular: false,
                       tags: ["b&w", "custom", "neutral"]),
    ]

    public static func metadata(for preset: FilmPreset) -> PresetMetadata? {
        all.first { $0.preset == preset }
    }

    public static func popularPresets() -> [FilmPreset] {
        all.filter { $0.isPopular }.map { $0.preset }
    }

    public static func presets(withTag tag: String) -> [FilmPreset] {
        all.filter { $0.tags.contains(tag) }.map { $0.preset }
    }
}

// MARK: - SwiftUI Preview Helper (if using SwiftUI)

#if canImport(SwiftUI)
import SwiftUI

/// Preview provider for preset picker UI
public struct PresetPickerPreview: View {
    @Binding var selectedPreset: FilmPreset
    @Binding var strength: Float

    public init(selectedPreset: Binding<FilmPreset>, strength: Binding<Float>) {
        self._selectedPreset = selectedPreset
        self._strength = strength
    }

    public var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 12) {
                ForEach(PresetGroup.allCases, id: \.self) { group in
                    if !group.presets.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(group.rawValue)
                                .font(.caption)
                                .foregroundStyle(.secondary)

                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(group.presets, id: \.self) { preset in
                                        PresetCard(
                                            preset: preset,
                                            isSelected: selectedPreset == preset,
                                            onTap: { selectedPreset = preset }
                                        )
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal)
        }
    }
}

private struct PresetCard: View {
    let preset: FilmPreset
    let isSelected: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            VStack(spacing: 4) {
                // Preview swatch would go here
                RoundedRectangle(cornerRadius: 8)
                    .fill(preset.isBlackAndWhite ? Color.gray : Color.orange.opacity(0.3))
                    .frame(width: 60, height: 80)
                    .overlay(
                        Image(systemName: "film")
                            .foregroundStyle(isSelected ? .white : .secondary)
                    )

                Text(preset.displayName)
                    .font(.caption2)
                    .lineLimit(1)
                    .foregroundStyle(.primary)
            }
            .padding(8)
            .background(isSelected ? Color.accentColor.opacity(0.2) : Color.clear)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(isSelected ? Color.accentColor : Color.clear, lineWidth: 2)
            )
        }
        .buttonStyle(.plain)
    }
}
#endif