import UIKit

// MARK: - core/auto_framer (port)

extension FramedAI {

    enum CropStrategy: String, CaseIterable {
        case subjectCentered = "subject_centered"
        case ruleOfThirds = "rule_of_thirds"
        case goldenRatio = "golden_ratio"
        case balanced
        case cinematic
        case portrait
        case landscape
        case square
        case story
    }

    struct CropSuggestion {
        var rect: RectF
        var aspectRatio: (Int, Int)
        var strategy: CropStrategy
        var confidence: Double
        var scoreBreakdown: [String: Double] = [:]
        var metadata: [String: Double] = [:]
    }

    final class AutoFramer {

        var config: AutoFrameConfig
        var compositionAnalyzer: CompositionAnalyzer

        init(config: AutoFrameConfig = AutoFrameConfig(),
             compositionAnalyzer: CompositionAnalyzer = CompositionAnalyzer()) {
            self.config = config
            self.compositionAnalyzer = compositionAnalyzer
        }

        func suggestFrame(frame: UIImage, tracks: [Track]? = nil,
                          compositionAnalysis: CompositionAnalysis? = nil) -> [CropSuggestion] {
            let gray = FramedAI.gray(frame)
            let w = Double(gray.width)
            let h = Double(gray.height)

            let analysis: CompositionAnalysis
            if let compositionAnalysis {
                analysis = compositionAnalysis
            } else {
                let subjects = tracks?.map { $0.bbox }
                analysis = compositionAnalyzer.analyze(frame: frame, subjectRegions: subjects)
            }

            let subjects = (tracks ?? [])
                .filter { $0.state == .tracked || $0.state == .new }
                .map { $0.bbox }

            var suggestions: [CropSuggestion] = []
            for (aspectW, aspectH) in config.aspectRatios {
                let strategy = inferStrategy(aspectW, aspectH)
                if let crop = computeBestCrop(gray: gray, aspectW: aspectW, aspectH: aspectH,
                                              subjects: subjects, analysis: analysis, strategy: strategy,
                                              w: w, h: h) {
                    suggestions.append(crop)
                }
            }
            suggestions.sort { $0.confidence > $1.confidence }
            return suggestions
        }

        private func inferStrategy(_ aspectW: Int, _ aspectH: Int) -> CropStrategy {
            let ratio = Double(aspectW) / Double(aspectH)
            if abs(ratio - 9.0 / 16.0) < 0.05 { return .story }
            if abs(ratio - 16.0 / 9.0) < 0.05 { return .cinematic }
            if abs(ratio - 1.0) < 0.05 { return .square }
            if abs(ratio - 3.0 / 4.0) < 0.05 { return .portrait }
            if abs(ratio - 4.0 / 3.0) < 0.05 { return .landscape }
            return ratio > 1 ? .landscape : .portrait
        }

        private func computeBestCrop(gray: GrayImage, aspectW: Int, aspectH: Int,
                                     subjects: [RectF], analysis: CompositionAnalysis,
                                     strategy: CropStrategy, w: Double, h: Double) -> CropSuggestion? {
            let targetAspect = Double(aspectW) / Double(aspectH)
            let currentAspect = w / h

            var cropW: Double
            var cropH: Double
            if currentAspect > targetAspect {
                cropH = h
                cropW = h * targetAspect
            } else {
                cropW = w
                cropH = w / targetAspect
            }

            let minW = w * config.minCropRatio
            let minH = h * config.minCropRatio
            let maxW = w * config.maxCropRatio
            let maxH = h * config.maxCropRatio
            cropW = FramedAI.clamp(cropW, minW, maxW)
            cropH = FramedAI.clamp(cropH, minH, maxH)

            let candidates = generateCropCandidates(w: w, h: h, cropW: cropW, cropH: cropH,
                                                    subjects: subjects, analysis: analysis, strategy: strategy)
            guard let best = candidates.max(by: { $0.score < $1.score }) else { return nil }

            return CropSuggestion(
                rect: RectF(best.x / w, best.y / h, best.w / w, best.h / h),
                aspectRatio: (aspectW, aspectH),
                strategy: strategy,
                confidence: best.score,
                scoreBreakdown: best.breakdown,
                metadata: ["num_candidates": Double(candidates.count)]
            )
        }

        private struct Candidate {
            var x: Double
            var y: Double
            var w: Double
            var h: Double
            var score: Double
            var breakdown: [String: Double]
        }

