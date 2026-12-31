import AppKit
import SwiftUI

// Standalone macOS smoke test. Exercise a real TIFF → JPEG conversion and
// capture only offscreen views containing generated fixtures.
@main
@MainActor
struct Capture {
    static func main() async throws {
        _ = NSApplication.shared.setActivationPolicy(.prohibited)
        let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let work = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: work) }
        let options = CompressionOptions(resize: true, longestEdge: "512")
        var rows: [BatchItem] = []
        for name in ["Coast_03", "Field guide", "Cover"] {
            let url = work.appendingPathComponent(name + ".tiff")
            let image = NSImage(size: NSSize(width: 1280, height: 720), flipped: false) { rect in
                NSColor.systemBlue.setFill()
                rect.fill()
                NSColor.systemYellow.setFill()
                NSBezierPath(ovalIn: NSRect(x: 300, y: 80, width: 540, height: 540)).fill()
                return true
            }
            guard let source = image.tiffRepresentation else { throw CompressionError.invalidInput }
            try source.write(to: url)
            let input = try BatchInput(url: url)
            let result = try await FileProcessor(outputDirectory: work, update: { _, _ in }).process(input, options: options)
            let decoded = NSBitmapImageRep(data: try Data(contentsOf: result.file.url))
            precondition(decoded?.pixelsWide == 512 && decoded?.pixelsHigh == 288)
            precondition(result.file.url.pathExtension == "jpg" && result.sizes.saved > 0)
            let original = try Data(contentsOf: url)
            precondition(source == original)
            var row = BatchItem(input: input)
            row.phase = .finished(result)
            rows.append(row)
        }
        try capture([], options: CompressionOptions(), to: folder.appendingPathComponent("empty.png"))
        try capture(rows, options: options, to: folder.appendingPathComponent("results.png"))
        try capture(rows, options: options, to: folder.appendingPathComponent("dark.png"), dark: true)
    }

    private static func capture(_ rows: [BatchItem], options: CompressionOptions, to url: URL, dark: Bool = false) throws {
        let summary = BatchSummary(rows)
        let view = NSHostingView(rootView: VStack(spacing: 0) {
            if rows.isEmpty {
                DropZoneView(targeted: false, choose: {})
            } else {
                BatchHeader(summary: summary)
                Divider()
                ForEach(rows) { item in
                    FileRow(item: item, save: {}, retry: {}, remove: {})
                    Divider().padding(.leading, 64)
                }
                Spacer()
            }
            Divider()
            BatchFooter(summary: summary, options: options, importing: false, exporting: false, edit: {}, save: {})
                .background(Color(nsColor: .windowBackgroundColor))
        }
        .frame(width: 620, height: 510)
        .background(Color(nsColor: .textBackgroundColor))
        .environment(\.colorScheme, dark ? .dark : .light))
        view.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        view.frame = CGRect(x: 0, y: 0, width: 620, height: 510)
        view.layoutSubtreeIfNeeded()
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
            throw CompressionError.conversionFailed
        }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        guard let png = bitmap.representation(using: .png, properties: [:]) else {
            throw CompressionError.conversionFailed
        }
        try png.write(to: url, options: .withoutOverwriting)
    }
}
