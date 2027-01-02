import SwiftUI
import TasklineCore

struct RootView: View {
    var themed = Themed()
    @EnvironmentObject private var model: AppModel
    @ObservedObject var studio: StudioModel
    @State private var typing = false
    @AppStorage(ShortcutMap.key) private var shortcuts = ""
    @ObservedObject private var recording = ShortcutRecording.shared
    /// O título grande subiu: o nome aparece na barra. Só muda ao cruzar o limite.
    @State private var collapsed = false
    /// As posições ficam numa caixa: mudam a cada quadro de rolagem e não podem redesenhar a tela.
    @State private var edges = Edges()

    private final class Edges {
        var title = CGFloat.greatestFiniteMagnitude
        var bar: CGFloat = 0
    }

    private func moved() {
        let now = edges.title < edges.bar
        if now != collapsed { collapsed = now }
    }

    var body: some View {
        main.tint(TLColor.text)
    }

    private var main: some View {
        ZStack(alignment: .bottom) {
            VStack(spacing: 0) {
                if !(studio.section == .studio && (studio.openDoc != nil || studio.openFolder != nil)) { topBar }
                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                    // corta em cima e dos lados; embaixo a lista passa por trás da barra
                    .mask(Rectangle().ignoresSafeArea(edges: .bottom))
                    .onPreferenceChange(ScreenTitleOffset.self) {
                        edges.title = $0
                        moved()
                    }
                    // com o teclado aberto a barra sai, para sobrar espaço de escrita
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        if !typing { FloatingBar(studio: studio) }
                    }
            }
            ToastView()
            CaptureLayer()
        }
        .background { hardwareKeys }
        .overlay {
            if studio.paletteOpen {
                PaletteView(studio: studio, host: model)
                    .background(TLColor.bg.ignoresSafeArea())
                    .transition(.opacity)
            }
        }
        .kExternalEntry(studio, host: model)
        .background(TLColor.bg.ignoresSafeArea())
        .background {
            Color.clear.sheet(isPresented: themeShown) {
                ThemeHud(studio: studio, host: model)
                    .presentationDetents([.height(580), .large])
                    .presentationDragIndicator(.visible)
            }
        }
        .sheet(isPresented: detailShown) {
            if let id = model.inspected {
                DetailView(taskID: id).id(id)
            }
        }
        .background {
            Color.clear.sheet(isPresented: $studio.settingsOpen) { SettingsView(studio: studio) }
        }
        .background {
            Color.clear.sheet(isPresented: $studio.onboardingOpen) {
                OnboardingView(studio: studio, host: model, calendarAccess: model.calendarAccess, calendarError: model.calendarError,
                               allowCalendar: { model.allowCalendar() }, close: { studio.onboardingOpen = false })
                    .preferredColorScheme(model.theme.scheme)
                    .interactiveDismissDisabled()
            }
        }
        .onAppear {
            if !UserDefaults.standard.bool(forKey: OnboardingView<AppModel>.doneKey) {
                studio.onboardingOpen = true
            }
        }
        .background {
            Color.clear.sheet(item: meetingShown) { detail in
                MeetingDetailView(detail, join: { Links.web($0) }, copy: { Links.copy($0) },
                                  maps: { Links.maps($0) }, close: { model.openedMeeting = nil })
                    .presentationDetents([.medium, .large])
            }
        }
        .sensoryFeedback(.success, trigger: model.createdCount)
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in typing = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in typing = false }
        .onChange(of: studio.message) { _, text in
            if !text.isEmpty {
                model.toast = Toast(text: text)
                studio.message = ""
            }
        }
    }

    /// Atalhos de teclado físico (iPad ou iPhone). O toque continua igual.
    private var hardwareKeys: some View {
        let map = ShortcutMap(stored: shortcuts)
        return ZStack {
            ForEach(ShortcutAction.allCases.filter { $0.onPhone && $0 != .closeTab && $0 != .nextTab && $0 != .previousTab && $0 != .moveTabLeft && $0 != .moveTabRight && $0 != .promoteTask }) { action in
                Button(action.title) { run(action) }.kShortcut(action, map)
            }
        }
        .disabled(recording.action != nil)
        .opacity(0)
        .frame(width: 0, height: 0)
        .accessibilityHidden(true)
    }

    private func run(_ action: ShortcutAction) {
        switch action {
        case .palette: studio.paletteOpen.toggle()
        case .newTask: model.captureOpen = true
        case .newNote: studio.newNote(today: model.today)
        case .settings: studio.settingsOpen = true
        case .toggleScheme: model.toggleScheme()
        case .themes:
            studio.settingsTab = "aparencia"
            studio.settingsOpen = true
        case .home: model.go(.home)
        case .agenda: model.go(.agenda)
        case .tasks: model.go(.tasks)
        // sem mapa no iPhone: as teclas antigas caem no Estúdio
        case .map, .graph: model.go(StudioModel.hasMap ? .map : .studio)
        case .changes: model.go(.changes)
        case .daily: studio.daily(host: model)
        case .properties: studio.showProperties.toggle()
        // abas ficam na barra de abas; barra lateral e atualizar são do Mac;
        // ⌘⇧↵ é tratado pelo próprio editor
        case .closeTab, .nextTab, .previousTab, .moveTabLeft, .moveTabRight, .toggleSidebar, .refresh, .promoteTask: break
        }
    }

    /// O nome da tela aparece quando o título grande sai; + e ajustes à direita.
    private var topBar: some View {
        HStack(spacing: 0) {
            Text(studio.section.title)
                .font(.headline)
                .foregroundStyle(TLColor.text)
                .opacity(collapsed ? 1 : 0)
                .accessibilityHidden(!collapsed)
            Spacer()
            Button { studio.paletteOpen = true } label: { barIcon("magnifyingglass") }
                .accessibilityLabel("Buscar ou agir")
            Button { studio.settingsOpen = true } label: { barIcon("gearshape") }
                .accessibilityLabel("Configurações")
        }
        .padding(.leading, 20)
        .padding(.trailing, 8)
        .overlay(alignment: .bottom) { if collapsed { Hairline() } }
        .background(GeometryReader { geo in
            Color.clear
                .onAppear {
                    edges.bar = geo.frame(in: .global).maxY
                    moved()
                }
                .onChange(of: geo.frame(in: .global).maxY) { _, value in
                    edges.bar = value
                    moved()
                }
        })
        .animation(.easeOut(duration: 0.15), value: collapsed)
    }

    private func barIcon(_ name: String) -> some View {
        Image(systemName: name)
            .font(.body.weight(.semibold))
            .foregroundStyle(TLColor.muted)
            .frame(width: 44, height: 36)
            .contentShape(Rectangle())
    }

    private var detailShown: Binding<Bool> {
        Binding(get: { model.inspected != nil }, set: { if !$0 { model.inspected = nil } })
    }

    /// Arrastar a folha para baixo cancela a prévia.
    private var themeShown: Binding<Bool> {
        Binding(get: { studio.themeHudOpen }, set: { if !$0 { studio.closeThemeHud(apply: false) } })
    }

    private var meetingShown: Binding<MeetingDetail?> {
        Binding(get: { model.meetingDetail }, set: { if $0 == nil { model.openedMeeting = nil } })
    }

    @ViewBuilder private var content: some View {
        switch studio.section {
        case .home: HomeView(studio: studio, host: model)
        // "Tarefas" vira Agenda › Tarefas assim que é escolhido
        case .agenda, .tasks: agenda
        case .studio: StudioScreen(studio: studio, github: model.github)
        case .changes:
            ChangesView(studio: studio, sync: model.github, isDemo: model.isDemo) {
                studio.settingsTab = "sync"
                studio.settingsOpen = true
            }
        case .map:
            if StudioModel.hasMap {
                MapView(studio: studio, host: model)
            } else {
                StudioScreen(studio: studio, github: model.github)
            }
        }
    }

    /// Hoje · Calendário · Tarefas (TL-43).
    private enum AgendaPart: String, CaseIterable {
        case today = "Hoje", calendar = "Calendário", tasks = "Tarefas", habits = "Hábitos"
    }

    private var part: Binding<AgendaPart> {
        Binding(get: {
            switch studio.agendaTab {
            case .today: return .today
            case .week, .month: return .calendar
            case .list: return .tasks
            case .habits: return .habits
            }
        }, set: { value in
            switch value {
            case .today: studio.agendaTab = .today
            case .calendar: studio.agendaTab = .week
            case .tasks: studio.agendaTab = .list
            case .habits: studio.agendaTab = .habits
            }
        })
    }

    private var agenda: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Agenda").screenTitle().foregroundStyle(TLColor.text)
                .padding(.horizontal, 16)
            PillSegments("Agenda", selection: part, options: AgendaPart.allCases, expands: true) { $0.rawValue }
                .padding(.horizontal, 16)
            switch studio.agendaTab {
            case .today: TodayView()
            case .week, .month:
                HStack {
                    Spacer()
                    PillSegments("Calendário", selection: $studio.agendaTab, options: [AgendaTab.week, .month]) { $0.title }
                }
                .padding(.horizontal, 16)
                WeekView(showsMonth: studio.agendaTab == .month)
            case .list: TasksView(host: model)
            case .habits:
                ScrollView { HabitsBoard(host: model).padding(16) }
            }
        }
    }
}

