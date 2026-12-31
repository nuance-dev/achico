import Foundation
import Observation

// Only app-created files get this owner. An in-flight job keeps its input alive
// even if the row disappears or the window closes.
final class TemporaryFile {
    let url: URL

    init(_ url: URL) { self.url = url }

    deinit { try? FileManager.default.removeItem(at: url) }
}

struct BatchInput: Identifiable {
    let id = UUID()
    let url: URL
    let name: String
    let bytes: Int64
    let staged: TemporaryFile?

    init(url: URL, named name: String? = nil, staged: TemporaryFile? = nil) throws {
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard values.isRegularFile == true, let size = values.fileSize, size > 0 else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.url = url
        self.name = name ?? url.lastPathComponent
        self.bytes = Int64(size)
        self.staged = staged
    }
}

struct SizeComparison: Equatable {
    let input: Int64
    let output: Int64

    var saved: Int64 { input - output }
    var fraction: Double { input > 0 ? min(1, Double(output) / Double(input)) : 0 }

    static func format(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }

    var change: String {
        guard input > 0, saved != 0 else { return "Same size" }
        let percent = 100 * Double(abs(saved)) / Double(input)
        let value = percent < 1 ? "<1" : (saved > 0 && percent > 99 ? ">99" : String(format: "%.0f", percent))
        return "\(value)% " + (saved > 0 ? "smaller" : "larger")
    }

    var sizes: String { "\(Self.format(input)) → \(Self.format(output))" }
}

struct CompressedFile {
    let file: TemporaryFile
    let sizes: SizeComparison
}

struct CompressionOptions: Equatable {
    var jpegQuality = 70
    var resize = false
    var longestEdge = "2048"

    var pixels: Int? {
        guard resize, let n = Int(longestEdge), (16...32768).contains(n) else { return nil }
        return n
    }

    var isValid: Bool { (10...100).contains(jpegQuality) && (!resize || pixels != nil) }
    var summary: String { "JPEG \(jpegQuality)%" + (pixels.map { " · \($0) px" } ?? "") }
}

struct BatchItem: Identifiable {
    enum Phase {
        case queued
        case running(progress: Double, estimate: Int64?)
        case finished(CompressedFile)
        case failed(String)
    }

    let input: BatchInput
    var id: UUID { input.id }
    var phase = Phase.queued
    var savedURL: URL?
    var saveError: String?

    var output: CompressedFile? {
        if case let .finished(output) = phase { return output }
        return nil
    }

    var isSmaller: Bool { (output?.sizes.saved ?? 0) > 0 }
    var isFailed: Bool {
        if case .failed = phase { return true }
        return false
    }
}

struct BatchSummary {
    let count: Int
    let completed: Int
    let failed: Int
    let smaller: Int
    let sizes: SizeComparison
    let pending: [BatchItem]

    init(_ items: [BatchItem]) {
        count = items.count
        failed = items.filter(\.isFailed).count
        completed = items.compactMap(\.output).count + failed
        let reduced = items.filter(\.isSmaller)
        smaller = reduced.count
        pending = reduced.filter { $0.savedURL == nil }
        let measurements = reduced.compactMap { $0.output?.sizes }
        sizes = SizeComparison(input: measurements.reduce(0) { $0 + $1.input },
                               output: measurements.reduce(0) { $0 + $1.output })
    }

    var title: String {
        if completed < count { return "Compressing \(count == 1 ? "1 file" : "\(count) files")" }
        if smaller > 0 { return "\(SizeComparison.format(sizes.saved)) smaller" }
        return failed == count ? "Compression failed" : "No smaller copies"
    }

    var detail: String {
        var parts: [String] = []
        if completed < count { parts.append("\(completed) of \(count) finished") }
        if smaller > 0 {
            parts.append(smaller == 1 ? "1 smaller copy" : "\(smaller) smaller copies")
        }
        let skipped = completed - smaller - failed
        if skipped > 0 { parts.append("\(skipped) skipped") }
        if failed > 0 { parts.append("\(failed) failed") }
        return parts.joined(separator: " · ")
    }
}

@Observable @MainActor
final class CompressionBatch {
    typealias Update = @MainActor (_ progress: Double, _ estimate: Int64?) -> Void
    typealias Run = @MainActor (BatchInput, CompressionOptions, @escaping Update) async throws -> CompressedFile

    private let run: Run
    private var tasks: [UUID: Task<Void, Never>] = [:]
    private(set) var items: [BatchItem] = []
    private(set) var options = CompressionOptions()
    var isBusy: Bool { !tasks.isEmpty }

    init(run: @escaping Run) { self.run = run }

    func add(_ inputs: [BatchInput]) {
        items.append(contentsOf: inputs.map { BatchItem(input: $0) })
        schedule()
    }

    func remove(_ id: UUID) {
        tasks[id]?.cancel()
        items.removeAll { $0.id == id }
    }

    func clear() {
        tasks.values.forEach { $0.cancel() }
        items.removeAll()
    }

    func retry(_ id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }), items[index].isFailed else { return }
        items[index].phase = .queued
        schedule()
    }

    func apply(_ newOptions: CompressionOptions) {
        guard !isBusy, newOptions.isValid, options != newOptions else { return }
        options = newOptions
        items = items.map { BatchItem(input: $0.input) }
        schedule()
    }

    func recordExport(_ id: UUID, result: Result<URL, Error>) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        switch result {
        case let .success(url):
            items[index].savedURL = url
            items[index].saveError = nil
        case let .failure(error):
            items[index].saveError = error.localizedDescription
        }
    }

    // Keep memory and concurrent AV exports bounded, including cancelling jobs.
    private func schedule() {
        while tasks.count < 2, let index = items.firstIndex(where: {
            if case .queued = $0.phase { return true }
            return false
        }) {
            let input = items[index].input
            let id = input.id
            items[index].phase = .running(progress: 0, estimate: nil)
            tasks[id] = Task { [weak self, run, options] in
                defer {
                    self?.tasks[id] = nil
                    self?.schedule()
                }
                do {
                    try Task.checkCancellation()
                    let result = try await run(input, options) { [weak self] progress, estimate in
                        guard let self, let i = self.items.firstIndex(where: { $0.id == id }),
                              case .running = self.items[i].phase else { return }
                        self.items[i].phase = .running(progress: progress, estimate: estimate)
                    }
                    self?.finish(id, with: .finished(result))
                } catch {
                    self?.finish(id, with: .failed(error.localizedDescription))
                }
            }
        }
    }

    private func finish(_ id: UUID, with phase: BatchItem.Phase) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].phase = phase
    }
}
