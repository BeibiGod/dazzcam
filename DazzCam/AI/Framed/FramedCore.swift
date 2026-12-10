import CoreImage
import CoreImage.CIFilterBuiltins
import UIKit

/// Port a Swift de `framed_ai_core` (Python/OpenCV/MediaPipe).
/// Todo vive bajo el namespace `FramedAI` para no chocar con tipos de la app.
/// Las piezas que en Python usaban OpenCV se resuelven con CoreImage / CoreGraphics
/// y los detectores con Vision (sustituto de MediaPipe).
enum FramedAI {
    static let context = CIContext(options: [.useSoftwareRenderer: false])
    static let defaultConfig = AppConfig()
}

// MARK: - utils/math_utils

extension FramedAI {

    static func clamp(_ value: Double, _ lo: Double, _ hi: Double) -> Double {
        max(lo, min(hi, value))
    }

    static func lerp(_ a: Double, _ b: Double, _ t: Double) -> Double {
        a + (b - a) * t
    }

    struct Point2D: Equatable {
        var x: Double
        var y: Double

        init(_ x: Double, _ y: Double) {
            self.x = x
            self.y = y
        }

        func distance(to other: Point2D) -> Double {
            ((x - other.x) * (x - other.x) + (y - other.y) * (y - other.y)).squareRoot()
        }
    }

    struct RectF: Equatable {
        var x: Double
        var y: Double
        var width: Double
        var height: Double

        init(_ x: Double, _ y: Double, _ width: Double, _ height: Double) {
            self.x = x
            self.y = y
            self.width = width
            self.height = height
        }

        var center: Point2D { Point2D(x + width / 2, y + height / 2) }
        var area: Double { width * height }
        var right: Double { x + width }
        var bottom: Double { y + height }

        func intersection(_ other: RectF) -> RectF? {
            let x1 = max(x, other.x)
            let y1 = max(y, other.y)
            let x2 = min(right, other.right)
            let y2 = min(bottom, other.bottom)
            guard x2 > x1, y2 > y1 else { return nil }
            return RectF(x1, y1, x2 - x1, y2 - y1)
        }

        func iou(_ other: RectF) -> Double {
            guard let inter = intersection(other) else { return 0 }
            let union = area + other.area - inter.area
            return union > 0 ? inter.area / union : 0
        }
    }

    static func lerpPoint(_ a: Point2D, _ b: Point2D, _ t: Double) -> Point2D {
        Point2D(lerp(a.x, b.x, t), lerp(a.y, b.y, t))
    }

    static func lerpRect(_ a: RectF, _ b: RectF, _ t: Double) -> RectF {
        RectF(lerp(a.x, b.x, t), lerp(a.y, b.y, t),
              lerp(a.width, b.width, t), lerp(a.height, b.height, t))
    }
}

// MARK: - utils/image_utils (equivalente OpenCV sobre CoreImage)

extension FramedAI {

    /// Imagen en escala de grises 0-1, reducida para analisis (como `ensure_gray`).
    struct GrayImage {
        var width: Int
        var height: Int
        var pixels: [Double]

        var isEmpty: Bool { width <= 0 || height <= 0 || pixels.isEmpty }

        func pixel(_ x: Int, _ y: Int) -> Double {
            guard x >= 0, y >= 0, x < width, y < height else { return 0 }
            return pixels[y * width + x]
        }

        var mean: Double {
            pixels.isEmpty ? 0 : pixels.reduce(0, +) / Double(pixels.count)
        }

        /// Desviacion estandar (equivalente `np.std`).
        var std: Double {
            guard !pixels.isEmpty else { return 0 }
            let m = mean
            let variance = pixels.reduce(0) { $0 + ($1 - m) * ($1 - m) } / Double(pixels.count)
            return variance.squareRoot()
        }

        func minMax() -> (min: Double, max: Double) {
            guard let first = pixels.first else { return (0, 0) }
            var lo = first, hi = first
            for v in pixels {
                if v < lo { lo = v }
                if v > hi { hi = v }
            }
            return (lo, hi)
        }

