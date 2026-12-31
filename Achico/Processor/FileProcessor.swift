import AVFoundation
import AppKit
import CoreGraphics
import Foundation
import PDFKit
import Quartz
import UniformTypeIdentifiers

enum CompressionError: LocalizedError {
    case unsupportedFormat
    case conversionFailed
    case compressionFailed
    case invalidInput
    case videoProcessingFailed

    var errorDescription: String? {
        switch self {
        case .unsupportedFormat:
            return "This file format is not supported"
        case .conversionFailed:
            return "Failed to convert the file"
        case .compressionFailed:
            return "Failed to compress the file"
        case .invalidInput:
            return "The input file is invalid or corrupted"
        case .videoProcessingFailed:
            return "Failed to process video file"
        }
    }
}

final class FileProcessor {
    private let update: CompressionBatch.Update

    private let outputDirectory: URL

    init(outputDirectory: URL = CacheManager.shared.cacheDirectory, update: @escaping CompressionBatch.Update) {
        self.outputDirectory = outputDirectory
        self.update = update
    }

    func process(_ input: BatchInput, options: CompressionOptions) async throws -> CompressedFile {
        let url = input.url
        let type = CompressionFormat(url: url)
        guard type != .unknown else { throw CompressionError.unsupportedFormat }
        let settings = CompressionSettings(
            quality: CGFloat(options.jpegQuality) / 100,
            preserveMetadata: true,
            maxDimension: options.pixels.map { CGFloat($0) }
        )
        var ext = type.defaultOutputExtension
        var webImage: NSImage?
        if type == .webp {
            guard let image = NSImage(contentsOf: url) else { throw CompressionError.conversionFailed }
            webImage = image
            ext = imageHasAlpha(image) ? "png" : "jpg"
        } else if type == .gif {
            guard let image = CGImageSourceCreateWithURL(url as CFURL, nil) else {
                throw CompressionError.conversionFailed
            }
            if CGImageSourceGetCount(image) == 1 { ext = "png" }
        }

        // Choose the encoded type once, before writing, measuring or exporting.
        let file = TemporaryFile(outputDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension(ext))
        let destination = file.url
        try Task.checkCancellation()
        let original = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard original > 0 else { throw CompressionError.invalidInput }
        if type.isVideo {
            try await VideoProcessor.compress(
                url, to: destination, longestEdge: settings.maxDimension, update: update)
        } else if type.isAudio {
            try await processAudio(from: url, to: destination)
        } else {
            switch type {
            case .pdf:
                try processPDF(from: url, to: destination)
            case .svg:
                try processSVG(from: url, to: destination)
            case .raw:
                try processRAW(from: url, to: destination, settings: settings)
            case .gif where ext == "gif":
                guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
                    throw CompressionError.conversionFailed
                }
                try compressAnimatedGIF(
                    source, frameCount: CGImageSourceGetCount(source), to: destination,
                    maxDimension: settings.maxDimension)
            default:
                guard let image = webImage ?? NSImage(contentsOf: url),
                    let data = compressImage(image, format: ext == "png" ? .png : .jpeg, settings: settings)
                else { throw CompressionError.conversionFailed }
                try data.write(to: destination)
            }
        }
        try Task.checkCancellation()
        guard let encoded = try destination.resourceValues(forKeys: [.fileSizeKey]).fileSize, encoded > 0 else {
            throw CompressionError.compressionFailed
        }
        return CompressedFile(file: file, sizes: SizeComparison(input: Int64(original), output: Int64(encoded)))
    }

    private func processAudio(from url: URL, to destination: URL) async throws {
        let asset = AVURLAsset(url: url)
        let composition = AVMutableComposition()
        guard let audioTrack = try await asset.loadTracks(withMediaType: .audio).first,
            let track = composition.addMutableTrack(
                withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
        else { throw CompressionError.invalidInput }
        let duration = try await asset.load(.duration)
        try track.insertTimeRange(CMTimeRange(start: .zero, duration: duration), of: audioTrack, at: .zero)
        guard let session = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetAppleM4A)
        else { throw CompressionError.compressionFailed }
        session.outputURL = destination
        session.outputFileType = .m4a
        try await session.compress(update: update)
    }

    private func processSVG(from url: URL, to tempURL: URL) throws {
        guard let data = try? Data(contentsOf: url),
            let svgString = String(data: data, encoding: .utf8)
        else {
            throw CompressionError.conversionFailed
        }

        let cleanedSVG =
            svgString
            .replacingOccurrences(of: "<!--[\\s\\S]*?-->", with: "", options: .regularExpression)
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .replacingOccurrences(of: "> <", with: "><")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        try cleanedSVG.data(using: .utf8)?.write(to: tempURL)
    }

    private func processRAW(from url: URL, to tempURL: URL, settings: CompressionSettings) throws {
        guard let imageSource = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            throw CompressionError.conversionFailed
        }

        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: settings.maxDimension ?? 2048,
        ]

        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(imageSource, 0, options as CFDictionary) else {
            throw CompressionError.conversionFailed
        }

        let image = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
        guard let compressedData = compressImage(image, format: .jpeg, settings: settings) else {
            throw CompressionError.compressionFailed
        }

        try compressedData.write(to: tempURL)
    }

    // MARK: - Private Methods - Format-Specific Processing
    private func processPDF(from url: URL, to tempURL: URL) throws {
        guard let document = PDFDocument(url: url),
              document.pageCount > 0, !document.isEncrypted, !document.isLocked else {
            throw CompressionError.invalidInput
        }

        // Apply the macOS filter to embedded images. A page-wide JPEG would
        // flatten transparency and discard searchable text and links.
        try Task.checkCancellation()
        let preset = URL(fileURLWithPath: "/System/Library/Filters/Reduce File Size.qfilter")
        guard let filter = QuartzFilter(url: preset) else { throw CompressionError.compressionFailed }
        let options: [PDFDocumentWriteOption: Any] = [
            PDFDocumentWriteOption(rawValue: "QuartzFilter"): filter
        ]
        guard document.write(to: tempURL, withOptions: options),
              let output = PDFDocument(url: tempURL), output.pageCount == document.pageCount else {
            throw CompressionError.compressionFailed
        }

        for index in 0..<document.pageCount {
            try Task.checkCancellation()
            try autoreleasepool {
                guard let source = document.page(at: index), let copy = output.page(at: index),
                      copy.rotation == source.rotation,
                      copy.annotations.count == source.annotations.count,
                      copy.bounds(for: .mediaBox) == source.bounds(for: .mediaBox),
                      copy.bounds(for: .cropBox) == source.bounds(for: .cropBox) else {
                    throw CompressionError.compressionFailed
                }
            }
        }
    }

    // MARK: - Private Methods - Helper Functions
    private func compressImage(_ image: NSImage, format: NSBitmapImageRep.FileType, settings: CompressionSettings)
        -> Data?
    {

        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let processedCGImage: CGImage
        if let limit = settings.maxDimension {
            guard let resized = resizeImage(cgImage, maxDimension: limit) else { return nil }
            processedCGImage = resized
        } else {
            processedCGImage = cgImage
        }
        let bitmapRep = NSBitmapImageRep(cgImage: processedCGImage)

        var compressionProperties: [NSBitmapImageRep.PropertyKey: Any] = [:]

        switch format {
        case .jpeg:
            compressionProperties[.compressionFactor] = settings.quality
        case .png:
            compressionProperties[.compressionFactor] = 1.0
        default:
            break
        }

        return bitmapRep.representation(using: format, properties: compressionProperties)
    }

    private func imageHasAlpha(_ image: NSImage) -> Bool {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return false
        }

        let alphaInfo = cgImage.alphaInfo
        return alphaInfo != .none && alphaInfo != .noneSkipLast && alphaInfo != .noneSkipFirst
    }

    private func resizeImage(_ cgImage: CGImage, maxDimension: CGFloat) -> CGImage? {
        let currentWidth = CGFloat(cgImage.width)
        let currentHeight = CGFloat(cgImage.height)

        // Calculate scale factor to maintain aspect ratio
        let scaleFactor = min(maxDimension / currentWidth, maxDimension / currentHeight)

        // Only resize if the image is larger than maxDimension
        if scaleFactor >= 1.0 {
            return cgImage
        }

        let newWidth = max(1, Int(currentWidth * scaleFactor))
        let newHeight = max(1, Int(currentHeight * scaleFactor))

        // Create a bitmap context with the proper color space and bitmap info
        let bitmapInfo: UInt32
        if cgImage.alphaInfo == .none {
            bitmapInfo = CGImageAlphaInfo.noneSkipLast.rawValue
        } else {
            bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue
        }

        guard
            let context = CGContext(
                data: nil,
                width: newWidth,
                height: newHeight,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: bitmapInfo
            )
        else {
            print("Debug - Failed to create context")
            return nil
        }

        // Set high quality image interpolation
        context.interpolationQuality = .high

        // Draw the image in the new size
        let newRect = CGRect(x: 0, y: 0, width: newWidth, height: newHeight)
        context.draw(cgImage, in: newRect)

        // Get the resized image
        guard let resizedImage = context.makeImage() else {

            return nil
        }

        return resizedImage
    }

    private func compressAnimatedGIF(
        _ imageSource: CGImageSource, frameCount: Int, to url: URL, maxDimension: CGFloat?
    ) throws {
        guard
            let destination = CGImageDestinationCreateWithURL(
                url as CFURL,
                UTType.gif.identifier as CFString,
                frameCount,
                nil
            )
        else {
            throw CompressionError.compressionFailed
        }

        if let properties = CGImageSourceCopyProperties(imageSource, nil) {
            CGImageDestinationSetProperties(destination, properties)
        }

        for i in 0..<frameCount {
            try Task.checkCancellation()
            try autoreleasepool {
                guard let frameProperties = CGImageSourceCopyPropertiesAtIndex(imageSource, i, nil) else {
                    throw CompressionError.invalidInput
                }

                // Extract GIF-specific properties
                let gifProperties =
                    (frameProperties as Dictionary)[kCGImagePropertyGIFDictionary] as? [CFString: Any]

                // Get delay time for the frame
                let defaultDelay = 0.1
                let delayTime: Double
                if let delay = gifProperties?[kCGImagePropertyGIFDelayTime] as? Double {
                    delayTime = delay
                } else {
                    delayTime = defaultDelay
                }

                // Create optimized frame
                guard let frame = CGImageSourceCreateImageAtIndex(imageSource, i, nil) else {
                    throw CompressionError.invalidInput
                }
                let frameImage = maxDimension.flatMap { resizeImage(frame, maxDimension: $0) } ?? frame

                // Prepare frame properties for destination
                let destFrameProperties: [CFString: Any] = [
                    kCGImagePropertyGIFDictionary: [
                        kCGImagePropertyGIFDelayTime: delayTime
                    ]
                ]

                CGImageDestinationAddImage(destination, frameImage, destFrameProperties as CFDictionary)
            }

            DispatchQueue.main.async {
                self.update(Double(i + 1) / Double(frameCount), nil)
            }
        }

        if !CGImageDestinationFinalize(destination) {
            throw CompressionError.compressionFailed
        }
    }

}
