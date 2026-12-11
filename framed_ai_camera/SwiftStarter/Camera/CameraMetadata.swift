// CameraMetadata.swift
// Framed AI Camera - Camera EXIF/Metadata Types for Specs Frame
// Copy to your Xcode project: Camera/CameraMetadata.swift

import Foundation
import CoreImage
import ImageIO
import UniformTypeIdentifiers
import AVFoundation

// MARK: - Camera Metadata Model

/// Complete camera metadata extracted from captured photo
public struct CameraMetadata: Codable, Sendable, Equatable {
    // Device info
    public var deviceModel: String          // e.g., "iPhone 15 Pro Max"
    public var deviceName: String           // e.g., "iPhone"
    public var systemVersion: String        // e.g., "17.2"

    // Lens info
    public var lensModel: String            // e.g., "iPhone 15 Pro Max Main Camera"
    public var lensMake: String             // e.g., "Apple"
    public var focalLength: Float           // mm (35mm equivalent)
    public var focalLength35mm: Float       // mm (35mm equivalent)
    public var aperture: Float              // f-number
    public var maxAperture: Float           // max f-number

    // Exposure settings
    public var iso: Int                     // ISO speed
    public var shutterSpeed: Float          // seconds (e.g., 0.008 for 1/125)
    public var shutterSpeedString: String   // formatted (e.g., "1/125")
    public var exposureCompensation: Float  // EV
    public var exposureMode: String         // "Auto", "Manual", etc.
    public var meteringMode: String         // "Multi-segment", "Spot", etc.

    // White balance
    public var whiteBalance: String         // "Auto", "Daylight", etc.
    public var colorTemperature: Int        // Kelvin
    public var tint: Int                    // -150 to +150

    // Flash
    public var flashFired: Bool
    public var flashMode: String            // "Auto", "On", "Off", "Red-eye"

    // Image properties
    public var imageWidth: Int
    public var imageHeight: Int
    public var orientation: Int             // EXIF orientation (1-8)
    public var colorSpace: String           // "sRGB", "P3", etc.

    // GPS (if available)
    public var gpsLatitude: Double?
    public var gpsLongitude: Double?
    public var gpsAltitude: Double?
    public var gpsTimestamp: Date?

    // Timestamps
    public var dateTaken: Date
    public var dateModified: Date?

    // Additional
    public var software: String             // e.g., "Framed AI Camera 1.0"
    public var lensSerialNumber: String?
    public var bodySerialNumber: String?
    public var lensSpecification: String?   // e.g., "24mm f/1.78, 28mm f/1.78, 48mm f/2.8"

    public init(
        deviceModel: String = "",
        deviceName: String = "",
        systemVersion: String = "",
        lensModel: String = "",
        lensMake: String = "",
        focalLength: Float = 0,
        focalLength35mm: Float = 0,
        aperture: Float = 0,
        maxAperture: Float = 0,
        iso: Int = 0,
        shutterSpeed: Float = 0,
        shutterSpeedString: String = "",
        exposureCompensation: Float = 0,
        exposureMode: String = "",
        meteringMode: String = "",
        whiteBalance: String = "",
        colorTemperature: Int = 0,
        tint: Int = 0,
        flashFired: Bool = false,
        flashMode: String = "",
        imageWidth: Int = 0,
        imageHeight: Int = 0,
        orientation: Int = 1,
        colorSpace: String = "",
        gpsLatitude: Double? = nil,
        gpsLongitude: Double? = nil,
        gpsAltitude: Double? = nil,
        gpsTimestamp: Date? = nil,
        dateTaken: Date = Date(),
        dateModified: Date? = nil,
        software: String = "",
        lensSerialNumber: String? = nil,
        bodySerialNumber: String? = nil,
        lensSpecification: String? = nil
    ) {
        self.deviceModel = deviceModel
        self.deviceName = deviceName
        self.systemVersion = systemVersion
        self.lensModel = lensModel
        self.lensMake = lensMake
        self.focalLength = focalLength
        self.focalLength35mm = focalLength35mm
        self.aperture = aperture
        self.maxAperture = maxAperture
        self.iso = iso
        self.shutterSpeed = shutterSpeed
        self.shutterSpeedString = shutterSpeedString
        self.exposureCompensation = exposureCompensation
        self.exposureMode = exposureMode
        self.meteringMode = meteringMode
        self.whiteBalance = whiteBalance
        self.colorTemperature = colorTemperature
        self.tint = tint
        self.flashFired = flashFired
        self.flashMode = flashMode
        self.imageWidth = imageWidth
        self.imageHeight = imageHeight
        self.orientation = orientation
        self.colorSpace = colorSpace
        self.gpsLatitude = gpsLatitude
        self.gpsLongitude = gpsLongitude
        self.gpsAltitude = gpsAltitude
        self.gpsTimestamp = gpsTimestamp
        self.dateTaken = dateTaken
        self.dateModified = dateModified
        self.software = software
        self.lensSerialNumber = lensSerialNumber
        self.bodySerialNumber = bodySerialNumber
        self.lensSpecification = lensSpecification
    }
}

