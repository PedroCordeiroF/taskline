#if canImport(SwiftUI)
import SwiftUI
#if os(iOS)
import UIKit
#endif

/// Primeiro acesso em 3 passos: onde guardar, aparência e calendário.
public struct OnboardingView<Host: StudioHost>: View {
    public static var doneKey: String { "aelira.onboarded" }

    @ObservedObject private var studio: StudioModel
    @ObservedObject private var host: Host
    private let calendarAccess: CalendarAccess
    private let calendarError: String?
    private let allowCalendar: () -> Void
    private let close: () -> Void
    @State private var step = UserDefaults.standard.integer(forKey: "smokeStep")
    @State private var github = false
    @Environment(\.colorScheme) private var scheme
    @Environment(\.openURL) private var openURL

    public init(studio: StudioModel, host: Host, calendarAccess: CalendarAccess, calendarError: String?, allowCalendar: @escaping () -> Void,
                close: @escaping () -> Void) {
        self.studio = studio
        self.host = host
        self.calendarAccess = calendarAccess
        self.calendarError = calendarError
        self.allowCalendar = allowCalendar
        self.close = close
    }

    private let titles = ["Onde guardar", "A sua cara", "Calendário"]

    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            KuroeMark(size: 44).frame(maxWidth: .infinity)
            HStack(spacing: 6) {
                ForEach(titles.indices, id: \.self) { i in
                    VStack(alignment: .leading, spacing: 4) {
                        Capsule().fill(i <= step ? TLColor.accent : TLColor.line).frame(height: 4)
                        Text("\(i + 1). \(titles[i])").font(.caption2.weight(i == step ? .bold : .regular))
                            .foregroundStyle(i == step ? TLColor.text : TLColor.muted)
                    }
                }
            }
            #if os(macOS)
            // no Mac a janela tem a altura do conteúdo
            if step == 0, github { ScrollView { page }.frame(height: 460) } else { page.id(studio.stamp + String(step)) }
            #else
            ScrollView { page }.id(studio.stamp + String(step))
            #endif
            HStack {
                Button("Pular") { finish() }.buttonStyle(.plain).foregroundStyle(TLColor.muted)
                Spacer()
                if step > 0 { Button("Voltar") { step -= 1 }.buttonStyle(AeliraButtonStyle()) }
                Button(step == 2 ? "Começar" : "Continuar") {
                    if step == 0 { host.useMyFiles() }
                    if step == 2 { finish() } else { step += 1 }
                }
                .buttonStyle(AeliraButtonStyle(filled: true))
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .foregroundStyle(TLColor.text)
        .background(TLColor.bg)
    }

