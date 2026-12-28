import SwiftUI
import TasklineCore

struct RootView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Group {
            if model.showLogin {
                login
            } else {
                main
            }
        }
        .tint(TLColor.text)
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
        ZStack(alignment: .bottom) {
            TLColor.bg.ignoresSafeArea()
            // conteúdo e barra empilhados: a rolagem termina onde a barra começa
            VStack(spacing: 0) {
                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .clipped()
                bottomChrome
                    .zIndex(10) // os toques nas abas nunca passam para o conteúdo
            }
            .ignoresSafeArea(.keyboard, edges: .bottom)
            DragOverlay()
            ToastView()
            CaptureLayer()
        }
        .background(screenReader)
        .sheet(isPresented: detailShown) {
            if let id = model.inspected {
                DetailView(taskID: id).id(id)
            }
        }
        .background {
            Color.clear.sheet(isPresented: $model.showSettings) { SettingsView() }
        }
        .background {
            Color.clear.sheet(item: meetingShown) { detail in
                MeetingDetailView(detail, join: { Links.web($0) }, copy: { Links.copy($0) },
                                  maps: { Links.maps($0) }, close: { model.openedMeeting = nil })
                    .presentationDetents([.medium, .large])
            }
        }
        .sensoryFeedback(.selection, trigger: model.drag?.start)
        .sensoryFeedback(.success, trigger: model.createdCount)
    }

    private var screenReader: some View {
        GeometryReader { geo in
            Color.clear
                .onAppear { model.screen = geo.size }
                .onChange(of: geo.size) { _, size in model.screen = size }
        }
        .ignoresSafeArea()
    }

    private var detailShown: Binding<Bool> {
        Binding(get: { model.inspected != nil }, set: { if !$0 { model.inspected = nil } })
    }

    private var meetingShown: Binding<MeetingDetail?> {
        Binding(get: { model.meetingDetail }, set: { if $0 == nil { model.openedMeeting = nil } })
    }

    @ViewBuilder private var content: some View {
        switch model.tab {
        case .today: TodayView()
        case .week: WeekView()
        case .list: ListsView()
        case .metrics: MetricsView()
        }
    }

    private var hasTray: Bool { model.tab == .today || model.tab == .week }

    /// Bandeja e abas numa peça só, com um fundo e uma borda.
    @ViewBuilder private var bottomChrome: some View {
        if !(model.tab == .today && model.showBriefing) {
            let shape = UnevenRoundedRectangle(topLeadingRadius: 24, topTrailingRadius: 24, style: .continuous)
            VStack(spacing: 0) {
                if hasTray {
                    TrayView()
                    Rectangle().fill(TLColor.line).frame(height: 1)
                }
                TabBar()
            }
            .background {
                shape.fill(TLColor.dock)
                    .overlay(shape.stroke(TLColor.line))
                    .shadow(color: .black.opacity(0.18), radius: 10, y: -3)
                    .ignoresSafeArea(edges: .bottom)
            }
        }
    }
}

struct ToastView: View {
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
            .foregroundStyle(TLColor.ink)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(TLColor.butter, in: Capsule())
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