// MARK: - Specs Frame Display Model

/// Configuration for what metadata to show in specs frame
public struct SpecsFrameConfig: Sendable, Equatable {
    public var showDeviceInfo: Bool = true
    public var showLensInfo: Bool = true
    public var showExposureInfo: Bool = true
    public var showWhiteBalance: Bool = true
    public var showFlash: Bool = true
    public var showImageInfo: Bool = true
    public var showGPS: Bool = false
    public var showTimestamp: Bool = true
    public var showSoftware: Bool = true
    public var compactMode: Bool = false  // For smaller frames

    public init() {}

    /// Minimal config for small frames (story/reels)
    public static let compact = SpecsFrameConfig(
        showDeviceInfo: true,
        showLensInfo: true,
        showExposureInfo: true,
        showWhiteBalance: false,
        showFlash: false,
        showImageInfo: false,
        showGPS: false,
        showTimestamp: true,
        showSoftware: false,
        compactMode: true
    )

    /// Full config for regular photos
    public static let full = SpecsFrameConfig()
}

/// Individual metadata item for display
public struct SpecsItem: Sendable, Equatable, Identifiable {
    public let id = UUID()
    public let icon: String       // SF Symbol name
    public let label: String      // Short label
    public let value: String      // Formatted value
    public let category: SpecsCategory
    public let detail: String?    // Optional detail/explanation

    public init(icon: String, label: String, value: String, category: SpecsCategory, detail: String? = nil) {
        self.icon = icon
        self.label = label
        self.value = value
        self.category = category
        self.detail = detail
    }
}

public enum SpecsCategory: String, Sendable, CaseIterable {
    case device = "Device"
    case lens = "Lens"
    case exposure = "Exposure"
    case whiteBalance = "White Balance"
    case flash = "Flash"
    case image = "Image"
    case location = "Location"
    case other = "Other"
}

// MARK: - Specs Frame Generator

/// Generates specs frame items from camera metadata
public struct SpecsFrameGenerator {
    private let config: SpecsFrameConfig
    private let dateFormatter: DateFormatter
    private let coordinateFormatter: NumberFormatter

    public init(config: SpecsFrameConfig = .full) {
        self.config = config
        self.dateFormatter = DateFormatter()
        self.dateFormatter.dateStyle = .medium
        self.dateFormatter.timeStyle = .short
        self.dateFormatter.locale = Locale.current

        self.coordinateFormatter = NumberFormatter()
        self.coordinateFormatter.numberStyle = .decimal
        self.coordinateFormatter.maximumFractionDigits = 6
    }