    private var page: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch step {
            case 0: storage
            case 1: look
            default: calendar
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Miniatura do app com o tema escolhido.
    private var preview: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 5) {
                KuroeMark(size: 16)
                ForEach(0..<3, id: \.self) { i in
                    Capsule().fill(i == 0 ? TLColor.accent : TLColor.line).frame(width: 34, height: 5)
                }
            }
            .padding(8)
            .frame(maxHeight: .infinity, alignment: .top)
            .background(TLColor.dock)
            ForEach(0..<2, id: \.self) { _ in
                VStack(alignment: .leading, spacing: 6) {
                    Capsule().fill(TLColor.text).frame(width: 60, height: 6)
                    Capsule().fill(TLColor.line).frame(height: 5)
                    Capsule().fill(TLColor.line).frame(width: 80, height: 5)
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(TLColor.card, in: RoundedRectangle(cornerRadius: 8))
                .padding(.vertical, 10).padding(.leading, 10)
            }
        }
        .padding(.trailing, 10)
        .frame(height: 76)
        .background(TLColor.bg)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(TLColor.edge))
        .accessibilityLabel("Prévia da aparência escolhida")
    }

    private func finish() {
        UserDefaults.standard.set(true, forKey: Self.doneKey)
        close()
    }

    private func choice(_ title: String, _ detail: String, symbol: String, on: Bool, pick: @escaping () -> Void) -> some View {
        Button(action: pick) {
            HStack(spacing: 12) {
                Image(systemName: symbol).font(.title2).foregroundStyle(TLColor.accentText).frame(width: 34)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.headline)
                    Text(detail).font(.caption).foregroundStyle(TLColor.muted).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 0)
                Image(systemName: on ? "largecircle.fill.circle" : "circle").foregroundStyle(on ? TLColor.accentText : TLColor.faint)
            }
            .padding(14)
            .background(on ? TLColor.accentSoft : TLColor.card, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(on ? TLColor.accent : TLColor.line))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    @ViewBuilder private var storage: some View {
        Text("Onde ficam as suas notas?").font(.title2.weight(.bold))
        choice("Só neste aparelho", "Arquivos .md no seu aparelho. Nada sai dele.", symbol: "internaldrive", on: !github) {
            github = false
        }
        choice("Repositório privado no GitHub", "Criar ou ligar um repositório seu para Mac e iPhone verem o mesmo.",
               symbol: "arrow.triangle.2.circlepath", on: github) { github = true }
        if github {
            if let repo = host.github.repo, !host.github.needsToken {
                Label("Ligado a \(repo)", systemImage: "checkmark.circle").font(.callout)
            } else {
                GitHubConnectView(sync: host.github) {
                    host.useMyFiles()
                    step = 1
                }
            }
        }
    }

    @ViewBuilder private var look: some View {
        Text("Escolha a aparência").font(.title2.weight(.bold))
        preview
        HStack(spacing: 10) {
            PillSegments("Modo", selection: Binding(
                get: { host.schemeName == "Sistema" ? (scheme == .dark ? "Escuro" : "Claro") : host.schemeName },
                set: { host.schemeName = $0 }), options: ["Escuro", "Claro"]) { $0 }
            PillSegments("Superfície", selection: Binding(get: { Appearance.surface }, set: { studio.setSurface($0) }),
                         options: SurfaceStyle.allCases) { $0.title }
        }
        ScrollViewReader { proxy in
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(ThemeCatalog.all) { theme in
                    let on = Appearance.themeID == theme.id
                    Button { studio.setTheme(theme.id) } label: {
                        VStack(spacing: 6) {
                            HStack(spacing: -4) {
                                ForEach(theme.dots.indices, id: \.self) { i in
                                    Circle().fill(TLColor.swatch(theme.dots[i])).frame(width: 18, height: 18)
                                }
                            }
                            HStack(spacing: 3) {
                                if on { Image(systemName: "checkmark.circle.fill").font(.caption).foregroundStyle(TLColor.accentText) }
                                Text(theme.name).font(.caption.weight(.semibold)).lineLimit(2)
                                    .multilineTextAlignment(.center)
                            }
                        }
                        .padding(10)
                        .frame(width: 110)
                        .background(on ? TLColor.accentSoft : TLColor.card, in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(on ? TLColor.accent : TLColor.line))
                    }
                    .buttonStyle(.plain)
                    .id(theme.id)
                }
            }
        }
        .onAppear { proxy.scrollTo(Appearance.themeID, anchor: .center) }
        }
    }

    @ViewBuilder private var calendar: some View {
        Text("Quer ver suas reuniões?").font(.title2.weight(.bold))
        Text("Opcional. O app lê os calendários deste aparelho para montar o seu dia.").foregroundStyle(TLColor.muted)
        SettingGroup("Calendário") {
            SettingRow("Permissão", detail: calendarAccess.title, divider: false) {
                if calendarAccess == .notDetermined {
                    Button("Permitir acesso", action: allowCalendar).buttonStyle(AeliraButtonStyle())
                } else if !calendarAccess.canRead {
                    Button("Abrir Ajustes") {
                        #if os(iOS)
                        let address = UIApplication.openSettingsURLString
                        #else
                        let address = "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars"
                        #endif
                        if let url = URL(string: address) { openURL(url) }
                    }
                    .buttonStyle(AeliraButtonStyle())
                }
            }
        }
        if let calendarError { Text(calendarError).font(.callout).foregroundStyle(TLColor.warn) }
    }
}
#endif
