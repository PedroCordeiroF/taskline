import Foundation

/// Abre a biblioteca (a pasta de `.md`), semeia o Demo e traz o que versões antigas guardavam em JSON.
public enum Library {
    static let preferenceKey = "prefersDemo"
    /// Restos das versões com conta: apagados depois que os dados viram arquivos.
    private static let obsolete = ["config.json", "queue.json"]

    /// Onde as versões antigas guardavam `cache.json`.
    public static var legacyFolder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("taskline", isDirectory: true)
    }

    /// Sem escolha salva, só começa no Demo quem não tem nada próprio.
    public static func startsInDemo(_ vault: Vault, legacy folder: URL = legacyFolder,
                                    defaults: UserDefaults = .standard) -> Bool {
        if defaults.object(forKey: preferenceKey) != nil { return defaults.bool(forKey: preferenceKey) }
        let had = ["cache.json", "config.json"].contains {
            FileManager.default.fileExists(atPath: folder.appendingPathComponent($0).path)
        }
        return !had && !FileStore(vault).hasTasks
    }

    public static func remember(demo: Bool, defaults: UserDefaults = .standard) {
        defaults.set(demo, forKey: preferenceKey)
    }

    /// Lê os arquivos. Antes disso, semeia o Demo vazio ou migra o cache antigo, sem sobrescrever nada.
    public static func open(_ vault: Vault, demo: Bool, today: Day, legacy folder: URL = legacyFolder,
                            habits: HabitData? = nil) throws -> Snapshot {
        let store = FileStore(vault)
        if demo {
            if !store.hasTasks {
                let example = Demo.snapshot(today: today)
                _ = try vault.mirror(example.projects)
                try store.addMissing(example)
            }
        } else {
            try migrate(store, legacy: folder, habits: habits)
        }
        return store.load()
    }

    private static func migrate(_ store: FileStore, legacy folder: URL, habits: HabitData?) throws {
        let cache = folder.appendingPathComponent("cache.json")
        guard let data = try? Data(contentsOf: cache),
              var saved = try? TLJSON.decoder.decode(Snapshot.self, from: data) else { return }
        // o cache já traz aplicadas as mudanças que ainda estavam na fila
        if saved.habitData == nil { saved.habitData = habits ?? HabitLocalStore.load() }
        _ = try store.vault.mirror(saved.projects)
        try store.addMissing(saved)
        let kept = folder.appendingPathComponent("cache.migrado.json")
        try? FileManager.default.removeItem(at: kept)
        try FileManager.default.moveItem(at: cache, to: kept)
        for name in obsolete { try? FileManager.default.removeItem(at: folder.appendingPathComponent(name)) }
    }
}