        private func generateCropCandidates(w: Double, h: Double, cropW: Double, cropH: Double,
                                            subjects: [RectF], analysis: CompositionAnalysis,
                                            strategy: CropStrategy) -> [Candidate] {
            var candidates: [Candidate] = []
            let margin = min(w, h) * config.edgeMargin
            let stepX = max(1, (w - cropW) / 10)
            let stepY = max(1, (h - cropH) / 10)

            var y = margin
            while y <= h - cropH - margin + 1 {
                var x = margin
                while x <= w - cropW - margin + 1 {
                    let (score, breakdown) = scoreCrop(x: x, y: y, cropW: cropW, cropH: cropH,
                                                       w: w, h: h, subjects: subjects,
                                                       analysis: analysis, strategy: strategy)
                    candidates.append(Candidate(x: x, y: y, w: cropW, h: cropH,
                                                score: score, breakdown: breakdown))
                    x += stepX
                }
                y += stepY
            }
            return candidates
        }

        private func scoreCrop(x: Double, y: Double, cropW: Double, cropH: Double,
                               w: Double, h: Double, subjects: [RectF],
                               analysis: CompositionAnalysis,
                               strategy: CropStrategy) -> (score: Double, breakdown: [String: Double]) {
            let cropRect = RectF(x, y, cropW, cropH)
            let cropCenter = Point2D(x + cropW / 2, y + cropH / 2)
            var breakdown: [String: Double] = [:]
            var total = 0.0

            var subjectScore = 0.0
            for region in subjects {
                let subjectPx = RectF(region.x * w, region.y * h, region.width * w, region.height * h)
                var coverage = 0.0
                if let intersection = cropRect.intersection(subjectPx), subjectPx.area > 0 {
                    coverage = intersection.area / subjectPx.area
                }
                let distance = cropCenter.distance(to: subjectPx.center)
                let maxDistance = hypot(cropW, cropH) / 2
                let centerScore = 1.0 - FramedAI.clamp(distance / maxDistance, 0, 1)
                subjectScore = max(subjectScore, coverage * 0.7 + centerScore * 0.3)
            }
            breakdown["subject"] = subjectScore
            total += subjectScore * config.subjectWeight

            let compositionScore = scoreCompositionAlignment(cropRect, w: w, h: h, analysis: analysis)
            breakdown["composition"] = compositionScore
            total += compositionScore * config.compositionWeight

            let balanceScore = scoreBalance(analysis)
            breakdown["balance"] = balanceScore
            total += balanceScore * config.balanceWeight

            let strategyScore = scoreStrategy(cropCenter, w: w, h: h, strategy: strategy)
            breakdown["strategy"] = strategyScore
            total += strategyScore * 0.1

            let penalty = edgePenalty(x: x, y: y, cropW: cropW, cropH: cropH, w: w, h: h)
            breakdown["edge_penalty"] = -penalty
            total -= penalty * 0.1

            return (FramedAI.clamp(total, 0, 1), breakdown)
        }

        private func scoreCompositionAlignment(_ cropRect: RectF, w: Double, h: Double,
                                                analysis: CompositionAnalysis) -> Double {
            var thirdsScore = 0.0
            if analysis.ruleScores[.ruleOfThirds] != nil {
                let center = cropRect.center
                let powerPoints = [
                    Point2D(w / 3, h / 3), Point2D(2 * w / 3, h / 3),
                    Point2D(w / 3, 2 * h / 3), Point2D(2 * w / 3, 2 * h / 3)
                ]
                let minDistance = powerPoints.map { center.distance(to: $0) }.min() ?? 0
                thirdsScore = 1.0 - FramedAI.clamp(minDistance / (hypot(w, h) / 3), 0, 1)
            }
            let subjectScore = analysis.ruleScores[.subjectPosition]?.score ?? 0
            return (thirdsScore + subjectScore) / 2
        }

        private func scoreBalance(_ analysis: CompositionAnalysis) -> Double {
            analysis.ruleScores[.visualBalance]?.score ?? 0.5
        }

