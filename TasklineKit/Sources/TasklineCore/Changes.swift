import Foundation

extension TaskItem {
    /// Só os campos que mudaram, prontos para um `patch`. Campo apagado vai como nulo.
    public func changes(from old: TaskItem) -> JSONObject {
        guard let new = try? TLJSON.object(self), let before = try? TLJSON.object(old) else { return [:] }
        var fields: JSONObject = [:]
        for key in Set(new.keys).union(before.keys) where key != "id" {
            let value = new[key] ?? .null
            if value != (before[key] ?? .null) { fields[key] = value }
        }
        return fields
    }
}
