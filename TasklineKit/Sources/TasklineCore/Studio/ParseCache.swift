import Foundation

/// Guarda o que já foi lido de cada texto. As telas perguntam o mesmo de todas as notas a cada desenho:
/// sem isto, abrir um projeto relia o cofre inteiro dezenas de vezes.
/// Duas gerações com teto em bytes: quando a nova enche, a antiga sai. Seguro entre threads.
final class KeyedMemo<Value>: @unchecked Sendable {
    /// Compara e espalha byte a byte, sem a normalização Unicode de `String`.
    private struct Key: Hashable {
        let text: String

        func hash(into hasher: inout Hasher) {
            text.utf8.withContiguousStorageIfAvailable { hasher.combine(bytes: UnsafeRawBufferPointer($0)) }
        }

        static func == (a: Key, b: Key) -> Bool {
            guard a.text.utf8.count == b.text.utf8.count else { return false }
            return a.text.utf8.withContiguousStorageIfAvailable { x in
                b.text.utf8.withContiguousStorageIfAvailable { y in
                    x.count == 0 || memcmp(x.baseAddress!, y.baseAddress!, x.count) == 0
                }
            } == true
        }
    }

    private let lock = NSLock()
    private let limit: Int
    private var young: [Key: Value] = [:]
    private var old: [Key: Value] = [:]
    private var bytes = 0

    init(limit: Int) {
        #if os(iOS)
        // menos memória no iPhone: um terço do teto do Mac
        self.limit = limit / 3
        #else
        self.limit = limit
        #endif
    }

    func value(_ text: String, _ make: (String) -> Value) -> Value {
        var text = text
        text.makeContiguousUTF8()
        let key = Key(text: text)
        lock.lock()
        if let found = young[key] {
            lock.unlock()
            return found
        }
        let kept = old[key]
        lock.unlock()
        let value = kept ?? make(text)
        lock.lock()
        defer { lock.unlock() }
        bytes += text.utf8.count + 64
        if bytes > limit {
            old = young
            young = [:]
            bytes = text.utf8.count + 64
        }
        young[key] = value
        return value
    }
}
