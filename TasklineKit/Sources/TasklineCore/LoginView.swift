#if canImport(SwiftUI)
import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// O que já vem preenchido no login. A senha nunca é guardada.
public struct LoginDraft: Equatable, Sendable {
    public static let lastEmailKey = "lastEmail"

    public var url: String
    public var key: String
    public var email: String

    public init(config: SupabaseConfig?, email: String) {
        url = config?.url.absoluteString ?? ""
        key = config?.publishableKey ?? ""
        self.email = email
    }
}

/// Marca Aelira "Vela · Aurora", desenhada em vetor (igual a `assets/icon`).
public struct TasklineMark: View {
    private let size: CGFloat

    public init(size: CGFloat = 72) { self.size = size }

    public var body: some View {
        Canvas { context, canvas in
            context.scaleBy(x: canvas.width / 1000, y: canvas.height / 1000)
            context.translateBy(x: 500, y: 506)
            context.scaleBy(x: 0.94, y: 0.94)
            context.translateBy(x: -505, y: -500)
            func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
            var sail = Path()
            sail.move(to: p(150, 778))
            sail.addCurve(to: p(566, 148), control1: p(158, 520), control2: p(318, 250))
            sail.addCurve(to: p(724, 222), control1: p(640, 118), control2: p(706, 146))
            sail.addLine(to: p(858, 758))
            sail.addCurve(to: p(764, 864), control1: p(876, 830), control2: p(834, 868))
            sail.addLine(to: p(220, 848))
            sail.addCurve(to: p(150, 778), control1: p(172, 846), control2: p(149, 822))
            var light = Path()
            light.move(to: p(218, 758))
            light.addCurve(to: p(564, 232), control1: p(236, 552), control2: p(362, 334))
            light.addCurve(to: p(616, 274), control1: p(602, 213), control2: p(630, 236))
            light.addCurve(to: p(548, 748), control1: p(552, 446), control2: p(530, 612))
            light.addCurve(to: p(500, 799), control1: p(553, 784), control2: p(532, 800))
            light.addLine(to: p(258, 792))
            light.addCurve(to: p(218, 758), control1: p(230, 791), control2: p(216, 782))
            context.fill(sail, with: .color(Color(red: 0.97, green: 0.96, blue: 0.95)))
            let aurora = Gradient(stops: [
                .init(color: Color(red: 247 / 255, green: 227 / 255, blue: 166 / 255), location: 0.1),
                .init(color: Color(red: 79 / 255, green: 111 / 255, blue: 224 / 255), location: 0.55),
                .init(color: Color(red: 63 / 255, green: 176 / 255, blue: 216 / 255), location: 1),
            ])
            context.fill(light, with: .linearGradient(aurora, startPoint: p(218, 225), endPoint: p(278, 800)))
        }
        .frame(width: size, height: size)
        .background(Color(red: 22 / 255, green: 22 / 255, blue: 24 / 255),
                    in: RoundedRectangle(cornerRadius: size * 0.23, style: .continuous))
        .accessibilityHidden(true)
    }
}

/// Campos de login usados no Mac e no iPhone, na tela de entrada e nos Ajustes.
public struct LoginForm: View {
    public typealias Submit = @MainActor (_ url: String, _ key: String, _ email: String, _ password: String) async -> String?

    private enum Field: Hashable { case url, key, email, password }

    private let submit: Submit
    private let secondaryTitle: String?
    private let secondary: () -> Void

    @State private var url: String
    @State private var key: String
    @State private var email: String
    @State private var password = ""
    @State private var editingServer: Bool
    @State private var showPassword = false
    @State private var error: String?
    @State private var busy = false
    @FocusState private var focus: Field?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(draft: LoginDraft, secondaryTitle: String? = nil, secondary: @escaping () -> Void = {},
                submit: @escaping Submit) {
        self.submit = submit
        self.secondaryTitle = secondaryTitle
        self.secondary = secondary
        _url = State(initialValue: draft.url)
        _key = State(initialValue: draft.key)
        _email = State(initialValue: draft.email)
        _editingServer = State(initialValue: draft.url.isEmpty || draft.key.isEmpty)
    }

    private var canSubmit: Bool {
        !busy && !url.isEmpty && !key.isEmpty
            && !email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !password.isEmpty
    }

    public var body: some View {
        VStack(spacing: 12) {
            server
            emailField
            passwordField
            if let error {
                Text(error)
                    .font(.footnote)
                    .foregroundStyle(TLColor.red)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity)
            }
            Button(action: send) {
                Text(busy ? "Entrando…" : "Entrar")
                    .font(.body.weight(.bold))
                    .foregroundStyle(canSubmit || busy ? TLColor.bg : TLColor.muted)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .background(canSubmit || busy ? TLColor.text : TLColor.card2,
                                in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(TLColor.line))
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(!canSubmit)
            .keyboardShortcut(.defaultAction)
            if let secondaryTitle {
                Button(secondaryTitle, action: secondary)
                    .buttonStyle(.plain)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(TLColor.muted)
                    .frame(minHeight: 32)
                    .disabled(busy)
            }
        }
        .textFieldStyle(.plain)
        .foregroundStyle(TLColor.text)
    }

