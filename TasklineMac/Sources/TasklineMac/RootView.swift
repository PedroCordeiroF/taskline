import SwiftUI
import TasklineCore

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var studio: StudioModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openSettings) private var openSettings
    @AppStorage("sidebarCollapsed") private var collapsed = false

    var body: some View {
        if model.showLogin {
            login
        } else {
            main
        }
    }

    private var login: some View {
        let expired = model.needsLogin
        return LoginScreen(
            notice: expired ? "Sua sessão expirou. Entre de novo para sincronizar." : nil,
            form: LoginForm(draft: model.loginDraft,
                            secondaryTitle: expired ? "Agora não" : "Explorar em modo Demo",
                            secondary: { expired ? model.dismissLogin() : model.useDemo() },
                            submit: { await model.connect(url: $0, key: $1, email: $2, password: $3) })
        )
    }

    private var main: some View {
        HStack(spacing: 0) {
            Sidebar(studio: studio, collapsed: $collapsed)
            VStack(spacing: 0) {
                banner
                screen.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            // reserva o lugar do painel lateral
            if model.inspected != nil, model.detailPresentation == .sidebar {
                Color.clear.frame(width: TLLayout.inspectorWidth)
            }
        }
        // redesenha quando o tema ou o vidro mudam
        .id(studio.stamp)
        .background(AmbientBackground().id(studio.stamp))
        .overlay { detailOverlay }
        .overlay { captureOverlay }
        .overlay { paletteOverlay }
        .overlay(alignment: .bottom) { toast }
        .sheet(item: meetingShown) { detail in
            MeetingDetailView(detail, join: { Open.web($0) }, copy: { Open.copy($0) },
                              maps: { Open.maps($0) }, close: { model.openedMeeting = nil })
        }
        .onChange(of: studio.settingsOpen) { _, open in
            if open {
                openSettings()
                studio.settingsOpen = false
            }
        }
        .onChange(of: studio.message) { _, text in
            if !text.isEmpty {
                model.toast = Toast(text: text)
                studio.message = ""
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
        case .studio:
            if let id = studio.openDoc {
                NoteView(studio: studio, host: model, id: id, trailing: TLLayout.scrollGutter).id(id)
            } else {
                Text("Escolha um arquivo na barra lateral ou use ⌘K.")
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
        if model.isDemo {
            AccountNotice(AccountNotice.demo, actionTitle: "Entrar") { model.openLogin() }
                .padding(.top, 8)
        } else if model.needsLogin {
            AccountNotice(AccountNotice.expired, actionTitle: "Entrar") { model.openLogin() }
                .padding(.top, 8)
        } else if !model.status.isEmpty {
            Text(model.status).font(.system(size: 11)).foregroundStyle(TLColor.red).padding(.top, 6)
        } else if model.emptyAccount {
            AccountNotice(AccountNotice.empty, actionTitle: "Ok") { model.emptyAccount = false }
                .padding(.top, 8)
        }
    }

    @ViewBuilder private var captureOverlay: some View {
        if let origin = model.capture {
            let fromPlus = origin == .plus
            ZStack(alignment: fromPlus ? .topLeading : .top) {
                Color.black.opacity(0.25).onTapGesture { model.capture = nil }
                CaptureView(close: { model.capture = nil })
                    .padding(.top, 56)
                    .padding(.leading, fromPlus ? 20 : 0)
                    .transition(.scale(scale: 0.1, anchor: fromPlus ? .topLeading : .top).combined(with: .opacity))
            }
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

/// Barra lateral: destinos, pastas com permissão e atalhos. `⌘\\` recolhe.
struct Sidebar: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var studio: StudioModel
    @Binding var collapsed: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            item("Buscar ou agir", "magnifyingglass", hint: "⌘K", active: false) { studio.paletteOpen = true }
            ForEach([AeliraSection.home, .agenda, .tasks, .map]) { section in
                item(section.title, section.symbol,
                     badge: section == .home ? model.snapshot.pendingProposals.count + studio.proposals.count : 0,
                     active: studio.section == section) { model.go(section) }
            }
            if collapsed {
                item("Estúdio", "folder", active: studio.section == .studio) { model.go(.studio) }
                Spacer()
            } else {
                Divider().padding(.vertical, 6)
                HStack {
                    Text("Estúdio").font(.caption.weight(.bold)).foregroundStyle(TLColor.muted)
                    Spacer()
                    NewDocMenu(studio: studio, host: model)
                        .menuStyle(.borderlessButton)
                        .font(.caption)
                }
                .padding(.horizontal, 8)
                ScrollView {
                    FolderTree(studio: studio).padding(.horizontal, 4)
                }
            }
            UpdateBadge()
            item("Nova tarefa", "plus.circle.fill", hint: "N", active: false) { model.openCapture(.plus) }
            item("Claro ↔ Escuro", "circle.lefthalf.filled", hint: "⌘⇧L", active: false) { model.toggleScheme() }
            item("Configurações", "gearshape", hint: "⌘,", active: false) { studio.settingsOpen = true }
            item(collapsed ? "Abrir barra" : "Recolher", "sidebar.left", hint: "⌘\\", active: false) { collapsed.toggle() }
        }
        .foregroundStyle(TLColor.text)
        .padding(.top, 40)
        .padding(.bottom, 12)
        .padding(.horizontal, 8)
        .frame(width: collapsed ? TLLayout.dockWidth : 240)
        .background(TLColor.dock.opacity(Appearance.surface == .glass ? 0.7 : 1))
        .overlay(alignment: .trailing) { Rectangle().fill(TLColor.line).frame(width: 1) }
    }

    private func item(_ title: String, _ icon: String, hint: String = "", badge: Int = 0, active: Bool,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: icon).font(.system(size: 15)).frame(width: 22)
                if !collapsed {
                    Text(title).font(.system(size: 13, weight: .semibold))
                    Spacer(minLength: 0)
                    if badge > 0 { badgeView(badge) } else { Text(hint).font(.caption2).foregroundStyle(TLColor.faint) }
                }
            }
            .foregroundStyle(active ? TLColor.text : TLColor.muted)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 30, alignment: collapsed ? .center : .leading)
            .background(active ? TLColor.accentSoft : Color.clear, in: RoundedRectangle(cornerRadius: 9))
            .overlay(alignment: .topTrailing) { if collapsed, badge > 0 { badgeView(badge) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(hint.isEmpty ? title : "\(title) (\(hint))")
    }

    private func badgeView(_ count: Int) -> some View {
        Text("\(count)")
            .font(.system(size: 9, weight: .bold))
            .foregroundStyle(TLColor.ink)
            .padding(4)
            .background(TLColor.butter, in: Circle())
    }
}
