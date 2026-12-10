import UIKit

// MARK: - core/film_processor (port)

extension FramedAI {

    enum ProcessingMode: String {
        case fast, balanced, high
    }

    struct ProcessingParams {
        var preset: FilmPreset = .portra400
        var strength: Double = 1.0
        var grainOverride: Double?
        var halationOverride: Double?
        var vignetteOverride: Double?
        var lightLeakOverride: Double?
        var customWhiteBalance: (Double, Double, Double)?
        var customExposure: Double = 0.0
        var mode: ProcessingMode = .balanced
        var seed: Int?

        init(preset: FilmPreset = .portra400, strength: Double = 1.0, mode: ProcessingMode = .balanced) {
            self.preset = preset
            self.strength = strength
            self.mode = mode
        }
    }

    final class FilmProcessor {

        var config: FilmProcessorConfig
        private(set) var lastParams: ProcessingParams?

        init(config: FilmProcessorConfig = FilmProcessorConfig()) {
            self.config = config
        }

        func process(frame: UIImage, params: ProcessingParams? = nil) -> UIImage {
            let params = params ?? ProcessingParams(preset: config.defaultPreset)
            lastParams = params
            let preset = config.presets[params.preset]
                ?? config.presets[config.defaultPreset]
                ?? FilmPresetConfig(name: "Default")
            guard var ci = FramedAI.ciImage(frame) else { return frame }
            let strength = params.strength

            if config.processInLinear {
                ci = FramedAI.toLinear(ci)
            }

            if params.customExposure != 0 {
                ci = ci.applyingFilter("CIExposureAdjust", parameters: ["inputEV": params.customExposure])
            }

            if let gains = params.customWhiteBalance {
                ci = ci.applyingFilter("CIColorMatrix", parameters: [
                    "inputRVector": CIVector(x: CGFloat(gains.0), y: 0, z: 0, w: 0),
                    "inputGVector": CIVector(x: 0, y: CGFloat(gains.1), z: 0, w: 0),
                    "inputBVector": CIVector(x: 0, y: 0, z: CGFloat(gains.2), w: 0),
                    "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
                    "inputBiasVector": CIVector(x: 0, y: 0, z: 0, w: 0)
                ])
            }

            // Matriz de color mezclada con identidad segun intensidad.
            var blended: [[Double]] = [[1, 0, 0], [0, 1, 0], [0, 0, 1]]
            for i in 0..<3 {
                for j in 0..<3 {
                    let target = preset.colorMatrix.count == 3 ? preset.colorMatrix[i][j] : (i == j ? 1 : 0)
                    let base = i == j ? 1.0 : 0.0
                    blended[i][j] = base + (target - base) * strength
                }
            }
            let offset = (preset.colorOffset.count == 3 ? preset.colorOffset : [0, 0, 0]).map { $0 * strength }
            ci = FramedAI.applyColorMatrix(ci, matrix: blended, offset: offset)

            if params.mode != .fast {
                ci = FramedAI.applyToneCurve(ci, points: preset.toneCurve, strength: strength)
            }

            if config.processInLinear {
                ci = FramedAI.toSRGB(ci)
            }

            let grain = (params.grainOverride ?? preset.grainStrength) * strength
            if grain > 0 {
                ci = FramedAI.applyFilmGrain(ci, strength: grain, size: preset.grainSize,
                                             iso: preset.grainISO, seed: params.seed)
            }

            let halation = (params.halationOverride ?? preset.halationStrength) * strength
            if halation > 0 && params.mode != .fast {
                ci = FramedAI.applyHalation(ci, strength: halation,
                                            threshold: preset.halationThreshold,
                                            radius: preset.halationRadius)
            }

            let leak = (params.lightLeakOverride ?? preset.lightLeakStrength) * strength
            if leak > 0 && preset.lightLeakType != "none" && params.mode == .high {
                ci = FramedAI.applyLightLeak(ci, type: preset.lightLeakType,
                                             strength: leak, seed: params.seed)
            }

            let vignette = (params.vignetteOverride ?? preset.vignetteStrength) * strength
            if vignette > 0 {
                ci = FramedAI.applyVignette(ci, strength: vignette, radius: preset.vignetteRadius)
            }

            let saturation = FramedAI.lerp(1.0, preset.saturation, strength)
            let contrast = FramedAI.lerp(1.0, preset.contrast, strength)
            if saturation != 1.0 || contrast != 1.0 {
                // shortcut: pivote de contraste en gris medio sRGB, no lineal 0.18.
                ci = ci.applyingFilter("CIColorControls", parameters: [
                    kCIInputSaturationKey: saturation,
                    kCIInputContrastKey: contrast
                ])
            }

            if preset.temperatureShift != 0 || preset.tintShift != 0 {
                ci = applyTemperatureTint(ci, temperature: preset.temperatureShift * strength,
                                          tint: preset.tintShift * strength)
            }

            if preset.addFilmBorder {
                ci = FramedAI.addFilmBorder(ci, color: preset.borderColor, width: preset.borderWidth)
            }

            var result = FramedAI.render(ci, fallback: frame)

            if preset.addDateStamp {
                let formatter = DateFormatter()
                formatter.dateFormat = preset.dateFormat
                result = FramedAI.addDateStamp(result, text: formatter.string(from: Date()),
                                               position: preset.stampPosition,
                                               fontScale: preset.stampFontScale,
                                               color: preset.stampColor,
                                               bgColor: preset.stampBgColor,
                                               bgAlpha: preset.stampBgAlpha)
            }
            return result
        }

