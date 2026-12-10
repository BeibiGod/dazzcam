import UIKit

// MARK: - core/light_analyzer (port)

extension FramedAI {

    enum LightQuality: String {
        case harsh, soft, mixed, lowKey = "low_key", highKey = "high_key"
        case backlit, flat, unknown
    }

    enum LightDirection: String {
        case front, side, back, top, bottom, ambient, unknown
    }

    struct LightInfo {
        var quality: LightQuality = .unknown
        var qualityScore: Double = 0.5
        var direction: LightDirection = .unknown
        var directionConfidence: Double = 0.0
        var colorTemperature: Double = 5500
        var tempConfidence: Double = 0.0
        var tint: Double = 0.0
        var meanBrightness: Double = 0.5
        var exposureScore: Double = 0.5
        var isOverexposed: Bool = false
        var isUnderexposed: Bool = false
        var highlightClipping: Double = 0.0
        var shadowClipping: Double = 0.0
        var contrast: Double = 0.5
        var dynamicRange: Double = 0.0
        var drPercentiles: (Double, Double) = (1, 99)
        var dominantColors: [(r: Double, g: Double, b: Double, weight: Double)] = []
        var colorCast: String? = nil
        var sceneCategory: String = "unknown"
        var sceneConfidence: Double = 0.0
        var subjectBrightness: Double? = nil
        var backgroundBrightness: Double? = nil
        var lightRatio: Double? = nil
        var metadata: [String: Double] = [:]
    }

    final class LightAnalyzer {

        var config: LightAnalysisConfig
        private(set) var lastAnalysis: LightInfo?

        init(config: LightAnalysisConfig = LightAnalysisConfig()) {
            self.config = config
        }

        func analyze(frame: UIImage, subjectRegions: [RectF]? = nil) -> LightInfo {
            let gray = FramedAI.gray(frame)
            let samples = FramedAI.rgbSamples(frame)
            let subjectSamples: [RGBSample]
            if let subjectRegions, !subjectRegions.isEmpty {
                let union = subjectRegions.reduce(subjectRegions[0]) { acc, r in
                    let minX = min(acc.x, r.x), minY = min(acc.y, r.y)
                    return RectF(minX, minY, max(acc.right, r.right) - minX, max(acc.bottom, r.bottom) - minY)
                }
                subjectSamples = union.width > 0 && union.height > 0
                    ? FramedAI.rgbSamples(FramedAI.crop(frame, region: union))
                    : samples
            } else {
                subjectSamples = samples
            }

            let mask = subjectRegions.map { FramedAI.mask(for: gray, regions: $0) }
            let brightness = analyzeBrightness(gray, mask: mask)
            let contrast = analyzeContrast(gray, mask: mask)
            let color = analyzeColor(subjectSamples.isEmpty ? samples : subjectSamples)
            let direction = analyzeLightDirection(gray)
            let dr = analyzeDynamicRange(gray)
            let scene = classifyScene(samples: samples, gray: gray, brightness: brightness)

            let info = LightInfo(
                quality: brightness.quality,
                qualityScore: brightness.qualityScore,
                direction: direction.direction,
                directionConfidence: direction.confidence,
                colorTemperature: color.temperature,
                tempConfidence: color.confidence,
                tint: color.tint,
                meanBrightness: brightness.mean,
                exposureScore: brightness.exposureScore,
                isOverexposed: brightness.overexposed,
                isUnderexposed: brightness.underexposed,
                highlightClipping: brightness.highlightClip,
                shadowClipping: brightness.shadowClip,
                contrast: contrast.rms,
                dynamicRange: dr.stops,
                drPercentiles: config.drPercentiles,
                dominantColors: color.dominant,
                colorCast: color.cast,
                sceneCategory: scene.category,
                sceneConfidence: scene.confidence,
                subjectBrightness: brightness.subjectMean,
                backgroundBrightness: brightness.backgroundMean,
                lightRatio: brightness.lightRatio,
                metadata: [
                    "michelson_contrast": contrast.michelson,
                    "local_contrast": contrast.local,
                    "highlight_clip": brightness.highlightClip,
                    "shadow_clip": brightness.shadowClip,
                    "dr_low": dr.low,
                    "dr_high": dr.high
                ]
            )
            lastAnalysis = info
            return info
        }

        // MARK: brightness