    /// Generate display items from camera metadata
    public func generateItems(from metadata: CameraMetadata) -> [SpecsItem] {
        var items: [SpecsItem] = []

        if config.showDeviceInfo {
            items.append(contentsOf: deviceItems(metadata))
        }
        if config.showLensInfo {
            items.append(contentsOf: lensItems(metadata))
        }
        if config.showExposureInfo {
            items.append(contentsOf: exposureItems(metadata))
        }
        if config.showWhiteBalance {
            items.append(contentsOf: whiteBalanceItems(metadata))
        }
        if config.showFlash {
            items.append(contentsOf: flashItems(metadata))
        }
        if config.showImageInfo {
            items.append(contentsOf: imageItems(metadata))
        }
        if config.showGPS, let gpsItems = gpsItems(metadata) {
            items.append(contentsOf: gpsItems)
        }
        if config.showTimestamp {
            items.append(timestampItem(metadata))
        }
        if config.showSoftware {
            items.append(softwareItem(metadata))
        }

        return items
    }

    private func deviceItems(_ m: CameraMetadata) -> [SpecsItem] {
        var items: [SpecsItem] = []

        if !m.deviceModel.isEmpty {
            items.append(SpecsItem(
                icon: "iphone.gen3.radiowaves.left.and.right",
                label: "Device",
                value: m.deviceModel,
                category: .device,
                detail: m.deviceName
            ))
        }

        if !m.systemVersion.isEmpty {
            items.append(SpecsItem(
                icon: "gear",
                label: "iOS",
                value: m.systemVersion,
                category: .device
            ))
        }

        return items
    }

    private func lensItems(_ m: CameraMetadata) -> [SpecsItem] {
        var items: [SpecsItem] = []

        if !m.lensModel.isEmpty {
            items.append(SpecsItem(
                icon: "camera.macro",
                label: "Lens",
                value: m.lensModel,
                category: .lens,
                detail: m.lensMake
            ))
        }

        if m.focalLength35mm > 0 {
            let fl = m.focalLength35mm == floor(m.focalLength35mm) ?
                "\(Int(m.focalLength35mm))mm" : String(format: "%.1fmm", m.focalLength35mm)
            items.append(SpecsItem(
                icon: "camera.aperture",
                label: "Focal Length",
                value: fl,
                category: .lens,
                detail: "35mm equivalent"
            ))
        } else if m.focalLength > 0 {
            let fl = m.focalLength == floor(m.focalLength) ?
                "\(Int(m.focalLength))mm" : String(format: "%.1fmm", m.focalLength)
            items.append(SpecsItem(
                icon: "camera.aperture",
                label: "Focal Length",
                value: fl,
                category: .lens
            ))
        }

        if m.aperture > 0 {
            let apertureStr = m.aperture == floor(m.aperture) ?
                "f/\(Int(m.aperture))" : String(format: "f/%.1f", m.aperture)
            items.append(SpecsItem(
                icon: "circle.lefthalf.filled",
                label: "Aperture",
                value: apertureStr,
                category: .lens,
                detail: m.maxAperture > 0 ? "Max: f/\(String(format: "%.1f", m.maxAperture))" : nil
            ))
        }

        if let lensSpec = m.lensSpecification, !lensSpec.isEmpty {
            items.append(SpecsItem(
                icon: "text.badge.star",
                label: "Lens Spec",
                value: lensSpec,
                category: .lens
            ))
        }

        return items
    }

