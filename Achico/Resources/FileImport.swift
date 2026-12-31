import Foundation
import UniformTypeIdentifiers

enum FileImport {
    static let types: [UTType] = [
        .pdf, .jpeg, .tiff, .png, .heic, .gif, .bmp, .webP, .svg, .rawImage, .ico,
        .mpeg4Movie, .movie, .avi, .mpeg2Video, .quickTimeMovie, .mpeg4Audio, .mp3, .wav, .aiff
    ]

    static func read(_ url: URL) throws -> BatchInput {
        guard CompressionFormat(url: url) != .unknown else { throw CompressionError.unsupportedFormat }
        return try BatchInput(url: url)
    }

    private static func fileURLData(_ provider: NSItemProvider) async -> Data? {
        await withCheckedContinuation { continuation in
            provider.loadDataRepresentation(for: .fileURL) { data, _ in
                continuation.resume(returning: data)
            }
        }
    }

    static func dropped(_ provider: NSItemProvider) async throws -> BatchInput {
        // Finder supplies a URL. Other apps may only offer a short-lived
        // representation that must be copied before the callback returns.
        if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier),
           let data = await fileURLData(provider),
           let url = URL(dataRepresentation: data, relativeTo: nil), url.isFileURL,
           let input = try? read(url) {
            return input
        }
        guard let type = types.first(where: { provider.hasItemConformingToTypeIdentifier($0.identifier) })
        else { throw CompressionError.unsupportedFormat }
        return try await withCheckedThrowingContinuation { continuation in
            provider.loadFileRepresentation(forTypeIdentifier: type.identifier) { url, error in
                do {
                    guard let url else { throw error ?? CompressionError.invalidInput }
                    let source = try read(url)
                    let staged = TemporaryFile(FileManager.default.temporaryDirectory
                        .appendingPathComponent(UUID().uuidString).appendingPathExtension(url.pathExtension))
                    try FileManager.default.copyItem(at: url, to: staged.url)
                    continuation.resume(returning: try BatchInput(url: staged.url, named: source.name, staged: staged))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }
}
