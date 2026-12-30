import AppKit
import SwiftUI
import TasklineCore

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var studio: StudioModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @AppStorage("sidebarCollapsed") private var collapsed = false

    var body: some View { main }

    private var main: some View {
        HStack(spacing: 0) {
            Sidebar(studio: studio, collapsed: $collapsed, github: model.github)
            // o conteúdo passa por baixo da barra, que desfoca (M21)
            screen
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .safeAreaInset(edge: .top, spacing: 0) {
                    VStack(spacing: 0) {
                        topBar
                        if studio.section == .studio, studio.openDoc != nil, studio.tabs.ids.count >= 2 {
                            NoteTabsBar(studio: studio)
                        }
                        banner
                    }
                }
                // fundo liso só no conteúdo: a barra lateral fica livre para o vidro
                .background(TLColor.bg.ignoresSafeArea())
            // reserva o lugar do painel lateral
            if model.inspected != nil, model.detailPresentation == .sidebar {
                TLColor.bg.frame(width: TLLayout.inspectorWidth)
            }
        }
        // redesenha quando o tema ou o vidro mudam
        .id(studio.stamp)
        .overlay { detailOverlay }
        .overlay { paletteOverlay }
        .overlay { themeOverlay }
        .overlay { settingsOverlay }
        .overlay { onboardingOverlay }
        .overlay(alignment: .bottom) { toast }
        // a janela não tem faixa de título: o conteúdo sobe até o topo
        .ignoresSafeArea(.container, edges: .top)
        .background(MergedTitlebar(clear: Appearance.surface == .glass && !reduceTransparency))
        .onAppear {
            if !UserDefaults.standard.bool(forKey: OnboardingView<AppModel>.doneKey) { studio.onboardingOpen = true }
        }
        // a permissão do calendário pode ter mudado nos Ajustes do sistema
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.reloadCalendars()
        }
        .sheet(item: meetingShown) { detail in
            MeetingDetailView(detail, join: { Open.web($0) }, copy: { Open.copy($0) },
                              maps: { Open.maps($0) }, close: { model.openedMeeting = nil })
        }
        .onChange(of: studio.settingsOpen) { _, open in
            // o texto que estava em edição deixa de receber as teclas
            if open { NSApp.keyWindow?.makeFirstResponder(nil) }
        }
        .onChange(of: studio.message) { _, text in
            if !text.isEmpty {
                model.toast = Toast(text: text)
                studio.message = ""
            }
        }
    }

    /// Título da tela e a busca, no lugar da barra de título do sistema.
    private var topBar: some View {
        HStack {
            breadcrumb
            Spacer()
            Button { studio.paletteOpen = true } label: {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                    Text("Buscar")
                    Keycap("⌘K")
                }
                .font(.system(size: 12, weight: .medium))
                .padding(.leading, 10)
                .padding(.trailing, 4)
                .padding(.vertical, 3)
                .background(TLColor.card, in: RoundedRectangle(cornerRadius: 9))
                .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(TLColor.line))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Buscar ou agir")
        }
        .foregroundStyle(TLColor.text)
        .padding(.horizontal, 16)
        .frame(height: 48)
        .background(.bar)
        .overlay(alignment: .bottom) { Rectangle().fill(TLColor.line).frame(height: 1) }
    }

    /// `Projetos / x / nota`: cada pasta do caminho abre a coleção dela (M13).
    private var breadcrumb: some View {
        HStack(spacing: 6) {
            ForEach(crumbs, id: \.path) { crumb in
                Button(crumb.title) { studio.show(folder: crumb.path) }
                    .buttonStyle(.plain)
                    .foregroundStyle(TLColor.muted)
                    .font(.system(size: 13, weight: .medium))
                Text("/").font(.system(size: 13)).foregroundStyle(TLColor.faint).accessibilityHidden(true)
            }
            Text(screenTitle).font(.system(size: 13, weight: .bold))
        }
        .lineLimit(1)
    }

    private var crumbs: [(path: String, title: String)] {
        guard studio.section == .studio,
              let path = studio.openDoc.flatMap({ studio.doc($0)?.directory }) ?? studio.openFolder else { return [] }
        var parts = path.split(separator: "/").map(String.init)
        // numa coleção, a última parte já é o título
        if studio.openDoc == nil { parts = Array(parts.dropLast()) }
        return parts.indices.map { i in
            let prefix = parts[...i].joined(separator: "/")
            return (prefix, StudioFolder(rawValue: prefix)?.title ?? studio.folderTitle(prefix))
        }
    }

    private var screenTitle: String {
        if studio.section == .studio, let id = studio.openDoc {
            return studio.docs.first { $0.id == id }?.title ?? AeliraSection.studio.title
        }
        if studio.section == .studio, let folder = studio.openFolder {
            return StudioFolder(rawValue: folder)?.title ?? studio.folderTitle(folder)
        }
        return studio.section.title
    }

    @ViewBuilder private var settingsOverlay: some View {
        if studio.settingsOpen {
            GeometryReader { geo in
                ZStack {
                    Color.black.opacity(0.4).onTapGesture { studio.settingsOpen = false }
                    SettingsView(studio: studio)
                        .frame(width: max(min(780, geo.size.width - 48), 320),
                               height: max(min(760, geo.size.height - 48), 320))
                        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(TLColor.edge))
                        .shadow(color: .black.opacity(0.3), radius: 24, y: 10)
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }
        }
    }

    @ViewBuilder private var onboardingOverlay: some View {
        if studio.onboardingOpen {
            ZStack {
                Color.black.opacity(0.45)
                OnboardingView(studio: studio, host: model, calendarAccess: model.calendarAccess, calendarError: model.calendarError,
                               allowCalendar: { model.allowCalendar() }, close: { studio.onboardingOpen = false })
                    .frame(width: 560)
                    .fixedSize(horizontal: false, vertical: true)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(TLColor.edge))
                    .shadow(color: .black.opacity(0.3), radius: 24, y: 10)
            }
        }
    }

    @ViewBuilder private var paletteOverlay: some View {
        if studio.paletteOpen {
            ZStack(alignment: .top) {
                Color.black.opacity(0.35).onTapGesture { studio.paletteOpen = false }
                PaletteView(studio: studio, host: model).padding(.top, 80)
            }
        }
    }

    /// O leque de temas fica na borda direita; clicar fora aplica.
    @ViewBuilder private var themeOverlay: some View {
        if studio.themeHudOpen {
            ZStack(alignment: .trailing) {
                Color.clear.contentShape(Rectangle()).onTapGesture { studio.closeThemeHud(apply: true) }
                ThemeHud(studio: studio, host: model).padding(.trailing, 16)
            }
        }
    }

    private var meetingShown: Binding<MeetingDetail?> {
        Binding(get: { model.meetingDetail }, set: { if $0 == nil { model.openedMeeting = nil } })
    }

    /// Uma só InspectorView para os dois modos: trocar muda o desenho, não perde o que foi digitado.
    private var detailOverlay: some View {
        let popup = model.detailPresentation == .popup
        return GeometryReader { geo in
            ZStack(alignment: popup ? .center : .trailing) {
                if popup, model.inspected != nil {
                    Color.black.opacity(0.45)
                        .onTapGesture { model.inspected = nil }
                        .transition(.opacity)
                }
                if let id = model.inspected {
                    InspectorView(taskID: id)
                        .id(id)
                        .frame(width: popup ? max(min(560, geo.size.width - 48), 320) : TLLayout.inspectorWidth,
                               height: popup ? max(min(760, geo.size.height - 48), 320) : geo.size.height)
                        .clipShape(RoundedRectangle(cornerRadius: popup ? 22 : 0, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: popup ? 22 : 0, style: .continuous).strokeBorder(TLColor.line))
                        .shadow(color: Color.black.opacity(popup ? 0.3 : 0), radius: 24, y: 10)
                        .transition(popup ? AnyTransition.scale(scale: 0.96).combined(with: .opacity) : AnyTransition.move(edge: .trailing))
                        .onExitCommand { model.inspected = nil }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: popup ? .center : .trailing)
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: model.inspected)
    }

    @ViewBuilder private var screen: some View {
        switch studio.section {
        case .home: HomeView(studio: studio, host: model, trailing: TLLayout.scrollGutter)
        case .tasks: TasksView(host: model, trailing: TLLayout.scrollGutter)
        case .map: MapView(studio: studio, host: model)
        case .changes:
            ChangesView(studio: studio, sync: model.github, isDemo: model.isDemo) {
                studio.settingsTab = "sync"
                studio.settingsOpen = true
            }
        case .studio:
            if let id = studio.openDoc {
                NoteView(studio: studio, host: model, id: id, trailing: TLLayout.scrollGutter).id(id)
            } else if let folder = studio.openFolder {
                CollectionView(studio: studio, host: model, folder: folder, trailing: TLLayout.scrollGutter).id(folder)
            } else {
                Text("Escolha um arquivo ou uma pasta na barra lateral, ou use ⌘K.")
                    .foregroundStyle(TLColor.muted)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        case .agenda:
            VStack(alignment: .leading, spacing: 0) {
                PillSegments("Agenda", selection: $studio.agendaTab, options: AgendaTab.allCases) { $0.rawValue }
                    .padding(.horizontal, 20)
                    .padding(.top, 12)
                switch studio.agendaTab {
                case .today: TodayView()
                case .week: WeekView(showsMonth: false)
                case .month: WeekView(showsMonth: true)
                case .habits:
                    ScrollView {
                        HabitsBoard(host: model)
                            .padding(20)
                            .padding(.trailing, TLLayout.scrollGutter)
                    }
                }
            }
        }
    }

    @ViewBuilder private var banner: some View {
        // o modo Demo fica no rodapé da barra lateral (M08); erros de arquivo continuam à vista
        if !model.status.isEmpty {
            Text(model.status).font(.system(size: 11)).foregroundStyle(TLColor.red).padding(.top, 6)
        }
    }

    @ViewBuilder private var toast: some View {
        if let toast = model.toast {
            HStack(spacing: 14) {
                Text(toast.text).font(.system(size: 13, weight: .semibold))
                if !toast.undo.isEmpty {
                    Button("Desfazer") {
                        model.perform(toast.undo)
                        model.toast = nil
                    }
                    .buttonStyle(PillStyle())
                }
            }
            .foregroundStyle(TLColor.text)
            .padding(.horizontal, 18).padding(.vertical, 10)
            .panel(30)
            .padding(.bottom, 18)
            .task(id: toast.id) {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                if !Task.isCancelled { model.toast = nil }
            }
        }
    }
}

/// Barra lateral: destinos, pastas com permissão e Configurações. `⌘\\` recolhe.
struct Sidebar: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var studio: StudioModel
    @Binding var collapsed: Bool
    @ObservedObject var github: GitHubSync
    @Environment(\.accessibilityReduceTransparency) private var reduce

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            header
            item(.home, badge: studio.attentionCount(model.snapshot))
            item(.agenda)
            item(.tasks, badge: model.snapshot.liveTasks.filter(\.isOpen).count)
            item(.map)
            item(.changes, badge: model.isDemo ? 0 : github.pending.count)
                .task { if !model.isDemo { await github.refreshPending() } }
            if collapsed {
                row("Estúdio", "folder", active: studio.section == .studio) { model.go(.studio) }
                Spacer()
            } else {
                ScrollView {
                    FolderTree(studio: studio, host: model).padding(.top, 10).padding(.bottom, 24)
                }
                // sem barra nem trilho, mesmo com "Mostrar barras de rolagem: Sempre"
                .scrollIndicators(.never)
                .mask {
                    VStack(spacing: 0) {
                        // só o respiro do topo quando parada; rolando, os itens somem aos poucos
                        LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 10)
                        Color.black
                        LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 24)
                    }
                }
            }
            if !model.isDemo { UpdateBadge(studio: studio, collapsed: collapsed) }
            footer
        }
        .foregroundStyle(TLColor.text)
        .padding(.top, 44)
        .padding(.bottom, 10)
        .padding(.horizontal, 10)
        .frame(width: collapsed ? TLLayout.dockWidth : 240)
        .background {
            if Appearance.surface == .glass, !reduce {
                ZStack {
                    BehindWindowGlass()
                    TLColor.dock.opacity(0.08)
                }
            } else {
                TLColor.dock
            }
        }
        .overlay(alignment: .trailing) { Rectangle().fill(TLColor.line).frame(width: 1) }
    }

    @ViewBuilder private var header: some View {
        HStack(spacing: 8) {
            KuroeMark(size: 20, withName: !collapsed)
            if !collapsed {
                Spacer()
                NewDocMenu(studio: studio, host: model)
                    .menuStyle(.borderlessButton)
                    .labelStyle(.iconOnly)
                    .menuIndicator(.hidden)
            }
        }
        .frame(maxWidth: .infinity, alignment: collapsed ? .center : .leading)
        .padding(.horizontal, collapsed ? 0 : 6)
        .padding(.bottom, 8)
    }

    @ViewBuilder private var footer: some View {
        if model.isDemo {
            row("Modo Demo · sair", "testtube.2", active: false) { model.useMyFiles() }
                .accessibilityHint("Dados de exemplo, só neste Mac")
        }
        Rectangle().fill(TLColor.line).frame(height: 1).padding(.vertical, 4)
        row("Configurações", "gearshape", hint: "⌘,", active: studio.settingsOpen) { studio.settingsOpen = true }
        let tools = Group {
            small("Nova tarefa (N)", "plus.circle") { model.openCapture() }
            small("Claro ↔ Escuro (⌘⇧L)", "circle.lefthalf.filled") { model.toggleScheme() }
            small(collapsed ? "Abrir barra (⌘\\)" : "Recolher (⌘\\)", "sidebar.left") { collapsed.toggle() }
        }
        if collapsed {
            VStack(spacing: 2) { tools }.frame(maxWidth: .infinity)
        } else {
            HStack(spacing: 2) { tools }
        }
    }

    private func small(_ title: String, _ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 14)).foregroundStyle(TLColor.muted)
                .frame(width: 34, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(title)
        .accessibilityLabel(title)
    }

    private func item(_ section: AeliraSection, badge: Int = 0) -> some View {
        row(section.title, section.symbol, badge: badge, active: studio.section == section) { model.go(section) }
    }

    private func row(_ title: String, _ icon: String, hint: String = "", badge: Int = 0, active: Bool,
                     action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon).font(.system(size: 14)).frame(width: 20)
                    .foregroundStyle(active ? TLColor.accentText : TLColor.muted)
                if !collapsed {
                    Text(title).font(.system(size: 13, weight: active ? .bold : .medium)).lineLimit(1)
                    Spacer(minLength: 0)
                    if badge > 0 { Text("\(badge)").font(.caption2.weight(.semibold)).foregroundStyle(TLColor.muted) }
                    if !hint.isEmpty { Keycap(hint) }
                }
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 30, alignment: collapsed ? .center : .leading)
            .background(active ? TLColor.accentSoft : Color.clear, in: RoundedRectangle(cornerRadius: 8))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(hint.isEmpty ? title : "\(title) (\(hint))")
    }
}

/// O vidro do macOS: desfoca o que está atrás da janela.
private struct BehindWindowGlass: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .sidebar
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

/// Funde a barra de título com o conteúdo, sem a faixa cinza no topo.
/// `clear`: no modo Vidro a janela fica transparente, para a barra lateral mostrar o que está atrás.
private struct MergedTitlebar: NSViewRepresentable {
    let clear: Bool

    final class Probe: NSView {
        var clear = false { didSet { apply() } }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            apply()
        }

        private func apply() {
            guard let window else { return }
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.titlebarSeparatorStyle = .none
            window.styleMask.insert(.fullSizeContentView)
            window.isOpaque = !clear
            window.backgroundColor = clear ? .clear : .windowBackgroundColor
            if UserDefaults.standard.bool(forKey: "smokeWindow") {
                for delay in [1.0, 4.0] {
                    DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                        guard let screen = NSScreen.screens.first else { return }
                        window.setFrame(NSRect(x: 100, y: screen.frame.maxY - 900, width: 1240, height: 800), display: true)
                        NSApp.activate(ignoringOtherApps: true)
                    }
                }
            }
        }
    }

    func makeNSView(context: Context) -> Probe { Probe() }
    func updateNSView(_ view: Probe, context: Context) { view.clear = clear }
}
