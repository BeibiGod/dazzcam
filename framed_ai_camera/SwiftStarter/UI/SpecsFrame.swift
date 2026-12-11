// SpecsFrame.swift
// Framed AI Camera - Specs Frame Overlay for Camera Metadata
// Copy to your Xcode project: UI/SpecsFrame.swift

import SwiftUI
import CoreGraphics
import CoreImage

// MARK: - Specs Frame Style

/// Visual style for the specs frame
public struct SpecsFrameStyle: Sendable, Equatable {
    public var backgroundColor: Color
    public var textColor: Color
    public var accentColor: Color
    public var iconColor: Color
    public var fontSize: CGFloat
    public var iconSize: CGFloat
    public var spacing: CGFloat
    public var padding: CGFloat
    public var cornerRadius: CGFloat
    public var opacity: Double
    public var blurRadius: CGFloat
    public var showBackground: Bool

    public init(
        backgroundColor: Color = .black.opacity(0.75),
        textColor: Color = .white,
        accentColor: Color = .orange,
        iconColor: Color = .white,
        fontSize: CGFloat = 12,
        iconSize: CGFloat = 14,
        spacing: CGFloat = 8,
        padding: CGFloat = 16,
        cornerRadius: CGFloat = 12,
        opacity: Double = 1.0,
        blurRadius: CGFloat = 10,
        showBackground: Bool = true
    ) {
        self.backgroundColor = backgroundColor
        self.textColor = textColor
        self.accentColor = accentColor
        self.iconColor = iconColor
        self.fontSize = fontSize
        self.iconSize = iconSize
        self.spacing = spacing
        self.padding = padding
        self.cornerRadius = cornerRadius
        self.opacity = opacity
        self.blurRadius = blurRadius
        self.showBackground = showBackground
    }

    /// Classic film border style
    public static let film = SpecsFrameStyle(
        backgroundColor: .black.opacity(0.85),
        textColor: .white,
        accentColor: .yellow,
        iconColor: .white,
        fontSize: 11,
        iconSize: 13,
        spacing: 6,
        padding: 14,
        cornerRadius: 8,
        opacity: 0.95,
        blurRadius: 0,
        showBackground: true
    )

    /// Modern translucent style
    public static let modern = SpecsFrameStyle(
        backgroundColor: .clear,
        textColor: .primary,
        accentColor: .accentColor,
        iconColor: .secondary,
        fontSize: 12,
        iconSize: 14,
        spacing: 8,
        padding: 16,
        cornerRadius: 16,
        opacity: 1.0,
        blurRadius: 20,
        showBackground: true
    )

    /// Minimal style for stories/reels
    public static let minimal = SpecsFrameStyle(
        backgroundColor: .black.opacity(0.6),
        textColor: .white,
        accentColor: .white,
        iconColor: .white.opacity(0.8),
        fontSize: 10,
        iconSize: 12,
        spacing: 4,
        padding: 10,
        cornerRadius: 6,
        opacity: 0.9,
        blurRadius: 0,
        showBackground: true
    )

    /// No background - text only
    public static let overlay = SpecsFrameStyle(
        backgroundColor: .clear,
        textColor: .white,
        accentColor: .orange,
        iconColor: .white,
        fontSize: 11,
        iconSize: 13,
        spacing: 6,
        padding: 0,
        cornerRadius: 0,
        opacity: 1.0,
        blurRadius: 0,
        showBackground: false
    )
}

// MARK: - Specs Frame Position

/// Where to position the specs frame on the image
public enum SpecsFramePosition: String, Sendable, CaseIterable {
    case bottomLeading = "Bottom Left"
    case bottomTrailing = "Bottom Right"
    case topLeading = "Top Left"
    case topTrailing = "Top Right"
    case bottomCenter = "Bottom Center"
    case topCenter = "Top Center"
    case center = "Center"

    public var alignment: Alignment {
        switch self {
        case .bottomLeading: return .bottomLeading
        case .bottomTrailing: return .bottomTrailing
        case .topLeading: return .topLeading
        case .topTrailing: return .topTrailing
        case .bottomCenter: return .bottom
        case .topCenter: return .top
        case .center: return .center
        }
    }

