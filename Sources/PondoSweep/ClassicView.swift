import AppKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Modo de visualização

enum ViewMode: String, CaseIterable, Identifiable {
    case map, classic
    var id: String { rawValue }
    var label: String {
        switch self {
        case .map: L("Map", "Mapa")
        case .classic: L("Classic", "Clássico")
        }
    }
    var symbol: String {
        switch self {
        case .map: "square.grid.3x3.topleft.filled"
        case .classic: "list.bullet.indent"
        }
    }
}

/// Vidro no modo mapa; fundo liso, sem enfeite, no modo clássico.
struct Card: ViewModifier {
    @Environment(AppModel.self) private var model
    let radius: CGFloat
    var tint: Color?

    func body(content: Content) -> some View {
        if model.viewMode == .classic {
            content
                .background((tint ?? Color.primary).opacity(tint == nil ? 0.05 : 0.12), in: .rect(cornerRadius: 6))
        } else if let tint {
            content.glassEffect(.regular.tint(tint.opacity(0.15)), in: .rect(cornerRadius: radius))
        } else {
            content.glassEffect(.regular, in: .rect(cornerRadius: radius))
        }
    }
}

extension View {
    func card(_ radius: CGFloat, tint: Color? = nil) -> some View { modifier(Card(radius: radius, tint: tint)) }
}

// MARK: - Visão clássica: árvore com barras de porcentagem

struct ClassicView: View {
    @Environment(AppModel.self) private var model
    let root: FileNode
    @State private var tab = 0

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Picker("", selection: $tab) {
                    Text(L("Folders", "Pastas")).tag(0)
                    Text(L("Largest Files", "Maiores arquivos")).tag(1)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                Spacer()
                if !model.lockedAreas.isEmpty {
                    Button(L("\(model.lockedAreas.count) protected areas", "\(model.lockedAreas.count) áreas protegidas"), systemImage: "lock") {
                        model.showProtected = true
                    }
                    .controlSize(.small)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            if model.isPartial {
                AccessBanner().padding(.horizontal, 12).padding(.bottom, 8)
            }
            Divider()
            if tab == 0 {
                ClassicTree(root: root, version: model.treeVersion)
            } else {
                LargestFilesList(node: root)
            }
            Divider()
            ClassicStatusBar(root: root)
        }
        .background(Color(nsColor: .controlBackgroundColor))
    }
}

/// Caminho do item selecionado e ações, no rodapé.
struct ClassicStatusBar: View {
    @Environment(AppModel.self) private var model
    let root: FileNode

    var body: some View {
        let _ = model.treeVersion
        HStack(spacing: 10) {
            if let n = model.selected {
                Text(n.note ?? DiskAccess.logical(n.path))
                    .lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                    .help(n.note ?? DiskAccess.logical(n.path))
                Spacer(minLength: 8)
                if !n.isBlock {
                    Button(L("Show in Finder", "Mostrar no Finder"), systemImage: "magnifyingglass") { model.revealInFinder(n) }
                }
                Button(L("Move to Trash…", "Mover para a Lixeira…"), systemImage: "trash") { model.confirmTrash(n) }
                    .disabled(!model.canTrash(n))
            } else {
                Text(L("\(Fmt.bytes(root.size)) in \(Fmt.count(root.fileCount)) files", "\(Fmt.bytes(root.size)) em \(Fmt.count(root.fileCount)) arquivos"))
                Spacer(minLength: 8)
            }
        }
        .font(.callout)
        .controlSize(.small)
        .frame(height: 24)
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
    }
}

