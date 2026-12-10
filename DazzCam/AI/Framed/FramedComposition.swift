import UIKit

// MARK: - core/composition_analyzer (port)

extension FramedAI {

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
        var gridOverlay: UIImage?
        var metadata: [String: Double] = [:]
    }

    final class CompositionAnalyzer {

        var config: CompositionConfig
        private(set) var lastAnalysis: CompositionAnalysis?

        init(config: CompositionConfig = CompositionConfig()) {
            self.config = config
        }

        func analyze(frame: UIImage, subjectRegions: [RectF]? = nil) -> CompositionAnalysis {
            let gray = FramedAI.gray(frame)
            let w = Double(gray.width)
            let h = Double(gray.height)
            var ruleScores: [CompositionRule: CompositionScore] = [:]

            if config.ruleOfThirdsWeight > 0 {
                ruleScores[.ruleOfThirds] = analyzeRuleOfThirds(gray, subjects: subjectRegions, w: w, h: h)
            }
            if config.enableLeadingLines && config.leadingLinesWeight > 0 {
                ruleScores[.leadingLines] = analyzeLeadingLines(gray, w: w, h: h)
            }
            if config.enableBalanceAnalysis && config.visualBalanceWeight > 0 {
                ruleScores[.visualBalance] = analyzeVisualBalance(gray, subjects: subjectRegions, w: w, h: h)
            }
            if config.subjectPositionWeight > 0, let subjects = subjectRegions, !subjects.isEmpty {
                ruleScores[.subjectPosition] = analyzeSubjectPosition(subjects, w: w, h: h)
            }

            let overall = calculateOverallScore(ruleScores)
            let analysis = CompositionAnalysis(
                overallScore: overall,
                ruleScores: ruleScores,
                suggestedCrops: suggestCrops(gray: gray, subjects: subjectRegions, w: w, h: h),
                gridOverlay: config.showGrid ? createGridOverlay(w: Int(w), h: Int(h), scale: frame.scale) : nil,
                metadata: ["frame_width": w, "frame_height": h,
                           "num_subjects": Double(subjectRegions?.count ?? 0)]
            )
            lastAnalysis = analysis
            return analysis
        }

        // MARK: rule of thirds

        private func analyzeRuleOfThirds(_ gray: GrayImage, subjects: [RectF]?, w: Double, h: Double) -> CompositionScore {
            let thirdW = w / 3, thirdH = h / 3
            let powerPoints = [
                Point2D(thirdW, thirdH), Point2D(2 * thirdW, thirdH),
                Point2D(thirdW, 2 * thirdH), Point2D(2 * thirdW, 2 * thirdH)
            ]
            let vLines = [thirdW, 2 * thirdW]
            let hLines = [thirdH, 2 * thirdH]

            var score = 0.0
            var details: [String: Double] = [:]
            var regions: [RectF] = []
            regions.append(contentsOf: vLines.map { RectF($0 - 1, 0, 2, h) })
            regions.append(contentsOf: hLines.map { RectF(0, $0 - 1, w, 2) })

            if let subjects, !subjects.isEmpty {
                var aligned = 0
                for region in subjects {
                    let center = region.center
                    let minDist = powerPoints.map { center.distance(to: $0) }.min() ?? 0
                    let maxDist = hypot(w, h) / 6
                    let proximity = 1.0 - FramedAI.clamp(minDist / maxDist, 0, 1)
                    let vDist = vLines.map { abs(center.x - $0) }.min() ?? 0
                    let hDist = hLines.map { abs(center.y - $0) }.min() ?? 0
                    let lineScore = 1.0 - FramedAI.clamp(min(vDist, hDist) / (max(w, h) / 6), 0, 1)
                    let subjectScore = max(proximity, lineScore * 0.7)
                    if subjectScore > 0.5 { aligned += 1 }
                }
                details["aligned_subjects"] = Double(aligned)
                score = min(1.0, Double(aligned) / max(1.0, Double(subjects.count)) * 1.2)
            } else {
                score = analyzeSaliencyThirds(gray, powerPoints: powerPoints, vLines: vLines, hLines: hLines)
            }

            return CompositionScore(rule: .ruleOfThirds, score: score, details: details, regions: regions)
        }

        private func analyzeSaliencyThirds(_ gray: GrayImage, powerPoints: [Point2D],
                                           vLines: [Double], hLines: [Double]) -> Double {
            let (magnitude, _, _) = gray.sobel()
            let maxMagnitude = magnitude.max() ?? 0
            guard maxMagnitude > 0 else { return 0 }
            var scores: [Double] = []
            for pp in powerPoints {
                let x = Int(FramedAI.clamp(pp.x, 0, Double(gray.width - 1)))
                let y = Int(FramedAI.clamp(pp.y, 0, Double(gray.height - 1)))
                scores.append(magnitude[y * gray.width + x] / maxMagnitude)
            }
            for vl in vLines {
                let x = Int(FramedAI.clamp(vl, 0, Double(gray.width - 1)))
                var maxV = 0.0
                for y in 0..<gray.height { maxV = max(maxV, magnitude[y * gray.width + x]) }
                scores.append(maxV / maxMagnitude)
            }
            for hl in hLines {
                let y = Int(FramedAI.clamp(hl, 0, Double(gray.height - 1)))
                var maxV = 0.0
                for x in 0..<gray.width { maxV = max(maxV, magnitude[y * gray.width + x]) }
                scores.append(maxV / maxMagnitude)
            }
            return scores.isEmpty ? 0 : scores.reduce(0, +) / Double(scores.count)
        }

        // MARK: leading lines

        private func analyzeLeadingLines(_ gray: GrayImage, w: Double, h: Double) -> CompositionScore {
            let lines = FramedAI.detectLines(gray,
                                             cannyLow: config.cannyLowThreshold,
                                             cannyHigh: config.cannyHighThreshold,
                                             threshold: 50,
                                             minLineLength: config.minLineLength,
                                             maxLineGap: config.maxLineGap)
            var details: [String: Double] = ["num_lines": Double(lines.count)]
            var score = 0.0
            if !lines.isEmpty {
                var vectors: [(x: Double, y: Double)] = []
                for line in lines {
                    let length = max(line.length, 1e-6)
                    vectors.append((x: (line.x2 - line.x1) / length,
                                    y: (line.y2 - line.y1) / length))
                }
                let convergence = checkLineConvergence(lines, w: w, h: h)
                let direction = checkDirectionalConsistency(vectors)
                score = (convergence + direction) / 2
                details["convergence_score"] = convergence
                details["direction_score"] = direction
            }
            let regions = lines.prefix(10).map {
                RectF($0.x1, $0.y1, $0.x2 - $0.x1, $0.y2 - $0.y1)
            }
            return CompositionScore(rule: .leadingLines, score: score,
                                    details: details, regions: Array(regions))
        }

        private func checkLineConvergence(_ lines: [LineSegment], w: Double, h: Double) -> Double {
            guard lines.count >= 2 else { return 0 }
            var intersections: [Point2D] = []
            let limit = min(lines.count, 10)
            for i in 0..<limit {
                for j in (i + 1)..<limit {
                    let a = lines[i], b = lines[j]
                    let denom = (a.x1 - a.x2) * (b.y1 - b.y2) - (a.y1 - a.y2) * (b.x1 - b.x2)
                    if abs(denom) < 1e-6 { continue }
                    let px = ((a.x1 * a.y2 - a.y1 * a.x2) * (b.x1 - b.x2)
                              - (a.x1 - a.x2) * (b.x1 * b.y2 - b.y1 * b.x2)) / denom
                    let py = ((a.x1 * a.y2 - a.y1 * a.x2) * (b.y1 - b.y2)
                              - (a.y1 - a.y2) * (b.x1 * b.y2 - b.y1 * b.x2)) / denom
                    if px > -w, px < 2 * w, py > -h, py < 2 * h {
                        intersections.append(Point2D(px, py))
                    }
                }
            }
            guard !intersections.isEmpty else { return 0 }
            var clusters: [(center: Point2D, count: Int)] = []
            for pt in intersections {
                if let index = clusters.firstIndex(where: { $0.center.distance(to: pt) < max(w, h) * 0.1 }) {
                    clusters[index].count += 1
                } else {
                    clusters.append((pt, 1))
                }
            }
            let maxCluster = clusters.map { $0.count }.max() ?? 0
            return min(1.0, Double(maxCluster) / 5.0)
        }

        private func checkDirectionalConsistency(_ vectors: [(x: Double, y: Double)]) -> Double {
            guard vectors.count >= 2 else { return 0 }
            let sumX = vectors.reduce(0) { $0 + $1.x }
            let sumY = vectors.reduce(0) { $0 + $1.y }
            let avgLength = hypot(sumX, sumY) / Double(vectors.count)
            return min(1.0, avgLength * 2)
        }

        // MARK: visual balance

        private func analyzeVisualBalance(_ gray: GrayImage, subjects: [RectF]?, w: Double, h: Double) -> CompositionScore {
            let divisions = max(2, config.balanceGridDivisions)
            let cellW = w / Double(divisions)
            let cellH = h / Double(divisions)
            var weights = [[Double]](repeating: [Double](repeating: 0, count: divisions), count: divisions)

            let (magnitude, _, _) = gray.sobel()
            let maxMagnitude = magnitude.max() ?? 0
            for j in 0..<divisions {
                for i in 0..<divisions {
                    let x1 = Int(Double(i) * cellW)
                    let y1 = Int(Double(j) * cellH)
                    let x2 = min(gray.width, Int(Double(i + 1) * cellW))
                    let y2 = min(gray.height, Int(Double(j + 1) * cellH))
                    guard x2 > x1, y2 > y1, maxMagnitude > 0 else { continue }
                    var sum = 0.0
                    for y in y1..<y2 {
                        for x in x1..<x2 {
                            sum += magnitude[y * gray.width + x] / maxMagnitude
                        }
                    }
                    weights[j][i] = sum / Double((x2 - x1) * (y2 - y1))
                }
            }

            if let subjects {
                for region in subjects {
                    let ix = Int(FramedAI.clamp(region.center.x / cellW, 0, Double(divisions - 1)))
                    let iy = Int(FramedAI.clamp(region.center.y / cellH, 0, Double(divisions - 1)))
                    weights[iy][ix] += 1.0
                }
            }

            let maxWeight = weights.flatMap { $0 }.max() ?? 0
            if maxWeight > 0 {
                for j in 0..<divisions {
                    for i in 0..<divisions { weights[j][i] /= maxWeight }
                }
            }

            let half = divisions / 2
            var left = 0.0, right = 0.0, top = 0.0, bottom = 0.0
            var quads = [0.0, 0.0, 0.0, 0.0]
            for j in 0..<divisions {
                for i in 0..<divisions {
                    let v = weights[j][i]
                    if i < half { left += v } else { right += v }
                    if j < half { top += v } else { bottom += v }
                    let q = (j < half ? 0 : 2) + (i < half ? 0 : 1)
                    quads[q] += v
                }
            }
            let lr = 1.0 - abs(left - right) / max(left + right, 1e-6)
            let tb = 1.0 - abs(top - bottom) / max(top + bottom, 1e-6)
            let quad = 1.0 - ((quads.max() ?? 0) - (quads.min() ?? 0)) / max(quads.reduce(0, +), 1e-6)
            let overall = (lr + tb + quad) / 3

            return CompositionScore(rule: .visualBalance, score: overall, details: [
                "left_right_balance": lr,
                "top_bottom_balance": tb,
                "quadrant_balance": quad
            ])
        }

        // MARK: subject position

        private func analyzeSubjectPosition(_ subjects: [RectF], w: Double, h: Double) -> CompositionScore {
            let powerPoints = [
                Point2D(w / 3, h / 3), Point2D(2 * w / 3, h / 3),
                Point2D(w / 3, 2 * h / 3), Point2D(2 * w / 3, 2 * h / 3)
            ]
            var scores: [Double] = []
            for region in subjects {
                let center = region.center
                let best = powerPoints.map { center.distance(to: $0) }.min() ?? 0
                scores.append(1.0 - FramedAI.clamp(best / (hypot(w, h) / 3), 0, 1))
            }
            let average = scores.isEmpty ? 0.5 : scores.reduce(0, +) / Double(scores.count)
            return CompositionScore(rule: .subjectPosition, score: average,
                                    details: ["num_subjects": Double(subjects.count)],
                                    regions: subjects)
        }

        // MARK: overall + crops

        private func calculateOverallScore(_ ruleScores: [CompositionRule: CompositionScore]) -> Double {
            let weights: [CompositionRule: Double] = [
                .ruleOfThirds: config.ruleOfThirdsWeight,
                .leadingLines: config.leadingLinesWeight,
                .visualBalance: config.visualBalanceWeight,
                .subjectPosition: config.subjectPositionWeight
            ]
            var totalWeight = 0.0
            var weightedSum = 0.0
            for (rule, score) in ruleScores {
                let weight = weights[rule] ?? 0
                if weight > 0 {
                    weightedSum += score.score * weight
                    totalWeight += weight
                }
            }
            return totalWeight > 0 ? weightedSum / totalWeight : 0.5
        }

        private func suggestCrops(gray: GrayImage, subjects: [RectF]?, w: Double, h: Double) -> [(rect: RectF, confidence: Double)] {
            var suggestions: [(rect: RectF, confidence: Double)] = []
            if let subjects, !subjects.isEmpty {
                let minX = subjects.map { $0.x }.min() ?? 0
                let minY = subjects.map { $0.y }.min() ?? 0
                let maxX = subjects.map { $0.right }.max() ?? w
                let maxY = subjects.map { $0.bottom }.max() ?? h
                let all = RectF(minX, minY, maxX - minX, maxY - minY)
                let thirdW = w / 3, thirdH = h / 3
                let snapX = (all.center.x / thirdW).rounded() * thirdW
                let snapY = (all.center.y / thirdH).rounded() * thirdH
                let cropW = min(all.width * 2, w * 0.8)
                let cropH = min(all.height * 2, h * 0.8)
                suggestions.append((RectF(FramedAI.clamp(snapX - cropW / 2, 0, w - cropW),
                                          FramedAI.clamp(snapY - cropH / 2, 0, h - cropH),
                                          cropW, cropH), 0.8))
            }
            suggestions.append((RectF(w * 0.1, h * 0.1, w * 0.8, h * 0.8), 0.5))
            return suggestions
        }

        // MARK: overlay + debug draw

        func createGridOverlay(w: Int, h: Int, scale: CGFloat = 1) -> UIImage {
            let size = CGSize(width: CGFloat(w), height: CGFloat(h))
            let format = UIGraphicsImageRendererFormat.default()
            format.scale = scale
            format.opaque = false
            let renderer = UIGraphicsImageRenderer(size: size, format: format)
            return renderer.image { context in
                let cg = context.cgContext
                let color = UIColor(red: CGFloat(config.gridColor.0 / 255),
                                    green: CGFloat(config.gridColor.1 / 255),
                                    blue: CGFloat(config.gridColor.2 / 255),
                                    alpha: CGFloat(config.gridAlpha))
                cg.setStrokeColor(color.cgColor)
                cg.setLineWidth(CGFloat(config.gridLineThickness))
                for x in [CGFloat(w) / 3, CGFloat(w) * 2 / 3] {
                    cg.move(to: CGPoint(x: x, y: 0))
                    cg.addLine(to: CGPoint(x: x, y: CGFloat(h)))
                }
                for y in [CGFloat(h) / 3, CGFloat(h) * 2 / 3] {
                    cg.move(to: CGPoint(x: 0, y: y))
                    cg.addLine(to: CGPoint(x: CGFloat(w), y: y))
                }
                cg.strokePath()
            }
        }

        func drawAnalysis(frame: UIImage, analysis: CompositionAnalysis) -> UIImage {
            let renderer = UIGraphicsImageRenderer(size: frame.size)
            let size = frame.size
            let gw = max(1.0, analysis.metadata["frame_width"] ?? 1)
            let gh = max(1.0, analysis.metadata["frame_height"] ?? 1)
            let kx = Double(size.width) / gw
            let ky = Double(size.height) / gh
            return renderer.image { context in
                frame.draw(in: CGRect(origin: .zero, size: size))
                if let overlay = analysis.gridOverlay {
                    overlay.draw(in: CGRect(origin: .zero, size: size))
                }
                let cg = context.cgContext
                if let subjects = analysis.ruleScores[.subjectPosition] {
                    cg.setLineWidth(2)
                    cg.setStrokeColor(UIColor.green.cgColor)
                    for region in subjects.regions {
                        cg.stroke(CGRect(x: CGFloat(region.x * kx), y: CGFloat(region.y * ky),
                                         width: CGFloat(region.width * kx), height: CGFloat(region.height * ky)))
                    }
                }
                if let lines = analysis.ruleScores[.leadingLines] {
                    cg.setStrokeColor(UIColor.cyan.cgColor)
                    cg.setLineWidth(1)
                    for region in lines.regions.prefix(5) {
                        cg.move(to: CGPoint(x: CGFloat(region.x * kx), y: CGFloat(region.y * ky)))
                        cg.addLine(to: CGPoint(x: CGFloat(region.right * kx), y: CGFloat(region.bottom * ky)))
                    }
                    cg.strokePath()
                }
                let text = "Composition: \(String(format: "%.2f", analysis.overallScore))"
                let attributes: [NSAttributedString.Key: Any] = [
                    .font: UIFont.boldSystemFont(ofSize: 16),
                    .foregroundColor: UIColor.yellow
                ]
                text.draw(at: CGPoint(x: 10, y: 10), withAttributes: attributes)
            }
        }
    }
}
