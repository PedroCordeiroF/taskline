import AppIntents
import CoreSpotlight
import os
import Foundation
import TasklineCore
import Vision

/// Atalhos, Siri e Botão de Ação. Tudo local; pede o iPhone desbloqueado e nunca escreve no Demo.
@MainActor
private func actions() throws -> ExternalActions {
    let vault = Vault(root: StudioModel.root(demo: false))
    guard !Library.startsInDemo(vault) else { throw DemoError() }
    return ExternalActions(vault: vault)
}

private struct DemoError: Error, CustomLocalizedStringResourceConvertible {
    var localizedStringResource: LocalizedStringResource { "Abra o Kuroe e escolha usar os seus arquivos." }
}

@AppIntent(.tool)
struct CaptureIntent: AppIntent {
    static let title: LocalizedStringResource = "Captura rápida"
    static let description = IntentDescription("Cria uma tarefa ou nota no Kuroe. Aceita data e #projeto no texto.")
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "Texto", description: "O que anotar, com as palavras da pessoa.", requestValueDialog: "O que guardar?")
    var text: String

    @Parameter(title: "Guardar como nota", description: "Verdadeiro só se a pessoa pedir uma nota; senão vira tarefa.", default: false)
    var asNote: Bool

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let message = try actions().capture(text, asNote: asNote)
        ExternalRequests.changedFiles()
        return .result(dialog: IntentDialog(stringLiteral: message))
    }
}

struct HabitEntity: IndexedEntity {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Hábito"
    static var defaultQuery = HabitQuery()
    let id: UUID
    let name: String
    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", synonyms: HabitMatch.spokenNames(name).map { "\($0)" })
    }
}

/// A Siri nova só enxerga o que está no índice do Spotlight. No Demo, fica vazio.
/// Uma reindexação por vez: a nova cancela a que ainda espera e só começa quando a anterior termina.
@MainActor
func indexHabits() {
    let previous = habitIndexing
    previous?.cancel()
    habitIndexing = Task {
        await previous?.value
        guard !Task.isCancelled else { return }
        do {
            let habits = try await HabitQuery().suggestedEntities()
            let index = CSSearchableIndex(name: "KuroeHabits")
            // apagar e gravar andam juntos: não cancelar no meio deixa o índice vazio
            try await index.deleteAppEntities(ofType: HabitEntity.self)
            try await index.indexAppEntities(habits)
        } catch {
            Logger(subsystem: "app.taskline.ios", category: "siri").error("Índice de hábitos: \(error.localizedDescription)")
        }
    }
}

@MainActor
private var habitIndexing: Task<Void, Never>?

struct HabitQuery: EntityStringQuery {
    /// O que a Siri ouviu quando pergunta qual hábito.
    @MainActor
    func entities(matching string: String) async throws -> [HabitEntity] {
        HabitMatch.find(string, in: try actions().habits()).map { HabitEntity(id: $0.id, name: $0.name) }
    }

    @MainActor
    func entities(for identifiers: [UUID]) async throws -> [HabitEntity] {
        try await suggestedEntities().filter { identifiers.contains($0.id) }
    }

    @MainActor
    func suggestedEntities() async throws -> [HabitEntity] {
        try actions().habits().map { HabitEntity(id: $0.id, name: $0.name) }
    }
}

@AppIntent(.tool)
struct CheckHabitIntent: AppIntent {
    static let title: LocalizedStringResource = "Marcar hábito de hoje"
    static let description = IntentDescription("Marca como feito hoje um hábito acompanhado no Kuroe.")
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "Hábito", description: "O hábito que a pessoa fez hoje.")
    var habit: HabitEntity

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let message = try actions().checkIn(habit.id)
        ExternalRequests.changedFiles()
        return .result(dialog: IntentDialog(stringLiteral: message))
    }
}

@AppIntent(.tool)
struct OpenDailyIntent: AppIntent {
    static let title: LocalizedStringResource = "Abrir o Diário de hoje"
    static let description = IntentDescription("Abre no Kuroe a nota de Diário de hoje.")
    static var openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        ExternalRequests.open(.daily)
        return .result()
    }
}

struct AddImageIntent: AppIntent {
    static var title: LocalizedStringResource = "Guardar imagem numa nota"
    static var description = IntentDescription("Guarda uma foto ou captura de tela no Diário de hoje ou na nota escolhida.")
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Parameter(title: "Imagem", supportedTypeIdentifiers: ["public.image"])
    var image: IntentFile

    @Parameter(title: "Título da nota (vazio: Diário de hoje)")
    var note: String?

    @Parameter(title: "Extrair o texto da imagem (no aparelho)", default: false)
    var extractText: Bool

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let actions = try actions()
        guard let ready = NoteAssets.prepare(image.data) else { throw ImageError() }
        let text = extractText ? try? recognizedText(ready.data) : nil
        let message = try actions.addImage(ready.data, ext: ready.ext, note: note, text: text)
        ExternalRequests.changedFiles()
        return .result(dialog: IntentDialog(stringLiteral: message))
    }

    /// Vision roda no próprio aparelho; a imagem não sai dele.
    private func recognizedText(_ data: Data) throws -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["pt-BR", "en-US"]
        try VNImageRequestHandler(data: data).perform([request])
        return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }
}

private struct ImageError: Error, CustomLocalizedStringResourceConvertible {
    var localizedStringResource: LocalizedStringResource { "Não consegui ler essa imagem." }
}

@AppIntent(.tool)
struct HelpIntent: AppIntent {
    static let title: LocalizedStringResource = "O que posso fazer"
    static let description = IntentDescription("Explica o que dá para pedir ao Kuroe: capturar, marcar hábito, abrir o Diário.")

    func perform() async throws -> some IntentResult & ProvidesDialog {
        .result(dialog: "Você pode dizer: capturar no Kuroe, marcar hábito no Kuroe, abrir o Diário no Kuroe ou guardar imagem no Kuroe. Para um hábito direto, diga: marcar Leitura no Kuroe.")
    }
}

struct KuroeShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: CaptureIntent(), phrases: ["Capturar no \(.applicationName)"],
                    shortTitle: "Captura rápida", systemImageName: "plus.circle")
        AppShortcut(intent: CheckHabitIntent(), phrases: ["Marcar hábito no \(.applicationName)",
                              "Marcar \(\.$habit) no \(.applicationName)",
                              "Marcar hábito \(\.$habit) no \(.applicationName)"],
                    shortTitle: "Marcar hábito", systemImageName: "checkmark.circle")
        AppShortcut(intent: OpenDailyIntent(), phrases: ["Abrir o Diário no \(.applicationName)"],
                    shortTitle: "Diário de hoje", systemImageName: "book")
        AppShortcut(intent: AddImageIntent(), phrases: ["Guardar imagem no \(.applicationName)"],
                    shortTitle: "Guardar imagem", systemImageName: "photo")
        AppShortcut(intent: HelpIntent(), phrases: ["O que posso fazer no \(.applicationName)",
                                                    "O que posso fazer com o \(.applicationName)",
                                                    "Ajuda do \(.applicationName)"],
                    shortTitle: "O que posso fazer", systemImageName: "questionmark.circle")
    }
}