    private func exposureItems(_ m: CameraMetadata) -> [SpecsItem] {
        var items: [SpecsItem] = []

        if m.iso > 0 {
            items.append(SpecsItem(
                icon: "sun.max.fill",
                label: "ISO",
                value: "\(m.iso)",
                category: .exposure
            ))
        }

        if !m.shutterSpeedString.isEmpty {
            items.append(SpecsItem(
                icon: "timer",
                label: "Shutter",
                value: m.shutterSpeedString,
                category: .exposure
            ))
        } else if m.shutterSpeed > 0 {
            let ss = formatShutterSpeed(m.shutterSpeed)
            items.append(SpecsItem(
                icon: "timer",
                label: "Shutter",
                value: ss,
                category: .exposure
            ))
        }

        if m.exposureCompensation != 0 {
            let ev = m.exposureCompensation > 0 ? "+\(String(format: "%.1f", m.exposureCompensation))" : String(format: "%.1f", m.exposureCompensation)
            items.append(SpecsItem(
                icon: "plusminus",
                label: "EV",
                value: ev,
                category: .exposure
            ))
        }

        if !m.exposureMode.isEmpty {
            items.append(SpecsItem(
                icon: "slider.horizontal.3",
                label: "Exposure",
                value: m.exposureMode,
                category: .exposure
            ))
        }

        if !m.meteringMode.isEmpty {
            items.append(SpecsItem(
                icon: "circle.grid.3x3",
                label: "Metering",
                value: m.meteringMode,
                category: .exposure
            ))
        }

        return items
    }

    private func whiteBalanceItems(_ m: CameraMetadata) -> [SpecsItem] {
        var items: [SpecsItem] = []

        if !m.whiteBalance.isEmpty {
            items.append(SpecsItem(
                icon: "circle.lefthalf.filled.inverse",
                label: "WB",
                value: m.whiteBalance,
                category: .whiteBalance
            ))
        }

        if m.colorTemperature > 0 {
            items.append(SpecsItem(
                icon: "thermometer",
                label: "Temp",
                value: "\(m.colorTemperature)K",
                category: .whiteBalance
            ))
        }

        if m.tint != 0 {
            let tintStr = m.tint > 0 ? "+\(m.tint)" : "\(m.tint)"
            items.append(SpecsItem(
                icon: "paintpalette",
                label: "Tint",
                value: tintStr,
                category: .whiteBalance
            ))
        }

        return items
    }

    private func flashItems(_ m: CameraMetadata) -> [SpecsItem] {
        var items: [SpecsItem] = []

        if m.flashFired {
            items.append(SpecsItem(
                icon: "bolt.fill",
                label: "Flash",
                value: "Fired",
                category: .flash,
                detail: m.flashMode
            ))
        } else if !m.flashMode.isEmpty {
            items.append(SpecsItem(
                icon: "bolt.slash",
                label: "Flash",
                value: m.flashMode,
                category: .flash
            ))
        }

        return items
    }

    private func imageItems(_ m: CameraMetadata) -> [SpecsItem] {
        var items: [SpecsItem] = []

        if m.imageWidth > 0 && m.imageHeight > 0 {
            let mp = Double(m.imageWidth) * Double(m.imageHeight) / 1_000_000
            let mpStr = mp == floor(mp) ? "\(Int(mp))MP" : String(format: "%.1fMP", mp)
            items.append(SpecsItem(
                icon: "photo",
                label: "Resolution",
                value: "\(m.imageWidth)×\(m.imageHeight) (\(mpStr))",
                category: .image
            ))
        }

        if !m.colorSpace.isEmpty {
            items.append(SpecsItem(
                icon: "paintpalette.fill",
                label: "Color Space",
                value: m.colorSpace,
                category: .image
            ))
        }

        if m.orientation != 1 {
            items.append(SpecsItem(
                icon: "rotate.right",
                label: "Orientation",
                value: "\(m.orientation)",
                category: .image
            ))
        }

        return items
    }

    private func gpsItems(_ m: CameraMetadata) -> [SpecsItem]? {
        guard let lat = m.gpsLatitude, let lon = m.gpsLongitude else { return nil }

        var items: [SpecsItem] = []

        let latStr = coordinateFormatter.string(from: NSNumber(value: abs(lat))) ?? "0"
        let lonStr = coordinateFormatter.string(from: NSNumber(value: abs(lon))) ?? "0"
        let latDir = lat >= 0 ? "N" : "S"
        let lonDir = lon >= 0 ? "E" : "W"

        items.append(SpecsItem(
            icon: "location.fill",
            label: "Location",
            value: "\(latStr)°\(latDir), \(lonStr)°\(lonDir)",
            category: .location
        ))

        if let alt = m.gpsAltitude {
            let altStr = coordinateFormatter.string(from: NSNumber(value: alt)) ?? "0"
            items.append(SpecsItem(
                icon: "mountain.2.fill",
                label: "Altitude",
                value: "\(altStr)m",
                category: .location
            ))
        }

        return items
    }

