import SwiftUI

struct BatchHeader: View {
    let summary: BatchSummary

    var body: some View {
        HStack(spacing: 20) {
            VStack(alignment: .leading, spacing: 5) {
                Text(summary.title)
                    .font(.title.weight(.semibold))
                    .monospacedDigit()
                Text(summary.detail)
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            if summary.completed < summary.count {
                ProgressView(value: Double(summary.completed), total: Double(summary.count))
                    .frame(width: 132)
                    .accessibilityLabel("Files finished")
            } else if summary.smaller > 0 {
                VStack(alignment: .leading, spacing: 5) {
                    measure("Original", summary.sizes.input, fraction: 1, color: .secondary)
                    measure("Copies", summary.sizes.output, fraction: summary.sizes.fraction, color: .accentColor)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Smaller copies, from \(SizeComparison.format(summary.sizes.input)) to \(SizeComparison.format(summary.sizes.output))")
                .help("Measured sizes of smaller copies only")
            }
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 20)
    }

    private func measure(_ label: String, _ bytes: Int64, fraction: Double, color: Color) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.callout)
                .foregroundStyle(.secondary)
                .frame(width: 48, alignment: .leading)
            Capsule()
                .fill(color)
                .frame(width: max(2, 76 * CGFloat(fraction)), height: 6)
                .frame(width: 76, alignment: .leading)
            Text(SizeComparison.format(bytes))
                .font(.callout.monospacedDigit())
                .frame(minWidth: 68, alignment: .trailing)
        }
    }
}

struct FileRow: View {
    let item: BatchItem
    let save: () -> Void
    let retry: () -> Void
    let remove: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: item.input.url.path))
                .resizable()
                .frame(width: 30, height: 30)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(item.input.name)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(item.input.name)
                status
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
                if let error = item.saveError {
                    Text("Save failed · \(error)").font(.callout).foregroundStyle(.red)
                }
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            action
            Button("Remove \(item.input.name)", systemImage: "xmark", action: remove)
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .foregroundStyle(.secondary)
                .help("Remove from list")
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 13)
    }

    @ViewBuilder private var status: some View {
        switch item.phase {
        case .queued:
            Text("\(SizeComparison.format(item.input.bytes)) · Waiting")
        case let .running(progress, estimate):
            if let estimate {
                let comparison = SizeComparison(input: item.input.bytes, output: estimate)
                Text("Estimated · \(comparison.sizes) · \(comparison.change)")
            } else {
                Text("\(SizeComparison.format(item.input.bytes)) · Compressing…")
            }
            if progress > 0 {
                ProgressView(value: min(progress, 1))
                    .controlSize(.small)
                    .accessibilityLabel("Compression progress")
            }
        case let .failed(message):
            Label(message, systemImage: "exclamationmark.triangle")
                .foregroundStyle(.red)
        case let .finished(output):
            let type = output.file.url.pathExtension.uppercased()
            Text("\(output.sizes.sizes) · \(type)")
        }
    }

    @ViewBuilder private var action: some View {
        switch item.phase {
        case .queued:
            EmptyView()
        case let .running(progress, _):
            if progress > 0 {
                Text(min(progress, 1), format: .percent.precision(.fractionLength(0)))
                    .monospacedDigit()
            } else {
                ProgressView().controlSize(.small).accessibilityLabel("Compressing")
            }
        case .failed:
            Button("Retry", action: retry)
                .accessibilityLabel("Retry \(item.input.name)")
        case let .finished(output):
            Text(output.sizes.change)
                .font(.callout.weight(.medium))
                .monospacedDigit()
                .foregroundStyle(item.isSmaller ? Color.primary : Color.secondary)
                .help(item.isSmaller ? "Measured size change" : "Skipped when saving smaller copies")
            if let url = item.savedURL {
                Button("Show in Finder", systemImage: "magnifyingglass") {
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                }
                .labelStyle(.iconOnly)
                .help("Saved as \(url.lastPathComponent) · Show in Finder")
                .accessibilityLabel("Show \(url.lastPathComponent) in Finder")
                .contextMenu { Button("Save Another Copy…", action: save) }
            } else {
                Button("Save Copy…", systemImage: "square.and.arrow.down", action: save)
                    .labelStyle(.iconOnly)
                    .help("Save a copy…")
                    .accessibilityLabel("Save a copy of \(item.input.name)")
            }
        }
    }
}

struct BatchFooter: View {
    let summary: BatchSummary
    let options: CompressionOptions
    let importing: Bool
    let exporting: Bool
    let edit: () -> Void
    let save: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: edit) {
                Label("Options · \(options.summary)", systemImage: "slider.horizontal.3")
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Compression options, \(options.summary)")
            .help("Adjust JPEG quality and resize images and videos")
            Spacer()
            if exporting || importing {
                ProgressView().controlSize(.small)
                Text(exporting ? "Saving copies…" : "Adding files…")
            } else if summary.count == 0 {
                Label("Files stay on this Mac", systemImage: "lock")
                    .foregroundStyle(.secondary)
            } else if summary.completed < summary.count {
                Text("Drop more files to add").foregroundStyle(.secondary)
            } else if !summary.pending.isEmpty {
                Button(summary.pending.count == 1 ? "Save 1 Copy…" : "Save \(summary.pending.count) Copies…", action: save)
                    .keyboardShortcut("s")
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .help("Save smaller copies only (⌘S)")
            } else if summary.smaller > 0 {
                Label("Smaller copies saved", systemImage: "checkmark")
            } else {
                Text("Originals unchanged").foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 22)
        .frame(height: 60)
    }
}
