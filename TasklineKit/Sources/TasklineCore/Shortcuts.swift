import Foundation
#if os(iOS)
import UIKit
#endif

/// Uma combinação de teclas. `key` é o caractere sem os modificadores, em minúscula.
public struct KeyCombo: Codable, Equatable, Hashable, Sendable {
    public var key: String
    public var command: Bool
    public var shift: Bool
    public var option: Bool
    public var control: Bool
    /// Código físico da tecla no Mac, para o atalho que vale fora do app.
    public var keyCode: Int?

    public init(_ key: String, command: Bool = true, shift: Bool = false, option: Bool = false,
                control: Bool = false, keyCode: Int? = nil) {
        self.key = key.lowercased()
        self.command = command
        self.shift = shift
        self.option = option
        self.control = control
        self.keyCode = keyCode
    }

    /// Duas combinações são a mesma tecla mesmo que só uma conheça o código físico.
    public func same(as other: KeyCombo) -> Bool {
        key == other.key && command == other.command && shift == other.shift
            && option == other.option && control == other.control
    }

    public var display: String {
        (control ? "⌃" : "") + (option ? "⌥" : "") + (command ? "⌘" : "") + (shift ? "⇧" : "") + (key == "\r" ? "↵" : key.uppercased())
    }
}

/// Tudo que dá para remapear.
/// Em que aparelho o app está. O iPad mantém o mapa; o iPhone não.
public enum DeviceKind: Sendable, CaseIterable {
    case mac, phone, pad
    public var hasMap: Bool { self != .phone }

    public static var current: DeviceKind {
        #if os(iOS)
        // UIDevice é da thread principal; só a interface pergunta isto
        guard Thread.isMainThread else { return .phone }
        return MainActor.assumeIsolated { UIDevice.current.userInterfaceIdiom == .pad ? .pad : .phone }
        #else
        return .mac
        #endif
    }
}

public enum ShortcutAction: String, CaseIterable, Identifiable, Sendable {
    case toggleSidebar, palette, newTask, newNote, settings, toggleScheme, themes, refresh
    case home, agenda, tasks, map, changes, graph, daily, properties
    case closeTab, nextTab, previousTab, moveTabLeft, moveTabRight, promoteTask

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .toggleSidebar: return "Recolher a barra lateral"
        case .palette: return "Buscar ou agir"
        case .newTask: return "Nova tarefa"
        case .newNote: return "Nova nota"
        case .settings: return "Configurações"
        case .toggleScheme: return "Alternar Claro / Escuro"
        case .themes: return "Temas e aparência"
        case .refresh: return "Atualizar"
        case .home: return "Início"
        case .agenda: return "Agenda"
        case .tasks: return "Tarefas"
        case .map: return "Mapa Geral"
        case .changes: return "Alterações"
        case .graph: return "Abrir o grafo"
        case .daily: return "Diário de hoje"
        case .properties: return "Propriedades da nota"
        case .closeTab: return "Fechar a aba"
        case .nextTab: return "Próxima aba"
        case .previousTab: return "Aba anterior"
        case .moveTabLeft: return "Mover a aba para a esquerda"
        case .moveTabRight: return "Mover a aba para a direita"
        case .promoteTask: return "Transformar a linha em tarefa"
        }
    }

    /// No iPhone e no iPad não há barra lateral nem "Atualizar" por tecla; o mapa, só no iPad.
    public func onTouch(_ device: DeviceKind) -> Bool {
        if [.toggleSidebar, .refresh, .moveTabLeft, .moveTabRight].contains(self) { return false }
        return device.hasMap || ![.map, .graph].contains(self)
    }
    public var onPhone: Bool { onTouch(.current) }

    public var standard: KeyCombo {
        switch self {
        case .toggleSidebar: return KeyCombo("s")
        case .palette: return KeyCombo("k")
        case .newTask: return KeyCombo("n")
        case .newNote: return KeyCombo("n", shift: true)
        case .settings: return KeyCombo(",")
        case .toggleScheme: return KeyCombo("l", shift: true, keyCode: 37)
        case .themes: return KeyCombo("t", shift: true)
        case .refresh: return KeyCombo("r")
        case .home: return KeyCombo("1")
        case .agenda: return KeyCombo("2")
        case .tasks: return KeyCombo("3")
        case .map: return KeyCombo("4")
        case .changes: return KeyCombo("5")
        case .graph: return KeyCombo("g", shift: true)
        case .daily: return KeyCombo("d", shift: true)
        case .properties: return KeyCombo("p", shift: true)
        case .closeTab: return KeyCombo("w")
        case .nextTab: return KeyCombo("]", shift: true)
        case .previousTab: return KeyCombo("[", shift: true)
        case .moveTabLeft: return KeyCombo("[", option: true, keyCode: 33)
        case .moveTabRight: return KeyCombo("]", option: true, keyCode: 30)
        case .promoteTask: return KeyCombo("\r", shift: true, keyCode: 36)
        }
    }
}