    private func timestampItem(_ m: CameraMetadata) -> SpecsItem {
        SpecsItem(
            icon: "calendar",
            label: "Date",
            value: dateFormatter.string(from: m.dateTaken),
            category: .other,
            detail: m.dateModified != nil ? "Modified: \(dateFormatter.string(from: m.dateModified!))" : nil
        )
    }

    private func softwareItem(_ m: CameraMetadata) -> SpecsItem {
        SpecsItem(
            icon: "app.fill",
            label: "App",
            value: m.software.isEmpty ? "Framed AI Camera" : m.software,
            category: .other
        )
    }

    /// Format shutter speed as fraction string (e.g., 0.008 -> "1/125")
    private func formatShutterSpeed(_ speed: Float) -> String {
        if speed >= 1 {
            return String(format: "%.1f\"", speed)
        }
        let denominator = Int(round(1.0 / speed))
        return "1/\(denominator)"
    }
}

// MARK: - EXIF Extraction

/// Extracts camera metadata from image data or CVPixelBuffer
public struct CameraMetadataExtractor {

    /// Extract metadata from image data (JPEG/HEIC with EXIF)
    public static func extract(from imageData: Data) -> CameraMetadata? {
        guard let source = CGImageSourceCreateWithData(imageData as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else {
            return nil
        }

        return parseProperties(properties)
    }

    /// Extract metadata from CVPixelBuffer (live preview - limited info)
    public static func extract(from pixelBuffer: CVPixelBuffer) -> CameraMetadata {
        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
        return extractFromCIImage(ciImage)
    }

    /// Extract metadata from CIImage
    public static func extractFromCIImage(_ image: CIImage) -> CameraMetadata {
        var metadata = CameraMetadata()

        // Get basic image properties
        metadata.imageWidth = Int(image.extent.width)
        metadata.imageHeight = Int(image.extent.height)
        metadata.dateTaken = Date()
        metadata.software = "Framed AI Camera"

        // Try to get properties from CIImage
        if let props = image.properties as? [CFString: Any] {
            mergeProperties(&metadata, from: props)
        }

        // Get device info
        metadata.deviceModel = UIDevice.current.modelName
        metadata.deviceName = UIDevice.current.name
        metadata.systemVersion = UIDevice.current.systemVersion

        return metadata
    }

    /// Extract from AVCapturePhoto (most complete for captured photos)
    public static func extract(from photo: AVCapturePhoto) -> CameraMetadata {
        var metadata = CameraMetadata()

        metadata.dateTaken = Date()
        metadata.software = "Framed AI Camera"

        // Get pixel buffer dimensions
        if let pixelBuffer = photo.pixelBuffer {
            metadata.imageWidth = CVPixelBufferGetWidth(pixelBuffer)
            metadata.imageHeight = CVPixelBufferGetHeight(pixelBuffer)
        }

        // Get EXIF data if available
        if let exifData = photo.metadata[kCGImagePropertyExifDictionary as String] as? [String: Any] {
            parseExifDictionary(&metadata, exifData)
        }

        // Get TIFF data
        if let tiffData = photo.metadata[kCGImagePropertyTIFFDictionary as String] as? [String: Any] {
            parseTIFFDictionary(&metadata, tiffData)
        }

        // Get GPS data
        if let gpsData = photo.metadata[kCGImagePropertyGPSDictionary as String] as? [String: Any] {
            parseGPSDictionary(&metadata, gpsData)
        }

        // Device info
        metadata.deviceModel = UIDevice.current.modelName
        metadata.deviceName = UIDevice.current.name
        metadata.systemVersion = UIDevice.current.systemVersion

        return metadata
    }

    /// Extract from file URL
    public static func extract(from url: URL) -> CameraMetadata? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return extract(from: data)
    }

