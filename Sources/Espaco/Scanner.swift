import Foundation

/// Contador compartilhado entre as tarefas de varredura (thread-safe).
final class ScanCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var _files = 0
    private var _bytes: Int64 = 0
    private var _current = ""
    private var _locked: [LockedArea] = []
    private var _cancelled = false
    private var _seenLinks = Set<UInt64>()
    private var _seenClones = Set<Int64>()
    private var _shared: Int64 = 0

    /// Hard links e clones do APFS ocupam o disco uma vez só. Devolve true na segunda vez que o mesmo conteúdo aparece.
    func alreadyCounted(link: UInt64?, clone: Int64?, size: Int64) -> Bool {
        lock.lock(); defer { lock.unlock() }
        var dup = false
        if let link, !_seenLinks.insert(link).inserted { dup = true }
        if !dup, let clone, !_seenClones.insert(clone).inserted { dup = true }
        if dup { _shared += size }
        return dup
    }
    var sharedBytes: Int64 { lock.lock(); defer { lock.unlock() }; return _shared }

    func add(files: Int, bytes: Int64) {
        lock.lock(); _files += files; _bytes += bytes; lock.unlock()
    }
    func setCurrent(_ p: String) { lock.lock(); _current = p; lock.unlock() }
    func markLocked(_ path: String, _ reason: LockReason) {
        let area = LockedArea(path: DiskAccess.logical(path), reason: reason)
        lock.lock(); _locked.append(area); lock.unlock()
    }
    var lockedAreas: [LockedArea] {
        lock.lock(); defer { lock.unlock() }
        return _locked.sorted { $0.path < $1.path }
    }
    func cancel() { lock.lock(); _cancelled = true; lock.unlock() }

    var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return _cancelled }

    var snapshot: (files: Int, bytes: Int64, current: String, unreadable: Int) {
        lock.lock(); defer { lock.unlock() }
        return (_files, _bytes, _current, _locked.count)
    }
}

struct ScanOptions: Sendable {
    /// Google Drive, OneDrive, Dropbox etc. (~/Library/CloudStorage). Listar essas pastas é lento
    /// porque o macOS consulta a nuvem, e os arquivos só "na nuvem" não ocupam disco.
    var includeCloudStorage = false
    /// Sem Acesso Total ao Disco, pula as pastas protegidas em vez de disparar uma pergunta para cada app.
    var fullAccess = false
}

enum Scanner {
    private static let keys: [URLResourceKey] = [
        .isDirectoryKey, .isSymbolicLinkKey, .isPackageKey,
        .totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .volumeIdentifierKey,
        .linkCountKey, .fileIdentifierKey, .mayShareFileContentKey, .fileContentIdentifierKey,
    ]
    private static let keySet = Set(keys)

    static func scan(path: String, displayName: String, options: ScanOptions, counter: ScanCounter) async -> FileNode {
        let rootURL = URL(fileURLWithPath: path, isDirectory: true)
        let root = FileNode(name: displayName, isDirectory: true, rootPath: path)
        let vol = (try? rootURL.resourceValues(forKeys: [.volumeIdentifierKey]))?.volumeIdentifier as? NSObject
        let cloudPath = (NSHomeDirectory() as NSString).appendingPathComponent("Library/CloudStorage")
        await scanDirectory(root, url: rootURL, depth: 0, volume: vol,
                            skipPath: options.includeCloudStorage ? nil : cloudPath,
                            fullAccess: options.fullAccess, counter: counter)
        root.finalize()
        return root
    }

    private static func scanDirectory(_ node: FileNode, url: URL, depth: Int, volume: NSObject?,
                                      skipPath: String?, fullAccess: Bool, counter: ScanCounter) async {
        if counter.isCancelled { return }
        let path = url.path
        if let skipPath, DiskAccess.logical(path) == skipPath {
            counter.markLocked(path, .cloud)
            return
        }
        // depth 0 é o lugar que o usuário escolheu: aí uma única pergunta é esperada
        if !fullAccess && depth > 0 && DiskAccess.isGuarded(path) {
            node.unreadable = true
            counter.markLocked(path, .fullDisk)
            return
        }
        let items: [URL]
        do {
            items = try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: keys, options: [])
        } catch {
            node.unreadable = true
            let posix = ((error as NSError).userInfo[NSUnderlyingErrorKey] as? NSError)?.code
            // pasta apagada durante a análise não é pasta protegida
            if posix == Int(ENOENT) { return }
            counter.markLocked(path, posix == Int(EACCES) ? .admin : (fullAccess ? .system : .fullDisk))
            return
        }
        if depth <= 4 { counter.setCurrent(DiskAccess.logical(path)) }

        var subdirs: [(FileNode, URL)] = []
        var files = 0
        var bytes: Int64 = 0
        node.children.reserveCapacity(items.count)
        for item in items {
            guard let rv = try? item.resourceValues(forKeys: keySet) else { continue }
            if rv.isSymbolicLink == true { continue }
            let name = item.lastPathComponent
            if rv.isDirectory == true {
                if let volume, let v = rv.volumeIdentifier as? NSObject, !v.isEqual(volume) { continue }
                let child = FileNode(name: name, isDirectory: true, isPackage: rv.isPackage ?? false)
                child.parent = node
                node.children.append(child)
                subdirs.append((child, item))
            } else {
                var size = Int64(rv.totalFileAllocatedSize ?? rv.fileAllocatedSize ?? 0)
                let link = (rv.linkCount ?? 1) > 1 ? rv.fileIdentifier : nil
                let clone = rv.mayShareFileContent == true ? rv.fileContentIdentifier : nil
                if size > 0, link != nil || clone != nil,
                   counter.alreadyCounted(link: link, clone: clone, size: size) { size = 0 }
                let child = FileNode(name: name, isDirectory: false)
                child.size = size
                child.category = FileCategory.forFile(name)
                child.parent = node
                node.children.append(child)
                files += 1
                bytes += size
            }
        }
        counter.add(files: files, bytes: bytes)

        if depth < 4 && subdirs.count > 1 {
            await withTaskGroup(of: Void.self) { group in
                for (child, childURL) in subdirs {
                    group.addTask {
                        await scanDirectory(child, url: childURL, depth: depth + 1, volume: volume,
                                            skipPath: skipPath, fullAccess: fullAccess, counter: counter)
                    }
                }
            }
        } else {
            for (child, childURL) in subdirs {
                await scanDirectory(child, url: childURL, depth: depth + 1, volume: volume,
                                    skipPath: skipPath, fullAccess: fullAccess, counter: counter)
            }
        }
    }
}

// MARK: - Volume

struct VolumeInfo {
    var name: String
    var total: Int64
    var available: Int64          // livre "de verdade" (inclui o que o macOS pode purgar)
    var availableStrict: Int64    // livre sem contar purgável
    var used: Int64 { max(0, total - available) }

    static func current(for path: String = "/") -> VolumeInfo? {
        let url = URL(fileURLWithPath: path)
        guard let v = try? url.resourceValues(forKeys: [
            .volumeNameKey, .volumeTotalCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey,
        ]) else { return nil }
        let total = Int64(v.volumeTotalCapacity ?? 0)
        let important = v.volumeAvailableCapacityForImportantUsage ?? 0
        let strict = Int64(v.volumeAvailableCapacity ?? 0)
        return VolumeInfo(name: v.volumeName ?? "Macintosh HD", total: total,
                          available: important > 0 ? important : strict, availableStrict: strict)
    }
}
