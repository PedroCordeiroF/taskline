#if canImport(SwiftUI)
import SwiftUI
import UniformTypeIdentifiers
import Vision
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// "Guardar este print.": imagem, destino e leitura do texto no próprio aparelho (desligada por padrão).
struct PrintCaptureSheet<Host: StudioHost>: View {
    var themed = Themed()
    @ObservedObject var studio: StudioModel
    @ObservedObject var host: Host
    @Environment(\.dismiss) private var dismiss

    private enum Reading: Equatable { case idle, reading, found(String), nothing, failed }

    @State var image: Data?
    @State private var destination: String?
    @State private var picking = false
    @State private var reading = Reading.idle
    // privacidade: ler o texto é uma escolha de cada print, então não fica lembrada
    @State private var ocr = false

    #if os(macOS)
    private let device = "Neste Mac"
    #else
    private let device = "Neste iPhone"
    #endif

    private var target: StudioDoc? { destination.flatMap { studio.doc($0) } }
    private var isPrivate: Bool { target?.isPrivate ?? true }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ZStack {
                KuroeMark(size: 36).foregroundStyle(TLColor.text)
                HStack {
                    Button { dismiss() } label: {
                        HStack(spacing: 8) {
                            Text("Cancelar")
                            #if os(macOS)
                            Keycap("esc").accessibilityHidden(true)
                            #endif
                        }
                    }
                    .buttonStyle(AeliraButtonStyle(.quiet))
                    .keyboardShortcut(.cancelAction)
                    Spacer()
                }
            }
            Text("Guardar este print.").font(.system(.largeTitle, design: .serif).weight(.semibold))
                .foregroundStyle(TLColor.text)
            preview
            if image != nil {
                options
                Button {
                    save()
                } label: {
                    Text(destination == nil ? "Salvar no Diário" : "Salvar").font(.headline)
                        .foregroundStyle(TLColor.onAccent)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(Capsule().fill(TLColor.accent))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .disabled(reading == .reading)
            }
        }
        .padding(24)
        #if os(macOS)
        .frame(width: 520)
        #else
        .frame(maxHeight: .infinity, alignment: .top)
        #endif
        .fileImporter(isPresented: $picking, allowedContentTypes: [.image]) { result in
            guard case .success(let url) = result else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            if let data = try? Data(contentsOf: url) { use(data) }
        }
        .onChange(of: ocr) { _, _ in read() }
    }

    private var preview: some View {
        VStack(spacing: 12) {
            if let image {
                ImageStack(images: [image], width: 220)
            }
            HStack(spacing: 8) {
                Button { paste() } label: { Label("Colar", systemImage: "doc.on.clipboard") }
                Button { picking = true } label: { Label(image == nil ? "Escolher imagem…" : "Trocar…", systemImage: "photo") }
            }
            .buttonStyle(AeliraButtonStyle())
        }
        .padding(.vertical, 20)
        .modifier(PreviewWash())
    }

    private var options: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Destino").font(.body.weight(.semibold))
                Spacer()
                KMenu("Destino") {
                    [KItem("Diário de hoje", id: "daily", checked: destination == nil) { destination = nil }]
                        + studio.recents.compactMap { studio.doc($0) }.filter { $0.folder != .templates }.map { doc in
                            KItem(doc.title, id: doc.id, checked: destination == doc.id) { destination = doc.id }
                        }
                } label: {
                    KCapsule(target?.title ?? "Diário de hoje", symbol: target == nil ? "calendar" : "doc.text")
                }
                .fixedSize()
            }
            if isPrivate {
                Label("Vai para a pasta privada.", systemImage: "lock").font(.caption).foregroundStyle(TLColor.muted)
            }
            Hairline()
            Toggle(isOn: $ocr) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Ler texto da imagem").font(.body.weight(.semibold))
                    Text("\(device). Nada é enviado.").font(.caption).foregroundStyle(TLColor.muted)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .toggleStyle(.kuroe)
            state
        }
        .foregroundStyle(TLColor.text)
        .padding(16)
        .glass()
    }

    @ViewBuilder private var state: some View {
        switch reading {
        case .idle: EmptyView()
        case .reading:
            HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Lendo…").font(.caption) }
        case .nothing: Text("Nenhum texto encontrado.").font(.caption).foregroundStyle(TLColor.muted)
        case .failed: Text("Não consegui ler esta imagem.").font(.caption).foregroundStyle(TLColor.warn)
        case .found(let text):
            let lines = text.components(separatedBy: "\n")
            HStack(spacing: 10) {
                Capsule().fill(TLColor.accent).frame(width: 3)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Texto encontrado · \(lines.count) linha\(lines.count == 1 ? "" : "s")")
                        .font(.caption).foregroundStyle(TLColor.muted)
                    Text(lines.first ?? "").font(.system(.body, design: .serif).weight(.semibold)).lineLimit(1)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func paste() {
        #if os(macOS)
        let data = NSPasteboard.general.data(forType: .png) ?? NSPasteboard.general.data(forType: .tiff)
        #else
        let data = UIPasteboard.general.data(forPasteboardType: "public.png")
            ?? UIPasteboard.general.data(forPasteboardType: "public.jpeg") ?? UIPasteboard.general.image?.pngData()
        #endif
        if let data { use(data) } else { studio.message = "Não há imagem copiada." }
    }

    private func use(_ data: Data) {
        image = data
        read()
    }

    private func read() {
        guard ocr, let data = image else {
            reading = .idle
            return
        }
        reading = .reading
        Task {
            let result = await Self.recognize(data)
            // a imagem ou a opção podem ter mudado enquanto lia
            guard ocr, image == data else { return }
            switch result {
            case .some(let text) where !text.isEmpty: reading = .found(text)
            case .some: reading = .nothing
            case nil: reading = .failed
            }
        }
    }

    /// Vision, no aparelho. `nil` quando a leitura falha.
    private static func recognize(_ data: Data) async -> String? {
        await Task.detached(priority: .userInitiated) { () -> String? in
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.recognitionLanguages = ["pt-BR", "en-US"]
            do { try VNImageRequestHandler(data: data).perform([request]) } catch { return nil }
            return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
        }.value
    }

    private func save() {
        guard let image else { return }
        var text: String?
        if case .found(let found) = reading { text = found }
        if studio.keep(print: image, text: text, into: destination, host: host) { dismiss() }
    }
}
#endif