    // MARK: - Private Parsing

    private static func parseProperties(_ properties: [CFString: Any]) -> CameraMetadata {
        var metadata = CameraMetadata()

        // TIFF properties
        if let tiff = properties[kCGImagePropertyTIFFDictionary] as? [CFString: Any] {
            parseTIFFDictionary(&metadata, tiff as [String: Any])
        }

        // EXIF properties
        if let exif = properties[kCGImagePropertyExifDictionary] as? [CFString: Any] {
            parseExifDictionary(&metadata, exif as [String: Any])
        }

        // GPS properties
        if let gps = properties[kCGImagePropertyGPSDictionary] as? [CFString: Any] {
            parseGPSDictionary(&metadata, gps as [String: Any])
        }

        // Image dimensions
        if let width = properties[kCGImagePropertyPixelWidth] as? Int {
            metadata.imageWidth = width
        }
        if let height = properties[kCGImagePropertyPixelHeight] as? Int {
            metadata.imageHeight = height
        }

        // Orientation
        if let orient = properties[kCGImagePropertyOrientation] as? Int {
            metadata.orientation = orient
        }

        // Color model
        if let colorModel = properties[kCGImagePropertyColorModel] as? String {
            metadata.colorSpace = colorModel
        }

        // Date
        if let dateStr = properties[kCGImagePropertyExifDateTimeOriginal] as? String {
            metadata.dateTaken = parseEXIFDate(dateStr) ?? Date()
        }

        metadata.deviceModel = UIDevice.current.modelName
        metadata.deviceName = UIDevice.current.name
        metadata.systemVersion = UIDevice.current.systemVersion
        metadata.software = "Framed AI Camera"

        return metadata
    }

    private static func parseTIFFDictionary(_ metadata: inout CameraMetadata, _ tiff: [String: Any]) {
        if let make = tiff[kCGImagePropertyTIFFMake as String] as? String {
            metadata.lensMake = make
        }
        if let model = tiff[kCGImagePropertyTIFFModel as String] as? String {
            metadata.lensModel = model
        }
        if let software = tiff[kCGImagePropertyTIFFSoftware as String] as? String {
            metadata.software = software
        }
        if let dateTime = tiff[kCGImagePropertyTIFFDateTime as String] as? String {
            metadata.dateModified = parseEXIFDate(dateStr: dateStr)
        }
    }

