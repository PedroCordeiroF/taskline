import Foundation
#if canImport(ImageIO)
import ImageIO
#endif

/// Imagens coladas nas notas, no estilo do Obsidian: arquivo em `assets/`, link relativo na nota.
public enum NoteAssets {
    /// Maior lado, em pontos de imagem, depois de reduzir.
    public static let maxSide = 2048
    /// Teto do arquivo gravado, para o envio ao GitHub não travar.
    public static let maxBytes = 4_000_000

    /// Nota privada guarda a imagem dentro de `human/`, junto do que é só da pessoa.
    public static func folder(isPrivate: Bool) -> String { isPrivate ? "human/assets" : "assets" }

    public static func fileName(now: Date, ext: String, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: now)
        return String(format: "imagem-%04d%02d%02d-%02d%02d%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0,
                      c.hour ?? 0, c.minute ?? 0, c.second ?? 0) + "." + ext
    }

    /// Link que vai para a nota. Nota comum: `assets/x.png`. Privada: caminho relativo até `human/assets`.
    public static func link(to path: String, from note: String, isPrivate: Bool) -> String {
        guard isPrivate else { return path }
        var from = note.split(separator: "/").dropLast().map(String.init)[...]
        var to = path.split(separator: "/").map(String.init)[...]
        while let a = from.first, let b = to.first, a == b {
            from.removeFirst()
            to.removeFirst()
        }
        return (from.map { _ in ".." } + to).joined(separator: "/")
    }

    /// Texto a inserir para a imagem ficar numa linha só dela.
    public static func insertion(_ link: String, into text: String, at cursor: Int) -> String {
        let ns = text as NSString
        let location = min(max(cursor, 0), ns.length)
        let atStart = location == 0 || ns.substring(with: NSRange(location: location - 1, length: 1)) == "\n"
        return (atStart ? "" : "\n") + "![](\(link))\n"
    }

    /// Tira da nota a linha da imagem.
    public static func removing(_ source: String, from body: String) -> String {
        var lines = body.components(separatedBy: "\n")
        if let index = lines.firstIndex(of: source) { lines.remove(at: index) }
        return lines.joined(separator: "\n")
    }

    #if canImport(ImageIO)
    /// Reduz e recomprime. PNG pequeno (tela, diagrama) continua PNG; o resto vira JPEG.
    public static func prepare(_ data: Data) -> (data: Data, ext: String)? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int else { return nil }
        let type = CGImageSourceGetType(source) as String? ?? ""
        let small = max(width, height) <= maxSide && data.count <= 1_500_000
        // já pequena e num formato comum: grava como veio
        if small, type == "public.png" { return (data, "png") }
        if small, type == "public.jpeg" { return (data, "jpg") }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: min(maxSide, max(width, height)),
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        func encode(_ type: String, quality: Double) -> Data? {
            let out = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(out, type as CFString, 1, nil) else { return nil }
            CGImageDestinationAddImage(destination, image,
                                       [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
            return CGImageDestinationFinalize(destination) ? out as Data : nil
        }
        if type == "public.png", let png = encode("public.png", quality: 1), png.count <= 1_500_000 { return (png, "png") }
        for quality in [0.82, 0.65, 0.45] {
            if let jpg = encode("public.jpeg", quality: quality), jpg.count <= maxBytes { return (jpg, "jpg") }
        }
        return nil
    }
    #endif
}

extension Vault {
    /// Grava a imagem e devolve o link para a nota.
    public func addImage(_ data: Data, ext: String, for note: String, now: Date = Date()) throws -> String {
        let isPrivate = Area.of(path: note) == .humana || read(note)?.isPrivate == true
        let folder = NoteAssets.folder(isPrivate: isPrivate)
        let name = NoteAssets.fileName(now: now, ext: ext)
        let stem = (name as NSString).deletingPathExtension
        var path = "\(folder)/\(name)", n = 2
        while let file = location(path), FileManager.default.fileExists(atPath: file.path) {
            path = "\(folder)/\(stem)-\(n).\(ext)"
            n += 1
        }
        guard let target = location(path) else { throw VaultError.badPath }
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: target, options: .atomic)
        return NoteAssets.link(to: path, from: note, isPrivate: isPrivate)
    }
}