    public var icon: String {
        switch self {
        case .bottomLeading: return "square.bottomleft.fill"
        case .bottomTrailing: return "square.bottomright.fill"
        case .topLeading: return "square.topleft.fill"
        case .topTrailing: return "square.topright.fill"
        case .bottomCenter: return "rectangle.bottomhalf.filled"
        case .topCenter: return "rectangle.tophalf.filled"
        case .center: return "square.fill"
        }
    }
}

// MARK: - Specs Item Row

/// Individual row in the specs frame
struct SpecsItemRow: View {
    let item: SpecsItem
    let style: SpecsFrameStyle

    var body: some View {
        HStack(spacing: style.spacing) {
            // Icon
            Image(systemName: item.icon)
                .font(.system(size: style.iconSize, weight: .medium))
                .foregroundStyle(style.iconColor)
                .frame(width: style.iconSize + 4)

            // Label and value
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Text(item.label)
                        .font(.system(size: style.fontSize, weight: .medium))
                        .foregroundStyle(style.accentColor)

                    Text(item.value)
                        .font(.system(size: style.fontSize, weight: .regular))
                        .foregroundStyle(style.textColor)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }

                if let detail = item.detail, !detail.isEmpty {
                    Text(detail)
                        .font(.system(size: style.fontSize - 1, weight: .light))
                        .foregroundStyle(style.textColor.opacity(0.6))
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 0)
        }
    }
}

// MARK: - Specs Frame View (SwiftUI)

/// SwiftUI view that renders the specs frame overlay
public struct SpecsFrameView: View {
    let items: [SpecsItem]
    let style: SpecsFrameStyle
    let position: SpecsFramePosition
    let maxWidth: CGFloat?
    let grouping: GroupingMode

    public enum GroupingMode: Sendable {
        case none
        case byCategory
        case compact
    }

    public init(
        items: [SpecsItem],
        style: SpecsFrameStyle = .modern,
        position: SpecsFramePosition = .bottomTrailing,
        maxWidth: CGFloat? = nil,
        grouping: GroupingMode = .byCategory
    ) {
        self.items = items
        self.style = style
        self.position = position
        self.maxWidth = maxWidth
        self.grouping = grouping
    }

    var groupedItems: [(category: SpecsCategory?, items: [SpecsItem])] {
        switch grouping {
        case .none:
            return [(nil, items)]
        case .byCategory:
            let grouped = Dictionary(grouping: items, by: { $0.category })
            return SpecsCategory.allCases.compactMap { cat in
                grouped[cat].map { (cat, $0) }
            }
        case .compact:
            // Group into rows of 2-3 items
            let chunked = items.chunked(into: 3)
            return chunked.enumerated().map { (i, chunk) in (nil, chunk) }
        }
    }

    public var body: some View {
        VStack(alignment: position.alignment.horizontal, spacing: style.spacing) {
            ForEach(groupedItems.indices, id: \.self) { groupIndex in
                let group = groupedItems[groupIndex]

                if grouping == .byCategory, let category = group.category {
                    // Category header
                    HStack(spacing: 4) {
                        Image(systemName: category.icon)
                            .font(.system(size: style.iconSize - 1))
                        Text(category.rawValue)
                            .font(.system(size: style.fontSize - 1, weight: .semibold))
                    }
                    .foregroundStyle(style.accentColor.opacity(0.8))
                    .padding(.vertical, 2)
                }

                VStack(alignment: position.alignment.horizontal, spacing: max(style.spacing - 2, 4)) {
                    ForEach(group.items) { item in
                        SpecsItemRow(item: item, style: style)
                    }
                }
            }
        }
        .padding(style.padding)
        .frame(maxWidth: maxWidth, alignment: position.alignment)
        .background {
            if style.showBackground {
                RoundedRectangle(cornerRadius: style.cornerRadius)
                    .fill(style.backgroundColor)
                    .overlay {
                        if style.blurRadius > 0 {
                            RoundedRectangle(cornerRadius: style.cornerRadius)
                                .fill(.ultraThinMaterial)
                                .opacity(0.3)
                        }
                    }
                    .blur(radius: style.blurRadius)
            }
        }
        .opacity(style.opacity)
    }
}

