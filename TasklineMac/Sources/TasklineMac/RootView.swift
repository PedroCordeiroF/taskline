import SwiftUI
import TasklineCore

struct RootView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
            Dock()
            VStack(spacing: 0) {
                banner
                screen.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            // reserva o lugar do painel lateral
            if model.inspected != nil, model.detailPresentation == .sidebar {
                Color.clear.frame(width: TLLayout.inspectorWidth)
            }
        }
        .background(TLColor.bg)
        .overlay { detailOverlay }
        .overlay { captureOverlay }
        .overlay(alignment: .bottom) { toast }
        .sheet(item: meetingShown) { detail in
            MeetingDetailView(detail, join: { Open.web($0) }, copy: { Open.copy($0) },
                              maps: { Open.maps($0) }, close: { model.openedMeeting = nil })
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
        if model.showBriefing {
            BriefingView()
        } else {
            switch model.screen {
            case .today: TodayView()
            case .week: WeekView()
            case .list: ListsView()
            case .metrics: MetricsView()
            case .habits:
                ScrollView {
                    HabitsBoard(host: model)
                        .padding(20)
                        .padding(.trailing, TLLayout.scrollGutter)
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

struct Dock: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 6) {
            Button {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.72)) { model.openCapture(.plus) }
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(TLColor.bg)
                    .frame(width: 46, height: 46)
                    .background(TLColor.text, in: Circle())
            }
            .buttonStyle(.plain)
            .help("Nova tarefa (N)")
            .padding(.bottom, 8)

            item("Hoje", "sun.max", active: model.screen == .today) { model.go(.today) }
            item("Semana", "calendar", active: model.screen == .week) { model.go(.week) }
            item("Lista", "list.bullet", active: model.screen == .list && model.listTab != .archive,
                 badge: model.snapshot.pendingProposals.count) {
                model.go(.list)
                model.listTab = .open
            }
            if model.habitData != nil {
                item("Hábitos", "repeat", active: model.screen == .habits) { model.go(.habits) }
            }
            item("Métricas", "chart.bar", active: model.screen == .metrics) { model.go(.metrics) }
            item("Arquivo", "archivebox", active: model.screen == .list && model.listTab == .archive) {
                model.go(.list)
                model.listTab = .archive
            }
            Spacer()
            UpdateBadge()
            item("Tema", "circle.lefthalf.filled", active: false) {
                let all = ThemeChoice.allCases
                let index = all.firstIndex(of: model.theme) ?? 0
                model.theme = all[(index + 1) % all.count]
            }
        }
        .padding(.top, 40)
        .padding(.bottom, 14)
        .frame(width: TLLayout.dockWidth)
        .background(TLColor.dock)
    }

    private func item(_ title: String, _ icon: String, active: Bool, badge: Int = 0, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 17))
                Text(title).font(.system(size: 10, weight: .semibold))
            }
            .foregroundStyle(active ? TLColor.text : TLColor.muted)
            .frame(width: 62, height: 50)
            .background(active ? TLColor.card2 : Color.clear, in: RoundedRectangle(cornerRadius: 14))
            .overlay(alignment: .topTrailing) {
                if badge > 0 {
                    Text("\(badge)")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(TLColor.ink)
                        .padding(4)
                        .background(TLColor.butter, in: Circle())
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
