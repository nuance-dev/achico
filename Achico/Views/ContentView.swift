import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
struct ContentView: View {
    @State private var batch = CompressionBatch { input, options, update in
        try await FileProcessor(update: update).process(input, options: options)
    }
    @AppStorage("isDarkMode") private var isDarkMode = false
    @State private var targeted = false
    @State private var importing = false
    @State private var exporting = false
    @State private var showOptions = false
    @State private var problem: String?

    var body: some View {
        let summary = BatchSummary(batch.items)
        VStack(spacing: 0) {
            ZStack {
                if batch.items.isEmpty {
                    DropZoneView(targeted: targeted, choose: choose)
                } else {
                    VStack(spacing: 0) {
                        BatchHeader(summary: summary)
                        Divider()
                        ScrollView {
                            LazyVStack(spacing: 0) {
                                ForEach(batch.items) { item in
                                    FileRow(
                                        item: item,
                                        save: { Task { await export([item], individually: true) } },
                                        retry: { batch.retry(item.id) },
                                        remove: { batch.remove(item.id) }
                                    )
                                    Divider().padding(.leading, 64)
                                }
                            }
                        }
                    }
                }
                if targeted {
                    RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(Color.accentColor, lineWidth: 2)
                        .background(Color.accentColor.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
                        .padding(8)
                        .allowsHitTesting(false)
                }
            }
            .background(Color(nsColor: .textBackgroundColor))
            .contentShape(Rectangle())
            .onDrop(of: exporting || importing ? [UTType]() : [.fileURL] + FileImport.types, isTargeted: $targeted) { providers in
                guard !importing, !exporting, !providers.isEmpty else { return false }
                importing = true
                Task {
                    var failures = 0
                    for provider in providers {
                        do { batch.add([try await FileImport.dropped(provider)]) }
                        catch { failures += 1 }
                    }
                    finishImport(failures)
                }
                return true
            }
            Divider()
            BatchFooter(
                summary: summary, options: batch.options, importing: importing, exporting: exporting,
                edit: { showOptions = true },
                save: { Task { await export(summary.pending, individually: summary.count == 1) } }
            )
            .popover(isPresented: $showOptions, arrowEdge: .bottom) {
                CompressionControls(options: batch.options, hasFiles: !batch.items.isEmpty) { options in
                    batch.apply(options)
                    showOptions = false
                }
            }
            .disabled(batch.isBusy || importing || exporting)
        }
        .frame(minWidth: 500, minHeight: 400)
        .disabled(exporting)
        .navigationTitle("Achico")
        .toolbar {
            ToolbarItemGroup {
                Button("Add Files…", systemImage: "plus", action: choose)
                    .keyboardShortcut("o")
                    .disabled(importing || exporting)
                    .help("Add files (⌘O)")
                Menu {
                    Toggle("Dark Mode", isOn: $isDarkMode)
                    Divider()
                    Button("Clear List") { batch.clear() }
                        .disabled(batch.items.isEmpty || importing)
                } label: {
                    Label("More actions", systemImage: "ellipsis.circle")
                }
                .disabled(exporting)
            }
        }
        .alert("Couldn’t finish", isPresented: Binding(
            get: { problem != nil }, set: { if !$0 { problem = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: { Text(problem ?? "") }
        .onDisappear { batch.clear() }
    }

    private func choose() {
        guard !importing, !exporting, let window = NSApp.keyWindow, window.attachedSheet == nil else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = FileImport.types
        panel.allowsMultipleSelection = true
        panel.prompt = "Compress"
        panel.beginSheetModal(for: window) { response in
            guard response == .OK else { return }
            importing = true
            let urls = panel.urls
            Task {
                let inputs = await Task.detached {
                    urls.compactMap { try? FileImport.read($0) }
                }.value
                batch.add(inputs)
                finishImport(urls.count - inputs.count)
            }
        }
    }

    private func finishImport(_ failures: Int) {
        importing = false
        guard failures > 0 else { return }
        let subject = failures == 1 ? "1 file was" : "\(failures) files were"
        problem = "\(subject) skipped. Choose supported, readable files with content."
    }

    private func export(_ items: [BatchItem], individually: Bool) async {
        guard !exporting, !items.isEmpty, let window = NSApp.keyWindow else { return }
        exporting = true
        defer { exporting = false }
        let destination: URL
        if individually, let item = items.first, let output = item.output {
            let panel = NSSavePanel()
            panel.nameFieldStringValue = CopyExport(source: output.file.url, originalName: item.input.name).suggestedName
            panel.allowedContentTypes = [UTType(filenameExtension: output.file.url.pathExtension)].compactMap { $0 }
            panel.message = "Choose a new name. Existing files are kept."
            guard await panel.beginSheetModal(for: window) == .OK, let url = panel.url else { return }
            destination = url
        } else {
            let panel = NSOpenPanel()
            panel.canChooseFiles = false
            panel.canChooseDirectories = true
            panel.canCreateDirectories = true
            panel.prompt = "Save Copies"
            panel.message = "Only smaller copies will be saved. Duplicate names get a number."
            guard await panel.beginSheetModal(for: window) == .OK, let url = panel.url else { return }
            destination = url
        }
        var failures = 0
        for item in items {
            guard let output = item.output else { continue }
            let copy = CopyExport(source: output.file.url, originalName: item.input.name)
            let result = await Task.detached {
                Result { try individually ? copy.save(to: destination) : copy.save(in: destination) }
            }.value
            batch.recordExport(item.id, result: result)
            if case .failure = result { failures += 1 }
        }
        if failures > 0 {
            problem = individually
                ? "Couldn’t save this copy. Try a new filename or folder."
                : "Saved \(items.count - failures) of \(items.count) copies. Save again to retry the remaining files."
        }
    }
}