    @ViewBuilder private var server: some View {
        if editingServer {
            labeled("Endereço da API (….supabase.co)") {
                TextField("Cole o endereço aqui", text: $url)
                    .accessibilityLabel("Endereço da API")
                    .focused($focus, equals: .url)
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    #endif
                    .submitLabel(.next)
                    .onSubmit { focus = .key }
            }
            labeled("Chave publicável") {
                // a chave publicável não é segredo: fica legível para conferir
                TextField("Nunca a chave secreta", text: $key)
                    .accessibilityLabel("Chave publicável")
                    .focused($focus, equals: .key)
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    #endif
                    .submitLabel(.next)
                    .onSubmit { focus = .email }
            }
            Button(action: paste) { Label("Colar", systemImage: "doc.on.clipboard") }
                .buttonStyle(.plain)
                .font(.footnote.weight(.semibold))
                .frame(maxWidth: .infinity, alignment: .trailing)
        } else {
            Button {
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { editingServer = true }
            } label: {
                Label("Servidor configurado · Alterar", systemImage: "checkmark.circle")
                    .font(.footnote)
                    .foregroundStyle(TLColor.muted)
            }
            .buttonStyle(.plain)
        }
    }

    private var emailField: some View {
        boxed {
            TextField("E-mail", text: $email)
                .focused($focus, equals: .email)
                .textContentType(.username)
                .autocorrectionDisabled()
                #if os(iOS)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                #endif
                .submitLabel(.next)
                .onSubmit {
                    #if os(macOS)
                    if canSubmit { send() } else { focus = .password }
                    #else
                    focus = .password
                    #endif
                }
        }
    }

    private var passwordField: some View {
        boxed {
            HStack(spacing: 8) {
                Group {
                    if showPassword {
                        TextField("Senha", text: $password)
                            .autocorrectionDisabled()
                            #if os(iOS)
                            .textInputAutocapitalization(.never)
                            #endif
                    } else {
                        SecureField("Senha", text: $password)
                    }
                }
                .focused($focus, equals: .password)
                .textContentType(.password)
                .submitLabel(.go)
                .onSubmit(send)
                Button {
                    showPassword.toggle()
                    Task { @MainActor in focus = .password }
                } label: {
                    Image(systemName: showPassword ? "eye.slash" : "eye")
                        .foregroundStyle(TLColor.muted)
                        .frame(width: 28, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(showPassword ? "Ocultar senha" : "Mostrar senha")
            }
        }
    }

    private func labeled<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(TLColor.muted)
                .accessibilityHidden(true)
            boxed(content)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func boxed<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .background(TLColor.card2, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(TLColor.line))
    }

    private func paste() {
        #if canImport(UIKit)
        let text = UIPasteboard.general.string ?? ""
        #else
        let text = NSPasteboard.general.string(forType: .string) ?? ""
        #endif
        if let config = ConfigPaste.parse(text) {
            url = config.url.absoluteString
            key = config.publishableKey
            error = nil
            focus = email.isEmpty ? .email : .password
        } else if ConfigPaste.containsSecret(text) {
            error = "Isso tem uma chave secreta. Use só a publicável (sb_publishable_…)."
        } else {
            error = "Não achei o endereço e a chave no que foi copiado."
        }
    }

    private func send() {
        guard canSubmit else { return }
        busy = true
        error = nil
        // mostra o endereço como ele será usado (ex.: o do painel vira o da API)
        if let config = SupabaseConfig(url: url, key: key) { url = config.url.absoluteString }
        Task { @MainActor in
            error = await submit(url, key, email, password)
            if error == nil { password = "" }
            busy = false
        }
    }
}

/// Tela inteira de login: primeiro acesso, "Entrar" ou sessão vencida.
public struct LoginScreen: View {
    private let notice: String?
    private let form: LoginForm

    public init(notice: String? = nil, form: LoginForm) {
        self.notice = notice
        self.form = form
    }

    public var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(spacing: 20) {
                    VStack(spacing: 8) {
                        TasklineMark(size: 72)
                        Text("Aelira").font(.title.weight(.bold))
                        Text(notice ?? "Entre para ver suas tarefas e sua agenda.")
                            .font(.footnote)
                            .foregroundStyle(TLColor.muted)
                            .multilineTextAlignment(.center)
                    }
                    form
                        .padding(18)
                        .background(TLColor.card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(TLColor.line))
                }
                .foregroundStyle(TLColor.text)
                .frame(maxWidth: 380)
                .padding(20)
                .frame(maxWidth: .infinity, minHeight: geometry.size.height)
            }
            #if os(iOS)
            .scrollDismissesKeyboard(.interactively)
            #endif
        }
        .background(TLColor.bg.ignoresSafeArea())
    }
}

/// Aviso discreto, sem bloquear: modo Demo, sessão vencida ou conta sem dados.
public struct AccountNotice: View {
    private let text: String
    private let actionTitle: String
    private let action: () -> Void

    public static let demo = "Modo Demo: dados de exemplo."
    public static let expired = "Sua sessão expirou. As mudanças ficam guardadas aqui."
    public static let empty = "Conectado, mas sem dados ainda. Se você recriou sua conta, "
        + "confira se ela está registrada como dona no banco."

    public init(_ text: String, actionTitle: String, action: @escaping () -> Void) {
        self.text = text
        self.actionTitle = actionTitle
        self.action = action
    }

    public var body: some View {
        HStack(spacing: 10) {
            Text(text)
                .font(.footnote)
                .foregroundStyle(TLColor.muted)
                .fixedSize(horizontal: false, vertical: true)
            Button(actionTitle, action: action)
                .buttonStyle(.plain)
                .font(.footnote.weight(.bold))
                .foregroundStyle(TLColor.text)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(TLColor.card2, in: Capsule())
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(TLColor.card, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(TLColor.line))
    }
}
#endif
