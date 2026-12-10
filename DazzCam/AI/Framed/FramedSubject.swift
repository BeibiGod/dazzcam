import UIKit
import Vision

// MARK: - core/subject_tracker (port; MediaPipe -> Vision)

extension FramedAI {

    struct Keypoint {
        var x: Double
        var y: Double
        var confidence: Double
        var name: String = ""

        func point() -> Point2D { Point2D(x, y) }
    }

    enum TrackType: String {
        case face, pose, hand, object
    }

    enum TrackState: String {
        case new, tracked, lost, removed
    }

    final class Track {
        var id: Int
        var trackType: TrackType
        var bbox: RectF
        var keypoints: [Keypoint]
        var confidence: Double
        var state: TrackState
        var age: Int = 0
        var lostFrames: Int = 0
        var label: String = ""

        init(id: Int, trackType: TrackType, bbox: RectF, keypoints: [Keypoint],
             confidence: Double, state: TrackState = .new, label: String = "") {
            self.id = id
            self.trackType = trackType
            self.bbox = bbox
            self.keypoints = keypoints
            self.confidence = confidence
            self.state = state
            self.label = label
        }

        var center: Point2D { bbox.center }
    }

    // MARK: Kalman 2D (equivalente KalmanFilter2D de numpy)

    final class KalmanFilter2D {
        private var state: [Double] = [0, 0, 0, 0]
        private var covariance: [[Double]]
        private let processNoise: Double
        private let measurementNoise: Double
        private(set) var initialized = false

        init(processNoise: Double = 0.01, measurementNoise: Double = 0.1) {
            self.processNoise = processNoise
            self.measurementNoise = measurementNoise
            var p = [[Double]](repeating: [Double](repeating: 0, count: 4), count: 4)
            for i in 0..<4 { p[i][i] = 1000 }
            covariance = p
        }

        private var transition: [[Double]] {
            [[1, 0, 1, 0], [0, 1, 0, 1], [0, 0, 1, 0], [0, 0, 0, 1]]
        }

        private var processCovariance: [[Double]] {
            var q = [[Double]](repeating: [Double](repeating: 0, count: 4), count: 4)
            for i in 0..<4 { q[i][i] = processNoise }
            q[2][2] = processNoise * 10
            q[3][3] = processNoise * 10
            return q
        }

        private var measurementCovariance: [[Double]] {
            [[measurementNoise, 0], [0, measurementNoise]]
        }

        func predict() -> Point2D {
            guard initialized else { return Point2D(0, 0) }
            state = FramedAI.matrixVector(transition, state)
            let fpfT = FramedAI.matrixMultiply(FramedAI.matrixMultiply(transition, covariance),
                                              FramedAI.transpose(transition))
            covariance = FramedAI.matrixAdd(fpfT, processCovariance)
            return Point2D(state[0], state[1])
        }

        func update(_ measurement: Point2D) -> Point2D {
            if !initialized {
                state = [measurement.x, measurement.y, 0, 0]
                initialized = true
                return measurement
            }
            let h = [[1.0, 0, 0, 0], [0, 1.0, 0, 0]]
            let innovation = [measurement.x - state[0], measurement.y - state[1]]
            let hphT = FramedAI.matrixMultiply(FramedAI.matrixMultiply(h, covariance), FramedAI.transpose(h))
            let s = FramedAI.matrixAdd(hphT, measurementCovariance)
            let sInv = FramedAI.invert2x2(s)
            let k = FramedAI.matrixMultiply(FramedAI.matrixMultiply(covariance, FramedAI.transpose(h)), sInv)
            state = FramedAI.vectorAdd(state, FramedAI.matrixVector(k, innovation))
            let identity = FramedAI.identity(4)
            covariance = FramedAI.matrixMultiply(FramedAI.matrixSubtract(identity, FramedAI.matrixMultiply(k, h)), covariance)
            return Point2D(state[0], state[1])
        }

        var position: Point2D { Point2D(state[0], state[1]) }
        var velocity: Point2D { Point2D(state[2], state[3]) }
    }

    // MARK: tracker

    final class SubjectTracker {

        var config: TrackingConfig
        private var tracks: [Int: Track] = [:]
        private var nextId = 1
        private var frameCount = 0
        private var kalmanFilters: [Int: KalmanFilter2D] = [:]

        init(config: TrackingConfig = TrackingConfig()) {
            self.config = config
        }

