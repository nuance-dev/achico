import SwiftUI

struct CompressionControls: View {
    @Environment(\.dismiss) private var dismiss
    @State private var draft: CompressionOptions
    let original: CompressionOptions
    let hasFiles: Bool
    let apply: (CompressionOptions) -> Void

    init(options: CompressionOptions, hasFiles: Bool, apply: @escaping (CompressionOptions) -> Void) {
        _draft = State(initialValue: options)
        self.original = options
        self.hasFiles = hasFiles
        self.apply = apply
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("JPEG quality").font(.headline)
                Spacer()
                Text("\(draft.jpegQuality)%").monospacedDigit()
            }
            Slider(value: Binding(
                get: { Double(draft.jpegQuality) },
                set: { draft.jpegQuality = Int($0) }
            ), in: 10...100, step: 1)
            .accessibilityLabel("JPEG quality")
            .accessibilityValue("\(draft.jpegQuality) percent")
            Divider()
            Toggle("Resize images and videos", isOn: $draft.resize)
            if draft.resize {
                HStack {
                    Text("Longest edge")
                    Spacer()
                    TextField("Pixels", text: $draft.longestEdge)
                        .frame(width: 76)
                        .multilineTextAlignment(.trailing)
                    Text("px")
                }
                if !draft.isValid {
                    Text("Enter a whole number from 16 to 32,768.").foregroundStyle(.red)
                }
            }
            if hasFiles {
                Text("Changes recompress the list from the originals. Saved copies stay in place.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Button("Reset") { draft = CompressionOptions() }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(hasFiles ? "Recompress" : "Apply") { apply(draft) }
                    .keyboardShortcut(.defaultAction)
                    .disabled(!draft.isValid || draft == original)
            }
        }
        .padding(20)
        .frame(width: 340)
    }
}
