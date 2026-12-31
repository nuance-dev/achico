import Foundation

@main
struct BatchChecks {
    @MainActor
    static func main() async throws {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: folder) }

        func fixture(_ name: String, _ count: Int = 1000) throws -> URL {
            let url = folder.appendingPathComponent(name)
            try Data(repeating: 42, count: count).write(to: url)
            return url
        }

        let formats = [
            "jpg": ["JPEG", "HEIC", "tif", "tiff", "cr2", "nef", "arw"],
            "png": ["png", "bmp", "ico"],
            "mp4": ["mp4", "m4v", "mov", "avi", "mpg", "mpeg", "qt"],
            "m4a": ["wav", "aiff", "aif", "mp3", "m4a"]
        ]
        for (expected, extensions) in formats {
            for ext in extensions {
                let input = folder.appendingPathComponent("test." + ext)
                precondition(CompressionFormat(url: input).defaultOutputExtension == expected)
            }
        }
        precondition(CompressionFormat(url: folder.appendingPathComponent("test.txt")) == .unknown)
        print("PASS  Image, audio and video output extensions")

        let source = try fixture("demo_take_03.wav")
        let encoded = try fixture("output.m4a", 600)
        let copy = CopyExport(source: encoded, originalName: source.lastPathComponent)
        precondition(copy.suggestedName == "demo_take_03_compressed.m4a")
        let existing = try fixture(copy.suggestedName, 42)
        do {
            _ = try copy.save(to: existing)
            fatalError("Single save overwrote a file")
        } catch CocoaError.fileWriteFileExists {}
        do {
            _ = try copy.save(to: source)
            fatalError("Mismatched extension accepted")
        } catch CocoaError.fileWriteInvalidFileName {}
        let second = try copy.save(in: folder)
        let third = try copy.save(in: folder)
        precondition(second.lastPathComponent == "demo_take_03_compressed 2.m4a")
        precondition(third.lastPathComponent == "demo_take_03_compressed 3.m4a")
        let sizes = try [source, existing, second, third].map { try Data(contentsOf: $0).count }
        precondition(sizes == [1000, 42, 600, 600])
        print("PASS  Keep existing files, converted extension, underscores and numbered copies")

        let options = CompressionOptions(jpegQuality: 82, resize: true, longestEdge: "960")
        precondition(options.isValid && options.pixels == 960)
        for invalid in ["", "NaN", "0", "-100", "32.5", "32769"] {
            precondition(!CompressionOptions(resize: true, longestEdge: invalid).isValid)
        }
        precondition(SizeComparison(input: 1000, output: 999).change == "<1% smaller")
        precondition(SizeComparison(input: 1000, output: 1000).change == "Same size")
        precondition(SizeComparison(input: 1000, output: 1100).change == "10% larger")
        do {
            _ = try BatchInput(url: fixture("empty.jpg", 0))
            fatalError("Empty file accepted")
        } catch CocoaError.fileReadCorruptFile {}
        print("PASS  Resize validation, size changes and invalid input")

        let inputs = try (0..<5).map { try BatchInput(url: fixture("frame_\($0).jpg")) }
        let batch = CompressionBatch { input, settings, update in
            update(0.25, 300)
            try await Task.sleep(for: .milliseconds(30))
            if input.id == inputs[2].id && !settings.resize { throw CocoaError(.fileReadCorruptFile) }
            let file = TemporaryFile(folder.appendingPathComponent(UUID().uuidString + ".jpg"))
            let count = input.id == inputs[3].id ? 1100 : settings.jpegQuality * 10
            try Data(repeating: 0, count: count).write(to: file.url)
            return CompressedFile(file: file, sizes: SizeComparison(input: 1000, output: Int64(count)))
        }
        func waitForBatch() async throws {
            for _ in 0..<200 {
                if !batch.isBusy { return }
                try await Task.sleep(for: .milliseconds(10))
            }
            fatalError("Queue stalled")
        }
        batch.add(Array(inputs.prefix(4)))
        guard case .running = batch.items[1].phase, case .queued = batch.items[2].phase else {
            fatalError("Incorrect worker limit")
        }
        batch.add([inputs[4]])
        batch.remove(inputs[0].id)
        batch.apply(options)
        precondition(batch.options != options)
        try await waitForBatch()
        let summary = BatchSummary(batch.items)
        precondition(summary.completed == 4 && summary.failed == 1 && summary.smaller == 2)
        precondition(summary.sizes == SizeComparison(input: 2000, output: 1400))
        precondition(summary.pending.map(\.id) == [inputs[1].id, inputs[4].id])
        print("PASS  Two workers, append, remove, failure isolation and measured-only totals")

        batch.recordExport(inputs[1].id, result: .success(second))
        batch.recordExport(inputs[4].id, result: .failure(CocoaError(.fileWriteNoPermission)))
        precondition(BatchSummary(batch.items).pending.map(\.id) == [inputs[4].id])
        precondition(batch.items.last?.saveError != nil)
        batch.retry(inputs[2].id)
        precondition(batch.isBusy)
        try await waitForBatch()
        batch.apply(options)
        try await waitForBatch()
        precondition(BatchSummary(batch.items).sizes.output == 2460)
        precondition(BatchSummary(batch.items).pending.count == 3)
        precondition(batch.items.allSatisfy { $0.savedURL == nil && $0.saveError == nil })
        let outputs = batch.items.compactMap { $0.output?.file.url }
        batch.clear()
        precondition(outputs.allSatisfy { !fm.fileExists(atPath: $0.path) })
        batch.add(inputs)
        batch.clear()
        try await waitForBatch()
        precondition(batch.items.isEmpty && inputs.allSatisfy { fm.fileExists(atPath: $0.url.path) })
        print("PASS  Partial saves, retry, recompression, cancellation and cleanup")
    }
}
