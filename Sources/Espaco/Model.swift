import SwiftUI

// MARK: - Categorias

enum FileCategory: Int, CaseIterable, Identifiable {
    case apps, videos, audio, images, documents, archives, dev, cache, other, system

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .apps: L("Apps & games", "Apps e jogos")
        case .videos: L("Videos", "Vídeos")
        case .audio: L("Music & audio", "Música e áudio")
        case .images: L("Photos & images", "Fotos e imagens")
        case .documents: L("Documents", "Documentos")
        case .archives: L("Installers & archives", "Instaladores e compactados")
        case .dev: L("Code & dependencies", "Código e dependências")
        case .cache: L("Caches", "Caches")
        case .other: L("Other", "Outros")
        case .system: L("System & protected", "Sistema e protegido")
        }
    }

    var symbol: String {
        switch self {
        case .apps: "app.badge"
        case .videos: "film"
        case .audio: "music.note"
        case .images: "photo"
        case .documents: "doc.text"
        case .archives: "shippingbox"
        case .dev: "chevron.left.forwardslash.chevron.right"
        case .cache: "clock.arrow.circlepath"
        case .other: "square.stack.3d.up"
        case .system: "lock.shield"
        }
    }

    var color: Color {
        switch self {
        case .apps: Color(hue: 0.74, saturation: 0.62, brightness: 0.86)
        case .videos: Color(hue: 0.97, saturation: 0.62, brightness: 0.90)
        case .audio: Color(hue: 0.07, saturation: 0.70, brightness: 0.95)
        case .images: Color(hue: 0.13, saturation: 0.70, brightness: 0.92)
        case .documents: Color(hue: 0.58, saturation: 0.65, brightness: 0.92)
        case .archives: Color(hue: 0.48, saturation: 0.60, brightness: 0.78)
        case .dev: Color(hue: 0.36, saturation: 0.55, brightness: 0.78)
        case .cache: Color(hue: 0.55, saturation: 0.20, brightness: 0.70)
        case .other: Color(hue: 0.62, saturation: 0.10, brightness: 0.62)
        case .system: Color(hue: 0.62, saturation: 0.35, brightness: 0.48)
        }
    }

    private var hsb: (CGFloat, CGFloat, CGFloat) {
        switch self {
        case .apps: (0.74, 0.62, 0.86)
        case .videos: (0.97, 0.62, 0.90)
        case .audio: (0.07, 0.70, 0.95)
        case .images: (0.13, 0.70, 0.92)
        case .documents: (0.58, 0.65, 0.92)
        case .archives: (0.48, 0.60, 0.78)
        case .dev: (0.36, 0.55, 0.78)
        case .cache: (0.55, 0.20, 0.70)
        case .other: (0.62, 0.10, 0.62)
        case .system: (0.62, 0.35, 0.48)
        }
    }

    /// Variação leve de tom por item, para blocos vizinhos da mesma categoria se distinguirem.
    func shaded(seed: String) -> Color {
        var h: UInt64 = 1469598103934665603
        for b in seed.utf8 { h = (h ^ UInt64(b)) &* 1099511628211 }
        let j1 = CGFloat(h & 0xFF) / 255 - 0.5
        let j2 = CGFloat((h >> 8) & 0xFF) / 255 - 0.5
        let (hu, s, b) = hsb
        var hue = hu + j1 * 0.07
        if hue < 0 { hue += 1 }
        if hue > 1 { hue -= 1 }
        return Color(hue: hue, saturation: min(1, max(0, s + j2 * 0.18)), brightness: min(1, max(0, b - abs(j2) * 0.16)))
    }

    private static let byExtension: [String: FileCategory] = {
        var m: [String: FileCategory] = [:]
        let groups: [(FileCategory, [String])] = [
            (.videos, ["mp4", "mov", "mkv", "avi", "m4v", "webm", "wmv", "flv", "mpg", "mpeg", "3gp", "mts"]),
            (.audio, ["mp3", "m4a", "wav", "flac", "aac", "opus", "aiff", "aif", "ogg", "alac", "m4p", "caf"]),
            (.images, ["jpg", "jpeg", "png", "heic", "heif", "gif", "webp", "tiff", "tif", "raw", "cr2", "cr3",
                       "nef", "arw", "dng", "psd", "svg", "bmp", "avif"]),
            (.documents, ["pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "pages", "numbers", "key", "txt",
                          "md", "epub", "odt", "ods", "csv", "rtf", "mobi", "azw3", "parquet", "json", "xml"]),
            (.archives, ["zip", "7z", "rar", "tar", "gz", "tgz", "bz2", "xz", "dmg", "iso", "pkg", "xip", "exe",
                         "msi", "apk", "ipa", "img", "vhdx", "vmdk", "qcow2"]),
            (.dev, ["swift", "py", "js", "ts", "tsx", "jsx", "java", "jar", "so", "dylib", "a", "o", "c", "h",
                    "cpp", "rs", "go", "rb", "php", "class", "pyc", "whl", "node", "wasm", "ipynb", "sql"]),
        ]
        for (cat, exts) in groups { for e in exts { m[e] = cat } }
        return m
    }()

    private static let dirOverrides: [String: FileCategory] = [
        "node_modules": .dev, ".git": .dev, "venv": .dev, ".venv": .dev, "site-packages": .dev,
        "DerivedData": .dev, ".build": .dev, ".gradle": .dev, ".cargo": .dev, ".rustup": .dev,
        "CoreSimulator": .dev, "Caches": .cache, "Cache": .cache, "caches": .cache, ".cache": .cache,
    ]

    static func forFile(_ name: String) -> FileCategory {
        let ext = (name as NSString).pathExtension.lowercased()
        return byExtension[ext] ?? .other
    }

    /// Categoria que "engole" a pasta inteira (ex.: um .app conta tudo como app).
    static func overrideForDirectory(_ name: String, isPackage: Bool) -> FileCategory? {
        if let c = dirOverrides[name] { return c }
        let ext = (name as NSString).pathExtension.lowercased()
        if ext == "app" { return .apps }
        if ext == "photoslibrary" { return .images }
        if ext == "musiclibrary" || ext == "tvlibrary" { return .audio }
        if ext == "xcarchive" || ext == "xcodeproj" { return .dev }
        if isPackage, let c = byExtension[ext] { return c }
        return nil
    }
}