        private struct Detection {
            var type: TrackType
            var bbox: RectF
            var confidence: Double
            var keypoints: [Keypoint]
            var label: String = ""
        }

        func update(frame: UIImage) -> [Track] {
            frameCount += 1
            var detections: [Detection] = []
            if let cg = frame.cgImage {
                let handler = VNImageRequestHandler(cgImage: cg, orientation: .up, options: [:])
                detections.append(contentsOf: faceDetections(handler))
                if config.enablePoseTracking {
                    detections.append(contentsOf: poseDetections(handler))
                }
                if config.enableHandTracking {
                    detections.append(contentsOf: handDetections(handler))
                }
            }

            associate(detections)
            updateTrackStates()

            let active = tracks.values.filter { $0.state == .tracked || $0.state == .new }
            if config.useKalmanSmoothing { applyKalmanSmoothing(Array(active)) }
            return Array(active)
        }

        // MARK: Vision detectors

        private func faceDetections(_ handler: VNImageRequestHandler) -> [Detection] {
            guard config.enableFaceTracking else { return [] }
            let request = VNDetectFaceLandmarksRequest()
            do { try handler.perform([request]) } catch { return [] }
            guard let results = request.results else { return [] }

            var out: [Detection] = []
            for face in results.prefix(config.maxNumFaces) {
                guard let bbox = face.boundingBox.normalizedTopLeft else { continue }
                var keypoints: [Keypoint] = []
                if let landmarks = face.landmarks {
                    func add(_ region: VNFaceLandmarkRegion2D?, name: String) {
                        guard let region else { return }
                        for point in region.normalizedPoints {
                            let x = face.boundingBox.minX + Double(point.x) * Double(face.boundingBox.width)
                            let y = face.boundingBox.minY + Double(point.y) * Double(face.boundingBox.height)
                            keypoints.append(Keypoint(x: x, y: 1 - y, confidence: 1, name: name))
                        }
                    }
                    add(landmarks.leftEye, name: "left_eye")
                    add(landmarks.rightEye, name: "right_eye")
                    add(landmarks.nose, name: "nose")
                    add(landmarks.outerLips, name: "mouth")
                }
                let confidence = Double(face.confidence)
                guard confidence >= config.minDetectionConfidence else { continue }
                out.append(Detection(type: .face, bbox: bbox, confidence: confidence, keypoints: keypoints))
            }
            return out
        }

        private func poseDetections(_ handler: VNImageRequestHandler) -> [Detection] {
            let request = VNDetectHumanBodyPoseRequest()
            do { try handler.perform([request]) } catch { return [] }
            guard let results = request.results else { return [] }

            var out: [Detection] = []
            for pose in results.prefix(config.maxNumPoses) {
                guard let points = try? pose.recognizedPoints(.all) else { continue }
                let visible = points.filter { $0.value.confidence > 0.1 }
                guard !visible.isEmpty else { continue }
                let xs = visible.map { Double($0.value.location.x) }
                let ys = visible.map { 1 - Double($0.value.location.y) }
                let minX = xs.min() ?? 0, maxX = xs.max() ?? 0
                let minY = ys.min() ?? 0, maxY = ys.max() ?? 0
                let bbox = RectF(minX, minY, max(0.01, maxX - minX), max(0.01, maxY - minY))
                let keypoints = visible.map {
                    Keypoint(x: Double($0.value.location.x), y: 1 - Double($0.value.location.y),
                             confidence: Double($0.value.confidence), name: $0.key.rawValue.rawValue)
                }
                let confidence = visible.map { Double($0.value.confidence) }.reduce(0, +) / Double(visible.count)
                out.append(Detection(type: .pose, bbox: bbox, confidence: confidence, keypoints: keypoints))
            }
            return out
        }

        private func handDetections(_ handler: VNImageRequestHandler) -> [Detection] {
            let request = VNDetectHumanHandPoseRequest()
            request.maximumHandCount = config.maxNumHands
            do { try handler.perform([request]) } catch { return [] }
            guard let results = request.results else { return [] }

            var out: [Detection] = []
            for hand in results.prefix(config.maxNumHands) {
                guard let points = try? hand.recognizedPoints(.all) else { continue }
                let visible = points.filter { $0.value.confidence > 0.1 }
                guard !visible.isEmpty else { continue }
                let xs = visible.map { Double($0.value.location.x) }
                let ys = visible.map { 1 - Double($0.value.location.y) }
                let minX = xs.min() ?? 0, maxX = xs.max() ?? 0
                let minY = ys.min() ?? 0, maxY = ys.max() ?? 0
                let bbox = RectF(minX, minY, max(0.01, maxX - minX), max(0.01, maxY - minY))
                let keypoints = visible.map {
                    Keypoint(x: Double($0.value.location.x), y: 1 - Double($0.value.location.y),
                             confidence: Double($0.value.confidence), name: $0.key.rawValue.rawValue)
                }
                out.append(Detection(type: .hand, bbox: bbox, confidence: 0.8, keypoints: keypoints))
            }
            return out
        }