    private static func parseExifDictionary(_ metadata: inout CameraMetadata, _ exif: [String: Any]) {
        // Focal length
        if let fl = exif[kCGImagePropertyExifFocalLength as String] as? Float {
            metadata.focalLength = fl
        }

        // Focal length 35mm equivalent
        if let fl35 = exif[kCGImagePropertyExifFocalLenIn35mmFilm as String] as? Int {
            metadata.focalLength35mm = Float(fl35)
        }

        // Aperture
        if let aperture = exif[kCGImagePropertyExifApertureValue as String] as? Float {
            metadata.aperture = pow(2.0, aperture / 2.0)
        }

        // Max aperture
        if let maxAperture = exif[kCGImagePropertyExifMaxApertureValue as String] as? Float {
            metadata.maxAperture = pow(2.0, maxAperture / 2.0)
        }

        // ISO
        if let iso = exif[kCGImagePropertyExifISOSpeedRatings as String] as? [Int] {
            metadata.iso = iso.first ?? 0
        } else if let iso = exif[kCGImagePropertyExifISOSpeedRatings as String] as? Int {
            metadata.iso = iso
        }

        // Shutter speed
        if let shutter = exif[kCGImagePropertyExifExposureTime as String] as? Float {
            metadata.shutterSpeed = shutter
            metadata.shutterSpeedString = formatShutterSpeed(shutter)
        }

        // Exposure compensation
        if let ev = exif[kCGImagePropertyExifExposureBiasValue as String] as? Float {
            metadata.exposureCompensation = ev
        }

        // Exposure mode
        if let mode = exif[kCGImagePropertyExifExposureMode as String] as? Int {
            metadata.exposureMode = exposureModeString(mode)
        }

        // Metering mode
        if let metering = exif[kCGImagePropertyExifMeteringMode as String] as? Int {
            metadata.meteringMode = meteringModeString(metering)
        }

        // White balance
        if let wb = exif[kCGImagePropertyExifWhiteBalance as String] as? Int {
            metadata.whiteBalance = whiteBalanceString(wb)
        }

        // Flash
        if let flash = exif[kCGImagePropertyExifFlash as String] as? Int {
            metadata.flashFired = (flash & 1) == 1
            metadata.flashMode = flashModeString(flash)
        }

        // Lens model
        if let lens = exif[kCGImagePropertyExifLensModel as String] as? String {
            metadata.lensModel = lens
        }

        // Lens specification
        if let lensSpec = exif[kCGImagePropertyExifLensSpecification as String] as? [Float] {
            metadata.lensSpecification = formatLensSpec(lensSpec)
        }

        // Lens serial
        if let lensSerial = exif[kCGImagePropertyExifLensSerialNumber as String] as? String {
            metadata.lensSerialNumber = lensSerial
        }

        // Body serial
        if let bodySerial = exif[kCGImagePropertyExifBodySerialNumber as String] as? String {
            metadata.bodySerialNumber = bodySerial
        }

        // Date taken
        if let dateStr = exif[kCGImagePropertyExifDateTimeOriginal as String] as? String {
            metadata.dateTaken = parseEXIFDate(dateStr) ?? Date()
        }
    }

    private static func parseGPSDictionary(_ metadata: inout CameraMetadata, _ gps: [String: Any]) {
        if let lat = gps[kCGImagePropertyGPSLatitude as String] as? Double,
           let latRef = gps[kCGImagePropertyGPSLatitudeRef as String] as? String {
            metadata.gpsLatitude = latRef == "S" ? -lat : lat
        }

        if let lon = gps[kCGImagePropertyGPSLongitude as String] as? Double,
           let lonRef = gps[kCGImagePropertyGPSLongitudeRef as String] as? String {
            metadata.gpsLongitude = lonRef == "W" ? -lon : lon
        }

        if let alt = gps[kCGImagePropertyGPSAltitude as String] as? Double {
            metadata.gpsAltitude = alt
        }

        if let timeStamp = gps[kCGImagePropertyGPSTimeStamp as String] as? String {
            metadata.gpsTimestamp = parseGPSTime(timeStamp)
        }
    }

    private static func mergeProperties(_ metadata: inout CameraMetadata, from props: [CFString: Any]) {
        // Merge additional properties from CIImage
        if let colorSpace = props[kCGImagePropertyColorModel as CFString] as? String {
            metadata.colorSpace = colorSpace
        }
    }

    // MARK: - Helpers

    private static func formatShutterSpeed(_ speed: Float) -> String {
        if speed >= 1 {
            return String(format: "%.1f\"", speed)
        }
        let denominator = Int(round(1.0 / speed))
        return "1/\(denominator)"
    }

    private static func exposureModeString(_ mode: Int) -> String {
        switch mode {
        case 0: return "Auto"
        case 1: return "Manual"
        case 2: return "Auto Bracket"
        default: return "Unknown"
        }
    }

    private static func meteringModeString(_ mode: Int) -> String {
        switch mode {
        case 0: return "Unknown"
        case 1: return "Average"
        case 2: return "Center Weighted"
        case 3: return "Spot"
        case 4: return "Multi-Segment"
        case 5: return "Partial"
        case 6: return "Other"
        default: return "Unknown"
        }
    }

    private static func whiteBalanceString(_ wb: Int) -> String {
        switch wb {
        case 0: return "Auto"
        case 1: return "Manual"
        default: return "Unknown"
        }
    }