extension SpecsCategory {
    var icon: String {
        switch self {
        case .device: return "iphone.gen3"
        case .lens: return "camera.macro"
        case .exposure: return "sun.max.fill"
        case .whiteBalance: return "circle.lefthalf.filled.inverse"
        case .flash: return "bolt.fill"
        case .image: return "photo"
        case .location: return "location.fill"
        case .other: return "info.circle"
        }
    }
}

extension SpecsFramePosition {
    var horizontal: HorizontalAlignment {
        switch self {
        case .bottomLeading, .topLeading: return .leading
        case .bottomTrailing, .topTrailing: return .trailing
        case .bottomCenter, .topCenter, .center: return .center
        }
    }
}

extension Alignment {
    var horizontal: HorizontalAlignment {
        switch self {
        case .leading, .topLeading, .bottomLeading, .center: return .leading
        case .trailing, .topTrailing, .bottomTrailing: return .trailing
        default: return .center
        }
    }
}

// MARK: - Specs Frame Renderer (Core Image / UIKit)

/// Renders specs frame as CIImage for integration with existing pipeline
public struct SpecsFrameRenderer {
    let style: SpecsFrameStyle
    let position: SpecsFramePosition
    let config: SpecsFrameConfig
    let generator: SpecsFrameGenerator

    public init(
        style: SpecsFrameStyle = .modern,
        position: SpecsFramePosition = .bottomTrailing,
        config: SpecsFrameConfig = .full
    ) {
        self.style = style
        self.position = position
        self.config = config
        self.generator = SpecsFrameGenerator(config: config)
    }

    /// Render specs frame onto an image
    public func render(
        on image: CIImage,
        metadata: CameraMetadata,
        targetSize: CGSize? = nil
    ) -> CIImage {
        let items = generator.generateItems(from: metadata)
        let textImage = createTextOverlay(items: items, imageSize: image.extent.size)

        return compositeText(textImage, onto: image, targetSize: targetSize)
    }

    /// Render specs frame onto CVPixelBuffer
    public func render(
        on pixelBuffer: CVPixelBuffer,
        metadata: CameraMetadata
    ) -> CVPixelBuffer {
        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
        let result = render(on: ciImage, metadata: metadata)

        let context = CIContext(options: [.useSoftwareRenderer: false])
        var outputBuffer: CVPixelBuffer?
        CVPixelBufferCreate(
            kCFAllocatorDefault,
            CVPixelBufferGetWidth(pixelBuffer),
            CVPixelBufferGetHeight(pixelBuffer),
            CVPixelBufferGetPixelFormatType(pixelBuffer),
            nil,
            &outputBuffer
        )

        if let output = outputBuffer {
            context.render(result, to: output)
            return output
        }

        return pixelBuffer
    }

    // MARK: - Private Rendering

    private func createTextOverlay(items: [SpecsItem], imageSize: CGSize) -> CIImage {
        // Create a graphics context to draw text
        let renderer = UIGraphicsImageRenderer(size: imageSize)
        let uiImage = renderer.image { context in
            let cgContext = context.cgContext

            // Calculate layout
            let padding = style.padding
            let lineHeight = style.fontSize + 4
            let iconSize = style.iconSize
            let spacing = style.spacing

            // Group items by category for layout
            let grouped = Dictionary(grouping: items, by: { $0.category })
            var yOffset: CGFloat = padding
            let maxWidth = min(imageSize.width * 0.8, 300)

            for category in SpecsCategory.allCases {
                guard let catItems = grouped[category], !catItems.isEmpty else { continue }

                // Category header
                drawCategoryHeader(category, at: yOffset, context: cgContext, maxWidth: maxWidth)
                yOffset += lineHeight + 2

                // Items
                for item in catItems {
                    drawItem(item, at: yOffset, context: cgContext, maxWidth: maxWidth)
                    yOffset += lineHeight
                }

                yOffset += 4
            }
        }

        return CIImage(image: uiImage) ?? CIImage.empty()
    }

