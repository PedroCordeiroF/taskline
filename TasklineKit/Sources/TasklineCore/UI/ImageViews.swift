#if canImport(SwiftUI)
import SwiftUI
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Miniaturas inclinadas sobre a lavagem do tema (TL-30 e TL-28).
struct ImageStack: View {
    var themed = Themed()
    let images: [Data]
    var width: CGFloat = 170

    var body: some View {
        ZStack {
            ForEach(Array(images.prefix(3).enumerated()), id: \.offset) { index, data in
                thumbnail(data)
                    .rotationEffect(.degrees(images.count == 1 ? -3 : index % 2 == 0 ? -7 : 5))
                    .offset(x: (CGFloat(index) - CGFloat(min(images.count, 3) - 1) / 2) * width * 0.75)
            }
        }
    }

    private func thumbnail(_ data: Data) -> some View {
        Group {
            if let image = Self.image(data) {
                image.resizable().scaledToFit()
            } else {
                Image(systemName: "photo").font(.title2).foregroundStyle(TLColor.muted)
            }
        }
        .frame(width: width, height: width * 0.72)
        .background(TLColor.card)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .shadow(color: .black.opacity(0.18), radius: width / 12, y: width / 24)
    }

    static func image(_ data: Data) -> Image? {
        #if os(macOS)
        return NSImage(data: data).map(Image.init(nsImage:))
        #else
        return UIImage(data: data).map(Image.init(uiImage:))
        #endif
    }
}

/// Fundo do quadro de prévia: o destaque do tema se desfazendo na superfície.
struct PreviewWash: ViewModifier {
    var themed = Themed()
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity)
            .background(LinearGradient(colors: [TLColor.accent.opacity(scheme == .dark ? 0.22 : 0.14), Color.clear],
                                       startPoint: .topLeading, endPoint: .bottomTrailing))
            .background(TLColor.card)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(TLColor.line).allowsHitTesting(false))
    }
}

/// Confirmação antes de uma imagem privada passar a ser compartilhada.
/// De propósito sem botão padrão: `↩` não confirma; `esc` cancela.
struct ExposeImagesSheet: View {
    var themed = Themed()
    @ObservedObject var studio: StudioModel
    let note: StudioDoc
    let images: [PrivateImage]
    let confirm: () -> Void
    let skip: () -> Void
    let cancel: () -> Void

    private var title: String { images.count == 1 ? "1 imagem vai junto." : "\(images.count) imagens vão junto." }

    private var message: String {
        let origin = images.count == 1 ? "Ela está na sua pasta privada." : "Elas estão na sua pasta privada."
        let seen = images.count == 1 ? "vê-la" : "vê-las"
        let left = images.count == 1 ? "Sem a imagem, ela fica" : "Sem as imagens, elas ficam"
        return "\(origin) Depois de mover a nota, você e os agentes poderão \(seen). "
            + "\(left) na pasta privada e a nota mostra “imagem sumiu”."
    }

    private var confirmTitle: String { images.count == 1 ? "Mover nota e imagem" : "Mover nota e imagens" }
    private var skipTitle: String { images.count == 1 ? "Mover sem a imagem" : "Mover sem as imagens" }

    private var copied: Bool { images.contains { studio.vault.isUsed($0.file, besides: note.id) } }

