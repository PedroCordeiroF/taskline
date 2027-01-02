import Foundation

/// Grupo de abas: nome, cor pastel (`TLPalette`) e se está recolhido.
public struct TabGroup: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var color: String
    public var collapsed: Bool

    public init(id: String = UUID().uuidString, name: String, color: String, collapsed: Bool = false) {
        self.id = id
        self.name = name
        self.color = color
        self.collapsed = collapsed
    }
}

/// O que a aba abre. O identificador é o caminho da nota, `task:<uuid>` ou `pasta:<projeto>`.
public enum TabTarget: Equatable, Sendable {
    case note(String), task(UUID), folder(String)

    public init(_ id: String) {
        if id.hasPrefix("task:"), let task = UUID(uuidString: String(id.dropFirst(5))) {
            self = .task(task)
        } else if id.hasPrefix("pasta:") {
            self = .folder(String(id.dropFirst(6)))
        } else {
            self = .note(id)
        }
    }

    public var id: String {
        switch self {
        case .note(let path): return path
        case .task(let task): return "task:" + task.uuidString
        case .folder(let path): return "pasta:" + path
        }
    }
}

/// Abas abertas: ordem e grupos. Qual está na frente é decidido por quem mostra.
public struct NoteTabs: Codable, Equatable, Sendable {
    public static let limit = 12
    public private(set) var ids: [String]
    public private(set) var groups: [TabGroup] = []
    /// Aba → grupo. Abas do mesmo grupo ficam sempre vizinhas.
    public private(set) var membership: [String: String] = [:]

    /// O que cada aba mostrou antes, para o "voltar". Só em memória.
    private var past: [String: [String]] = [:]

    enum CodingKeys: String, CodingKey { case ids, groups, membership }

    public init(_ ids: [String] = []) { self.ids = ids }

    /// Clique simples (TL-49): troca o que a aba atual mostra, sem criar outra.
    /// Se o destino já está aberto, só vai até ele.
    public mutating func navigate(to id: String, from current: String?) {
        guard !ids.contains(id), let current, let i = ids.firstIndex(of: current) else {
            open(id, after: current)
            return
        }
        var trail = past.removeValue(forKey: current) ?? []
        trail.append(current)
        past[id] = Array(trail.suffix(30))
        swap(at: i, to: id)
    }

    /// Volta a aba para o que ela mostrava antes; `nil` se não há para onde voltar.
    public mutating func back(from id: String, exists: (String) -> Bool = { _ in true }) -> String? {
        guard let i = ids.firstIndex(of: id), var trail = past[id] else { return nil }
        while let target = trail.popLast() {
            guard exists(target) else { continue }
            past[id] = nil
            past[target] = trail
            // já está aberta em outra aba: só vai até ela, sem duplicar
            if ids.contains(target) {
                ids.remove(at: i)
                membership[id] = nil
                tidy()
                return target
            }
            swap(at: i, to: target)
            return target
        }
        past[id] = nil
        return nil
    }

    private mutating func swap(at i: Int, to id: String) {
        let old = ids[i]
        ids[i] = id
        if let key = membership.removeValue(forKey: old) {
            membership[id] = key
            update(key) { $0.collapsed = false }
        }
    }

    /// Um pedaço da faixa: uma aba solta ou um grupo com as suas.
    public struct Segment: Equatable, Identifiable, Sendable {
        public var group: TabGroup?
        public var ids: [String]
        public var id: String { group.map { "g:" + $0.id } ?? ids.first ?? "" }
    }

    public var segments: [Segment] {
        var out: [Segment] = []
        for id in ids {
            let group = group(of: id)
            if let group, out.last?.group?.id == group.id {
                out[out.count - 1].ids.append(id)
            } else {
                out.append(Segment(group: group, ids: [id]))
            }
        }
        return out
    }

    public func group(of id: String) -> TabGroup? {
        membership[id].flatMap { key in groups.first { $0.id == key } }
    }

    /// Reaproveita a aba se já está aberta; senão abre ao lado da atual, fora do grupo dela.
    /// Com `inGroup` (link seguido de dentro de um grupo), a aba nova entra no mesmo grupo.
    public mutating func open(_ id: String, after current: String? = nil, inGroup: Bool = false) {
        if ids.contains(id) {
            // abrir uma aba escondida num grupo recolhido abre o grupo
            if let key = membership[id] { update(key) { $0.collapsed = false } }
            return
        }
        if let current, var i = ids.firstIndex(of: current) {
            if let key = membership[current] {
                if inGroup {
                    membership[id] = key
                    update(key) { $0.collapsed = false }
                } else {
                    i = ids.lastIndex { membership[$0] == key } ?? i
                }
            }
            ids.insert(id, at: i + 1)
        } else {
            ids.append(id)
        }
        while ids.count > Self.limit, let old = ids.firstIndex(where: { $0 != id && $0 != current }) {
            membership[ids.remove(at: old)] = nil
        }
        tidy()
    }