// MARK: - Nó da árvore

final class FileNode: Identifiable, Hashable, @unchecked Sendable {
    let name: String
    let isDirectory: Bool
    let isPackage: Bool
    private let rootPath: String?
    weak var parent: FileNode?

    var size: Int64 = 0
    var fileCount: Int = 0
    var children: [FileNode] = []
    var category: FileCategory = .other
    var categorySizes: [Int64] = []
    var unreadable = false
    /// Preenchido só nos blocos que não são arquivos (macOS, swap, áreas protegidas): explica o que são.
    let note: String?
    var isBlock: Bool { note != nil }

    var id: FileNode { self }

    init(name: String, isDirectory: Bool, isPackage: Bool = false, rootPath: String? = nil) {
        self.name = name
        self.isDirectory = isDirectory
        self.isPackage = isPackage
        self.rootPath = rootPath
        self.note = nil
    }

    /// Bloco sem arquivo correspondente, já com tamanho conhecido.
    init(name: String, size: Int64, note: String) {
        self.name = name
        self.isDirectory = false
        self.isPackage = false
        self.rootPath = nil
        self.note = note
        self.size = size
        self.category = .system
    }

    /// Acrescenta um bloco à raiz, depois de `finalize()`.
    func addBlock(_ block: FileNode) {
        block.parent = self
        children.append(block)
        children.sort { $0.size > $1.size }
        size += block.size
        categorySizes[block.category.rawValue] += block.size
    }

    static func == (a: FileNode, b: FileNode) -> Bool { a === b }
    func hash(into h: inout Hasher) { h.combine(ObjectIdentifier(self)) }

    var path: String {
        if let rootPath { return rootPath }
        guard let parent else { return name }
        return (parent.path as NSString).appendingPathComponent(name)
    }

    var url: URL { URL(fileURLWithPath: path, isDirectory: isDirectory) }

    var childrenOrNil: [FileNode]? { isDirectory && !children.isEmpty ? children : nil }

    var canDrillDown: Bool { isDirectory && !children.isEmpty }

    var ancestry: [FileNode] {
        var out: [FileNode] = []
        var n: FileNode? = self
        while let cur = n { out.append(cur); n = cur.parent }
        return out.reversed()
    }

    /// Soma tamanhos de baixo para cima, ordena filhos e define categorias.
    func finalize() {
        guard isDirectory else { return }
        var total: Int64 = 0
        var count = 0
        var cats = [Int64](repeating: 0, count: FileCategory.allCases.count)
        for c in children {
            c.finalize()
            total += c.size
            count += c.isDirectory ? c.fileCount : 1
            if c.isDirectory {
                for i in cats.indices { cats[i] += c.categorySizes[i] }
            } else {
                cats[c.category.rawValue] += c.size
            }
        }
        children.sort { $0.size > $1.size }
        size = total
        fileCount = count
        if let o = FileCategory.overrideForDirectory(name, isPackage: isPackage) {
            cats = [Int64](repeating: 0, count: FileCategory.allCases.count)
            cats[o.rawValue] = total
            category = o
        } else {
            let best = cats.enumerated().max { $0.element < $1.element }?.offset ?? FileCategory.other.rawValue
            category = FileCategory(rawValue: best) ?? .other
        }
        categorySizes = cats
    }

    /// Remove este nó da árvore e desconta o tamanho dos ancestrais.
    func detachFromTree() {
        guard let parent else { return }
        parent.children.removeAll { $0 === self }
        var cats = categorySizes
        if !isDirectory {
            cats = [Int64](repeating: 0, count: FileCategory.allCases.count)
            cats[category.rawValue] = size
        }
        let files = isDirectory ? fileCount : 1
        var n: FileNode? = parent
        while let cur = n {
            cur.size -= size
            cur.fileCount -= files
            if !cur.categorySizes.isEmpty {
                for i in cur.categorySizes.indices { cur.categorySizes[i] = max(0, cur.categorySizes[i] - cats[i]) }
            }
            cur.children.sort { $0.size > $1.size }
            n = cur.parent
        }
        self.parent = nil
    }

    func largestFiles(limit: Int) -> [FileNode] {
        var all: [FileNode] = []
        var stack: [FileNode] = [self]
        while let n = stack.popLast() {
            if n.isDirectory { stack.append(contentsOf: n.children) } else if !n.isBlock { all.append(n) }
        }
        all.sort { $0.size > $1.size }
        return Array(all.prefix(limit))
    }
}

// MARK: - Formatação

enum Fmt {
    static func bytes(_ b: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: b, countStyle: .file)
    }

    static func percent(_ part: Int64, of total: Int64) -> String {
        guard total > 0 else { return "0%" }
        let p = Double(part) / Double(total) * 100
        let style = FloatingPointFormatStyle<Double>.Percent().precision(.fractionLength(1))
        return p < 0.1 ? "<" + (0.001).formatted(style) : (p / 100).formatted(style)
    }

    static func count(_ n: Int) -> String {
        n.formatted(.number.grouping(.automatic))
    }
}