/// Tabela em árvore nativa (NSOutlineView): só cria as linhas visíveis, então aguenta milhões de arquivos.
struct ClassicTree: NSViewRepresentable {
    @Environment(AppModel.self) private var model
    let root: FileNode
    let version: Int

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }

    func makeNSView(context: Context) -> NSScrollView {
        let outline = TreeOutlineView()
        outline.style = .fullWidth
        outline.rowHeight = 22
        outline.usesAlternatingRowBackgroundColors = true
        outline.gridStyleMask = [.solidVerticalGridLineMask]
        outline.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        outline.allowsMultipleSelection = false
        outline.indentationPerLevel = 16
        for c in Column.allCases {
            let col = NSTableColumn(identifier: .init(c.rawValue))
            col.title = c.title
            col.width = c.width
            col.minWidth = c.minWidth
            if c != .name { col.headerCell.alignment = .right }
            // a porcentagem é relativa à pasta de cima, então ordena igual ao tamanho
            col.sortDescriptorPrototype = NSSortDescriptor(key: c == .share ? Column.size.rawValue : c.rawValue, ascending: c == .name)
            outline.addTableColumn(col)
            if c == .name { outline.outlineTableColumn = col }
        }
        let co = context.coordinator
        outline.dataSource = co
        outline.delegate = co
        outline.target = co
        outline.doubleAction = #selector(Coordinator.doubleClicked(_:))
        outline.onDelete = { [weak co] in co?.trashSelected() }
        let menu = NSMenu()
        menu.delegate = co
        outline.menu = menu
        co.outline = outline

        let scroll = NSScrollView()
        scroll.documentView = outline
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        context.coordinator.show(root, version: version)
    }

    enum Column: String, CaseIterable {
        case name, share, size, files
        var title: String {
            switch self {
            case .name: L("Name", "Nome")
            case .share: L("% of Parent", "% da pasta")
            case .size: L("Size", "Tamanho")
            case .files: L("Files", "Arquivos")
            }
        }
        var width: CGFloat { switch self { case .name: 200; case .share: 190; case .size: 90; case .files: 90 } }
        var minWidth: CGFloat { switch self { case .name: 180; case .share: 90; case .size: 70; case .files: 60 } }
    }

    // MARK: Coordinator

    @MainActor
    final class Coordinator: NSObject, NSOutlineViewDataSource, NSOutlineViewDelegate, NSMenuDelegate {
        let model: AppModel
        weak var outline: TreeOutlineView?
        private var root: FileNode?
        private var version = -1
        private var sortKey = Column.size
        private var ascending = false
        private var sorted: [ObjectIdentifier: [FileNode]] = [:]

        init(model: AppModel) { self.model = model }

        func show(_ newRoot: FileNode, version newVersion: Int) {
            guard let outline, newRoot !== root || newVersion != version else { return }
            let isNew = newRoot !== root
            root = newRoot
            version = newVersion
            sorted = [:]
            let top = outline.enclosingScrollView?.contentView.bounds.origin
            outline.reloadData()
            if isNew {
                outline.expandItem(newRoot)
                // só depois do layout a tabela sabe a largura disponível
                DispatchQueue.main.async {
                    outline.sizeToFit()
                    outline.window?.makeFirstResponder(outline)   // setas e Delete funcionam sem clicar antes
                }
                if let s = model.selected { reveal(s) }
            } else if let top {
                outline.enclosingScrollView?.contentView.scroll(to: top)
            }
        }

        private func reveal(_ node: FileNode) {
            guard let outline else { return }
            for a in node.ancestry.dropLast() { outline.expandItem(a) }
            let row = outline.row(forItem: node)
            guard row >= 0 else { return }
            outline.selectRowIndexes([row], byExtendingSelection: false)
            outline.scrollRowToVisible(row)
        }

        /// Filhos na ordem da coluna escolhida. A varredura já entrega por tamanho, do maior para o menor.
        private func children(_ n: FileNode) -> [FileNode] {
            if sortKey == .size && !ascending { return n.children }
            if let c = sorted[ObjectIdentifier(n)] { return c }
            let c: [FileNode]
            switch sortKey {
            case .name:
                c = n.children.sorted { ($0.name.localizedStandardCompare($1.name) == .orderedAscending) == ascending }
            case .files:
                c = n.children.sorted { ascending ? $0.fileCount < $1.fileCount : $0.fileCount > $1.fileCount }
            case .size, .share:
                c = n.children.reversed()
            }
            sorted[ObjectIdentifier(n)] = c
            return c
        }

        // Dados
        func outlineView(_ v: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
            guard let n = item as? FileNode else { return root == nil ? 0 : 1 }
            return n.children.count
        }
        func outlineView(_ v: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
            guard let n = item as? FileNode else { return root! }
            return children(n)[index]
        }
        func outlineView(_ v: NSOutlineView, isItemExpandable item: Any) -> Bool {
            (item as? FileNode)?.canDrillDown ?? false
        }
        func outlineView(_ v: NSOutlineView, sortDescriptorsDidChange old: [NSSortDescriptor]) {
            guard let d = v.sortDescriptors.first, let key = Column(rawValue: d.key ?? "") else { return }
            sortKey = key
            ascending = d.ascending
            sorted = [:]
            let keep = model.selected
            v.reloadData()
            if let keep { reveal(keep) }
        }

        // Células
        func outlineView(_ v: NSOutlineView, viewFor col: NSTableColumn?, item: Any) -> NSView? {
            guard let n = item as? FileNode, let c = Column(rawValue: col?.identifier.rawValue ?? "") else { return nil }
            func reuse<T: NSView>(_ make: () -> T) -> T {
                if let old = v.makeView(withIdentifier: .init(c.rawValue), owner: nil) as? T { return old }
                let new = make()
                new.identifier = .init(c.rawValue)
                return new
            }
            switch c {
            case .name:
                let cell = reuse { NameCell() }
                cell.set(n)
                return cell
            case .share:
                let cell = reuse { BarCell() }
                let whole = n === root ? n.size : (n.parent?.size ?? n.size)
                cell.set(part: n.size, of: whole)
                return cell
            case .size:
                let cell = reuse { NumberCell() }
                cell.text.stringValue = n.unreadable ? L("no access", "sem acesso") : Fmt.bytes(n.size)
                cell.text.textColor = n.unreadable ? .secondaryLabelColor : .labelColor
                return cell
            case .files:
                let cell = reuse { NumberCell() }
                cell.text.stringValue = n.isDirectory && !n.unreadable ? Fmt.count(n.fileCount) : ""
                cell.text.textColor = .secondaryLabelColor
                return cell
            }
        }

        func outlineView(_ v: NSOutlineView, typeSelectStringFor col: NSTableColumn?, item: Any) -> String? {
            (item as? FileNode)?.name
        }

        // Seleção e ações
        private func node(at row: Int) -> FileNode? {
            guard let outline, row >= 0 else { return nil }
            return outline.item(atRow: row) as? FileNode
        }
        func outlineViewSelectionDidChange(_ n: Notification) {
            let new = node(at: outline?.selectedRow ?? -1)
            // fora do ciclo de desenho do SwiftUI
            Task { @MainActor [model] in if model.selected !== new { model.selected = new } }
        }
        @objc func doubleClicked(_ sender: Any?) {
            guard let outline, let n = node(at: outline.clickedRow) else { return }
            if n.canDrillDown {
                if outline.isItemExpanded(n) { outline.collapseItem(n) } else { outline.expandItem(n) }
            } else if !n.isBlock {
                model.revealInFinder(n)
            }
        }
        func trashSelected() {
            if let n = node(at: outline?.selectedRow ?? -1) { model.confirmTrash(n) }
        }

        // Menu do botão direito
        func menuNeedsUpdate(_ menu: NSMenu) {
            menu.removeAllItems()
            guard let outline, let n = node(at: outline.clickedRow) else { return }
            func add(_ title: String, _ symbol: String, _ action: @escaping () -> Void) {
                let item = ActionItem(title: title, action: action)
                item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
                menu.addItem(item)
            }
            let model = model
            if n.isBlock {
                add(L("What was left out", "O que ficou de fora"), "lock") { model.showProtected = true }
                return
            }
            add(L("Show in Finder", "Mostrar no Finder"), "magnifyingglass") { model.revealInFinder(n) }
            add(L("Open", "Abrir"), "arrow.up.forward.app") { model.openItem(n) }
            if n.canDrillDown {
                add(L("Open in Map", "Abrir no mapa"), "square.grid.3x3.topleft.filled") { model.viewMode = .map; model.open(n) }
            }
            add(L("Copy Path", "Copiar caminho"), "doc.on.doc") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(DiskAccess.logical(n.path), forType: .string)
            }
            if model.canTrash(n) {
                menu.addItem(.separator())
                add(L("Move to Trash…", "Mover para a Lixeira…"), "trash") { model.confirmTrash(n) }
            }
        }
    }
}