/// Estúdio no iPhone: pastas recolhíveis e o documento com o "voltar" do sistema.
private struct StudioScreen: View {
    var themed = Themed()
    @EnvironmentObject private var model: AppModel
    @ObservedObject var studio: StudioModel
    @ObservedObject var github: GitHubSync

    private var path: Binding<[String]> {
        Binding(get: { [studio.openFolder.map { "pasta:" + $0 }, studio.openDoc].compactMap { $0 } },
                set: { values in
                    studio.openFolder = values.first { $0.hasPrefix("pasta:") }.map { String($0.dropFirst(6)) }
                    studio.openDoc = values.last { !$0.hasPrefix("pasta:") }
                })
    }

    var body: some View {
        NavigationStack(path: path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("Estúdio").screenTitle()
                        Spacer()
                        NewDocMenu(studio: studio, host: model)
                    }
                    Button { studio.paletteOpen = true } label: {
                        Label("Buscar no Estúdio", systemImage: "magnifyingglass")
                            .foregroundStyle(TLColor.muted)
                            .frame(maxWidth: .infinity, minHeight: TLShape.row, alignment: .leading)
                            .padding(.horizontal, 12)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .glass()
                    Button { model.go(.changes) } label: {
                        HStack {
                            Label("Alterações", systemImage: "plus.forwardslash.minus")
                            Spacer()
                            if !model.isDemo, !github.pending.isEmpty {
                                Text("\(github.pending.count)").font(.caption.weight(.bold)).foregroundStyle(TLColor.muted)
                            }
                            Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(TLColor.faint)
                        }
                        .frame(minHeight: TLShape.row)
                        .padding(.horizontal, 12)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .glass()
                    .task { if !model.isDemo { await github.refreshPending() } }
                    ForEach(StudioFolder.allCases) { folder in
                        FolderTree(studio: studio, host: model, folders: [folder])
                            .padding(.horizontal, 6)
                            .padding(.vertical, 4)
                            .glass()
                    }
                }
                .foregroundStyle(TLColor.text)
                .padding(16)
                .padding(.bottom, 16)
            }
            .background(TLColor.bg.ignoresSafeArea())
            .navigationTitle("Estúdio")
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: String.self) { id in
                Group {
                    if id.hasPrefix("pasta:") {
                        CollectionView(studio: studio, host: model, folder: String(id.dropFirst(6)))
                    } else {
                        NoteView(studio: studio, host: model, id: id).id(id)
                    }
                }
                    .id(id)
                    .background(TLColor.bg.ignoresSafeArea())
                    .navigationBarTitleDisplayMode(.inline)
            }
        }
    }
}