        private func applyTemperatureTint(_ ci: CIImage, temperature: Double, tint: Double) -> CIImage {
            var r = 1.0, g = 1.0, b = 1.0
            if temperature > 0 {
                r *= 1 + temperature / 1000
                b *= 1 - temperature / 2000
            } else if temperature < 0 {
                b *= 1 - temperature / 1000
                r *= 1 + temperature / 2000
            }
            if tint > 0 {
                g *= 1 - tint / 1000
            } else if tint < 0 {
                g *= 1 + tint / 1000
            }
            return ci.applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: CGFloat(r), y: 0, z: 0, w: 0),
                "inputGVector": CIVector(x: 0, y: CGFloat(g), z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: CGFloat(b), w: 0),
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
                "inputBiasVector": CIVector(x: 0, y: 0, z: 0, w: 0)
            ])
        }

        func processBatch(frames: [UIImage], params: ProcessingParams? = nil) -> [UIImage] {
            var params = params ?? ProcessingParams(preset: config.defaultPreset)
            if params.seed == nil { params.seed = Int.random(in: 0...Int(UInt32.max)) }
            let baseSeed = params.seed ?? 0
            return frames.enumerated().map { index, frame in
                var frameParams = params
                frameParams.seed = baseSeed + index
                return process(frame: frame, params: frameParams)
            }
        }

        func createPresetPreview(frame: UIImage, preset: FilmPreset, size: CGSize = CGSize(width: 300, height: 300)) -> UIImage {
            var params = ProcessingParams(preset: preset, strength: 1.0, mode: .high)
            params.seed = 0
            let processed = process(frame: frame, params: params)
            let format = UIGraphicsImageRendererFormat.default()
            format.scale = 1
            return UIGraphicsImageRenderer(size: size, format: format).image { _ in
                processed.draw(in: CGRect(origin: .zero, size: size))
            }
        }

        func presetInfo(_ preset: FilmPreset) -> [String: Double] {
            guard let p = config.presets[preset] else { return [:] }
            return [
                "grain_iso": Double(p.grainISO),
                "grain_strength": p.grainStrength,
                "halation_strength": p.halationStrength,
                "vignette_strength": p.vignetteStrength,
                "saturation": p.saturation,
                "contrast": p.contrast,
                "temperature_shift": p.temperatureShift,
                "tint_shift": p.tintShift,
                "add_date_stamp": p.addDateStamp ? 1 : 0,
                "add_film_border": p.addFilmBorder ? 1 : 0
            ]
        }

        func listPresets() -> [(preset: FilmPreset, name: String)] {
            FilmPreset.allCases
                .filter { $0 != .custom }
                .map { ($0, config.presets[$0]?.name ?? $0.displayName) }
        }
    }

    static func quickFilmProcess(_ frame: UIImage, preset: FilmPreset = .portra400, strength: Double = 1.0) -> UIImage {
        var config = FilmProcessorConfig()
        config.defaultPreset = preset
        let params = ProcessingParams(preset: preset, strength: strength)
        return FilmProcessor(config: config).process(frame: frame, params: params)
    }
}
