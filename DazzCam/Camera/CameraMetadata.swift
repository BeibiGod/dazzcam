import AVFoundation
import ImageIO
import UIKit

/// Datos reales de la foto para el marco SPECS: camara, lente, apertura,
/// ISO, velocidad y fecha. Portado de framed_ai_camera/SwiftStarter/Camera.
/// Si la foto no trae EXIF se muestran los datos del telefono y la fecha.
struct CameraMetadata {
    var deviceModel = ""
    var lensModel = ""
    var focalLength: Float = 0
    var focalLength35mm: Float = 0
    var aperture: Float = 0
    var iso = 0
    var shutterSpeed: Float = 0
    var dateTaken = Date()

    /// Las lineas que van en la banda blanca del marco.
    var lineas: [String] {
        let camara = deviceModel.isEmpty ? Marco.nombreDispositivo() : deviceModel

        var primera: [String] = [camara]
        if let focal = focal {
            primera.append(focal)
        }
        if aperture > 0 {
            primera.append("f/" + decimal(Double(aperture), digitos: 2))
        }

        var segunda: [String] = []
        if iso > 0 {
            segunda.append("ISO \(iso)")
        }
        if shutterSpeed > 0 {
            segunda.append(obturador)
        }
        segunda.append(fecha)

        var salida = [primera.joined(separator: "  ·  ")]
        if !segunda.isEmpty {
            salida.append(segunda.joined(separator: "  ·  "))
        }
        return salida.filter { !$0.isEmpty }
    }

    // MARK: - Formato

    private var focal: String? {
        let mm = focalLength35mm > 0 ? focalLength35mm : focalLength
        guard mm > 0 else { return nil }
        return mm == mm.rounded() ? "\(Int(mm))mm" : decimal(Double(mm), digitos: 1) + "mm"
    }

    private var obturador: String {
        if shutterSpeed >= 1 {
            return decimal(Double(shutterSpeed), digitos: 1) + "s"
        }
        let denominador = Int((1.0 / Double(shutterSpeed)).rounded())
        return "1/\(max(denominador, 1))"
    }

    private var fecha: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "dd.MM.yyyy"
        return formatter.string(from: dateTaken)
    }

    private func decimal(_ valor: Double, digitos: Int) -> String {
        var texto = String(format: "%.\(digitos)f", valor)
        while texto.contains("."), texto.hasSuffix("0") {
            texto.removeLast()
        }
        if texto.hasSuffix(".") { texto.removeLast() }
        return texto
    }

    // MARK: - Lectura

    /// De los bytes de una foto o archivo importado (EXIF).
    static func leer(_ datos: Data) -> CameraMetadata? {
        guard let fuente = CGImageSourceCreateWithData(datos as CFData, nil),
              let propiedades = CGImageSourceCopyPropertiesAtIndex(fuente, 0, nil) as? [CFString: Any]
        else { return nil }

        var meta = CameraMetadata()
        meta.deviceModel = Marco.nombreDispositivo()
        if let exif = propiedades[kCGImagePropertyExifDictionary] as? [String: Any] {
            meta.leerExif(exif)
        }
        if let tiff = propiedades[kCGImagePropertyTIFFDictionary] as? [String: Any] {
            meta.leerTiff(tiff)
        }
        return meta
    }

    /// De la foto recien disparada: lo mas completo.
    static func leer(_ foto: AVCapturePhoto) -> CameraMetadata {
        var meta = CameraMetadata()
        meta.deviceModel = Marco.nombreDispositivo()

        if let exif = foto.metadata[kCGImagePropertyExifDictionary as String] as? [String: Any] {
            meta.leerExif(exif)
        }
        if let tiff = foto.metadata[kCGImagePropertyTIFFDictionary as String] as? [String: Any] {
            meta.leerTiff(tiff)
        }
        return meta
    }

    private mutating func leerTiff(_ tiff: [String: Any]) {
        if let modelo = tiff[kCGImagePropertyTIFFModel as String] as? String, !modelo.isEmpty {
            lensModel = modelo
        }
        if let fecha = texto(tiff[kCGImagePropertyTIFFDateTime as String]),
           let leida = Self.fechaExif(fecha) {
            dateTaken = leida
        }
    }

    private mutating func leerExif(_ exif: [String: Any]) {
        if let valor = numero(exif[kCGImagePropertyExifFocalLength as String]) {
            focalLength = Float(valor)
        }
        if let valor = numero(exif[kCGImagePropertyExifFocalLenIn35mmFilm as String]) {
            focalLength35mm = Float(valor)
        }
        if let valor = numero(exif[kCGImagePropertyExifFNumber as String]) {
            aperture = Float(valor)
        } else if let valor = numero(exif[kCGImagePropertyExifApertureValue as String]) {
            // APEX: f = 2^(valor / 2)
            aperture = Float(pow(2.0, valor / 2.0))
        }
        if let valores = exif[kCGImagePropertyExifISOSpeedRatings as String] as? [NSNumber],
           let primero = valores.first {
            iso = primero.intValue
        } else if let valor = numero(exif[kCGImagePropertyExifISOSpeedRatings as String]) {
            iso = Int(valor)
        }
        if let valor = numero(exif[kCGImagePropertyExifExposureTime as String]), valor > 0 {
            shutterSpeed = Float(valor)
        }
        let fecha = texto(exif[kCGImagePropertyExifDateTimeOriginal as String])
            ?? texto(exif[kCGImagePropertyExifDateTimeDigitized as String])
        if let fecha, let leida = Self.fechaExif(fecha) {
            dateTaken = leida
        }
        if let lente = exif[kCGImagePropertyExifLensModel as String] as? String, !lente.isEmpty {
            lensModel = lente
        }
    }

    private func numero(_ valor: Any?) -> Double? {
        if let numero = valor as? NSNumber { return numero.doubleValue }
        if let doble = valor as? Double { return doble }
        if let entero = valor as? Int { return Double(entero) }
        return nil
    }

    private func texto(_ valor: Any?) -> String? {
        if let texto = valor as? String, !texto.isEmpty { return texto }
        return nil
    }

    private static func fechaExif(_ texto: String) -> Date? {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        return formatter.date(from: texto)
    }
}