    /// Fecha e devolve quem deve ficar na frente, caso a fechada fosse a atual.
    @discardableResult
    public mutating func close(_ id: String) -> String? {
        guard let i = ids.firstIndex(of: id) else { return nil }
        ids.remove(at: i)
        membership[id] = nil
        tidy()
        return ids.isEmpty ? nil : ids[min(i, ids.count - 1)]
    }

    public mutating func keep(only id: String) {
        ids = ids.filter { $0 == id }
        tidy()
    }

    public mutating func rename(_ old: String, _ new: String) {
        ids = ids.map { $0 == old ? new : $0 }
        past = past.mapValues { $0.map { $0 == old ? new : $0 } }
        if let trail = past.removeValue(forKey: old) { past[new] = trail }
        if let key = membership.removeValue(forKey: old) { membership[new] = key }
    }

    public mutating func prune(_ existing: Set<String>) { prune { existing.contains($0) } }

    public mutating func prune(where keep: (String) -> Bool) {
        ids = ids.filter(keep)
        tidy()
    }

    public func next(after id: String, by step: Int) -> String? {
        guard let i = ids.firstIndex(of: id), ids.count > 1 else { return nil }
        return ids[(i + step + ids.count) % ids.count]
    }

    // MARK: arrastar e agrupar

    /// Arrastar: põe `id` antes ou depois de `target`, entrando no grupo dele (ou saindo do atual).
    public mutating func move(_ id: String, next target: String, after: Bool) {
        guard id != target, ids.contains(id), ids.contains(target) else { return }
        ids.removeAll { $0 == id }
        let i = ids.firstIndex(of: target)!
        ids.insert(id, at: after ? i + 1 : i)
        membership[id] = membership[target]
        tidy()
    }

    /// Atalho de teclado ou menu: anda uma posição. Na ponta do grupo sai dele;
    /// aba solta pula um grupo inteiro.
    public mutating func shift(_ id: String, by step: Int) {
        guard step != 0, let i = ids.firstIndex(of: id) else { return }
        let j = i + (step < 0 ? -1 : 1)
        let neighbor = ids.indices.contains(j) ? ids[j] : nil
        if let key = membership[id] {
            if let neighbor, membership[neighbor] == key {
                ids.swapAt(i, j)
            } else {
                membership[id] = nil
            }
        } else if var neighbor {
            if let key = membership[neighbor] {
                let block = ids.filter { membership[$0] == key }
                if let far = step < 0 ? block.first : block.last { neighbor = far }
            }
            ids.remove(at: i)
            let k = ids.firstIndex(of: neighbor)!
            ids.insert(id, at: step < 0 ? k : k + 1)
        }
        tidy()
    }

    /// Se "mover" muda alguma coisa (nas pontas não muda).
    public func canShift(_ id: String, by step: Int) -> Bool {
        var moved = self
        moved.shift(id, by: step)
        return moved != self
    }

    /// Arrastar o grupo inteiro: as abas dele vão juntas para antes ou depois de `target`.
    /// Um grupo nunca entra em outro: soltar sobre uma aba agrupada encosta no grupo inteiro.
    public mutating func moveGroup(_ key: String, next target: String, after: Bool) {
        let block = ids.filter { membership[$0] == key }
        guard !block.isEmpty, ids.contains(target), membership[target] != key else { return }
        var rest = ids.filter { membership[$0] != key }
        var anchor = target
        if let other = membership[target] {
            let neighbors = rest.filter { membership[$0] == other }
            anchor = (after ? neighbors.last : neighbors.first) ?? target
        }
        guard let i = rest.firstIndex(of: anchor) else { return }
        rest.insert(contentsOf: block, at: after ? i + 1 : i)
        ids = rest
    }

    /// Menu: o grupo pula a aba solta ou o grupo vizinho.
    public mutating func shiftGroup(_ key: String, by step: Int) {
        let parts = segments
        guard step != 0, let i = parts.firstIndex(where: { $0.group?.id == key }) else { return }
        let j = i + (step < 0 ? -1 : 1)
        guard parts.indices.contains(j), let target = parts[j].ids.first else { return }
        moveGroup(key, next: target, after: step > 0)
    }

    public func canShiftGroup(_ key: String, by step: Int) -> Bool {
        var moved = self
        moved.shiftGroup(key, by: step)
        return moved != self
    }

    /// O que viaja no arraste quando se puxa o nome do grupo (uma aba viaja só com o id dela).
    public static func dragPayload(group key: String) -> String { "grupo:" + key }

    public static func draggedGroup(_ payload: String) -> String? {
        payload.hasPrefix("grupo:") ? String(payload.dropFirst(6)) : nil
    }

