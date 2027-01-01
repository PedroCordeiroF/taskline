import Foundation
#if canImport(Dispatch)
import Dispatch
#endif

/// Ganchos de captura automatizada (Fumaça). Inativo sem `-smokeMode YES` (inclusive no Modo Demo real).
public enum SmokeHarness {
    public static var active: Bool {
        UserDefaults.standard.bool(forKey: "smokeMode")
    }

    public static func string(_ key: String) -> String? {
        active ? UserDefaults.standard.string(forKey: key) : nil
    }

    public static func bool(_ key: String) -> Bool {
        active && UserDefaults.standard.bool(forKey: key)
    }

    /// Indica se a cena atual depende de gancho tardio (folha, popover, editor, janela).
    public static var hasDeferredAction: Bool {
        guard active else { return false }
        let d = UserDefaults.standard
        return d.string(forKey: "smokeSelect") != nil
            || d.string(forKey: "smokeCursor") != nil
            || d.string(forKey: "smokeType") != nil
            || d.string(forKey: "smokeSheet") != nil
            || d.string(forKey: "smokeColor") != nil
            || d.bool(forKey: "smokeTabsSheet")
            || d.string(forKey: "smokeTask") != nil
            || d.string(forKey: "smokeDest") != nil
            || d.bool(forKey: "smokeThemes")
            || d.bool(forKey: "smokeCapture")
    }

    /// Grava o arquivo de sinal usado pelo workflow Fumaça para evitar `sleep` fixo.
    /// Caminho relativo resolve em `temporaryDirectory` (funciona dentro do sandbox do iOS).
    public static func markReady(after seconds: TimeInterval = 0.6) {
        guard let raw = string("smokeReady"), !raw.isEmpty else { return }
        let url: URL
        if raw.hasPrefix("/") {
            url = URL(fileURLWithPath: raw)
        } else {
            url = FileManager.default.temporaryDirectory.appendingPathComponent(raw)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) {
            try? Data("ok\n".utf8).write(to: url, options: .atomic)
        }
    }
}
