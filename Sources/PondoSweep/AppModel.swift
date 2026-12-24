import AppKit
import SwiftUI

struct ScanLocation: Identifiable, Hashable {
    let id: String
    let title: String
    let symbol: String
    let path: String

    static var presets: [ScanLocation] {
        let home = NSHomeDirectory()
        var list: [ScanLocation] = [
            ScanLocation(id: "mac", title: L("Entire Mac", "Mac inteiro"), symbol: "internaldrive", path: "/System/Volumes/Data"),
            ScanLocation(id: "home", title: L("Home folder", "Pasta pessoal"), symbol: "house", path: home),
            ScanLocation(id: "apps", title: L("Applications", "Aplicativos"), symbol: "square.grid.2x2", path: "/Applications"),
            ScanLocation(id: "downloads", title: L("Downloads", "Downloads"), symbol: "arrow.down.circle",
                         path: (home as NSString).appendingPathComponent("Downloads")),
            ScanLocation(id: "library", title: L("Library", "Biblioteca"), symbol: "books.vertical",
                         path: (home as NSString).appendingPathComponent("Library")),
        ]
        let icloud = (home as NSString).appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs")
        if FileManager.default.fileExists(atPath: icloud) {
            list.append(ScanLocation(id: "icloud", title: "iCloud Drive", symbol: "icloud", path: icloud))
        }
        return list
    }
}

enum ScanState {
    case idle
    case needsAccess
    case scanning
    case done
}

@MainActor
@Observable
final class AppModel {
    var state: ScanState = .idle
    var location: ScanLocation?
    var root: FileNode?
    var current: FileNode?
    var selected: FileNode?
    var hovered: FileNode?
    var volume: VolumeInfo? = VolumeInfo.current()
    var options = ScanOptions()

    // progresso
    var scannedFiles = 0
    var scannedBytes: Int64 = 0
    var currentPath = ""
    var lockedAreas: [LockedArea] = []
    var breakdown: DiskBreakdown?
    /// Bytes de clones e hard links que não foram contados de novo.
    var sharedBytes: Int64 = 0
    /// A última análise foi feita sem Acesso Total, num lugar que precisava dele.
    var isPartial = false
    var showProtected = false
    var showAccessInfo = false
    /// Única coisa que o app grava: a visualização preferida.
    var viewMode = ViewMode(rawValue: UserDefaults.standard.string(forKey: "viewMode") ?? "") ?? .map {
        didSet { UserDefaults.standard.set(viewMode.rawValue, forKey: "viewMode") }
    }
    var scanStarted = Date()

    /// Muda sempre que a árvore muda (ex.: algo foi para a Lixeira), para redesenhar.
    var treeVersion = 0

    var pendingTrash: FileNode?
    var lastError: String?

    private var counter: ScanCounter?
    private var scanTask: Task<Void, Never>?
    private var pollTask: Task<Void, Never>?
    private var accessTask: Task<Void, Never>?

    // MARK: Varredura

