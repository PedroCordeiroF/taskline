import Foundation

/// Leitura do vault no formato do ADR-15 (`projects/<slug>/_project.md` e `tasks/<id>.md`).
extension Vault {
    public func taskFiles() -> [TaskItem] { FileStore(self).load().tasks }

    /// Projetos e tarefas lidos só dos arquivos.
    public func fileSnapshot() -> Snapshot {
        var snapshot = Snapshot()
        snapshot.projects = projects().map(\.project)
        snapshot.tasks = taskFiles()
        return snapshot
    }

    /// Traz para este Estúdio o que falta de uma cópia do repositório. Nunca sobrescreve;
    /// ignora ocultos, atalhos e o que estiver fora das pastas conhecidas. Devolve o que copiou.
    @discardableResult
    public func importMissing(from source: URL) throws -> [String] {
        let fm = FileManager.default
        var copied: [String] = []
        let folders = StudioFolder.allCases.map(\.rawValue) + ["tasks", "habits", "daily-briefings", "assets"]
        for folder in folders {
            let base = source.appendingPathComponent(folder)
            guard let walk = fm.enumerator(atPath: base.path) else { continue }
            for case let name as String in walk {
                if name.split(separator: "/").contains(where: { $0.hasPrefix(".") }) { continue }
                let from = base.appendingPathComponent(name)
                guard walk.fileAttributes?[.type] as? FileAttributeType == .typeRegular else { continue }
                let path = folder + "/" + name
                let to = root.appendingPathComponent(path)
                if fm.fileExists(atPath: to.path) { continue }
                try fm.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fm.copyItem(at: from, to: to)
                copied.append(path)
            }
        }
        return copied.sorted()
    }
}