    private func drawCategoryHeader(_ category: SpecsCategory, at y: CGFloat, context: CGContext, maxWidth: CGFloat) {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: style.fontSize - 1, weight: .semibold),
            .foregroundColor: UIColor(style.accentColor)
        ]
        let text = "\(category.rawValue)  "
        let size = text.size(withAttributes: attrs)

        let x = position.horizontal == .leading ? style.padding : maxWidth - size.width - style.padding
        text.draw(at: CGPoint(x: x, y: y), withAttributes: attrs)
    }

    private func drawItem(_ item: SpecsItem, at y: CGFloat, context: CGContext, maxWidth: CGFloat) {
        let iconAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: style.iconSize, weight: .medium),
            .foregroundColor: UIColor(style.iconColor)
        ]
        let labelAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: style.fontSize, weight: .medium),
            .foregroundColor: UIColor(style.accentColor)
        ]
        let valueAttrs: [NSAttributedString.Key: Any] = [
            .font: UIFont.systemFont(ofSize: style.fontSize, weight: .regular),
            .foregroundColor: UIColor(style.textColor)
        ]

        let iconText = "\(item.icon)  "
        let labelText = "\(item.label): "
        let valueText = item.value

        let iconSize = iconText.size(withAttributes: iconAttrs)
        let labelSize = labelText.size(withAttributes: labelAttrs)
        let valueSize = valueText.size(withAttributes: valueAttrs)

        let totalWidth = iconSize.width + labelSize.width + valueSize.width
        let x = position.horizontal == .leading ? style.padding : maxWidth - totalWidth - style.padding

        var currentX = x
        iconText.draw(at: CGPoint(x: currentX, y: y), withAttributes: iconAttrs)
        currentX += iconSize.width
        labelText.draw(at: CGPoint(x: currentX, y: y), withAttributes: labelAttrs)
        currentX += labelSize.width
        valueText.draw(at: CGPoint(x: currentX, y: y), withAttributes: valueAttrs)
    }

    private func compositeText(_ textImage: CIImage, onto baseImage: CIImage, targetSize: CGSize?) -> CIImage {
        guard !textImage.extent.isEmpty else { return baseImage }

        // Calculate position
        let baseSize = baseImage.extent.size
        let textSize = textImage.extent.size
        let targetW = targetSize?.width ?? baseSize.width
        let targetH = targetSize?.height ?? baseSize.height

        var transform = CGAffineTransform.identity

        switch position {
        case .bottomLeading:
            transform = transform.translatedBy(x: style.padding, y: style.padding)
        case .bottomTrailing:
            transform = transform.translatedBy(x: targetW - textSize.width - style.padding, y: style.padding)
        case .topLeading:
            transform = transform.translatedBy(x: style.padding, y: targetH - textSize.height - style.padding)
        case .topTrailing:
            transform = transform.translatedBy(x: targetW - textSize.width - style.padding, y: targetH - textSize.height - style.padding)
        case .bottomCenter:
            transform = transform.translatedBy(x: (targetW - textSize.width) / 2, y: style.padding)
        case .topCenter:
            transform = transform.translatedBy(x: (targetW - textSize.width) / 2, y: targetH - textSize.height - style.padding)
        case .center:
            transform = transform.translatedBy(x: (targetW - textSize.width) / 2, y: (targetH - textSize.height) / 2)
        }

        let positionedText = textImage.transformed(by: transform)

        // Composite with background if needed
        if style.showBackground {
            let bgRect = positionedText.extent.insetBy(dx: -style.padding, dy: -style.padding/2)
            let background = CIImage(color: CIColor(color: UIColor(style.backgroundColor)))
                .cropped(to: bgRect)
                .transformed(by: transform)

            let withBackground = positionedText.composited(over: background)
            return withBackground.composited(over: baseImage)
        }

        return positionedText.composited(over: baseImage)
    }
}

// MARK: - Specs Frame Capture Integration

/// Handles capturing photo with specs frame applied
public struct SpecsFrameCapture {
    let renderer: SpecsFrameRenderer
    let extractor: CameraMetadataExtractor = CameraMetadataExtractor()

    public init(renderer: SpecsFrameRenderer = SpecsFrameRenderer()) {
        self.renderer = renderer
    }

