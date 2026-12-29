#if canImport(SwiftUI)
import SwiftUI

/// Aba "Aparência & Temas".
public struct AppearanceSettings<Host: StudioHost>: View {
    @ObservedObject private var studio: StudioModel
    @ObservedObject private var host: Host

    public init(studio: StudioModel, host: Host) {
        self.studio = studio
        self.host = host
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Modo").font(.headline)
            PillSegments("Modo", selection: $host.schemeName, options: ["Sistema", "Claro", "Escuro"], expands: true) { $0 }
            Text("Superfície").font(.headline)
            PillSegments("Superfície", selection: Binding(get: { Appearance.surface }, set: { studio.setSurface($0) }),
                         options: SurfaceStyle.allCases, expands: true) { $0.title }
            Text("16 temas").font(.headline)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 10)], spacing: 10) {
                ForEach(ThemeCatalog.all) { swatch($0) }
            }
            Text("Ícone Vela").font(.headline)
            ForEach(VelaIcon.allCases, id: \.self) { icon in
                Button { studio.setIcon(icon, host: host) } label: {
                    HStack {
                        Image(systemName: studio.icon == icon ? "largecircle.fill.circle" : "circle")
                        Text(icon.title)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .foregroundStyle(TLColor.text)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func swatch(_ theme: AeliraTheme) -> some View {
        let on = Appearance.themeID == theme.id
        return Button { studio.setTheme(theme.id) } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    ForEach(theme.dots.indices, id: \.self) { i in
                        Circle().fill(TLColor.swatch(theme.dots[i])).frame(width: 12, height: 12)
                    }
                    Spacer()
                    if on { Image(systemName: "checkmark.circle.fill").foregroundStyle(TLColor.accentText) }
                }
                Text(theme.name).font(.caption.weight(.bold)).lineLimit(1)
                Text(theme.subtitle).font(.caption2).foregroundStyle(TLColor.muted).lineLimit(1)
            }
            .padding(10)
            .background(TLColor.card2, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(on ? TLColor.accent : TLColor.line, lineWidth: on ? 2 : 1))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Aba "Sync / GitHub".
public struct SyncSettings<Host: StudioHost>: View {
    @ObservedObject private var studio: StudioModel
    @ObservedObject private var host: Host

    public init(studio: StudioModel, host: Host) {
        self.studio = studio
        self.host = host
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Tarefas, projetos e hábitos").font(.headline)
            Text(host.isDemo ? "Modo Demo: dados de exemplo, só neste aparelho." : host.syncStatus)
                .foregroundStyle(TLColor.muted)
            Text("Arquivos do Estúdio").font(.headline)
            Text("Ficam em arquivos .md neste aparelho. Cada mudança guarda a versão anterior.").foregroundStyle(TLColor.muted)
            Text(studio.vault.root.path).font(.caption).textSelection(.enabled)
            Label("Envio para o GitHub ainda não está ligado (próxima fase).", systemImage: "clock")
                .font(.callout).foregroundStyle(TLColor.warn)
        }
        .foregroundStyle(TLColor.text)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Aba "Agentes & Webhooks".
public struct AgentSettings: View {
    public init() {}
    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Agentes").font(.headline)
            Text("Tudo o que um agente produz chega como rascunho ou proposta e espera o seu OK.").foregroundStyle(TLColor.muted)
            Text("Minha área nunca é enviada sem você escolher.").foregroundStyle(TLColor.muted)
            Text("Webhooks").font(.headline)
            Label("Simulado: \"Enviar ao agente\" salva o pedido em .aelira/outbox. Nenhum endereço externo é chamado.",
                  systemImage: "clock")
                .font(.callout).foregroundStyle(TLColor.warn)
        }
        .foregroundStyle(TLColor.text)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Aba "Atalhos".
public struct ShortcutSettings: View {
    public static let list: [(String, String)] = [
        ("⌘⇧L", "Claro ↔ Escuro (vale no Mac inteiro)"), ("⌘K", "Buscar ou agir"), ("⌘⇧T", "Temas e aparência"),
        ("⌘,", "Configurações"), ("⌘\\", "Recolher a barra lateral"), ("⌘1", "Início"), ("⌘2", "Agenda"),
        ("⌘3", "Tarefas"), ("⌘4", "Mapa Geral"), ("⌘N", "Nova tarefa"), ("⌘⇧D", "Diário de hoje"),
        ("⌘⇧P", "Propriedades da nota"), ("⌘⇧H", "Marca-texto no trecho selecionado"), ("⌘⇧G", "Grafo"),
        ("N", "Capturar (fora de campos de texto)"), ("1 2 3", "Hoje, Semana, Mês (na Agenda, fora de campos de texto)"),
    ]

    public init() {}
    public var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Self.list, id: \.0) { key, what in
                HStack(alignment: .firstTextBaseline) {
                    Text(key).font(.system(.callout, design: .monospaced)).frame(width: 70, alignment: .leading)
                    Text(what).font(.callout)
                }
            }
        }
        .foregroundStyle(TLColor.text)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
#endif
