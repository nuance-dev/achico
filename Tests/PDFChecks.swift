import AppKit
import CoreText
import PDFKit

// Synthetic inputs only. Render onto both clear and white canvases so a
// flattened page cannot pass merely by looking right on white paper.
@main
struct PDFChecks {
    static let rgb = CGColorSpace(name: CGColorSpace.sRGB)!

    static func bitmap(_ width: Int, _ height: Int, opaque: Bool = false) -> CGContext {
        CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                  bytesPerRow: 4 * width, space: rgb,
                  bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | (opaque ? CGImageAlphaInfo.noneSkipLast : CGImageAlphaInfo.premultipliedLast).rawValue)!
    }

    static func fixture(at url: URL) {
        var box = CGRect(x: 0, y: 0, width: 612, height: 792)
        let pdf = CGContext(url as CFURL, mediaBox: &box, nil)!
        for var page in [box, CGRect(x: 0, y: 0, width: 595, height: 842),
                         CGRect(x: 0, y: 0, width: 375, height: 267)] {
            pdf.beginPage(mediaBox: &page)
            pdf.setFillColor(red: 0.9, green: 0.2, blue: 0.1, alpha: 1)
            pdf.fill(CGRect(x: 20, y: 20, width: 95, height: 95))
            pdf.endPage()
        }

        box = CGRect(x: 0, y: 0, width: 320, height: 240)
        pdf.beginPage(mediaBox: &box)
        pdf.setFillColor(red: 0, green: 0, blue: 1, alpha: 0.5)
        pdf.fill(CGRect(x: 10, y: 10, width: 100, height: 200))
        pdf.setFillColor(red: 1, green: 0, blue: 0, alpha: 0.5)
        pdf.fill(CGRect(x: 60, y: 10, width: 100, height: 200))
        let art = bitmap(800, 800)
        art.clear(CGRect(x: 0, y: 0, width: 800, height: 800))
        art.setFillColor(red: 0, green: 1, blue: 0, alpha: 0.5)
        art.fillEllipse(in: CGRect(x: 100, y: 100, width: 600, height: 600))
        pdf.draw(art.makeImage()!, in: CGRect(x: 180, y: 60, width: 120, height: 120))
        let text = NSAttributedString(string: "Searchable sample", attributes: [.font: NSFont.systemFont(ofSize: 12)])
        pdf.textPosition = CGPoint(x: 15, y: 220)
        CTLineDraw(CTLineCreateWithAttributedString(text), pdf)
        pdf.setURL(URL(string: "https://example.invalid/sample")! as CFURL,
                   for: CGRect(x: 15, y: 216, width: 120, height: 16))
        pdf.endPage()

        // A deterministic, oversized opaque image at a small display size.
        pdf.beginPage(mediaBox: &box)
        let photo = bitmap(1600, 1200, opaque: true)
        let bytes = photo.data!.assumingMemoryBound(to: UInt8.self)
        for y in 0..<1200 {
            for x in 0..<1600 {
                let offset = y * photo.bytesPerRow + 4 * x
                bytes[offset] = UInt8(x / 8)
                bytes[offset + 1] = UInt8(y / 6)
                bytes[offset + 2] = UInt8(48 + x / 12 + (x * 13 + y * 31) % 9)
                bytes[offset + 3] = 255
            }
        }
        pdf.draw(photo.makeImage()!, in: box)
        pdf.endPage()
        pdf.closePDF()
    }

    static func render(_ page: PDFPage, white: Bool) -> CGContext {
        let box = page.bounds(for: .mediaBox)
        let context = bitmap(Int(box.width), Int(box.height))
        context.clear(box)
        if white {
            context.setFillColor(gray: 1, alpha: 1)
            context.fill(box)
        }
        context.drawPDFPage(page.pageRef!)
        return context
    }

    static func pixel(_ context: CGContext, _ x: Int, _ y: Int) -> [Int] {
        let start = context.data!.assumingMemoryBound(to: UInt8.self)
            .advanced(by: (context.height - 1 - y) * context.bytesPerRow + x * 4)
        return (0..<4).map { Int(start[$0]) }
    }

    @MainActor static func main() async throws {
        _ = NSApplication.shared.setActivationPolicy(.prohibited)
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: folder, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: folder) }
        let source = folder.appendingPathComponent("Pages.pdf")
        fixture(at: source)
        let original = try Data(contentsOf: source)
        let processor = FileProcessor(outputDirectory: folder, update: { _, _ in })
        let result = try await processor.process(BatchInput(url: source), options: CompressionOptions())
        defer { withExtendedLifetime(result) {} }
        let output = result.file.url
        let before = PDFDocument(data: original)!
        let after = PDFDocument(url: output)!
        precondition(before.pageCount == 5 && after.pageCount == 5 && output != source)
        print("PDF bytes", result.sizes.input, "->", result.sizes.output)
        precondition(result.sizes.saved > 0)
        for i in 0..<5 {
            let a = before.page(at: i)!, b = after.page(at: i)!
            precondition(a.bounds(for: .mediaBox) == b.bounds(for: .mediaBox))
            precondition(a.bounds(for: .cropBox) == b.bounds(for: .cropBox) && a.rotation == b.rotation)
            if i == 3 {
                precondition(b.string?.contains("Searchable sample") == true)
                precondition(b.annotations.contains { $0.url?.absoluteString == "https://example.invalid/sample" })
            }
            for white in [true, false] {
                let ref = render(a, white: white), actual = render(b, white: white)
                let points = i < 3 ? [(60, 60), (ref.width / 2, ref.height / 2)]
                    : [(30, 100), (80, 100), (130, 100), (240, 120), (185, 65), (310, 230)]
                for (x, y) in points {
                    let expected = pixel(ref, x, y), observed = pixel(actual, x, y)
                    if i < 3 && white && x > 115 { precondition(observed == [255, 255, 255, 255]) }
                    if i == 3 && !white && x == 240 { precondition((124...131).contains(observed[3])) }
                    if i == 3 { print(white ? "paper" : "clear", x, y, expected, observed) }
                    for channel in 0..<4 {
                        precondition(abs(expected[channel] - observed[channel]) <= (i == 4 && channel < 3 ? 8 : 1),
                                     "Page \(i + 1) at \(x),\(y) changed from \(expected) to \(observed)")
                    }
                }
            }
        }
        let export = CopyExport(source: output, originalName: source.lastPathComponent)
        do {
            _ = try export.save(to: source)
            fatalError("Overwrote the input PDF")
        } catch CocoaError.fileWriteFileExists {}
        let first = try export.save(in: folder), second = try export.save(in: folder)
        let saved = try [first, second, output].map { try Data(contentsOf: $0) }
        let untouched = try Data(contentsOf: source)
        precondition(untouched == original && first != second && saved.allSatisfy { $0 == saved[2] })
        print("PASS  PDF geometry, color, alpha, searchable text, links, original and exports")
    }
}