    /// Capture photo with specs frame from AVCapturePhoto
    public func captureWithSpecs(
        photo: AVCapturePhoto,
        completion: @escaping (CVPixelBuffer?, CameraMetadata?) -> Void
    ) {
        let metadata = extractor.extract(from: photo)

        guard let pixelBuffer = photo.pixelBuffer else {
            completion(nil, metadata)
            return
        }

        let result = renderer.render(on: pixelBuffer, metadata: metadata)
        completion(result, metadata)
    }

    /// Capture from image data (e.g., saved photo)
    public func captureWithSpecs(
        from imageData: Data,
        completion: @escaping (CIImage?, CameraMetadata?) -> Void
    ) {
        guard let source = CGImageSourceCreateWithData(imageData as CFData, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            completion(nil, nil)
            return
        }

        let metadata = extractor.extract(from: imageData)
        let ciImage = CIImage(cgImage: cgImage)

        if let metadata = metadata {
            let result = renderer.render(on: ciImage, metadata: metadata)
            completion(result, metadata)
        } else {
            completion(ciImage, nil)
        }
    }
}

// MARK: - SwiftUI Preview

#if canImport(SwiftUI)
import SwiftUI

struct SpecsFrameView_Previews: PreviewProvider {
    static let sampleItems = [
        SpecsItem(icon: "iphone.gen3.radiowaves.left.and.right", label: "Device", value: "iPhone 15 Pro Max", category: .device, detail: "iPhone"),
        SpecsItem(icon: "camera.macro", label: "Lens", value: "Main Camera", category: .lens, detail: "Apple"),
        SpecsItem(icon: "camera.aperture", label: "Focal Length", value: "24mm", category: .lens, detail: "35mm equivalent"),
        SpecsItem(icon: "circle.lefthalf.filled", label: "Aperture", value: "f/1.78", category: .lens, detail: "Max: f/1.78"),
        SpecsItem(icon: "sun.max.fill", label: "ISO", value: "100", category: .exposure),
        SpecsItem(icon: "timer", label: "Shutter", value: "1/125", category: .exposure),
        SpecsItem(icon: "plusminus", label: "EV", value: "+0.3", category: .exposure),
        SpecsItem(icon: "circle.lefthalf.filled.inverse", label: "WB", value: "Auto", category: .whiteBalance),
        SpecsItem(icon: "thermometer", label: "Temp", value: "5500K", category: .whiteBalance),
        SpecsItem(icon: "bolt.slash", label: "Flash", value: "Off", category: .flash),
        SpecsItem(icon: "photo", label: "Resolution", value: "4032×3024 (12MP)", category: .image),
        SpecsItem(icon: "calendar", label: "Date", value: "Dec 10, 2026", category: .other),
        SpecsItem(icon: "app.fill", label: "App", value: "Framed AI Camera", category: .other),
    ]

    static var previews: some View {
        Group {
            // Modern style
            ZStack {
                Color.gray.opacity(0.3)
                SpecsFrameView(
                    items: sampleItems,
                    style: .modern,
                    position: .bottomTrailing
                )
            }
            .previewDisplayName("Modern Style")

            // Film style
            ZStack {
                Color.gray.opacity(0.3)
                SpecsFrameView(
                    items: sampleItems,
                    style: .film,
                    position: .bottomLeading
                )
            }
            .previewDisplayName("Film Style")

            // Minimal style
            ZStack {
                Color.gray.opacity(0.3)
                SpecsFrameView(
                    items: Array(sampleItems.prefix(6)),
                    style: .minimal,
                    position: .bottomTrailing,
                    grouping: .compact
                )
            }
            .previewDisplayName("Minimal/Compact")

            // Overlay style
            ZStack {
                Color.gray.opacity(0.3)
                SpecsFrameView(
                    items: sampleItems,
                    style: .overlay,
                    position: .bottomTrailing
                )
            }
            .previewDisplayName("Overlay Only")
        }
        .padding()
        .previewLayout(.sizeThatFits)
    }
}
#endif

// MARK: - Array Extension for Chunking

extension Array {
    func chunked(into size: Int) -> [[Element]] {
        stride(from: 0, to: count, by: size).map {
            Array(self[$0..<Swift.min($0 + size, count)])
        }
    }
}