        private struct BrightnessResult {
            var mean: Double
            var subjectMean: Double
            var backgroundMean: Double
            var lightRatio: Double
            var exposureScore: Double
            var overexposed: Bool
            var underexposed: Bool
            var highlightClip: Double
            var shadowClip: Double
            var quality: LightQuality
            var qualityScore: Double
        }

        private func analyzeBrightness(_ gray: GrayImage, mask: [Bool]?) -> BrightnessResult {
            let meanBrightness = gray.mean
            var subjectMean = meanBrightness
            var backgroundMean = meanBrightness
            if let mask, mask.count == gray.pixels.count {
                var subjectSum = 0.0, subjectCount = 0.0
                var bgSum = 0.0, bgCount = 0.0
                for (i, v) in gray.pixels.enumerated() {
                    if mask[i] { subjectSum += v; subjectCount += 1 }
                    else { bgSum += v; bgCount += 1 }
                }
                if subjectCount > 0 { subjectMean = subjectSum / subjectCount }
                if bgCount > 0 { backgroundMean = bgSum / bgCount } else { backgroundMean = subjectMean }
            }

            let histogram = gray.histogram()
            let highlightClip = histogram[250...].reduce(0, +)
            let shadowClip = histogram[...5].reduce(0, +)

            var exposureScore: Double
            var underexposed = false
            var overexposed = false
            if meanBrightness < 0.2 {
                exposureScore = meanBrightness / 0.2 * 0.5
                underexposed = true
            } else if meanBrightness > 0.8 {
                exposureScore = (1.0 - meanBrightness) / 0.2 * 0.5
                overexposed = true
            } else {
                exposureScore = 1.0 - abs(meanBrightness - 0.45) / 0.45
            }
            exposureScore = FramedAI.clamp(exposureScore, 0, 1)

            let quickContrast = gray.std
            let quality: LightQuality
            if highlightClip > 0.1 {
                quality = meanBrightness > 0.7 ? .highKey : .harsh
            } else if shadowClip > 0.1 {
                quality = .lowKey
            } else if quickContrast > 0.5 {
                quality = .harsh
            } else if quickContrast < 0.2 {
                quality = .soft
            } else {
                quality = .mixed
            }

            return BrightnessResult(
                mean: meanBrightness,
                subjectMean: subjectMean,
                backgroundMean: backgroundMean,
                lightRatio: backgroundMean > 0 ? subjectMean / max(backgroundMean, 0.001) : 1.0,
                exposureScore: exposureScore,
                overexposed: overexposed,
                underexposed: underexposed,
                highlightClip: highlightClip,
                shadowClip: shadowClip,
                quality: quality,
                qualityScore: 1.0 - (highlightClip + shadowClip)
            )
        }

        // MARK: contrast

        private struct ContrastResult {
            var rms: Double
            var michelson: Double
            var local: Double
        }

        private func analyzeContrast(_ gray: GrayImage, mask: [Bool]?) -> ContrastResult {
            var values = gray.pixels
            if let mask, mask.count == values.count {
                let filtered = values.enumerated().filter { mask[$0.offset] }.map { $0.element }
                if !filtered.isEmpty { values = filtered }
            }
            guard !values.isEmpty else { return ContrastResult(rms: 0, michelson: 0, local: 0) }
            let mean = values.reduce(0, +) / Double(values.count)
            let variance = values.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(values.count)
            let rms = variance.squareRoot()
            let lo = values.min() ?? 0, hi = values.max() ?? 0
            let michelson = (hi - lo) / (hi + lo + 1e-6)
            let (magnitude, _, _) = gray.sobel()
            let local = (magnitude.reduce(0, +) / Double(max(1, magnitude.count))) / 4.0
            return ContrastResult(rms: rms, michelson: michelson, local: FramedAI.clamp(local, 0, 1))
        }

        // MARK: color

        private struct ColorResult {
            var temperature: Double
            var confidence: Double
            var tint: Double
            var dominant: [(r: Double, g: Double, b: Double, weight: Double)]
            var cast: String?
        }

