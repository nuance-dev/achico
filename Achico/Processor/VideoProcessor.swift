import AVFoundation
import Foundation

enum VideoProcessor {
    static func compress(
        _ url: URL, to output: URL, longestEdge: CGFloat?, update: @escaping CompressionBatch.Update
    ) async throws {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .video).first,
              let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHighestQuality)
        else { throw CompressionError.videoProcessingFailed }

        let size = try await track.load(.naturalSize)
        let transform = try await track.load(.preferredTransform)
        let bounds = CGRect(origin: .zero, size: size).applying(transform)
        guard bounds.width > 0, bounds.height > 0 else { throw CompressionError.invalidInput }
        let edge = max(bounds.width, bounds.height)
        let scale = min(1, (longestEdge ?? edge) / edge)
        let composition = AVMutableVideoComposition()
        // H.264 needs even dimensions. Measure after rotation for portrait videos.
        composition.renderSize = CGSize(
            width: max(2, floor(bounds.width * scale / 2) * 2),
            height: max(2, floor(bounds.height * scale / 2) * 2)
        )
        composition.frameDuration = CMTime(value: 1, timescale: 30)
        let instruction = AVMutableVideoCompositionInstruction()
        instruction.timeRange = CMTimeRange(start: .zero, duration: try await asset.load(.duration))
        let layer = AVMutableVideoCompositionLayerInstruction(assetTrack: track)
        let scaled = transform
            .concatenating(CGAffineTransform(translationX: -bounds.minX, y: -bounds.minY))
            .concatenating(CGAffineTransform(scaleX: scale, y: scale))
        layer.setTransform(scaled, at: .zero)
        instruction.layerInstructions = [layer]
        composition.instructions = [instruction]
        session.videoComposition = composition
        session.outputURL = output
        session.outputFileType = .mp4
        try await session.compress(update: update)
    }
}

extension AVAssetExportSession {
    func compress(update: @escaping CompressionBatch.Update) async throws {
        let length = try? await estimatedOutputFileLengthInBytes
        let estimate = length.flatMap { $0 > 0 ? $0 : nil }
        try Task.checkCancellation()
        let monitor = Task {
            while !Task.isCancelled {
                await update(Double(progress), estimate)
                try await Task.sleep(for: .milliseconds(150))
            }
        }
        defer { monitor.cancel() }
        if #available(macOS 15, *), let outputURL, let outputFileType {
            try await export(to: outputURL, as: outputFileType)
        } else {
            await withTaskCancellationHandler {
                await export()
            } onCancel: {
                self.cancelExport()
            }
            if let error { throw error }
            guard status == .completed else { throw CompressionError.compressionFailed }
        }
    }
}
