import Foundation

enum CompressionFormat {
    case pdf
    case jpeg
    case png
    case heic
    case gif
    case tiff
    case bmp
    case webp
    case svg
    case raw
    case ico
    case mp4
    case mov
    case avi
    case mpeg2
    case quickTime
    case mp3
    case wav
    case m4a
    case aiff
    case unknown

    init(url: URL) {
        switch url.pathExtension.lowercased() {
        case "pdf": self = .pdf
        case "jpg", "jpeg": self = .jpeg
        case "png": self = .png
        case "heic": self = .heic
        case "gif": self = .gif
        case "tiff", "tif": self = .tiff
        case "bmp": self = .bmp
        case "webp": self = .webp
        case "svg": self = .svg
        case "raw", "cr2", "nef", "arw": self = .raw
        case "ico": self = .ico
        case "mp4", "m4v": self = .mp4
        case "mov": self = .mov
        case "avi": self = .avi
        case "mpg", "mpeg": self = .mpeg2
        case "qt": self = .quickTime
        case "mp3": self = .mp3
        case "wav": self = .wav
        case "m4a": self = .m4a
        case "aiff", "aif": self = .aiff
        default: self = .unknown
        }
    }

    var isAudio: Bool {
        switch self {
        case .mp3, .wav, .m4a, .aiff:
            return true
        default:
            return false
        }
    }

    var isVideo: Bool {
        switch self {
        case .mp4, .mov, .avi, .mpeg2, .quickTime:
            return true
        default:
            return false
        }
    }

    var defaultOutputExtension: String {
        switch self {
        case .pdf: return "pdf"
        case .jpeg: return "jpg"
        case .png: return "png"
        case .heic: return "jpg"
        case .gif: return "gif"
        case .tiff: return "jpg"
        case .bmp: return "png"
        case .webp: return "jpg"
        case .svg: return "svg"
        case .raw: return "jpg"
        case .ico: return "png"
        case .mp4, .mov, .avi, .mpeg2, .quickTime: return "mp4"
        case .mp3, .wav, .m4a, .aiff: return "m4a"
        case .unknown: return ""
        }
    }
}