        private func analyzeColor(_ samples: [RGBSample]) -> ColorResult {
            guard !samples.isEmpty else {
                return ColorResult(temperature: 5500, confidence: 0, tint: 0, dominant: [], cast: "neutral")
            }
            let count = Double(samples.count)
            let meanR = samples.reduce(0) { $0 + $1.r } / count
            let meanG = samples.reduce(0) { $0 + $1.g } / count
            let meanB = samples.reduce(0) { $0 + $1.b } / count

            let rbRatio = meanB > 0 ? meanR / meanB : 1.0
            let tempGray = 5500 * pow(rbRatio, 1.5)

            let meanBStar = samples.reduce(0) { $0 + FramedAI.labB($1) } / count
            let tempLab = 5500 - meanBStar * 100
            let temperature = FramedAI.clamp((tempGray + tempLab) / 2, 1000, 20000)

            let colorStd = (samples.reduce(0) { $0 + ($1.r - meanR) * ($1.r - meanR) } / count).squareRoot()
            let confidence = FramedAI.clamp(1.0 - colorStd * 2, 0, 1)
            let tint = FramedAI.clamp(samples.reduce(0) { $0 + FramedAI.labA($1) } / count / 127.0, -1, 1)

            var castParts: [String] = []
            let meanA = samples.reduce(0) { $0 + FramedAI.labA($1) } / count
            if meanA > 10 { castParts.append("magenta") } else if meanA < -10 { castParts.append("green") }
            if meanBStar > 10 { castParts.append("warm") } else if meanBStar < -10 { castParts.append("cool") }
            let saturationMean = samples.reduce(0) { $0 + FramedAI.hsv($1).s } / count
            var cast: String?
            if saturationMean < 0.117 {
                cast = castParts.isEmpty ? "neutral" : castParts.joined(separator: "+") + " (desaturated)"
            } else {
                cast = castParts.isEmpty ? "neutral" : castParts.joined(separator: "+")
            }

            return ColorResult(temperature: temperature, confidence: confidence, tint: tint,
                               dominant: dominantColors(samples, k: 5), cast: cast)
        }

        private func dominantColors(_ samples: [RGBSample], k: Int) -> [(r: Double, g: Double, b: Double, weight: Double)] {
            guard samples.count >= k else { return [] }
            let sample = Array(samples.prefix(5000))
            var centers: [RGBSample] = []
            let stride = max(1, sample.count / k)
            for i in 0..<k {
                centers.append(sample[min(sample.count - 1, i * stride)])
            }
            for _ in 0..<10 {
                var sums = [RGBSample](repeating: RGBSample(r: 0, g: 0, b: 0), count: k)
                var counts = [Int](repeating: 0, count: k)
                for s in sample {
                    var best = 0
                    var bestDist = Double.greatestFiniteMagnitude
                    for (i, c) in centers.enumerated() {
                        let d = (s.r - c.r) * (s.r - c.r) + (s.g - c.g) * (s.g - c.g) + (s.b - c.b) * (s.b - c.b)
                        if d < bestDist { bestDist = d; best = i }
                    }
                    sums[best].r += s.r
                    sums[best].g += s.g
                    sums[best].b += s.b
                    counts[best] += 1
                }
                for i in 0..<k where counts[i] > 0 {
                    centers[i] = RGBSample(r: sums[i].r / Double(counts[i]),
                                           g: sums[i].g / Double(counts[i]),
                                           b: sums[i].b / Double(counts[i]))
                }
            }
            return centers.map { ($0.r, $0.g, $0.b, 1.0 / Double(k)) }
        }

        // MARK: direction

        private func analyzeLightDirection(_ gray: GrayImage) -> (direction: LightDirection, confidence: Double) {
            let (magnitude, _, gradY) = gray.sobel()
            guard gray.width > 2, gray.height > 2 else { return (.unknown, 0) }
            var histogram = [Double](repeating: 0, count: 36)
            var totalWeight = 0.0
            for y in 1..<(gray.height - 1) {
                for x in 1..<(gray.width - 1) {
                    let i = y * gray.width + x
                    let m = magnitude[i]
                    guard m > 0 else { continue }
                    let gx = gray.pixel(x + 1, y) - gray.pixel(x - 1, y)
                    let gy = gray.pixel(x, y + 1) - gray.pixel(x, y - 1)
                    var angle = atan2(gy, gx) * 180 / Double.pi
                    if angle < 0 { angle += 360 }
                    let bin = min(35, Int(angle / 10))
                    histogram[bin] += m
                    totalWeight += m
                }
            }
            guard totalWeight > 0, let dominantValue = histogram.max() else { return (.ambient, 0) }
            let dominantBin = histogram.firstIndex(of: dominantValue) ?? 0
            let confidence = dominantValue / totalWeight
            let dominantAngle = Double(dominantBin) * 10 + 5
            let lightAngle = (dominantAngle + 90).truncatingRemainder(dividingBy: 360)

            var direction: LightDirection
            if confidence < 0.15 {
                direction = .ambient
            } else if lightAngle >= 315 || lightAngle < 45 {
                direction = .front
            } else if lightAngle >= 45 && lightAngle < 135 {
                direction = .side
            } else if lightAngle >= 135 && lightAngle < 225 {
                direction = .back
            } else if lightAngle >= 225 && lightAngle < 315 {
                direction = .side
            } else {
                direction = .unknown
            }

            let verticalGradient = gradY.reduce(0, +) / Double(max(1, gradY.count))
            let meanMagnitude = magnitude.reduce(0, +) / Double(max(1, magnitude.count))
            if abs(verticalGradient) > meanMagnitude * 0.3 {
                direction = verticalGradient > 0 ? .top : .bottom
            }
            return (direction, confidence)
        }

