import SwiftUI

struct DropZoneView: View {
    let targeted: Bool
    let choose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            Image(systemName: targeted ? "tray.and.arrow.down.fill" : "tray.and.arrow.down")
                .font(.system(size: 46, weight: .medium))
                .foregroundStyle(Color.accentColor)
                .accessibilityHidden(true)
            Text(targeted ? "Release to compress" : "Drop files to compress")
                .font(.title2.weight(.semibold))
                .padding(.top, 16)
            Text("Images, PDFs, videos and audio")
                .foregroundStyle(.secondary)
                .padding(.top, 6)
            Button("Choose Files…", action: choose)
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .padding(.top, 22)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture(perform: choose)
    }
}