        /// Histograma de 256 bins normalizado.
        func histogram(weights: [Double]? = nil) -> [Double] {
            var hist = [Double](repeating: 0, count: 256)
            for (i, v) in pixels.enumerated() {
                let bin = min(255, max(0, Int(v * 255)))
                hist[bin] += weights != nil ? weights![i] : 1
            }
            let total = hist.reduce(0, +)
            if total > 0 {
                for i in hist.indices { hist[i] /= total }
            }
            return hist
        }

        /// Percentil al estilo `np.percentile` (interpolacion lineal).
        func percentile(_ p: Double) -> Double {
            guard !pixels.isEmpty else { return 0 }
            let sorted = pixels.sorted()
            let k = clamp(p / 100, 0, 1) * Double(sorted.count - 1)
            let lo = Int(k.rounded(.down))
            let hi = min(lo + 1, sorted.count - 1)
            let t = k - Double(lo)
            return sorted[lo] * (1 - t) + sorted[hi] * t
        }

        /// Gradiente Sobel (equivalente `cv2.Sobel` ksize=3).
        func sobel() -> (magnitude: [Double], gradX: [Double], gradY: [Double]) {
            var gx = [Double](repeating: 0, count: pixels.count)
            var gy = [Double](repeating: 0, count: pixels.count)
            var mag = [Double](repeating: 0, count: pixels.count)
            guard width > 2, height > 2 else { return (mag, gx, gy) }
            for y in 1..<(height - 1) {
                for x in 1..<(width - 1) {
                    let tl = pixel(x - 1, y - 1), tc = pixel(x, y - 1), tr = pixel(x + 1, y - 1)
                    let ml = pixel(x - 1, y), mr = pixel(x + 1, y)
                    let bl = pixel(x - 1, y + 1), bc = pixel(x, y + 1), br = pixel(x + 1, y + 1)
                    let dx = (tr + 2 * mr + br) - (tl + 2 * ml + bl)
                    let dy = (bl + 2 * bc + br) - (tl + 2 * tc + tr)
                    let i = y * width + x
                    gx[i] = dx
                    gy[i] = dy
                    mag[i] = (dx * dx + dy * dy).squareRoot()
                }
            }
            return (mag, gx, gy)
        }

        func cropped(x: Int, y: Int, width cw: Int, height ch: Int) -> GrayImage {
            var out = [Double](repeating: 0, count: max(0, cw) * max(0, ch))
            guard cw > 0, ch > 0 else { return GrayImage(width: 0, height: 0, pixels: []) }
            for j in 0..<ch {
                for i in 0..<cw {
                    out[j * cw + i] = pixel(x + i, y + j)
                }
            }
            return GrayImage(width: cw, height: ch, pixels: out)
        }
    }

    /// Muestra RGB normalizada 0-1.
    struct RGBSample {
        var r: Double
        var g: Double
        var b: Double
    }