// MARK: - Peças AppKit

final class TreeOutlineView: NSOutlineView {
    var onDelete: (() -> Void)?
    override func keyDown(with event: NSEvent) {
        // Delete ou ⌘Delete: pede confirmação antes de mover para a Lixeira
        if event.keyCode == 51 { onDelete?() } else { super.keyDown(with: event) }
    }
}

private final class ActionItem: NSMenuItem {
    private let run: () -> Void
    init(title: String, action: @escaping () -> Void) {
        run = action
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
    }
    required init(coder: NSCoder) { fatalError() }
    @objc private func fire() { run() }
}

private func label(_ align: NSTextAlignment = .left) -> NSTextField {
    let t = NSTextField(labelWithString: "")
    t.alignment = align
    t.lineBreakMode = .byTruncatingMiddle
    t.translatesAutoresizingMaskIntoConstraints = false
    t.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    return t
}

private final class NameCell: NSTableCellView {
    private let icon = NSImageView()
    private let name = label()

    init() {
        super.init(frame: .zero)
        icon.translatesAutoresizingMaskIntoConstraints = false
        addSubview(icon)
        addSubview(name)
        textField = name
        imageView = icon
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 16),
            icon.heightAnchor.constraint(equalToConstant: 16),
            name.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 6),
            name.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            name.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }

    func set(_ n: FileNode) {
        name.stringValue = n.name
        toolTip = n.note ?? n.name
        icon.image = Self.image(for: n)
    }

    @MainActor private static var byType: [String: NSImage] = [:]

    /// Ícone pelo tipo, sem abrir o arquivo. Só pacotes (como apps) usam o ícone próprio.
    private static func image(for n: FileNode) -> NSImage? {
        if n.isBlock || n.unreadable { return NSImage(systemSymbolName: "lock.fill", accessibilityDescription: nil) }
        if n.isPackage { return NSWorkspace.shared.icon(forFile: n.path) }
        let ext = n.isDirectory ? "/" : (n.name as NSString).pathExtension.lowercased()
        if let i = byType[ext] { return i }
        let i = NSWorkspace.shared.icon(for: n.isDirectory ? .folder : (UTType(filenameExtension: ext) ?? .data))
        byType[ext] = i
        return i
    }
}