/// Os atalhos da pessoa: só o que difere do padrão é guardado, neste aparelho.
public struct ShortcutMap: Equatable, Sendable {
    public static let key = "shortcuts.custom"

    public enum Problem: Equatable, Sendable {
        /// Sem ⌘ ou ⌃ a tecla atrapalharia a escrita.
        case needsModifier
        /// Copiar, colar, desfazer e afins continuam do sistema.
        case reserved
        case taken(ShortcutAction)

        public var message: String {
            switch self {
            case .needsModifier: return "Use ⌘ ou ⌃ junto com a tecla."
            case .reserved: return "Essa combinação é do sistema ou do editor."
            case .taken(let action): return "Já usada em \"\(action.title)\"."
            }
        }
    }

    private static let reserved: [KeyCombo] = [
        KeyCombo("c"), KeyCombo("v"), KeyCombo("x"), KeyCombo("a"), KeyCombo("z"), KeyCombo("z", shift: true),
        KeyCombo("q"), KeyCombo("h"), KeyCombo("m"), KeyCombo("h", shift: true),
    ]

    private var custom: [String: KeyCombo] = [:]

    public init(stored: String = "") {
        custom = (try? JSONDecoder().decode([String: KeyCombo].self, from: Data(stored.utf8))) ?? [:]
    }

    public var stored: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        guard !custom.isEmpty, let data = try? encoder.encode(custom) else { return "" }
        return String(decoding: data, as: UTF8.self)
    }

    public var isStandard: Bool { custom.isEmpty }
    public func isCustom(_ action: ShortcutAction) -> Bool { custom[action.rawValue] != nil }
    public func combo(_ action: ShortcutAction) -> KeyCombo { custom[action.rawValue] ?? action.standard }

    public func problem(_ combo: KeyCombo, for action: ShortcutAction) -> Problem? {
        guard combo.command || combo.control else { return .needsModifier }
        guard combo.key.count == 1, combo.key == "\r" || combo.key.first?.isWhitespace == false,
              !Self.reserved.contains(where: { $0.same(as: combo) }) else { return .reserved }
        return ShortcutAction.allCases.first { $0 != action && self.combo($0).same(as: combo) }.map(Problem.taken)
    }

    /// Devolve o motivo quando não dá para usar a combinação.
    @discardableResult
    public mutating func set(_ combo: KeyCombo, for action: ShortcutAction) -> Problem? {
        if let problem = problem(combo, for: action) { return problem }
        custom[action.rawValue] = combo.same(as: action.standard) ? nil : combo
        return nil
    }

    @discardableResult
    public mutating func reset(_ action: ShortcutAction) -> Problem? { set(action.standard, for: action) }

    public mutating func resetAll() { custom = [:] }

    public static func load(_ defaults: UserDefaults = .standard) -> ShortcutMap {
        ShortcutMap(stored: defaults.string(forKey: key) ?? "")
    }
}
