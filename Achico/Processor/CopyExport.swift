import Foundation

struct CopyExport {
    let source: URL
    let originalName: String

    var suggestedName: String { name(number: 1) }

    private func name(number: Int) -> String {
        let base = (originalName as NSString).deletingPathExtension
        let suffix = number == 1 ? "" : " \(number)"
        return "\(base)_compressed\(suffix).\(source.pathExtension)"
    }

    // copyItem fails on collision. Never remove or replace a destination, even
    // if someone else creates it while the save panel is open.
    func save(to destination: URL) throws -> URL {
        guard source.pathExtension.lowercased() == destination.pathExtension.lowercased() else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        try FileManager.default.copyItem(at: source, to: destination)
        return destination
    }

    func save(in folder: URL) throws -> URL {
        for number in 1...10_000 {
            do {
                return try save(to: folder.appendingPathComponent(name(number: number)))
            } catch CocoaError.fileWriteFileExists {
                continue
            }
        }
        throw CocoaError(.fileWriteFileExists)
    }
}