        // MARK: asociacion

        private func associate(_ detections: [Detection]) {
            let trackList = Array(tracks.values)
            var matches: [(iou: Double, trackIndex: Int, detectionIndex: Int)] = []
            for (i, track) in trackList.enumerated() {
                for (j, detection) in detections.enumerated() {
                    let iou = track.bbox.iou(detection.bbox)
                    if iou > config.iouThreshold {
                        matches.append((iou, i, j))
                    }
                }
            }
            matches.sort { $0.iou > $1.iou }

            var matchedTracks = Set<Int>()
            var matchedDetections = Set<Int>()
            for match in matches where !matchedTracks.contains(match.trackIndex) && !matchedDetections.contains(match.detectionIndex) {
                matchedTracks.insert(match.trackIndex)
                matchedDetections.insert(match.detectionIndex)
                updateTrack(trackList[match.trackIndex], detection: detections[match.detectionIndex])
            }
            for (j, detection) in detections.enumerated() where !matchedDetections.contains(j) {
                createTrack(detection)
            }
            for (i, track) in trackList.enumerated() where !matchedTracks.contains(i) {
                track.lostFrames += 1
                track.state = .lost
            }
        }

        private func updateTrack(_ track: Track, detection: Detection) {
            let alpha = 0.7
            track.bbox = FramedAI.lerpRect(track.bbox, detection.bbox, alpha)
            track.keypoints = detection.keypoints
            track.confidence = detection.confidence
            track.lostFrames = 0
            track.age += 1
            track.state = .tracked
            if !detection.label.isEmpty { track.label = detection.label }
            kalmanFilters[track.id]?.update(track.center)
        }

        private func createTrack(_ detection: Detection) {
            let track = Track(id: nextId, trackType: detection.type, bbox: detection.bbox,
                              keypoints: detection.keypoints, confidence: detection.confidence,
                              state: .new, label: detection.label)
            nextId += 1
            tracks[track.id] = track
            if config.useKalmanSmoothing {
                let filter = KalmanFilter2D(processNoise: config.kalmanProcessNoise,
                                            measurementNoise: config.kalmanMeasurementNoise)
                _ = filter.update(track.center)
                kalmanFilters[track.id] = filter
            }
        }

        private func updateTrackStates() {
            var toRemove: [Int] = []
            for (id, track) in tracks {
                if track.state == .lost {
                    if track.lostFrames >= config.maxLostFrames {
                        track.state = .removed
                        toRemove.append(id)
                    }
                } else if track.state == .new {
                    if track.age >= config.minTrackLength { track.state = .tracked }
                }
            }
            for id in toRemove {
                tracks.removeValue(forKey: id)
                kalmanFilters.removeValue(forKey: id)
            }
        }

        private func applyKalmanSmoothing(_ active: [Track]) {
            for track in active {
                guard let filter = kalmanFilters[track.id] else { continue }
                let predicted = filter.predict()
                let alpha = 0.3
                let current = track.bbox.center
                let smoothed = Point2D(current.x * (1 - alpha) + predicted.x * alpha,
                                       current.y * (1 - alpha) + predicted.y * alpha)
                let dx = smoothed.x - current.x
                let dy = smoothed.y - current.y
                track.bbox = RectF(track.bbox.x + dx, track.bbox.y + dy, track.bbox.width, track.bbox.height)
            }
        }

        func track(_ id: Int) -> Track? { tracks[id] }

        func tracksByType(_ type: TrackType) -> [Track] {
            tracks.values.filter { $0.trackType == type }
        }

        func clear() {
            tracks.removeAll()
            kalmanFilters.removeAll()
            nextId = 1
            frameCount = 0
        }

        // MARK: dibujo