    var body: some View {
        #if os(macOS)
        VStack(alignment: .leading, spacing: 16) {
            details
            buttons
        }
        .padding(24)
        .frame(width: 600)
        #else
        ScrollView {
            details.padding(24)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            buttons.padding(.horizontal, 24).padding(.vertical, 12).background(TLColor.bg)
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        #endif
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 16) {
            ImageStack(images: images.compactMap { studio.vault.image($0.file, from: note.id) }, width: 150)
                .frame(height: 160)
                .modifier(PreviewWash())
            Text(title).font(.system(.largeTitle, design: .serif).weight(.semibold)).foregroundStyle(TLColor.text)
            Text(message + (copied ? " Outra nota usa uma delas: ela será copiada." : ""))
                .font(.callout).foregroundStyle(TLColor.muted)
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 6) {
                ForEach(images.prefix(6), id: \.file) { image in
                    Label(image.name, systemImage: "photo").font(.callout.weight(.semibold)).lineLimit(1)
                }
                if images.count > 6 { Text("+\(images.count - 6)").font(.callout).foregroundStyle(TLColor.muted) }
            }
            .foregroundStyle(TLColor.text)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private var buttons: some View {
        #if os(macOS)
        HStack(spacing: 12) {
            button("Cancelar", color: TLColor.text, border: TLColor.edge, hint: "esc", cancel).keyboardShortcut(.cancelAction)
            Spacer()
            Button(skipTitle, action: skip).buttonStyle(AeliraButtonStyle(.quiet)).fixedSize()
            button(confirmTitle, color: TLColor.warn, border: TLColor.warn, confirm)
        }
        #else
        VStack(spacing: 8) {
            button(confirmTitle, color: TLColor.warn, border: TLColor.warn, confirm)
            button("Cancelar", color: TLColor.text, border: TLColor.edge, cancel)
            Button(skipTitle, action: skip).buttonStyle(AeliraButtonStyle(.quiet)).frame(minHeight: 44)
        }
        #endif
    }

    private func button(_ title: String, color: Color, border: Color, hint: String? = nil,
                        _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(title).font(.callout.weight(.semibold)).foregroundStyle(color).lineLimit(1).fixedSize()
                if let hint { Keycap(hint).foregroundStyle(TLColor.muted).accessibilityHidden(true) }
            }
                .padding(.horizontal, 18)
                #if os(macOS)
                .frame(height: 34)
                #else
                .frame(maxWidth: .infinity, minHeight: 48)
                #endif
                .background(Capsule().strokeBorder(border, lineWidth: 1.5))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// "N prints ficaram para trás.": a nota compartilhada perdeu imagens que estão em `human/`.
struct LeftBehindBanner: View {
    var themed = Themed()
    let images: [Data]
    let count: Int
    let later: () -> Void
    let copy: () -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) {
                stack
                texts.frame(minWidth: 220, maxWidth: .infinity, alignment: .leading)
                actions
            }
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 16) { stack; texts }
                actions
            }
        }
        .padding(16)
        .modifier(PreviewWash())
    }

    private var stack: some View {
        ImageStack(images: images, width: 64).frame(width: 110, height: 64)
    }

    private var texts: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(count == 1 ? "1 print ficou para trás." : "\(count) prints ficaram para trás.")
                .font(.system(.title3, design: .serif).weight(.semibold)).foregroundStyle(TLColor.text)
            Text(count == 1 ? "Está na pasta privada. Copiar deixa a imagem visível para os agentes."
                 : "Estão na pasta privada. Copiar deixa as imagens visíveis para os agentes.")
                .font(.caption).foregroundStyle(TLColor.muted)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var actions: some View {
        HStack(spacing: 8) {
            Button("Agora não", action: later).buttonStyle(AeliraButtonStyle(.quiet))
            Button("Copiar para a nota", action: copy).buttonStyle(AeliraButtonStyle(.primary))
        }
        .fixedSize()
    }
}

/// "Essa imagem sumiu.": o link existe, o arquivo não. Mostra só o nome, nunca o caminho.
struct MissingImage: View {
    var themed = Themed()
    let name: String
    var locate: ((Data) -> Void)?
    var remove: (() -> Void)?

    @State private var picking = false

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) {
                who
                Spacer(minLength: 12)
                actions
            }
            VStack(alignment: .leading, spacing: 10) { who; actions }
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 88, alignment: .leading)
        .background(TLColor.card, in: RoundedRectangle(cornerRadius: TLShape.card, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: TLShape.card, style: .continuous)
            .strokeBorder(TLColor.edge, style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])).allowsHitTesting(false))
        .fileImporter(isPresented: $picking, allowedContentTypes: [.image]) { result in
            guard case .success(let url) = result else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            if let data = try? Data(contentsOf: url) { locate?(data) }
        }
    }

    private var who: some View {
        HStack(spacing: 14) {
            KuroeMark(size: 44).foregroundStyle(TLColor.faint)
            VStack(alignment: .leading, spacing: 2) {
                Text("Essa imagem sumiu.").font(.system(.title3, design: .serif).weight(.semibold))
                    .foregroundStyle(TLColor.text)
                Text(name).font(.caption).foregroundStyle(TLColor.muted).lineLimit(1).truncationMode(.middle)
            }
        }
    }

    @ViewBuilder private var actions: some View {
        if locate != nil || remove != nil {
            HStack(spacing: 8) {
                if locate != nil {
                    Button { picking = true } label: { Label("Localizar…", systemImage: "magnifyingglass") }
                        .buttonStyle(AeliraButtonStyle())
                }
                if let remove {
                    Button("Tirar da nota", action: remove).buttonStyle(AeliraButtonStyle(.quiet))
                }
            }
            .fixedSize()
        }
    }
}
#endif