/// Barra flutuante: Início, Agenda, Estúdio, Grafo e a busca (o ⌘K do iPhone).
private struct FloatingBar: View {
    var themed = Themed()
    @EnvironmentObject private var model: AppModel
    @ObservedObject var studio: StudioModel

    @State private var creating = false

    private var badge: Int { studio.attentionCount(model.snapshot) }

    /// Toque: menu de criar. Toque longo: captura rápida.
    private var createButton: some View {
        Image(systemName: "plus")
            .font(.title2.weight(.semibold))
            .foregroundStyle(TLColor.onAccent)
            .frame(width: 58, height: 58)
            .background(TLColor.accent, in: Circle())
            .contentShape(Circle())
            .onTapGesture { creating = true }
            .onLongPressGesture { model.captureOpen = true }
            .popover(isPresented: $creating) {
                VStack(alignment: .leading, spacing: 0) {
                    create("Nova tarefa", "checkmark.circle") { model.captureOpen = true }
                    create("Nova nota", "doc.text") { studio.newNote(today: model.today) }
                    create("Diário de hoje", "sun.max") { studio.daily(host: model) }
                }
                .padding(8)
                .frame(minWidth: 220)
                .presentationCompactAdaptation(.popover)
            }
            .accessibilityElement()
            .accessibilityLabel("Criar")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { creating = true }
            .accessibilityAction(named: "Captura rápida") { model.captureOpen = true }
    }