    func scan(_ loc: ScanLocation, allowPartial: Bool = false) {
        cancelScan()
        location = loc
        let fullAccess = DiskAccess.hasFull
        let needed = DiskAccess.isNeeded(for: loc.path)
        if needed && !fullAccess && !allowPartial {
            waitForAccess(loc)
            return
        }
        isPartial = needed && !fullAccess
        options.fullAccess = fullAccess
        root = nil
        current = nil
        selected = nil
        hovered = nil
        state = .scanning
        scannedFiles = 0
        scannedBytes = 0
        lockedAreas = []
        breakdown = nil
        currentPath = loc.path
        scanStarted = Date()

        let counter = ScanCounter()
        self.counter = counter
        let opts = options
        let name = loc.id == "mac" ? (volume?.name ?? "Macintosh HD") : loc.title

        pollTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(120))
                guard let self else { return }
                let s = counter.snapshot
                self.scannedFiles = s.files
                self.scannedBytes = s.bytes
                self.currentPath = s.current
            }
        }

        scanTask = Task.detached(priority: .userInitiated) { [weak self] in
            let tree = await Scanner.scan(path: loc.path, displayName: name, options: opts, counter: counter)
            var disk: DiskBreakdown?
            if loc.id == "mac", !counter.isCancelled {
                disk = DiskBreakdown.load()
                disk?.addBlocks(to: tree)
            }
            await self?.finishScan(tree, disk: disk, counter: counter)
        }
    }

    private func finishScan(_ tree: FileNode, disk: DiskBreakdown?, counter: ScanCounter) {
        guard !counter.isCancelled, counter === self.counter else { return }
        pollTask?.cancel()
        let s = counter.snapshot
        scannedFiles = s.files
        lockedAreas = counter.lockedAreas
        sharedBytes = counter.sharedBytes
        breakdown = disk
        root = tree
        current = tree
        state = .done
        volume = VolumeInfo.current()
        treeVersion += 1
    }

    func cancelScan() {
        counter?.cancel()
        scanTask?.cancel()
        pollTask?.cancel()
        accessTask?.cancel()
        if state == .scanning || state == .needsAccess { state = root == nil ? .idle : .done }
    }

    // MARK: Acesso Total ao Disco

    /// Mostra a tela que explica o acesso e começa a análise assim que ele for dado.
    private func waitForAccess(_ loc: ScanLocation) {
        state = .needsAccess
        accessTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled, let self else { return }
                if DiskAccess.hasFull { self.scan(loc); return }
            }
        }
    }

    func requestAccess() {
        if let location { scan(location) }
    }

    func scanWithoutAccess() {
        if let location { scan(location, allowPartial: true) }
    }

    /// O macOS às vezes só aplica a permissão depois de reabrir o app; retoma a mesma análise.
    func relaunch() {
        let conf = NSWorkspace.OpenConfiguration()
        conf.createsNewApplicationInstance = true
        if let location { conf.arguments = ["--scan", location.path] }
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: conf) { _, error in
            if error == nil { DispatchQueue.main.async { NSApp.terminate(nil) } }
        }
    }

    func resumeFromLaunchArguments() {
        let args = CommandLine.arguments
        guard state == .idle, let i = args.firstIndex(of: "--scan"), i + 1 < args.count else { return }
        let path = args[i + 1]
        scan(ScanLocation.presets.first { $0.path == path }
             ?? ScanLocation(id: "custom:" + path, title: (path as NSString).lastPathComponent, symbol: "folder", path: path))
    }

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = L("Analyze", "Analisar")
        panel.message = L("Choose the folder you want to analyze", "Escolha a pasta que você quer analisar")
        if panel.runModal() == .OK, let url = panel.url {
            scan(ScanLocation(id: "custom:" + url.path, title: url.lastPathComponent,
                              symbol: "folder", path: url.path))
        }
    }

    func rescan() {
        if let location { scan(location) }
    }

    // MARK: Navegação

    func open(_ node: FileNode) {
        guard node.canDrillDown else { selected = node; return }
        withAnimation(.smooth(duration: 0.35)) {
            current = node
            selected = nil
            hovered = nil
        }
    }

    func goUp() {
        if let p = current?.parent { open(p) }
    }

    // MARK: Ações

    func revealInFinder(_ node: FileNode) {
        NSWorkspace.shared.activateFileViewerSelecting([node.url])
    }

    func openItem(_ node: FileNode) {
        NSWorkspace.shared.open(node.url)
    }

    /// Só deixa mandar para a Lixeira o que está na sua pasta pessoal ou em /Applications,
    /// e nunca a pasta analisada inteira nem pastas de sistema da Biblioteca.
    func canTrash(_ node: FileNode) -> Bool {
        guard node !== root, !node.isBlock else { return false }
        let p = node.path
        let home = NSHomeDirectory()
        let protected = [home, home + "/Library", home + "/Desktop", home + "/Documents", home + "/Downloads",
                         home + "/Pictures", home + "/Movies", home + "/Music", home + "/Applications",
                         home + "/Library/Mobile Documents", home + "/Library/CloudStorage",
                         home + "/Library/Containers", home + "/Library/Application Support",
                         "/Applications", "/System/Volumes/Data/Applications"]
        if protected.contains(p) { return false }
        let underHome = p.hasPrefix(home + "/") || p.hasPrefix("/System/Volumes/Data" + home + "/")
        let underApps = p.hasPrefix("/Applications/") || p.hasPrefix("/System/Volumes/Data/Applications/")
        return underHome || underApps
    }

    func confirmTrash(_ node: FileNode) {
        guard canTrash(node) else { return }
        pendingTrash = node
    }

    func performTrash() {
        guard let node = pendingTrash else { return }
        pendingTrash = nil
        do {
            try FileManager.default.trashItem(at: node.url, resultingItemURL: nil)
            withAnimation(.smooth) {
                if selected === node { selected = nil }
                if hovered === node { hovered = nil }
                if let cur = current, cur.ancestry.contains(where: { $0 === node }) { current = node.parent }
                node.detachFromTree()
                treeVersion += 1
            }
            volume = VolumeInfo.current()
        } catch {
            lastError = L("Couldn’t move “\(node.name)” to the Trash: \(error.localizedDescription)", "Não foi possível mover “\(node.name)” para a Lixeira: \(error.localizedDescription)")
        }
    }

    func openFullDiskAccessSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }

    func emptyTrashHint() {
        NSWorkspace.shared.open(URL(fileURLWithPath: NSHomeDirectory() + "/.Trash"))
    }
}