    /// Convierte UIImage a GrayImage reducida (analisis rapido, 0-1).
    static func gray(_ image: UIImage, maxDimension: Int = 480) -> GrayImage {
        guard let cg = image.cgImage else { return GrayImage(width: 0, height: 0, pixels: []) }
        let factor = min(1.0, Double(maxDimension) / Double(max(cg.width, cg.height)))
        let w = max(1, Int(Double(cg.width) * factor))
        let h = max(1, Int(Double(cg.height) * factor))
        var raw = [UInt8](repeating: 0, count: w * h)
        let space = CGColorSpaceCreateDeviceGray()
        raw.withUnsafeMutableBytes { buffer in
            guard let ctx = CGContext(data: buffer.baseAddress, width: w, height: h,
                                      bitsPerComponent: 8, bytesPerRow: w, space: space,
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return }
            ctx.interpolationQuality = .medium
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: CGFloat(w), height: CGFloat(h)))
        }
        return GrayImage(width: w, height: h, pixels: raw.map { Double($0) / 255.0 })
    }

    /// Muestrea pixeles RGB (0-1) en rejilla; `step` 1 = todos.
    static func rgbSamples(_ image: UIImage, maxDimension: Int = 320) -> [RGBSample] {
        guard let cg = image.cgImage else { return [] }
        let factor = min(1.0, Double(maxDimension) / Double(max(cg.width, cg.height)))
        let w = max(1, Int(Double(cg.width) * factor))
        let h = max(1, Int(Double(cg.height) * factor))
        var raw = [UInt8](repeating: 0, count: w * h * 4)
        let space = CGColorSpaceCreateDeviceRGB()
        raw.withUnsafeMutableBytes { buffer in
            guard let ctx = CGContext(data: buffer.baseAddress, width: w, height: h,
                                      bitsPerComponent: 8, bytesPerRow: w * 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
            ctx.interpolationQuality = .medium
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: CGFloat(w), height: CGFloat(h)))
        }
        var samples: [RGBSample] = []
        samples.reserveCapacity(w * h)
        for i in stride(from: 0, to: raw.count, by: 4) {
            samples.append(RGBSample(r: Double(raw[i]) / 255.0,
                                     g: Double(raw[i + 1]) / 255.0,
                                     b: Double(raw[i + 2]) / 255.0))
        }
        return samples
    }

    static func ensureGray(_ image: UIImage) -> UIImage {
        guard let ci = CIImage(image: image) else { return image }
        let mono = ci.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: 0.299, y: 0.587, z: 0.114, w: 0),
            "inputGVector": CIVector(x: 0.299, y: 0.587, z: 0.114, w: 0),
            "inputBVector": CIVector(x: 0.299, y: 0.587, z: 0.114, w: 0),
            "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
            "inputBiasVector": CIVector(x: 0, y: 0, z: 0, w: 0)
        ])
        return render(mono, fallback: image)
    }

    static func ensureColor(_ image: UIImage) -> UIImage { image }

    // MARK: espacio lineal (equivalente to_linear/to_srgb)

    static func toLinear(_ ci: CIImage) -> CIImage {
        // shortcut: gamma 2.2 como aproximacion de sRGB lineal, subir a LUT exacta si se nota.
        ci.applyingFilter("CIGammaAdjust", parameters: ["inputPower": 2.2])
    }

    static func toSRGB(_ ci: CIImage) -> CIImage {
        ci.applyingFilter("CIGammaAdjust", parameters: ["inputPower": 1.0 / 2.2])
    }

    // MARK: matriz de color y curva de tono

    static func applyColorMatrix(_ ci: CIImage, matrix: [[Double]], offset: [Double]) -> CIImage {
        let m = matrix.count == 3 ? matrix : [[1, 0, 0], [0, 1, 0], [0, 0, 1]]
        let o = offset.count == 3 ? offset : [0, 0, 0]
        return ci.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: CGFloat(m[0][0]), y: CGFloat(m[0][1]), z: CGFloat(m[0][2]), w: 0),
            "inputGVector": CIVector(x: CGFloat(m[1][0]), y: CGFloat(m[1][1]), z: CGFloat(m[1][2]), w: 0),
            "inputBVector": CIVector(x: CGFloat(m[2][0]), y: CGFloat(m[2][1]), z: CGFloat(m[2][2]), w: 0),
            "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
            "inputBiasVector": CIVector(x: CGFloat(o[0]), y: CGFloat(o[1]), z: CGFloat(o[2]), w: 0)
        ])
    }

    static func applyToneCurve(_ ci: CIImage, points: [(Double, Double)], strength: Double) -> CIImage {
        let sorted = points.sorted { $0.0 < $1.0 }
        func sample(_ x: Double) -> Double {
            guard !sorted.isEmpty else { return x }
            if x <= sorted[0].0 { return sorted[0].1 }
            if x >= sorted[sorted.count - 1].0 { return sorted[sorted.count - 1].1 }
            for i in 1..<sorted.count where sorted[i].0 >= x {
                let (x0, y0) = sorted[i - 1]
                let (x1, y1) = sorted[i]
                let t = x1 > x0 ? (x - x0) / (x1 - x0) : 0
                let y = y0 + (y1 - y0) * t
                return FramedAI.lerp(x, y, strength)
            }
            return x
        }
        // CIToneCurve usa 5 puntos; se muestrean de la curva original.
        let xs = [0.0, 0.25, 0.5, 0.75, 1.0]
        let ys = xs.map { sample($0) }
        var params: [String: Any] = [:]
        for i in 0..<5 {
            params["inputPoint\(i)"] = CIVector(x: CGFloat(xs[i]), y: CGFloat(ys[i]))
        }
        return ci.applyingFilter("CIToneCurve", parameters: params)
    }

    // MARK: efectos (grano, halacion, fugas, vineta)

    static func applyFilmGrain(_ ci: CIImage, strength: Double, size: Double, iso: Int, seed: Int?) -> CIImage {
        guard strength > 0, let noise = CIFilter(name: "CIRandomGenerator")?.outputImage else { return ci }
        _ = iso
        _ = seed
        let scale = max(0.5, size)
        let zoomed = noise.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let alpha = min(1.0, strength * 1.6)
        let grain = zoomed.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: 0.45, y: 0.45, z: 0.45, w: 0),
            "inputGVector": CIVector(x: 0.45, y: 0.45, z: 0.45, w: 0),
            "inputBVector": CIVector(x: 0.45, y: 0.45, z: 0.45, w: 0),
            "inputAVector": CIVector(x: 0, y: 0, z: 0, w: alpha),
            "inputBiasVector": CIVector(x: 0, y: 0, z: 0, w: 0)
        ]).cropped(to: ci.extent)
        return grain.composited(over: ci).cropped(to: ci.extent)
    }

    static func applyHalation(_ ci: CIImage, strength: Double, threshold: Double, radius: Double) -> CIImage {
        guard strength > 0 else { return ci }
        let bright = ci
            .applyingFilter("CIColorControls", parameters: [
                kCIInputSaturationKey: 0,
                kCIInputContrastKey: 2.5,
                kCIInputBrightnessKey: -(1.0 - threshold) * 1.6
            ])
            .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: max(1, radius / 4)])
            .cropped(to: ci.extent)
            .applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: 1, y: 0, z: 0, w: 0),
                "inputGVector": CIVector(x: 0.55, y: 0, z: 0, w: 0),
                "inputBVector": CIVector(x: 0.25, y: 0, z: 0, w: 0),
                "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                "inputBiasVector": CIVector(x: 0, y: 0, z: 0, w: 0)
            ])
        let glow = bright.applyingFilter("CIColorMatrix", parameters: [
            "inputAVector": CIVector(x: 0, y: 0, z: 0, w: min(1.0, strength * 1.4))
        ])
        return glow.applyingFilter("CIScreenBlendMode", parameters: [
            kCIInputBackgroundImageKey: ci
        ]).cropped(to: ci.extent)
    }

    static func applyLightLeak(_ ci: CIImage, type: String, strength: Double, seed: Int?) -> CIImage {
        guard strength > 0, type != "none" else { return ci }
        let extent = ci.extent
        let color: CIColor
        let start: CGPoint
        let end: CGPoint
        switch type {
        case "vintage":
            color = CIColor(red: 1.0, green: 0.55, blue: 0.2, alpha: 1)
            start = CGPoint(x: extent.minX, y: extent.maxY)
            end = CGPoint(x: extent.midX, y: extent.midY)
        case "dramatic":
            color = CIColor(red: 1.0, green: 0.35, blue: 0.1, alpha: 1)
            start = CGPoint(x: extent.maxX, y: extent.maxY)
            end = CGPoint(x: extent.midX, y: extent.midY)
        default:
            color = CIColor(red: 1.0, green: 0.8, blue: 0.55, alpha: 1)
            start = CGPoint(x: extent.minX, y: extent.maxY)
            end = CGPoint(x: extent.midX, y: extent.midY)
        }
        _ = seed
        let gradient = CIFilter(name: "CILinearGradient", withInputParameters: [
            "inputPoint0": CIVector(cgPoint: start),
            "inputPoint1": CIVector(cgPoint: end),
            "inputColor0": color,
            "inputColor1": CIColor(red: 0, green: 0, blue: 0, alpha: 0)
        ])?.outputImage?.cropped(to: extent)
        guard let gradient else { return ci }
        let leak = gradient.applyingFilter("CIColorMatrix", parameters: [
            "inputAVector": CIVector(x: 0, y: 0, z: 0, w: min(1.0, strength * 1.5))
        ])
        return leak.applyingFilter("CIScreenBlendMode", parameters: [
            kCIInputBackgroundImageKey: ci
        ]).cropped(to: extent)
    }

    static func applyVignette(_ ci: CIImage, strength: Double, radius: Double) -> CIImage {
        guard strength > 0 else { return ci }
        return ci.applyingFilter("CIVignette", parameters: [
            "inputIntensity": min(2.0, strength * 3),
            "inputRadius": max(0.1, radius) * 2
        ]).cropped(to: ci.extent)
    }

    static func addFilmBorder(_ ci: CIImage, color: (Double, Double, Double), width: Int) -> CIImage {
        let border = max(0, width)
        guard border > 0 else { return ci }
        let expanded = ci.extent.insetBy(dx: -CGFloat(border), dy: -CGFloat(border))
        let bg = CIImage(color: CIColor(red: CGFloat(color.0 / 255), green: CGFloat(color.1 / 255), blue: CGFloat(color.2 / 255)))
            .cropped(to: expanded)
        return ci.composited(over: bg)
    }

    // MARK: sellos de texto

    static func addDateStamp(_ image: UIImage, text: String, position: String,
                             fontScale: Double, color: (Double, Double, Double),
                             bgColor: (Double, Double, Double), bgAlpha: Double) -> UIImage {
        let target = UIColor(red: CGFloat(color.0 / 255), green: CGFloat(color.1 / 255), blue: CGFloat(color.2 / 255), alpha: 1)
        let bg = UIColor(red: CGFloat(bgColor.0 / 255), green: CGFloat(bgColor.1 / 255), blue: CGFloat(bgColor.2 / 255), alpha: CGFloat(bgAlpha))
        return drawText(image, text: text, position: position, fontScale: fontScale, color: target, background: bg)
    }

    static func addCameraSpecsStamp(_ image: UIImage, specs: String, position: String = "bottom_left",
                                    fontScale: Double = 0.5) -> UIImage {
        let target = UIColor(white: 0.85, alpha: 0.95)
        let bg = UIColor(white: 0, alpha: 0.35)
        return drawText(image, text: specs, position: position, fontScale: fontScale, color: target, background: bg)
    }

    static func drawText(_ image: UIImage, text: String, position: String, fontScale: Double,
                         color: UIColor, background: UIColor) -> UIImage {
        let size = image.size
        guard size.width > 0, size.height > 0 else { return image }
        let fontSize = max(8, size.width * 0.02 * CGFloat(fontScale))
        let font = UIFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: color,
            .backgroundColor: background
        ]
        let attributed = NSAttributedString(string: text, attributes: attrs)
        let textSize = attributed.size()
        let margin = fontSize
        var origin: CGPoint
        switch position {
        case "bottom_left": origin = CGPoint(x: margin, y: size.height - textSize.height - margin)
        case "top_right": origin = CGPoint(x: size.width - textSize.width - margin, y: margin)
        case "top_left": origin = CGPoint(x: margin, y: margin)
        default: origin = CGPoint(x: size.width - textSize.width - margin, y: size.height - textSize.height - margin)
        }
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = image.scale
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
            attributed.draw(at: origin)
        }
    }

    // MARK: render

    static func ciImage(_ image: UIImage) -> CIImage? {
        CIImage(image: image)
    }

    static func render(_ ci: CIImage, fallback: UIImage) -> UIImage {
        let extent = ci.extent.isInfinite ? CGRect(origin: .zero, size: fallback.size) : ci.extent
        guard let cg = context.createCGImage(ci, from: extent) else { return fallback }
        return UIImage(cgImage: cg, scale: fallback.scale, orientation: fallback.imageOrientation)
    }
}

