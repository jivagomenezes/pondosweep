import Foundation

/// Contador compartilhado entre as tarefas de varredura (thread-safe).
final class ScanCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var _files = 0
    private var _bytes: Int64 = 0
    private var _current = ""
    private var _unreadable = 0
    private var _cancelled = false

    func add(files: Int, bytes: Int64) {
        lock.lock(); _files += files; _bytes += bytes; lock.unlock()
    }
    func setCurrent(_ p: String) { lock.lock(); _current = p; lock.unlock() }
    func markUnreadable() { lock.lock(); _unreadable += 1; lock.unlock() }
    func cancel() { lock.lock(); _cancelled = true; lock.unlock() }

    var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return _cancelled }

    var snapshot: (files: Int, bytes: Int64, current: String, unreadable: Int) {
        lock.lock(); defer { lock.unlock() }
        return (_files, _bytes, _current, _unreadable)
    }
}

struct ScanOptions: Sendable {
    /// Google Drive, OneDrive, Dropbox etc. (~/Library/CloudStorage). Listar essas pastas é lento
    /// porque o macOS consulta a nuvem, e os arquivos só "na nuvem" não ocupam disco.
    var includeCloudStorage = false
}

enum Scanner {
    private static let keys: [URLResourceKey] = [
        .isDirectoryKey, .isSymbolicLinkKey, .isPackageKey,
        .totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .volumeIdentifierKey,
    ]
    private static let keySet = Set(keys)

    static func scan(path: String, displayName: String, options: ScanOptions, counter: ScanCounter) async -> FileNode {
        let rootURL = URL(fileURLWithPath: path, isDirectory: true)
        let root = FileNode(name: displayName, isDirectory: true, rootPath: path)
        let vol = (try? rootURL.resourceValues(forKeys: [.volumeIdentifierKey]))?.volumeIdentifier as? NSObject
        let cloudPath = (NSHomeDirectory() as NSString).appendingPathComponent("Library/CloudStorage")
        await scanDirectory(root, url: rootURL, depth: 0, volume: vol,
                            skipPath: options.includeCloudStorage ? nil : cloudPath, counter: counter)
        root.finalize()
        return root
    }

    private static func scanDirectory(_ node: FileNode, url: URL, depth: Int, volume: NSObject?,
                                      skipPath: String?, counter: ScanCounter) async {
        if counter.isCancelled { return }
        if let skipPath, url.path == skipPath {
            node.unreadable = false
            return
        }
        let items: [URL]
        do {
            items = try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: keys, options: [])
        } catch {
            node.unreadable = true
            counter.markUnreadable()
            return
        }
        if depth <= 4 { counter.setCurrent(url.path) }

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
                let size = Int64(rv.totalFileAllocatedSize ?? rv.fileAllocatedSize ?? 0)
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
                                            skipPath: skipPath, counter: counter)
                    }
                }
            }
        } else {
            for (child, childURL) in subdirs {
                await scanDirectory(child, url: childURL, depth: depth + 1, volume: volume,
                                    skipPath: skipPath, counter: counter)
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
