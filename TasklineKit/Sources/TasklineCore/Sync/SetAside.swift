import Foundation

/// As versões que saíram do lugar num conflito. Ficam no aparelho; as privadas, trancadas.
struct SetAside {
    let vault: Vault
    typealias Replaced = RepoSync.Replaced

    private func index() -> [Replaced] {
        vault.data(RepoSync.conflictsIndex).flatMap { try? JSONDecoder().decode([Replaced].self, from: $0) } ?? []
    }

    private func saveIndex(_ list: [Replaced]) {
        guard let data = try? JSONEncoder().encode(list) else { return }
        store(data, at: RepoSync.conflictsIndex)
    }

    private func store(_ data: Data, at path: String) {
        guard (try? vault.put(data, path)) != nil, !Cofre.exists(vault.root) else { return }
        try? FileManager.default.setAttributes([.posixPermissions: 0o600],
                                               ofItemAtPath: vault.root.appendingPathComponent(path).path)
    }

    /// Copia para `conflictsPath`. O nome leva o sha: o mesmo conteúdo nunca vira duas cópias.
    @discardableResult
    func keep(_ data: Data, from path: String, shown: Bool = true) -> Bool {
        var original = path
        if let range = original.range(of: RepoSync.leftover, options: .regularExpression) {
            original.removeSubrange(range)
            let ext = (path as NSString).pathExtension
            original += ext.isEmpty ? "" : "." + ext
        }
        let flat = original.replacingOccurrences(of: ".aelira/", with: "") as NSString
        let ext = flat.pathExtension
        let copy = "\(RepoSync.conflictsPath)/\(flat.deletingPathExtension) (\(GitBlob.sha(data).prefix(8)))"
            + (ext.isEmpty ? "" : "." + ext)
        store(data, at: copy)
        guard vault.data(copy) == data else { return false }
        var list = index()
        let visible = shown || list.contains { $0.id == copy && $0.shown }
        list.removeAll { $0.id == copy }
        list.append(Replaced(id: copy, path: original, date: Date(), shown: visible))
        saveIndex(list)
        return true
    }

    func list() -> [Replaced] {
        purge()
        return index().filter(\.shown).sorted { $0.date > $1.date }.map { item in
            var item = item
            item.isPrivate = vault.data(item.id).map { AreaMap(vault: vault).of(item.path, data: $0) == .humana } == true
            return item
        }
    }

    func restore(_ id: String) throws -> Bool {
        guard let item = index().first(where: { $0.id == id }), RepoSync.managed(item.path),
              let data = vault.data(item.id) else { return false }
        let current = vault.data(item.path)
        if let current, current != data {
            guard keep(current, from: item.path) else { return false }
        }
        if current != data { try vault.receive(data, item.path) }
        saveIndex(index().filter { $0.id != id })
        try? vault.erase(id)
        return true
    }

    /// Apaga cópias com mais de `keepDays` dias.
    func purge(now: Date = Date()) {
        let list = index()
        let limit = now.addingTimeInterval(-Double(RepoSync.keepDays) * 86_400)
        let old = list.filter { $0.date < limit }
        guard !old.isEmpty else { return }
        for item in old { try? vault.erase(item.id) }
        saveIndex(list.filter { $0.date >= limit })
    }
}