        // MARK: dynamic range

        private func analyzeDynamicRange(_ gray: GrayImage) -> (stops: Double, low: Double, high: Double) {
            let low = gray.percentile(config.drPercentiles.0)
            let high = gray.percentile(config.drPercentiles.1)
            let stops = low > 0 ? log2(high / low) : 0
            return (stops, low, high)
        }

        // MARK: scene

        private func classifyScene(samples: [RGBSample], gray: GrayImage,
                                   brightness: BrightnessResult) -> (category: String, confidence: Double) {
            var scores: [String: Double] = [:]
            var skin = 0.0, green = 0.0
            for s in samples {
                let hsv = FramedAI.hsv(s)
                let hue = hsv.h * 360
                if hue <= 50 && hsv.s >= 0.08 && hsv.v >= 0.2 { skin += 1 }
                if hue >= 70 && hue <= 170 && hsv.s >= 0.12 && hsv.v >= 0.12 { green += 1 }
            }
            let total = Double(max(1, samples.count))
            scores["portrait"] = (skin / total) * 2
            if Double(gray.width) > Double(gray.height) * 1.2 { scores["landscape"] = 0.5 }
            if brightness.mean < 0.3 { scores["night"] = 0.7 }
            scores["indoor"] = 0.3
            let lines = FramedAI.detectLines(gray, cannyLow: 50, cannyHigh: 150,
                                             threshold: 50, minLineLength: 30, maxLineGap: 10, maxLines: 40)
            if lines.count > 20 { scores["architecture"] = min(1.0, Double(lines.count) / 100) }
            scores["nature"] = (green / total) * 2
            scores["street"] = 0.2
            scores["action"] = 0.1
            scores["macro"] = 0.1

            let sum = scores.values.reduce(0, +)
            if sum > 0 {
                for key in Array(scores.keys) { scores[key]! /= sum }
            }
            let best = scores.max { $0.value < $1.value }
            return (best?.key ?? "unknown", best?.value ?? 0)
        }

        // MARK: recomendaciones + debug

        func exposureRecommendations(_ info: LightInfo) -> [String: Double] {
            var ev = 0.0
            if info.isUnderexposed { ev = 1.0 }
            else if info.isOverexposed { ev = -1.0 }

            var iso = 100.0
            if info.meanBrightness < 0.2 { iso = 1600 }
            else if info.meanBrightness < 0.4 { iso = 400 }
            else if info.meanBrightness < 0.6 { iso = 200 }

            var wb = 0.0 // 0 tungsten, 1 fluorescent, 2 daylight, 3 cloudy, 4 shade
            if info.colorTemperature < 3500 { wb = 0 }
            else if info.colorTemperature < 5000 { wb = 1 }
            else if info.colorTemperature < 6500 { wb = 2 }
            else if info.colorTemperature < 8000 { wb = 3 }
            else { wb = 4 }

            return ["ev_compensation": ev, "suggested_iso": iso, "white_balance": wb,
                    "dynamic_range": info.dynamicRange]
        }