    private static func flashModeString(_ flash: Int) -> String {
        let fired = (flash & 1) == 1
        let returnDetected = (flash & 4) != 0
        let mode = (flash >> 1) & 3
        let function = (flash >> 3) & 1
        let redEye = (flash >> 5) & 1

        if !fired { return "Off" }
        if redEye == 1 { return "Red-eye" }
        switch mode {
        case 0: return returnDetected ? "Auto (Return detected)" : "Auto"
        case 1: return "On (Fill)"
        case 2: return "On (Return not detected)"
        case 3: return "On (Return detected)"
        default: return "On"
        }
    }

    private static func formatLensSpec(_ spec: [Float]) -> String {
        guard spec.count >= 4 else { return "" }
        let minFocal = spec[0]
        let maxFocal = spec[1]
        let minAperture = spec[2]
        let maxAperture = spec[3]

        if minFocal == maxFocal {
            return "\(Int(minFocal))mm f/\(String(format: "%.1f", minAperture))"
        } else {
            return "\(Int(minFocal))-\(Int(maxFocal))mm f/\(String(format: "%.1f", minAperture))-\(String(format: "%.1f", maxAperture))"
        }
    }

    private static func parseEXIFDate(_ dateStr: String) -> Date? {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        return formatter.date(from: dateStr)
    }

    private static func parseEXIFDate(dateStr: String) -> Date? {
        parseEXIFDate(dateStr)
    }

    private static func parseGPSTime(_ timeStr: String) -> Date? {
        // GPS time format: "HH:MM:SS"
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        return formatter.date(from: timeStr)
    }
}

// MARK: - UIDevice Extension for Model Name

extension UIDevice {
    /// Human-readable model name (e.g., "iPhone 15 Pro Max")
    var modelName: String {
        var systemInfo = utsname()
        uname(&systemInfo)
        let machineMirror = Mirror(reflecting: systemInfo.machine)
        let identifier = machineMirror.children.reduce("") { identifier, element in
            guard let value = element.value as? Int8, value != 0 else { return identifier }
            return identifier + String(UnicodeScalar(UInt8(value)))
        }

        // Map common identifiers to marketing names
        let modelMap: [String: String] = [
            // iPhone 15 series
            "iPhone16,1": "iPhone 15 Pro",
            "iPhone16,2": "iPhone 15 Pro Max",
            "iPhone15,4": "iPhone 15",
            "iPhone15,5": "iPhone 15 Plus",

            // iPhone 14 series
            "iPhone15,2": "iPhone 14 Pro",
            "iPhone15,3": "iPhone 14 Pro Max",
            "iPhone14,7": "iPhone 14",
            "iPhone14,8": "iPhone 14 Plus",

            // iPhone 13 series
            "iPhone14,2": "iPhone 13 Pro",
            "iPhone14,3": "iPhone 13 Pro Max",
            "iPhone14,4": "iPhone 13 mini",
            "iPhone14,5": "iPhone 13",

            // iPhone 12 series
            "iPhone13,1": "iPhone 12 mini",
            "iPhone13,2": "iPhone 12",
            "iPhone13,3": "iPhone 12 Pro",
            "iPhone13,4": "iPhone 12 Pro Max",

            // iPhone 11 series
            "iPhone12,1": "iPhone 11",
            "iPhone12,3": "iPhone 11 Pro",
            "iPhone12,5": "iPhone 11 Pro Max",

            // iPhone SE
            "iPhone14,6": "iPhone SE (3rd gen)",
            "iPhone12,8": "iPhone SE (2nd gen)",
            "iPhone8,4": "iPhone SE (1st gen)",

            // iPads (if needed)
            "iPad14,1": "iPad Pro 12.9\" (6th gen)",
            "iPad14,2": "iPad Pro 11\" (4th gen)",
        ]

        return modelMap[identifier] ?? identifier
    }
}