import AppKit
import SwiftUI

@main
struct EspacoApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model = AppModel()

    var body: some Scene {
        Window("Espaço", id: "main") {
            ContentView()
                .environment(model)
                .frame(minWidth: 1000, minHeight: 640)
                .preferredColorScheme(.dark)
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
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--self-check") else { return }
        let path = i + 1 < args.count ? args[i + 1] : "/Applications"
        Task.detached {
            let t0 = Date()
            let tree = await Scanner.scan(path: path, displayName: "teste", options: ScanOptions(), counter: ScanCounter())
            let tiles = TreemapBuilder.build(for: tree, in: CGRect(x: 0, y: 0, width: 1000, height: 700))
            print("scan: \(tree.fileCount) arquivos, \(Fmt.bytes(tree.size)), \(String(format: "%.1f", Date().timeIntervalSince(t0)))s")
            print("tiles: \(tiles.count); profundidade 0: \(tiles.filter { $0.depth == 0 }.count)")
            for t in tiles.prefix(6) { print("  \(t.label) d\(t.depth) \(t.rect) frame=\(t.isFrame)") }
            exit(0)
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