// MARK: - deteccion de lineas (Canny+HoughLinesP equivalentes)

extension FramedAI {

    struct LineSegment {
        var x1: Double
        var y1: Double
        var x2: Double
        var y2: Double

        var length: Double { ((x2 - x1) * (x2 - x1) + (y2 - y1) * (y2 - y1)).squareRoot() }
        var angle: Double { atan2(y2 - y1, x2 - x1) }
        var midpoint: Point2D { Point2D((x1 + x2) / 2, (y1 + y2) / 2) }
        var start: Point2D { Point2D(x1, y1) }
        var end: Point2D { Point2D(x2, y2) }
    }

    /// Bordes por umbral de magnitud Sobel.
    /// shortcut: Canny completo (NMS + histeresis) simplificado a umbral, mejora si se nota ruido.
    static func edges(_ gray: GrayImage, low: Double, high: Double) -> [Bool] {
        let (magnitude, _, _) = gray.sobel()
        let norm = max(1e-6, magnitude.max() ?? 0)
        let threshold = (max(low, 1) + max(high, 1)) / 2 / 255
        var out = [Bool](repeating: false, count: magnitude.count)
        for i in 0..<magnitude.count {
            out[i] = magnitude[i] / norm > threshold
        }
        return out
    }

    /// Hough de lineas (equivalente funcional de HoughLinesP para conteo y geometria).
    static func detectLines(_ gray: GrayImage, cannyLow: Double = 50, cannyHigh: Double = 150,
                            threshold: Int = 50, minLineLength: Int = 50,
                            maxGap: Int = 10, maxLines: Int = 12) -> [LineSegment] {
        _ = maxGap
        guard gray.width > 2, gray.height > 2 else { return [] }
        let edgeMap = edges(gray, low: cannyLow, high: cannyHigh)
        let w = gray.width
        let h = gray.height

        let thetaBins = 180
        let diag = Int(((Double(w * w + h * h)).squareRoot()).rounded(.up))
        let rhoOffset = diag
        let rhoBins = diag * 2 + 1
        var accum = [Int](repeating: 0, count: thetaBins * rhoBins)
        let cosTable = (0..<thetaBins).map { cos(Double($0) * Double.pi / 180) }
        let sinTable = (0..<thetaBins).map { sin(Double($0) * Double.pi / 180) }

        for y in 0..<h {
            for x in 0..<w where edgeMap[y * w + x] {
                for t in 0..<thetaBins {
                    let rho = Int((Double(x) * cosTable[t] + Double(y) * sinTable[t]).rounded()) + rhoOffset
                    if rho >= 0, rho < rhoBins {
                        accum[t * rhoBins + rho] += 1
                    }
                }
            }
        }

        struct Peak { var votes: Int; var theta: Int; var rho: Int }
        var peaks: [Peak] = []
        let minVotes = max(10, threshold)
        for t in 0..<thetaBins {
            for r in 0..<rhoBins {
                let votes = accum[t * rhoBins + r]
                if votes >= minVotes {
                    peaks.append(Peak(votes: votes, theta: t, rho: r - rhoOffset))
                }
            }
        }
        peaks.sort { $0.votes > $1.votes }

        var segments: [LineSegment] = []
        for peak in peaks.prefix(maxLines * 3) {
            let theta = Double(peak.theta) * Double.pi / 180
            let c = cos(theta)
            let s = sin(theta)
            let rho = Double(peak.rho)
            var points: [Point2D] = []
            if abs(s) > 1e-6 {
                for x in [0.0, Double(w - 1)] {
                    let y = (rho - x * c) / s
                    if y >= 0, y <= Double(h - 1) { points.append(Point2D(x, y)) }
                }
            }
            if abs(c) > 1e-6 {
                for y in [0.0, Double(h - 1)] {
                    let x = (rho - y * s) / c
                    if x >= 0, x <= Double(w - 1) { points.append(Point2D(x, y)) }
                }
            }
            guard points.count >= 2 else { continue }
            var best = LineSegment(x1: points[0].x, y1: points[0].y, x2: points[1].x, y2: points[1].y)
            for i in 0..<points.count {
                for j in (i + 1)..<points.count {
                    let a = points[i], b = points[j]
                    let candidate = LineSegment(x1: a.x, y1: a.y, x2: b.x, y2: b.y)
                    if candidate.length > best.length { best = candidate }
                }
            }
            if best.length >= Double(minLineLength) {
                segments.append(best)
            }
            if segments.count >= maxLines { break }
        }
        return segments
    }
}
