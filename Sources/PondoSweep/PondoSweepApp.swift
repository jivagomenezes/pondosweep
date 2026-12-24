import AppKit
import SwiftUI

@main
struct PondoSweepApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model = AppModel()

    var body: some Scene {
        Window("PondoSweep", id: "main") {
            ContentView()
                .environment(model)
                .frame(minWidth: 1000, minHeight: 640)
                .preferredColorScheme(model.viewMode == .map ? .dark : nil)
        }
        .defaultSize(width: 1360, height: 860)
        .windowToolbarStyle(.unified)
        .commands {
            CommandGroup(after: .newItem) {
                Button(L("Choose Folder…", "Escolher pasta…")) { model.chooseFolder() }
                    .keyboardShortcut("o")
                Button(L("Analyze Again", "Analisar de novo")) { model.rescan() }
                    .keyboardShortcut("r")
                Button(L("Enclosing Folder", "Pasta de cima")) { model.goUp() }
                    .keyboardShortcut(.upArrow, modifiers: .command)
            }
            CommandGroup(before: .sidebar) {
                Button(L("Map View", "Visão em mapa")) { model.viewMode = .map }
                    .keyboardShortcut("1")
                Button(L("Classic View", "Visão clássica")) { model.viewMode = .classic }
                    .keyboardShortcut("2")
                Divider()
            }
            CommandGroup(replacing: .help) {
                Button(L("What PondoSweep Accesses", "O que o PondoSweep acessa")) { model.showAccessInfo = true }
                Link(L("Source Code on GitHub", "Código-fonte no GitHub"), destination: Project.repository)
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    #if DIAGNOSTICS
    // Só em builds de diagnóstico (scripts/build.sh --diagnostics). Nunca no app distribuído: com Acesso
    // Total ao Disco, outro programa poderia chamar o PondoSweep por aqui e ler a lista de pastas protegidas.
    func applicationWillFinishLaunching(_ notification: Notification) {
        let args = CommandLine.arguments
        // --report <pasta> <saida.tsv> [MB mínimos]: grava tamanho de cada pasta/arquivo grande (usa as permissões do app)
        if let r = args.firstIndex(of: "--report"), r + 2 < args.count {
            let path = args[r + 1], out = args[r + 2]
            let minMB = r + 3 < args.count ? Int64(args[r + 3]) ?? 200 : 200
            Task.detached {
                let counter = ScanCounter()
                let full = DiskAccess.hasFull
                let tree = await Scanner.scan(path: path, displayName: path, options: ScanOptions(fullAccess: full), counter: counter)
                var lines = ["#total\t\(tree.size)\t\(tree.fileCount)\tunreadable=\(counter.snapshot.unreadable)\tfullAccess=\(full)\tshared=\(counter.sharedBytes)"]
                if path == DiskAccess.dataPrefix, let disk = DiskBreakdown.load() {
                    lines.append("#disk\tused=\(disk.used)\tdata=\(disk.data)\tsystem=\(disk.system)\tvm=\(disk.vm)\tsnapshots=\(disk.snapshotCount)")
                    disk.addBlocks(to: tree)
                }
                lines += counter.lockedAreas.map { "#locked\t\($0.reason)\t\($0.path)" }
                func walk(_ n: FileNode, depth: Int) {
                    for c in n.children where c.size >= minMB * 1_048_576 {
                        lines.append("\(depth)\t\(c.size)\t\(c.isDirectory ? "d" : "f")\t\(c.path)")
                        if c.isDirectory && depth < 8 { walk(c, depth: depth + 1) }
                    }
                }
                walk(tree, depth: 1)
                try? lines.joined(separator: "\n").write(toFile: out, atomically: true, encoding: .utf8)
                exit(0)
            }
            return
        }
        guard let i = args.firstIndex(of: "--self-check") else { return }
        let path = i + 1 < args.count ? args[i + 1] : "/Applications"
        Task.detached {
            let t0 = Date()
            let tree = await Scanner.scan(path: path, displayName: "teste", options: ScanOptions(fullAccess: DiskAccess.hasFull), counter: ScanCounter())
            let tiles = TreemapBuilder.build(for: tree, in: CGRect(x: 0, y: 0, width: 1000, height: 700))
            print("scan: \(tree.fileCount) arquivos, \(Fmt.bytes(tree.size)), \(String(format: "%.1f", Date().timeIntervalSince(t0)))s")
            print("tiles: \(tiles.count); profundidade 0: \(tiles.filter { $0.depth == 0 }.count)")
            for t in tiles.prefix(6) { print("  \(t.label) d\(t.depth) \(t.rect) frame=\(t.isFrame)") }
            exit(0)
        }
    }
    #endif

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        // Por padrão, uma janela sobreposta aberta (sheet) impede ⌘Q. Nenhuma daqui guarda trabalho a perder.
        NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { n in
            let window = n.object as? NSWindow
            MainActor.assumeIsolated { window?.preventsApplicationTerminationWhenModal = false }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
