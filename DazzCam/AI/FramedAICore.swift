import CoreGraphics

/// Port verificado de los nucleos puros de `framed_ai_core` (Python) a Swift.
/// No reemplaza `FilterEngine`, `RastreadorSujeto` ni `AestheticAnalyzer`;
/// aporta el scoring de composicion y el auto-encuadre que se pueden usar.
enum FramedAICore {

    // MARK: - utils/math_utils

    static func clamp(_ value: Double, _ minVal: Double, _ maxVal: Double) -> Double {
        max(minVal, min(maxVal, value))
    }

    static func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }

    struct Point2D: Equatable {
        var x: Double
        var y: Double
        func distance(to p: Point2D) -> Double { hypot(x - p.x, y - p.y) }
    }

    struct RectF: Equatable {
        var x: Double
        var y: Double
        var width: Double
        var height: Double

        var center: Point2D { Point2D(x: x + width / 2, y: y + height / 2) }
        var area: Double { width * height }
        var right: Double { x + width }
        var bottom: Double { y + height }

        func intersection(_ other: RectF) -> RectF? {
            let x1 = max(x, other.x), y1 = max(y, other.y)
            let x2 = min(right, other.right), y2 = min(bottom, other.bottom)
            guard x2 > x1, y2 > y1 else { return nil }
            return RectF(x: x1, y: y1, width: x2 - x1, height: y2 - y1)
        }
    }

    // MARK: - composition_analyzer

    enum CompositionRule: String, CaseIterable {
        case ruleOfThirds = "rule_of_thirds"
        case leadingLines = "leading_lines"
        case visualBalance = "visual_balance"
        case subjectPosition = "subject_position"
        case symmetry = "symmetry"
        case framing = "framing"
        case negativeSpace = "negative_space"
    }

    struct CompositionScore {
        var rule: CompositionRule
        var score: Double
        var details: [String: Double] = [:]
        var regions: [RectF] = []
    }

    struct CompositionAnalysis {
        var overallScore: Double
        var ruleScores: [CompositionRule: CompositionScore] = [:]
        var suggestedCrops: [(rect: RectF, confidence: Double)] = []
        var metadata: [String: Double] = [:]
    }

    /// `_analyze_rule_of_thirds` (rama subjects; la saliency con Sobel no
    /// se puede replicar sin OpenCV; se devuelve 0 si no hay sujetos).
    static func analyzeRuleOfThirds(subjectRegions: [RectF], w: Double, h: Double) -> CompositionScore {
        let thirdW = w / 3, thirdH = h / 3
        let powerPoints = [
            Point2D(x: thirdW, y: thirdH),
            Point2D(x: 2 * thirdW, y: thirdH),
            Point2D(x: thirdW, y: 2 * thirdH),
            Point2D(x: 2 * thirdW, y: 2 * thirdH)
        ]
        let vLines = [thirdW, 2 * thirdW]
        let hLines = [thirdH, 2 * thirdH]

        var score = 0.0
        if !subjectRegions.isEmpty {
            var aligned = 0
            for region in subjectRegions {
                let center = region.center
                let minDist = powerPoints.map { center.distance(to: $0) }.min() ?? 0
                let maxDist = hypot(w, h) / 6
                let proximity = 1.0 - clamp(minDist / maxDist, 0, 1)
                let vDist = vLines.map { abs(center.x - $0) }.min() ?? 0
                let hDist = hLines.map { abs(center.y - $0) }.min() ?? 0
                let lineScore = 1.0 - clamp(min(vDist, hDist) / (max(w, h) / 6), 0, 1)
                let subjectScore = max(proximity, lineScore * 0.7)
                if subjectScore > 0.5 { aligned += 1 }
            }
            score = min(1.0, Double(aligned) / max(1.0, Double(subjectRegions.count)) * 1.2)
        }

        return CompositionScore(rule: .ruleOfThirds, score: score)
    }

    static func analyzeSubjectPosition(subjectRegions: [RectF], w: Double, h: Double) -> CompositionScore {
        guard !subjectRegions.isEmpty else {
            return CompositionScore(rule: .subjectPosition, score: 0.5, details: ["method": 0])
        }

        let powerPoints = [
            Point2D(x: w / 3, y: h / 3),
            Point2D(x: 2 * w / 3, y: h / 3),
            Point2D(x: w / 3, y: 2 * h / 3),
            Point2D(x: 2 * w / 3, y: 2 * h / 3)
        ]

        var scores: [Double] = []
        for region in subjectRegions {
            let center = region.center
            let best = powerPoints.map { center.distance(to: $0) }.min() ?? 0
            let maxDist = hypot(w, h) / 3
            scores.append(1.0 - clamp(best / maxDist, 0, 1))
        }
        let avg = scores.reduce(0, +) / Double(scores.count)
        return CompositionScore(rule: .subjectPosition, score: avg, details: ["numSubjects": Double(scores.count)])
    }

    /// `_analyze_visual_balance` sin la saliency Sobel (solo pesos de
    /// sujeto sobre la rejilla); mantiene las formulas de equilibrio.
    static func analyzeVisualBalance(subjectRegions: [RectF], w: Double, h: Double, divisions: Int = 4) -> CompositionScore {
        let d = max(2, divisions)
        let cellW = w / Double(d), cellH = h / Double(d)
        var weights = [Double](repeating: 0, count: d * d)

        for region in subjectRegions {
            let cx = region.center.x, cy = region.center.y
            let ix = Int(clamp(cx / cellW, 0, Double(d - 1)))
            let iy = Int(clamp(cy / cellH, 0, Double(d - 1)))
            weights[iy * d + ix] += 1.0
        }
        let maxW = weights.max() ?? 0
        if maxW > 0 { for i in weights.indices { weights[i] /= maxW } }

        var left = 0.0, right = 0.0, top = 0.0, bottom = 0.0
        let half = d / 2
        for i in 0..<d {        // column
            for j in 0..<d {    // row
                let v = weights[j * d + i]
                if i < half { left += v } else { right += v }
                if j < half { top += v } else { bottom += v }
            }
        }
        let lrBalance = 1.0 - abs(left - right) / max(left + right, 1e-6)
        let tbBalance = 1.0 - abs(top - bottom) / max(top + bottom, 1e-6)

        var quads = [0.0, 0.0, 0.0, 0.0]
        for i in 0..<d {
            for j in 0..<d {
                let q = (j < half ? 0 : 2) + (i < half ? 0 : 1)
                quads[q] += weights[j * d + i]
            }
        }
        let quadBalance = 1.0 - ((quads.max() ?? 0) - (quads.min() ?? 0)) / max(quads.reduce(0, +), 1e-6)
        let overall = (lrBalance + tbBalance + quadBalance) / 3

        return CompositionScore(rule: .visualBalance, score: overall, details: [
            "left_right": lrBalance, "top_bottom": tbBalance, "quadrant": quadBalance
        ])
    }

    static func calculateOverallScore(
        _ ruleScores: [CompositionRule: CompositionScore],
        ruleOfThirdsWeight: Double = 0.3,
        leadingLinesWeight: Double = 0.2,
        visualBalanceWeight: Double = 0.25,
        subjectPositionWeight: Double = 0.25
    ) -> Double {
        let weights: [CompositionRule: Double] = [
            .ruleOfThirds: ruleOfThirdsWeight,
            .leadingLines: leadingLinesWeight,
            .visualBalance: visualBalanceWeight,
            .subjectPosition: subjectPositionWeight
        ]
        var total = 0.0, sum = 0.0
        for (rule, obj) in ruleScores {
            let w = weights[rule] ?? 0
            if w > 0 { sum += obj.score * w; total += w }
        }
        return total > 0 ? sum / total : 0.5
    }

    // MARK: - auto_framer scoring

    enum CropStrategy: String, CaseIterable {
        case subjectCentered = "subject_centered"
        case ruleOfThirds = "rule_of_thirds"
        case goldenRatio = "golden_ratio"
        case balanced = "balanced"
        case cinematic = "cinematic"
        case portrait = "portrait"
        case landscape = "landscape"
        case square = "square"
        case story = "story"
    }

    struct CropSuggestion {
        var rect: RectF          // normalizado 0-1
        var aspectRatio: (Int, Int)
        var strategy: CropStrategy
        var confidence: Double
        var scoreBreakdown: [String: Double] = [:]
    }

    static func scoreCrop(
        x: Double, y: Double, cropW: Double, cropH: Double,
        w: Double, h: Double,
        subjectRegions: [RectF],
        compositionAnalysis: CompositionAnalysis?,
        strategy: CropStrategy,
        subjectWeight: Double = 0.5,
        compositionWeight: Double = 0.3,
        balanceWeight: Double = 0.2,
        edgeMargin: Double = 0.05
    ) -> (score: Double, breakdown: [String: Double]) {
        let cropRectPx = RectF(x: x, y: y, width: cropW, height: cropH)   // pixeles
        let cropCenter = Point2D(x: x + cropW / 2, y: y + cropH / 2)

        // subject
        var subjectScore = 0.0
        for region in subjectRegions {
            let subjPx = RectF(
                x: region.x * w, y: region.y * h,
                width: region.width * w, height: region.height * h
            )
            var coverage = 0.0
            if let inter = cropRectPx.intersection(subjPx), subjPx.area > 0 {
                coverage = inter.area / subjPx.area
            }
            let dist = cropCenter.distance(to: subjPx.center)
            let maxDist = hypot(cropW, cropH) / 2
            let centerScore = 1.0 - clamp(dist / maxDist, 0, 1)
            subjectScore = max(subjectScore, coverage * 0.7 + centerScore * 0.3)
        }

        // composition alignment
        let compScore = scoreCompositionAlignment(cropRectPx, w: w, h: h, analysis: compositionAnalysis)
        // balance
        let balanceScore = scoreBalance(compositionAnalysis)
        let strategyBonus = scoreStrategy(cropRectPx, center: cropCenter, w: w, h: h, strategy: strategy)
        let edgePenalty = edgePenalty(x: x, y: y, cropW: cropW, cropH: cropH, w: w, h: h, margin: edgeMargin)

        let total = clamp(
            subjectScore * subjectWeight
            + compScore * compositionWeight
            + balanceScore * balanceWeight
            + strategyBonus * 0.1
            - edgePenalty * 0.1,
            0, 1
        )

        return (total, [
            "subject": subjectScore,
            "composition": compScore,
            "balance": balanceScore,
            "strategy": strategyBonus,
            "edge_penalty": -edgePenalty
        ])
    }

    static func scoreCompositionAlignment(
        _ cropRect: RectF, w: Double, h: Double, analysis: CompositionAnalysis?
    ) -> Double {
        guard let analysis else { return 0.5 }

        var thirdsScore = 0.0
        if let _ = analysis.ruleScores[.ruleOfThirds] {
            let cropCenter = cropRect.center
            let powerPoints = [
                Point2D(x: w / 3, y: h / 3), Point2D(x: 2 * w / 3, y: h / 3),
                Point2D(x: w / 3, y: 2 * h / 3), Point2D(x: 2 * w / 3, y: 2 * h / 3)
            ]
            let minDist = powerPoints.map { cropCenter.distance(to: $0) }.min() ?? 0
            let maxDist = hypot(w, h) / 3
            thirdsScore = 1.0 - clamp(minDist / maxDist, 0, 1)
        }

        let subjectScore = analysis.ruleScores[.subjectPosition]?.score ?? 0.0
        return (thirdsScore + subjectScore) / 2
    }

    static func scoreBalance(_ analysis: CompositionAnalysis?) -> Double {
        analysis?.ruleScores[.visualBalance]?.score ?? 0.5
    }

    static func scoreStrategy(
        _ rect: RectF, center cropCenter: Point2D, w: Double, h: Double, strategy: CropStrategy
    ) -> Double {
        var score = 0.0
        switch strategy {
        case .ruleOfThirds:
            let thirdW = w / 3, thirdH = h / 3
            let vDist = min(abs(cropCenter.x - thirdW), abs(cropCenter.x - 2 * thirdW))
            let hDist = min(abs(cropCenter.y - thirdH), abs(cropCenter.y - 2 * thirdH))
            score = 1.0 - clamp(min(vDist, hDist) / (max(w, h) / 6), 0, 1)
        case .goldenRatio:
            let phi = 0.618
            let grPoints = [
                Point2D(x: w * phi, y: h * phi), Point2D(x: w * (1 - phi), y: h * phi),
                Point2D(x: w * phi, y: h * (1 - phi)), Point2D(x: w * (1 - phi), y: h * (1 - phi))
            ]
            let minDist = grPoints.map { cropCenter.distance(to: $0) }.min() ?? 0
            let maxDist = hypot(w, h) / 2
            score = 1.0 - clamp(minDist / maxDist, 0, 1)
        case .cinematic:
            let targetX = w * (cropCenter.x < w / 2 ? 0.4 : 0.6)
            let targetY = h * 0.5
            let dist = cropCenter.distance(to: Point2D(x: targetX, y: targetY))
            let maxDist = hypot(w, h) / 2
            score = 1.0 - clamp(dist / maxDist, 0, 1)
        case .portrait:
            score = 1.0 - clamp(cropCenter.y / (h * 0.6), 0, 1)
        case .square, .subjectCentered, .balanced, .landscape, .story:
            break
        }
        _ = rect
        return score
    }

    static func edgePenalty(
        x: Double, y: Double, cropW: Double, cropH: Double, w: Double, h: Double, margin marginIn: Double? = nil
    ) -> Double {
        let margin = (marginIn ?? 0.05) * min(w, h)
        var penalties: [Double] = []
        if x < margin { penalties.append((margin - x) / margin) }
        if x + cropW > w - margin { penalties.append((x + cropW - (w - margin)) / margin) }
        if y < margin { penalties.append((margin - y) / margin) }
        if y + cropH > h - margin { penalties.append((y + cropH - (h - margin)) / margin) }
        return penalties.max() ?? 0.0
    }

    // MARK: - light_analyzer (puro; sin Lab/HSV/Sobel/kmeans/OpenCV)

    /// `_analyze_brightness` con mascara opcional sobre samples 0-1.
    static func analyzeBrightness(samples: [Double], subjectMask: [Bool]? = nil) -> [String: Double] {
        let gray = samples
        let subject: [Double]
        let background: [Double]
        if let mask = subjectMask, mask.count == samples.count {
            let s = zip(gray, mask).filter { $0.1 }.map { $0.0 }
            let b = zip(gray, mask).filter { !$0.1 }.map { $0.0 }
            subject = s.isEmpty ? gray : s
            background = b.isEmpty ? subject : b
        } else {
            subject = gray
            background = gray
        }

        let meanBrightness = gray.reduce(0, +) / max(1, Double(gray.count))
        let subjectMean = subject.reduce(0, +) / max(1, Double(subject.count))
        let backgroundMean = background.reduce(0, +) / max(1, Double(background.count))

        // histograma 256
        var hist = [Double](repeating: 0, count: 256)
        for v in gray { hist[min(255, max(0, Int(v * 255)))] += 1 }
        let total = hist.reduce(0, +)
        if total > 0 { for i in hist.indices { hist[i] /= total } }
        let highlightClip = hist[250...].reduce(0, +)
        let shadowClip = hist[...5].reduce(0, +)

        let exposureScore: Double
        let underexposed: Bool
        let overexposed: Bool
        if meanBrightness < 0.2 {
            exposureScore = clamp(meanBrightness / 0.2 * 0.5, 0, 1); underexposed = true; overexposed = false
        } else if meanBrightness > 0.8 {
            exposureScore = clamp((1.0 - meanBrightness) / 0.2 * 0.5, 0, 1); underexposed = false; overexposed = true
        } else {
            exposureScore = clamp(1.0 - abs(meanBrightness - 0.45) / 0.45, 0, 1); underexposed = false; overexposed = false
        }

        let lightRatio = subjectMean / max(backgroundMean, 0.001)   // Python max check incomplete; guarda
        let qualityScore = 1.0 - (highlightClip + shadowClip)

        return [
            "mean": meanBrightness,
            "subject_mean": subjectMean,
            "background_mean": backgroundMean,
            "light_ratio": backgroundMean > 0 ? lightRatio : 1.0,
            "exposure_score": exposureScore,
            "overexposed": overexposed ? 1 : 0,
            "underexposed": underexposed ? 1 : 0,
            "highlight_clip": highlightClip,
            "shadow_clip": shadowClip,
            "quality_score": qualityScore
        ]
    }

    static func analyzeContrast(samples: [Double]) -> [String: Double] {
        guard !samples.isEmpty else { return ["rms_contrast": 0, "michelson_contrast": 0] }
        let mean = samples.reduce(0, +) / Double(samples.count)
        let variance = samples.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(samples.count)
        let rms = variance.squareRoot()
        let maxV = samples.max() ?? 0, minV = samples.min() ?? 0
        let michelson = (maxV - minV) / (maxV + minV + 1e-6)
        return ["rms_contrast": rms, "michelson_contrast": michelson]
    }

    static func analyzeDynamicRange(samples: [Double], percentiles: (Double, Double) = (1.0, 99.0)) -> [String: Double] {
        let sorted = samples.sorted()
        func percentile(_ p: Double) -> Double {
            guard !sorted.isEmpty else { return 0 }
            let k = clamp(p / 100, 0, 1) * Double(sorted.count - 1)
            let lo = Int(k.rounded(.down)), hi = min(lo + 1, sorted.count - 1)
            let t = k - Double(lo)
            return sorted[lo] * (1 - t) + sorted[hi] * t
        }
        let low = percentile(percentiles.0), high = percentile(percentiles.1)
        let stops = low > 0 ? log2(high / low) : 0
        return ["stops": stops, "low_percentile": low, "high_percentile": high]
    }
}
