import SwiftUI
import PDFKit
import UniformTypeIdentifiers

struct SheetView: UIViewRepresentable {
    let document: PDFDocument?
    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        return view;
    }
    func updateUIView(_ view: PDFView, context: Context) {
        if view.document !== document {
            view.document = document
        }
    }
}

struct ContentView: View {
    @StateObject private var player = AudioPlayer()
    @State private var document:      PDFDocument?
    @State private var scrub:         Double?
    @State private var errorText:     String?
    @State private var importing    = false
    @State private var pickingSheet = true
    private let timer               = Timer.publish(every: 0.2, on: .main, in: .common)
                                           .autoconnect()
    
    var body: some View {
        VStack(spacing: 0) {
            SheetView(document: document)
            controls.padding()
        }
        .fileImporter(isPresented: $importing,
                      allowedContentTypes: pickingSheet ? [.pdf, .image] : [.audio],
                      allowsMultipleSelection: pickingSheet)
        { 
            result in
            do {
                try open(result.get())
            } catch {
                errorText = error.localizedDescription
            }
        }
        .onReceive(timer, perform: { _ in player.tick() })
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
    }
    private var controls: some View {
        VStack {
            if let errorText { 
                Text(errorText).foregroundColor(.red) 
            }
            Slider(value: Binding(get: { scrub ?? player.position },
                                  set: { scrub = $0 }),
                   in: 0...max(player.duration, 1)) 
            {
                editing in
                    if !editing,
                        let target = scrub {
                            player.seek(to: target)
                            scrub = nil
                        }
            }
            HStack(spacing: 24) {
                Button("Open sheet") {
                    pickingSheet = true
                    importing    = true
                }
                Button("Open audio") {
                    pickingSheet = false
                    importing    = true
                }
                Spacer()
                Button { player.togglePlay() } 
                label: {
                    Image(systemName: player.isPlaying ? "pause.fill" : "play.fill")
                    .font(.title)
                }
                Spacer()
                Stepper("Pitch: \(Int(player.semitones)) st",
                        value: $player.semitones, 
                        in: -24...24, 
                        step: 1)
                .fixedSize()
            }
        }
    }
    private func open(_ urls: [URL]) throws {
        errorText = nil

        let scoped = urls.filter { $0.startAccessingSecurityScopedResource() }
        defer {
            scoped.forEach { $0.stopAccessingSecurityScopedResource() }
        } 

        if pickingSheet {
            document = try makeDocument(from: urls)
        } else if let url = urls.first {
            // copy into the sandbox so it stays readable during playback
            let copy = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString + "." + url.pathExtension)

            try FileManager.default.copyItem(at: url, to: copy)
            try player.load(copy)

        }
    }
    private func makeDocument(from urls: [URL]) throws -> PDFDocument {
        let combined = PDFDocument()
        let sorted = urls.sorted {
            $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending
        }
        for url in sorted {
            let data = try Data(contentsOf: url)
            if let pdf = PDFDocument(data: data) {
                for i in 0..<pdf.pageCount {
                    if let page = pdf.page(at: i) {
                        combined.insert(page, at: combined.pageCount)
                    }
                }
            } else if let image = UIImage(data: data), let page = PDFPage(image: image) {
                combined.insert(page, at: combined.pageCount)
            } else {
                throw CocoaError(.fileReadCorruptFile)
            }
        }
        return combined
    }
}
