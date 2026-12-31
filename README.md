# Achico - A Free MacOS Native File Compression App

> New: [**Muestro**](https://github.com/nuance-dev/muestro) opens any file, on Mac, Windows, Linux and in the [browser](https://nuance-dev.github.io/muestro/desk/). Free and open source.

A lightweight, native macOS app that intelligently compresses files while maintaining quality. Support for PDF, images, videos, and more! Simple, fast, and efficient!

![image](https://github.com/user-attachments/assets/4e10b8a7-decc-4e0b-8b56-f88198e75ec9)

## Features

### File Support

- **PDFs**: Smart compression while preserving readability
- **Images**: Support for JPEG, PNG, HEIC, TIFF, GIF, BMP, WebP, SVG, RAW, and ICO
- **Videos**: MP4, MOV, AVI, and other common formats
- **Audio**: M4A, WAV, MP3, AIFF
- **File Resizing**: Optionally resize images and videos while compressing

### Core Features

- **Multiple Input Methods**: Drag & drop or click to select files
- **Real-time Progress**: Watch your files being compressed with a clean progress indicator
- **Compression Stats**: See how much space you've saved instantly
- **Dark and Light modes**: Seamlessly integrates with your system preferences
- **Native Performance**: Built with SwiftUI for optimal macOS integration

### Compression Options

- **Quality Control**: Adjust compression levels to balance size and quality
- **Size Limits**: Set maximum dimensions for images and videos
- **Format Conversion**: Automatic conversion of less efficient formats
- **Copy export**: Save individual results or just the smaller files in a batch

![compression-demo](https://github.com/user-attachments/assets/e494937d-7e52-4d6c-9046-d6b0d577c67e)

## 💻 Get Started

Download from the [releases](https://github.com/nuance-dev/Achico/releases/) page.

## ⚡️ How it Works

1. Drop files anywhere in the list or press **⌘O**. Achico processes up to two files at a time. Add more files while it works.
2. Open **Options** before adding files or after processing finishes. Adjust JPEG output quality or set a maximum edge length for raster images and videos. Recompressing uses the originals and keeps exported copies.
3. An **Estimated** row uses an audio or video encoder estimate when available. Completed rows show measured sizes and the encoded format. The summary compares only files that got smaller.
4. Press **⌘S** to save the remaining smaller copies. Batch saves number duplicate names. Use the save button on a row to choose a filename or keep a larger conversion. Existing files stay in place.
5. Reveal saved copies in Finder or clear the list from the toolbar menu. Removing a row discards only its temporary files.

Keep originals for editing. Conversions can change format and metadata. PDF compression uses the macOS Reduce File Size filter on embedded images. It can reduce image resolution. Achico checks page size, rotation and annotation counts before offering a copy and skips encrypted PDFs.

   ![42630](https://github.com/user-attachments/assets/6def2137-fd12-4f7d-b59a-4476ae506331)

## 🛠 Technical Details

- Built natively for macOS using SwiftUI
- Uses specialized frameworks for each file type:
  - PDFKit for PDF compression
  - AVFoundation for video processing
  - Core Graphics for image optimization
- Efficient memory management for handling large files
- Clean, modern interface following Apple's design guidelines
- Parallel processing for better performance

### Checks

Run `Tests/check.sh` with Swift 6 to parse the app and exercise the queue and copy logic. On macOS the same command also checks PDF compression, page geometry, color, transparency, text, links and safe exports using generated documents. On a Mac with Xcode 16 or later, build the app in Xcode and run `Tests/capture.sh` for an additional TIFF conversion and light/dark snapshot check with generated files.

## 🔮 Features Coming Soon

- Folder monitoring
- Quick Look integration
- Custom presets for different use cases
- Additional file format support
- Advanced compression options
- Progress notifications

## 🤝 Contributing

We welcome contributions! Here's how you can help:

1. Clone the repository
2. Create your feature branch (`git checkout -b feature/AmazingFeature`)
3. Commit your changes (`git commit -m 'Add some AmazingFeature'`)
4. Push to the branch (`git push origin feature/AmazingFeature`)
5. Open a Pull Request

Please ensure your PR:

- Follows the existing code style
- Includes appropriate tests if applicable
- Updates documentation as needed

## 📝 License

This project is licensed under the MIT License - see the [LICENSE](LICENSE) file for details.

## 🔗 Links

- Website: [Nuance](https://nuanc.me)
- Report issues: [GitHub Issues](https://github.com/nuance-dev/Achico/issues)
- Follow updates: [@NuanceDev](https://twitter.com/Nuancedev)

## Requirements

- macOS 14.0 or later

## Supported File Formats

### Images

- JPEG/JPG
- PNG
- HEIC
- TIFF/TIF
- GIF (including animated)
- BMP
- WebP
- SVG
- RAW (CR2, NEF, ARW)
- ICO

### Videos

- MP4
- MOV
- AVI
- MPEG/MPG

### Documents

- PDF