    /// Grupo solto sobre uma aba. Sobre outro grupo, vai para o lado de onde vinha;
    /// sobre uma aba solta, vale a metade em que foi solto.
    public mutating func drop(group key: String, on target: String, rightHalf: Bool) {
        var after = rightHalf
        if membership[target] != nil,
           let from = ids.firstIndex(where: { membership[$0] == key }),
           let to = ids.firstIndex(of: target) {
            after = from < to
        }
        moveGroup(key, next: target, after: after)
    }

    /// Onde o que está sendo arrastado vai cair: o marcador da faixa e o soltar usam a mesma resposta.
    public struct DropMark: Equatable, Sendable {
        public enum Edge: Equatable, Sendable { case before, after, join }
        public var id: String
        public var edge: Edge

        public init(_ id: String, _ edge: Edge) {
            self.id = id
            self.edge = edge
        }
    }

    /// `x` é o ponto dentro da aba `target`, de largura `width`. `nil`: soltar ali não muda nada.
    public func dropMark(of payload: String, over target: String, x: Double, width: Double) -> DropMark? {
        guard ids.contains(target) else { return nil }
        if let key = Self.draggedGroup(payload) {
            guard membership[target] != key, let from = ids.firstIndex(where: { membership[$0] == key }),
                  let to = ids.firstIndex(of: target) else { return nil }
            // um grupo nunca entra em outro: o marcador fica na ponta do grupo alvo
            guard let other = membership[target] else { return DropMark(target, x > width * 0.5 ? .after : .before) }
            let block = ids.filter { membership[$0] == other }
            return from < to ? DropMark(block.last!, .after) : DropMark(block.first!, .before)
        }
        guard payload != target, ids.contains(payload) else { return nil }
        return DropMark(target, x < width * 0.3 ? .before : x > width * 0.7 ? .after : .join)
    }

    public mutating func drop(_ payload: String, at mark: DropMark) {
        if let key = Self.draggedGroup(payload) {
            moveGroup(key, next: mark.id, after: mark.edge == .after)
        } else if mark.edge == .join {
            join(payload, with: mark.id)
        } else {
            move(payload, next: mark.id, after: mark.edge == .after)
        }
    }

    /// Soltar uma aba em cima de outra: entra no grupo dela, ou cria um com as duas.
    public mutating func join(_ id: String, with target: String) {
        guard id != target, ids.contains(id), ids.contains(target) else { return }
        if let key = membership[target] {
            add(id, to: key)
        } else {
            let group = newGroup(for: target)
            add(id, to: group)
        }
    }

    /// Cria um grupo com a aba e devolve o identificador dele.
    @discardableResult
    public mutating func newGroup(for id: String, name: String? = nil) -> String {
        let used = Set(groups.map(\.color))
        let color = TLPalette.names.first { !used.contains($0) } ?? TLPalette.names[groups.count % TLPalette.names.count]
        var number = groups.count + 1
        // depois de desfazer um grupo, a contagem repetiria um nome que ainda existe
        while groups.contains(where: { $0.name == "Grupo \(number)" }) { number += 1 }
        var title = name ?? "Grupo \(number)"
        var copy = 2
        // nome pedido que já existe ganha um número
        while groups.contains(where: { $0.name == title }) {
            title = "\(name ?? "Grupo") \(copy)"
            copy += 1
        }
        let group = TabGroup(name: title, color: color)
        ungroup(id)
        groups.append(group)
        membership[id] = group.id
        tidy()
        return group.id
    }

    public mutating func add(_ id: String, to key: String) {
        guard ids.contains(id), groups.contains(where: { $0.id == key }), membership[id] != key else { return }
        ids.removeAll { $0 == id }
        let end = ids.lastIndex { membership[$0] == key }.map { $0 + 1 } ?? ids.count
        ids.insert(id, at: end)
        membership[id] = key
        tidy()
    }

    /// Tira do grupo e deixa logo depois dele.
    public mutating func ungroup(_ id: String) {
        guard let key = membership.removeValue(forKey: id) else { return }
        ids.removeAll { $0 == id }
        let end = ids.lastIndex { membership[$0] == key }.map { $0 + 1 } ?? ids.count
        ids.insert(id, at: end)
        tidy()
    }

    /// Desfaz o grupo; as abas continuam abertas.
    public mutating func dissolve(_ key: String) {
        membership = membership.filter { $0.value != key }
        tidy()
    }

    public mutating func closeGroup(_ key: String) {
        ids.removeAll { membership[$0] == key }
        tidy()
    }

    public mutating func update(_ key: String, _ change: (inout TabGroup) -> Void) {
        guard let i = groups.firstIndex(where: { $0.id == key }) else { return }
        change(&groups[i])
    }

    /// Some com grupos vazios e referências a abas fechadas.
    private mutating func tidy() {
        let open = Set(ids)
        past = past.filter { open.contains($0.key) }
        membership = membership.filter { open.contains($0.key) }
        let used = Set(membership.values)
        groups.removeAll { !used.contains($0.id) }
    }
}