        func drawTracks(_ frame: UIImage, tracks: [Track], showKeypoints: Bool = true,
                        showIds: Bool = true, showBboxes: Bool = true) -> UIImage {
            let renderer = UIGraphicsImageRenderer(size: frame.size)
            return renderer.image { context in
                frame.draw(in: CGRect(origin: .zero, size: frame.size))
                let cg = context.cgContext
                let w = frame.size.width, h = frame.size.height
                for track in tracks {
                    let rect = CGRect(x: CGFloat(track.bbox.x) * w, y: CGFloat(track.bbox.y) * h,
                                      width: CGFloat(track.bbox.width) * w,
                                      height: CGFloat(track.bbox.height) * h)
                    cg.setStrokeColor((track.state == .tracked ? UIColor.green : UIColor.yellow).cgColor)
                    cg.setLineWidth(CGFloat(config.boxThickness))
                    if showBboxes { cg.stroke(rect) }
                    if showIds {
                        var label = "ID:\(track.id) \(track.trackType.rawValue)"
                        if !track.label.isEmpty { label += " \(track.label)" }
                        label += " \(String(format: "%.2f", track.confidence))"
                        label.draw(at: CGPoint(x: rect.minX, y: max(0, rect.minY - 14)),
                                   withAttributes: [.font: UIFont.systemFont(ofSize: 11),
                                                    .foregroundColor: UIColor.yellow])
                    }
                    if showKeypoints {
                        for kp in track.keypoints where kp.confidence > 0.5 {
                            let r: CGFloat = CGFloat(config.keypointRadius)
                            cg.setFillColor(UIColor.blue.cgColor)
                            cg.fillEllipse(in: CGRect(x: CGFloat(kp.x) * w - r, y: CGFloat(kp.y) * h - r,
                                                      width: r * 2, height: r * 2))
                        }
                    }
                }
            }
        }
    }

    // MARK: algebra lineal minima

    static func matrixMultiply(_ a: [[Double]], _ b: [[Double]]) -> [[Double]] {
        guard !a.isEmpty, !b.isEmpty else { return [] }
        let rows = a.count, cols = b[0].count, inner = b.count
        var out = [[Double]](repeating: [Double](repeating: 0, count: cols), count: rows)
        for i in 0..<rows {
            for j in 0..<cols {
                var sum = 0.0
                for k in 0..<inner { sum += a[i][k] * b[k][j] }
                out[i][j] = sum
            }
        }
        return out
    }

    static func matrixVector(_ a: [[Double]], _ v: [Double]) -> [Double] {
        a.map { row in row.enumerated().reduce(0) { $0 + $1.element * v[$1.offset] } }
    }

    static func matrixAdd(_ a: [[Double]], _ b: [[Double]]) -> [[Double]] {
        var out = a
        guard a.count == b.count else { return out }
        for i in 0..<a.count {
            for j in 0..<a[i].count where j < b[i].count {
                out[i][j] = a[i][j] + b[i][j]
            }
        }
        return out
    }

    static func matrixSubtract(_ a: [[Double]], _ b: [[Double]]) -> [[Double]] {
        var out = a
        guard a.count == b.count else { return out }
        for i in 0..<a.count {
            for j in 0..<a[i].count where j < b[i].count {
                out[i][j] = a[i][j] - b[i][j]
            }
        }
        return out
    }

    static func transpose(_ a: [[Double]]) -> [[Double]] {
        guard !a.isEmpty else { return [] }
        return (0..<a[0].count).map { j in a.map { $0[j] } }
    }

    static func identity(_ n: Int) -> [[Double]] {
        var out = [[Double]](repeating: [Double](repeating: 0, count: n), count: n)
        for i in 0..<n { out[i][i] = 1 }
        return out
    }

    static func vectorAdd(_ a: [Double], _ b: [Double]) -> [Double] {
        zip(a, b).map { $0 + $1 }
    }

    static func invert2x2(_ m: [[Double]]) -> [[Double]] {
        guard m.count == 2, m[0].count == 2 else { return m }
        let det = m[0][0] * m[1][1] - m[0][1] * m[1][0]
        guard abs(det) > 1e-12 else { return identity(2) }
        return [[m[1][1] / det, -m[0][1] / det], [-m[1][0] / det, m[0][0] / det]]
    }
}

private extension CGRect {
    /// Vision usa origen abajo-izquierda; se convierte a 0-1 arriba-izquierda.
    var normalizedTopLeft: FramedAI.RectF? {
        guard width > 0, height > 0 else { return nil }
        return FramedAI.RectF(Double(minX), Double(1 - maxY), Double(width), Double(height))
    }
}