        func drawAnalysis(frame: UIImage, info: LightInfo) -> UIImage {
            let renderer = UIGraphicsImageRenderer(size: frame.size)
            return renderer.image { _ in
                frame.draw(in: CGRect(origin: .zero, size: frame.size))
                let lines = [
                    "Quality: \(info.quality.rawValue) (\(String(format: "%.2f", info.qualityScore)))",
                    "Direction: \(info.direction.rawValue) (\(String(format: "%.2f", info.directionConfidence)))",
                    "Temp: \(String(format: "%.0f", info.colorTemperature))K",
                    "Tint: \(String(format: "%+.2f", info.tint))",
                    "Brightness: \(String(format: "%.2f", info.meanBrightness))",
                    "Contrast: \(String(format: "%.2f", info.contrast))",
                    "DR: \(String(format: "%.1f", info.dynamicRange)) stops",
                    "Scene: \(info.sceneCategory) (\(String(format: "%.2f", info.sceneConfidence)))",
                    "Cast: \(info.colorCast ?? "neutral")"
                ]
                let attributes: [NSAttributedString.Key: Any] = [
                    .font: UIFont.monospacedSystemFont(ofSize: 12, weight: .regular),
                    .foregroundColor: UIColor.yellow
                ]
                var y: CGFloat = 10
                for line in lines {
                    line.draw(at: CGPoint(x: 10, y: y), withAttributes: attributes)
                    y += 18
                }
            }
        }
    }

    // MARK: color helpers

    static func hsv(_ s: RGBSample) -> (h: Double, s: Double, v: Double) {
        let maxV = max(s.r, s.g, s.b)
        let minV = min(s.r, s.g, s.b)
        let delta = maxV - minV
        var h = 0.0
        if delta > 1e-6 {
            if maxV == s.r {
                h = ((s.g - s.b) / delta).truncatingRemainder(dividingBy: 6)
            } else if maxV == s.g {
                h = (s.b - s.r) / delta + 2
            } else {
                h = (s.r - s.g) / delta + 4
            }
            h /= 6
            if h < 0 { h += 1 }
        }
        return (h, maxV > 0 ? delta / maxV : 0, maxV)
    }

    private static func labComponents(_ s: RGBSample) -> (l: Double, a: Double, b: Double) {
        func linear(_ c: Double) -> Double {
            c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        let r = linear(s.r), g = linear(s.g), b = linear(s.b)
        let x = (0.4124 * r + 0.3576 * g + 0.1805 * b) / 0.95047
        let y = (0.2126 * r + 0.7152 * g + 0.0722 * b)
        let z = (0.0193 * r + 0.1192 * g + 0.9505 * b) / 1.08883
        func f(_ t: Double) -> Double {
            t > 0.008856 ? pow(t, 1.0 / 3.0) : (7.787 * t + 16.0 / 116.0)
        }
        let fx = f(x), fy = f(y), fz = f(z)
        return (116 * fy - 16, 500 * (fx - fy), 200 * (fy - fz))
    }

    static func FramedAI.labA(_ s: RGBSample) -> Double { labComponents(s).a }
    static func FramedAI.labB(_ s: RGBSample) -> Double { labComponents(s).b }

    // MARK: mascara y recorte

    static func mask(for gray: GrayImage, regions: [RectF]) -> [Bool] {
        var out = [Bool](repeating: false, count: gray.pixels.count)
        guard gray.width > 0, gray.height > 0 else { return out }
        for region in regions {
            let x1 = max(0, Int(region.x * Double(gray.width)))
            let y1 = max(0, Int(region.y * Double(gray.height)))
            let x2 = min(gray.width, Int(region.right * Double(gray.width)))
            let y2 = min(gray.height, Int(region.bottom * Double(gray.height)))
            guard x2 > x1, y2 > y1 else { continue }
            for y in y1..<y2 {
                for x in x1..<x2 { out[y * gray.width + x] = true }
            }
        }
        return out
    }

    /// Recorta UIImage por rectangulo normalizado 0-1.
    static func crop(_ image: UIImage, region: RectF) -> UIImage {
        guard let cg = image.cgImage else { return image }
        let w = Double(cg.width), h = Double(cg.height)
        let rect = CGRect(x: CGFloat(FramedAI.clamp(region.x, 0, 1) * w),
                          y: CGFloat(FramedAI.clamp(region.y, 0, 1) * h),
                          width: CGFloat(max(1, FramedAI.clamp(region.width, 0, 1) * w)),
                          height: CGFloat(max(1, FramedAI.clamp(region.height, 0, 1) * h)))
        guard let cropped = cg.cropping(to: rect) else { return image }
        return UIImage(cgImage: cropped, scale: image.scale, orientation: image.imageOrientation)
    }
}