        private func scoreStrategy(_ center: Point2D, w: Double, h: Double, strategy: CropStrategy) -> Double {
            switch strategy {
            case .ruleOfThirds:
                let thirdW = w / 3, thirdH = h / 3
                let vDistance = min(abs(center.x - thirdW), abs(center.x - 2 * thirdW))
                let hDistance = min(abs(center.y - thirdH), abs(center.y - 2 * thirdH))
                return 1.0 - FramedAI.clamp(min(vDistance, hDistance) / (max(w, h) / 6), 0, 1)
            case .goldenRatio:
                let phi = 0.618
                let points = [
                    Point2D(w * phi, h * phi), Point2D(w * (1 - phi), h * phi),
                    Point2D(w * phi, h * (1 - phi)), Point2D(w * (1 - phi), h * (1 - phi))
                ]
                let minDistance = points.map { center.distance(to: $0) }.min() ?? 0
                return 1.0 - FramedAI.clamp(minDistance / (hypot(w, h) / 2), 0, 1)
            case .subjectCentered, .balanced:
                let distance = center.distance(to: Point2D(w / 2, h / 2))
                return 1.0 - FramedAI.clamp(distance / (hypot(w, h) / 2), 0, 1)
            case .cinematic:
                let targetX = center.x < w / 2 ? w * 0.4 : w * 0.6
                let distance = center.distance(to: Point2D(targetX, h * 0.5))
                return 1.0 - FramedAI.clamp(distance / (hypot(w, h) / 2), 0, 1)
            case .portrait:
                return 1.0 - FramedAI.clamp(center.y / (h * 0.6), 0, 1)
            case .landscape, .square, .story:
                return 0
            }
        }

        private func edgePenalty(x: Double, y: Double, cropW: Double, cropH: Double,
                                 w: Double, h: Double) -> Double {
            let margin = min(w, h) * config.edgeMargin
            guard margin > 0 else { return 0 }
            var penalties: [Double] = []
            if x < margin { penalties.append((margin - x) / margin) }
            if x + cropW > w - margin { penalties.append((x + cropW - (w - margin)) / margin) }
            if y < margin { penalties.append((margin - y) / margin) }
            if y + cropH > h - margin { penalties.append((y + cropH - (h - margin)) / margin) }
            return penalties.max() ?? 0
        }

        func bestCrop(frame: UIImage, tracks: [Track]? = nil,
                      aspectRatio: (Int, Int)? = nil) -> CropSuggestion? {
            let suggestions = suggestFrame(frame: frame, tracks: tracks)
            guard !suggestions.isEmpty else { return nil }
            if let aspectRatio {
                if let match = suggestions.first(where: { $0.aspectRatio == aspectRatio }) {
                    return match
                }
            }
            return suggestions[0]
        }

        func applyCrop(frame: UIImage, suggestion: CropSuggestion) -> UIImage {
            guard let cg = frame.cgImage else { return frame }
            let w = Double(cg.width), h = Double(cg.height)
            let rect = suggestion.rect
            var x1 = Int(rect.x * w), y1 = Int(rect.y * h)
            var x2 = Int((rect.x + rect.width) * w), y2 = Int((rect.y + rect.height) * h)
            x1 = Int(FramedAI.clamp(Double(x1), 0, w - 1))
            y1 = Int(FramedAI.clamp(Double(y1), 0, h - 1))
            x2 = Int(FramedAI.clamp(Double(x2), Double(x1 + 1), w))
            y2 = Int(FramedAI.clamp(Double(y2), Double(y1 + 1), h))
            guard let cropped = cg.cropping(to: CGRect(x: CGFloat(x1), y: CGFloat(y1),
                                                       width: CGFloat(x2 - x1), height: CGFloat(y2 - y1))) else {
                return frame
            }
            return UIImage(cgImage: cropped, scale: frame.scale, orientation: frame.imageOrientation)
        }

        func drawSuggestions(frame: UIImage, suggestions: [CropSuggestion], maxDraw: Int = 3) -> UIImage {
            let renderer = UIGraphicsImageRenderer(size: frame.size)
            return renderer.image { context in
                frame.draw(in: CGRect(origin: .zero, size: frame.size))
                let cg = context.cgContext
                let w = frame.size.width, h = frame.size.height
                let colors: [UIColor] = [.green, .yellow, .orange]
                for (i, suggestion) in suggestions.prefix(maxDraw).enumerated() {
                    let rect = CGRect(x: CGFloat(suggestion.rect.x) * w, y: CGFloat(suggestion.rect.y) * h,
                                      width: CGFloat(suggestion.rect.width) * w,
                                      height: CGFloat(suggestion.rect.height) * h)
                    cg.setStrokeColor(colors[i % colors.count].cgColor)
                    cg.setLineWidth(CGFloat(max(1, 3 - i)))
                    cg.stroke(rect)
                    let label = "\(suggestion.aspectRatio.0):\(suggestion.aspectRatio.1) \(String(format: "%.2f", suggestion.confidence))"
                    label.draw(at: CGPoint(x: rect.minX, y: max(0, rect.minY - 14)),
                               withAttributes: [.font: UIFont.systemFont(ofSize: 11),
                                                .foregroundColor: colors[i % colors.count]])
                }
            }
        }
    }
}