    private func create(_ title: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button {
            creating = false
            action()
        } label: {
            Label(title, systemImage: symbol)
                .foregroundStyle(TLColor.text)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .padding(.horizontal, 8)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 2) {
                item(.home, "Início", "house", badge: badge)
                item(.agenda, "Agenda", "calendar")
                item(.studio, "Estúdio", "folder")
                if StudioModel.hasMap { item(.map, "Grafo", "point.3.connected.trianglepath.dotted") }
            }
            .padding(6)
            .glass(30, floating: true)
            createButton
        }
        .shadow(color: .black.opacity(0.18), radius: 10, y: 3)
        .padding(.horizontal, 12)
        .padding(.top, 6)
        .padding(.bottom, 4)
        .sensoryFeedback(.selection, trigger: studio.section)
    }

    private func item(_ section: AeliraSection, _ label: String, _ icon: String, badge: Int = 0) -> some View {
        let active = studio.section == section
        return Button {
            // tocar de novo em Estúdio volta para as pastas
            if section == .studio && active { studio.openDoc = nil; studio.openFolder = nil }
            model.go(section)
        } label: {
            VStack(spacing: 2) {
                Image(systemName: icon)
                    .font(.body.weight(.semibold))
                    .overlay(alignment: .topTrailing) {
                        if badge > 0 {
                            Text("\(badge)")
                                .font(.system(size: 10, weight: .bold))
                                .foregroundStyle(TLColor.accentText)
                                .padding(.horizontal, 5)
                                .background(TLColor.card, in: Capsule())
                                .overlay(Capsule().strokeBorder(TLColor.edge))
                                .offset(x: 12, y: -6)
                        }
                    }
                Text(label).font(.caption2.weight(.semibold))
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .foregroundStyle(active ? TLColor.text : TLColor.muted)
            .background(active ? TLColor.accentSoft : Color.clear, in: Capsule())
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

struct ToastView: View {
    var themed = Themed()
    @EnvironmentObject private var model: AppModel

    var body: some View {
        if let toast = model.toast {
            HStack(spacing: 12) {
                Text(toast.text).font(.footnote.weight(.semibold)).lineLimit(2)
                if !toast.undo.isEmpty {
                    Button("Desfazer") {
                        model.perform(toast.undo)
                        model.toast = nil
                    }
                    .font(.footnote.weight(.heavy))
                }
            }
            .foregroundStyle(TLColor.text)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .glass(24, floating: true)
            .padding(.horizontal, 16)
            .padding(.bottom, TLMetrics.chromeHeight)
            .transition(.opacity)
            .task(id: toast.id) {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                if !Task.isCancelled { model.toast = nil }
            }
        }
    }
}