private final class NumberCell: NSTableCellView {
    let text = label(.right)
    init() {
        super.init(frame: .zero)
        text.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        addSubview(text)
        textField = text
        NSLayoutConstraint.activate([
            text.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            text.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            text.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }
}

/// Barra preenchida com a porcentagem escrita por cima.
private final class BarCell: NSTableCellView {
    private var fraction: CGFloat = 0
    private var caption = ""

    func set(part: Int64, of whole: Int64) {
        fraction = whole > 0 ? min(1, CGFloat(Double(part) / Double(whole))) : 0
        caption = part > 0 ? Fmt.percent(part, of: whole) : ""
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        setAccessibilityValue(caption)
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        let r = bounds.insetBy(dx: 2, dy: 3)
        guard r.width > 0, !caption.isEmpty else { return }
        NSColor.quaternaryLabelColor.setFill()
        NSBezierPath(roundedRect: r, xRadius: 2, yRadius: 2).fill()
        var fill = r
        fill.size.width = max(1, r.width * fraction)
        NSColor.controlAccentColor.withAlphaComponent(0.6).setFill()
        NSBezierPath(roundedRect: fill, xRadius: 2, yRadius: 2).fill()
        let s = NSAttributedString(string: caption, attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium),
            .foregroundColor: NSColor.labelColor,
        ])
        let size = s.size()
        s.draw(at: NSPoint(x: r.maxX - size.width - 5, y: r.midY - size.height / 2))
    }
}
