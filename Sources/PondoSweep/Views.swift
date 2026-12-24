import AppKit
import SwiftUI

// MARK: - Janela principal

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @State private var showInspector = true

    var body: some View {
        @Bindable var model = model
        NavigationSplitView {
            SidebarView()
                .stableColumn(minWidth: 200)
                .navigationSplitViewColumnWidth(min: 210, ideal: 230, max: 280)
        } detail: {
            DetailView()
                .stableColumn(minWidth: 380)
                .inspector(isPresented: Binding(get: { showInspector && model.viewMode == .map }, set: { showInspector = $0 })) {
                    InspectorView()
                        .stableColumn(minWidth: 280)
                        .inspectorColumnWidth(min: 300, ideal: 360, max: 460)
                }
        }
        .task { model.resumeFromLaunchArguments() }
        .sheet(isPresented: $model.showProtected) { ProtectedAreasView() }
        .sheet(isPresented: $model.showAccessInfo) { AccessInfoView() }
        .toolbar(removing: .title)
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button { model.goUp() } label: { Image(systemName: "chevron.left") }
                    .help(L("Go to the enclosing folder", "Voltar para a pasta de cima"))
                    .disabled(model.current?.parent == nil || model.viewMode == .classic)
            }
            ToolbarItem(placement: .principal) {
                if model.viewMode == .map { BreadcrumbView() } else { ToolbarTitle(model.root?.name ?? "PondoSweep") }
            }
            ToolbarItem(placement: .primaryAction) {
                Picker(L("View", "Visualização"), selection: $model.viewMode) {
                    ForEach(ViewMode.allCases) { Label($0.label, systemImage: $0.symbol).tag($0) }
                }
                .pickerStyle(.segmented)
                .help(L("Map (⌘1) or Classic tree (⌘2)", "Mapa (⌘1) ou árvore clássica (⌘2)"))
            }
            ToolbarItemGroup(placement: .primaryAction) {
                if model.state == .scanning {
                    Button(L("Stop", "Parar"), systemImage: "stop.fill") { model.cancelScan() }
                } else {
                    Button(L("Analyze Again", "Analisar de novo"), systemImage: "arrow.clockwise") { model.rescan() }
                        .disabled(model.location == nil)
                }
                Button(L("Details", "Detalhes"), systemImage: "sidebar.trailing") { showInspector.toggle() }
                    .disabled(model.viewMode == .classic)
            }
        }
        .confirmationDialog(
            L("Move to Trash?", "Mover para a Lixeira?"),
            isPresented: Binding(get: { model.pendingTrash != nil }, set: { if !$0 { model.pendingTrash = nil } }),
            presenting: model.pendingTrash
        ) { node in
            Button(L("Move “\(node.name)” to Trash", "Mover “\(node.name)” para a Lixeira"), role: .destructive) { model.performTrash() }
            Button(L("Cancel", "Cancelar"), role: .cancel) { model.pendingTrash = nil }
        } message: { node in
            Text(L("\(Fmt.bytes(node.size)) · \(node.path)\n\nYou can restore it from the Trash until you empty it.", "\(Fmt.bytes(node.size)) · \(node.path)\n\nVocê pode recuperar pela Lixeira até esvaziá-la."))
        }
        .alert(L("Something went wrong", "Algo deu errado"),
               isPresented: Binding(get: { model.lastError != nil }, set: { if !$0 { model.lastError = nil } })) {
            Button("OK") { model.lastError = nil }
        } message: {
            Text(model.lastError ?? "")
        }
    }
}

extension View {
    /// Tamanho mínimo fixo para uma coluna da janela, qualquer que seja o conteúdo.
    /// Sem isso, trocar o conteúdo durante o redesenho muda o mínimo da coluna, o AppKit
    /// refaz as restrições da janela em laço e encerra o app (NSGenericException).
    func stableColumn(minWidth: CGFloat) -> some View {
        frame(minWidth: minWidth, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
    }
}

// MARK: - Barra lateral

struct SidebarView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        List {
            Section(L("Analyze", "Analisar")) {
                ForEach(ScanLocation.presets) { loc in
                    Button {
                        model.scan(loc)
                    } label: {
                        Label(loc.title, systemImage: loc.symbol)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .padding(.vertical, 3)
                    .listRowBackground(
                        model.location?.id == loc.id
                            ? RoundedRectangle(cornerRadius: 8).fill(Color.accentColor.opacity(0.18)).padding(.horizontal, 6)
                            : nil
                    )
                }
                Button {
                    model.chooseFolder()
                } label: {
                    Label(L("Choose Folder…", "Escolher pasta…"), systemImage: "folder.badge.plus")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .padding(.vertical, 3)
            }
            Section(L("Transparency", "Transparência")) {
                Button { model.showAccessInfo = true } label: {
                    Label(L("What It Accesses", "O que ele acessa"), systemImage: "hand.raised")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .padding(.vertical, 3)
            }
            Section(L("Options", "Opções")) {
                Toggle(isOn: $model.options.includeCloudStorage) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L("Include Google Drive & OneDrive", "Incluir Google Drive e OneDrive"))
                        Text(L("Slower; only counts downloaded files", "Mais lento; só conta o que está baixado"))
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }
                .toggleStyle(.switch)
                .controlSize(.mini)
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom) {
            DiskCard()
                .padding(12)
        }
    }
}

struct DiskCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let v = model.volume {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: "internaldrive.fill").foregroundStyle(.secondary)
                    Text(v.name).font(.callout.weight(.semibold))
                    Spacer()
                }
                CapacityBar(used: v.used, total: v.total)
                    .frame(height: 8)
                HStack {
                    Text(L("\(Fmt.bytes(v.used)) used", "\(Fmt.bytes(v.used)) usados")).font(.caption)
                    Spacer()
                    Text(L("\(Fmt.bytes(v.available)) free", "\(Fmt.bytes(v.available)) livres")).font(.caption.weight(.semibold))
                        .foregroundStyle(v.available < v.total / 10 ? .red : .green)
                }
                .foregroundStyle(.secondary)
            }
            .padding(12)
            .card(16)
        }
    }
}

struct CapacityBar: View {
    let used: Int64
    let total: Int64

    var body: some View {
        GeometryReader { g in
            let f = total > 0 ? CGFloat(Double(used) / Double(total)) : 0
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                Capsule()
                    .fill(LinearGradient(colors: f > 0.9 ? [.orange, .red] : [.blue, .purple],
                                         startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(6, g.size.width * f))
            }
        }
    }
}

// MARK: - Migalhas (caminho)

/// Título com respiro dentro da cápsula da barra. Cresce com o nome e corta no meio se for longo demais.
struct ToolbarTitle: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text)
            .font(.headline)
            .lineLimit(1)
            .truncationMode(.middle)
            .padding(.horizontal, 16)
            .frame(minWidth: 110, maxWidth: 420)
            .help(text)
    }
}

struct BreadcrumbView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if let cur = model.current {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 2) {
                    ForEach(Array(cur.ancestry.enumerated()), id: \.offset) { i, n in
                        if i > 0 {
                            Image(systemName: "chevron.compact.right").foregroundStyle(.tertiary)
                        }
                        Button(n.name) { model.open(n) }
                            .buttonStyle(.plain)
                            .font(.callout.weight(n === cur ? .semibold : .regular))
                            .foregroundStyle(n === cur ? .primary : .secondary)
                            .lineLimit(1)
                    }
                }
                .padding(.horizontal, 16)
            }
            .frame(maxWidth: 520)
        } else {
            ToolbarTitle("PondoSweep")
        }
    }
}

// MARK: - Área central

struct DetailView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ZStack {
            if model.viewMode == .map { BackdropView() }
            switch model.state {
            case .idle:
                WelcomeView()
            case .needsAccess:
                AccessGateView()
            case .scanning:
                ScanningView()
            case .done:
                if model.viewMode == .classic, let root = model.root {
                    ClassicView(root: root)
                } else if let cur = model.current {
                    VStack(spacing: 14) {
                        SummaryStrip(node: cur)
                        if model.isPartial {
                            AccessBanner()
                        }
                        TreemapView(node: cur)
                            .id(ObjectIdentifier(cur))
                            .transition(.opacity.combined(with: .scale(scale: 0.98)))
                    }
                    .padding(16)
                }
            }
        }
    }
}

struct BackdropView: View {
    var body: some View {
        LinearGradient(colors: [Color(hue: 0.62, saturation: 0.25, brightness: 0.22),
                                Color(hue: 0.78, saturation: 0.25, brightness: 0.16)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
            .overlay {
                RadialGradient(colors: [Color.blue.opacity(0.25), .clear], center: .topLeading,
                               startRadius: 0, endRadius: 600)
            }
            .overlay {
                RadialGradient(colors: [Color.purple.opacity(0.22), .clear], center: .bottomTrailing,
                               startRadius: 0, endRadius: 700)
            }
            .ignoresSafeArea()
    }
}

struct WelcomeView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 22) {
            Image(systemName: "square.grid.3x3.topleft.filled")
                .font(.system(size: 54, weight: .light))
                .foregroundStyle(LinearGradient(colors: [.cyan, .purple], startPoint: .top, endPoint: .bottom))
            VStack(spacing: 6) {
                Text(L("What’s taking up space on your Mac?", "O que está ocupando seu Mac?"))
                    .font(.largeTitle.weight(.semibold))
                Text(L("Pick a place to analyze. Nothing is deleted without your confirmation.", "Escolha um lugar para analisar. Nada é apagado sem você confirmar."))
                    .foregroundStyle(.secondary)
            }
            if let v = model.volume {
                VStack(spacing: 8) {
                    CapacityBar(used: v.used, total: v.total).frame(width: 360, height: 10)
                    Text(L("\(Fmt.bytes(v.used)) used of \(Fmt.bytes(v.total)) · \(Fmt.bytes(v.available)) free", "\(Fmt.bytes(v.used)) usados de \(Fmt.bytes(v.total)) · \(Fmt.bytes(v.available)) livres"))
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            GlassEffectContainer(spacing: 12) {
                HStack(spacing: 12) {
                    ForEach(ScanLocation.presets.prefix(4)) { loc in
                        Button {
                            model.scan(loc)
                        } label: {
                            VStack(spacing: 8) {
                                Image(systemName: loc.symbol).font(.title2)
                                Text(loc.title).font(.callout.weight(.medium))
                            }
                            .frame(width: 118, height: 82)
                        }
                        .buttonStyle(.glass)
                    }
                }
            }
            Button(L("Choose Another Folder…", "Escolher outra pasta…"), systemImage: "folder") { model.chooseFolder() }
                .buttonStyle(.glass)
        }
        .padding(40)
    }
}

struct ScanningView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 18) {
            ProgressView().controlSize(.large)
            Text(L("Analyzing \(model.location?.title ?? "")…", "Analisando \(model.location?.title ?? "")…"))
                .font(.title2.weight(.semibold))
            HStack(spacing: 28) {
                StatView(value: Fmt.count(model.scannedFiles), label: L("files", "arquivos"))
                StatView(value: Fmt.bytes(model.scannedBytes), label: L("counted", "contados"))
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    StatView(value: "\(Int(Date().timeIntervalSince(model.scanStarted)))s", label: L("time", "tempo"))
                }
            }
            Text(model.currentPath)
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: 520)
            Button(L("Stop", "Parar"), role: .cancel) { model.cancelScan() }
                .buttonStyle(.glass)
        }
        .padding(36)
        .card(28)
        .padding(40)
    }
}

struct StatView: View {
    let value: String
    let label: String
    var body: some View {
        VStack(spacing: 2) {
            Text(value).font(.title3.weight(.semibold).monospacedDigit())
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
    }
}

/// Faixa com o total da pasta e a divisão por tipo de arquivo.
struct SummaryStrip: View {
    @Environment(AppModel.self) private var model
    let node: FileNode

    var body: some View {
        let _ = model.treeVersion
        let cats = node.categorySizes.isEmpty ? [] : FileCategory.allCases
            .map { ($0, node.categorySizes[$0.rawValue]) }
            .filter { $0.1 > 0 }
            .sorted { $0.1 > $1.1 }
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(Fmt.bytes(node.size)).font(.system(size: 30, weight: .bold, design: .rounded))
                VStack(alignment: .leading, spacing: 1) {
                    Text(node.name).font(.headline).lineLimit(1)
                    Text(L("\(Fmt.count(node.fileCount)) files", "\(Fmt.count(node.fileCount)) arquivos")).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if node === model.root, !model.lockedAreas.isEmpty {
                    Button(L("\(model.lockedAreas.count) protected areas", "\(model.lockedAreas.count) áreas protegidas"), systemImage: "lock.shield") {
                        model.showProtected = true
                    }
                    .buttonStyle(.glass)
                    .help(L("See which folders were left out and why", "Ver quais pastas ficaram de fora e por quê"))
                }
            }
            GeometryReader { g in
                HStack(spacing: 2) {
                    ForEach(cats, id: \.0) { c, s in
                        let w = node.size > 0 ? g.size.width * CGFloat(Double(s) / Double(node.size)) : 0
                        if w >= 1 {
                            Rectangle().fill(c.color.gradient).frame(width: max(1, w - 2))
                                .help("\(c.label): \(Fmt.bytes(s))")
                        }
                    }
                }
                .clipShape(Capsule())
            }
            .frame(height: 10)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 14) {
                    ForEach(cats.prefix(10), id: \.0) { c, s in
                        HStack(spacing: 5) {
                            Circle().fill(c.color).frame(width: 8, height: 8)
                            Text(c.label).font(.caption)
                            Text(Fmt.bytes(s)).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .padding(16)
        .glassEffect(.regular, in: .rect(cornerRadius: 18))
    }
}

// MARK: - Painel da direita

struct InspectorView: View {
    @Environment(AppModel.self) private var model
    @State private var tab = 0

    var body: some View {
        VStack(spacing: 12) {
            if let n = model.selected ?? model.hovered {
                SelectionCard(node: n)
            }
            Picker("", selection: $tab) {
                Text(L("Folders", "Pastas")).tag(0)
                Text(L("Largest Files", "Maiores arquivos")).tag(1)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 12)

            if let cur = model.current {
                if tab == 0 {
                    FolderTreeList(node: cur)
                } else {
                    LargestFilesList(node: cur)
                }
            } else {
                ContentUnavailableView(L("Nothing analyzed yet", "Nada analisado ainda"), systemImage: "chart.bar.doc.horizontal",
                                       description: Text(L("Pick a place in the sidebar.", "Escolha um lugar na barra lateral.")))
            }
        }
        .padding(.top, 10)
    }
}

struct SelectionCard: View {
    @Environment(AppModel.self) private var model
    let node: FileNode

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                if node.isBlock {
                    Image(systemName: node.category.symbol).font(.title)
                        .foregroundStyle(node.category.color).frame(width: 40, height: 40)
                } else {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: node.path))
                        .resizable().frame(width: 40, height: 40)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(node.name).font(.headline).lineLimit(2)
                    if let note = node.note {
                        Text(note).font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text(DiskAccess.logical(node.path)).font(.caption2).foregroundStyle(.secondary)
                            .lineLimit(2).truncationMode(.middle).textSelection(.enabled)
                    }
                }
            }
            HStack {
                Label(Fmt.bytes(node.size), systemImage: "scalemass").font(.callout.weight(.semibold))
                if let p = node.parent {
                    Text(L("· \(Fmt.percent(node.size, of: p.size)) of \(p.name)", "· \(Fmt.percent(node.size, of: p.size)) de \(p.name)"))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
            }
            if node.isDirectory {
                Text(L("\(Fmt.count(node.fileCount)) files", "\(Fmt.count(node.fileCount)) arquivos") + (node.unreadable ? L(" · no read permission", " · sem permissão de leitura") : ""))
                    .font(.caption).foregroundStyle(.secondary)
            }
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    if node.canDrillDown {
                        Button(L("Open", "Abrir"), systemImage: "arrow.down.right.circle") { model.open(node) }
                    }
                    if node.isBlock {
                        Button(L("What was left out", "O que ficou de fora"), systemImage: "lock.shield") { model.showProtected = true }
                    } else {
                        Button("Finder", systemImage: "magnifyingglass") { model.revealInFinder(node) }
                    }
                    Spacer()
                    if model.canTrash(node) {
                        Button(L("Trash", "Lixeira"), systemImage: "trash", role: .destructive) { model.confirmTrash(node) }
                            .tint(.red)
                    }
                }
                .buttonStyle(.glass)
                .controlSize(.small)
            }
        }
        .padding(14)
        .glassEffect(.regular, in: .rect(cornerRadius: 18))
        .padding(.horizontal, 12)
    }
}

struct SizeRow: View {
    let node: FileNode
    let total: Int64

    var body: some View {
        HStack(spacing: 8) {
            Group {
                if node.isPackage {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: node.path)).resizable()
                } else {
                    Image(systemName: node.isDirectory ? "folder.fill" : node.category.symbol)
                        .foregroundStyle(node.category.color)
                }
            }
            .frame(width: 18, height: 18)
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(node.name).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 6)
                    Text(Fmt.bytes(node.size)).monospacedDigit().foregroundStyle(.secondary)
                }
                .font(.callout)
                GeometryReader { g in
                    let f = total > 0 ? CGFloat(Double(node.size) / Double(total)) : 0
                    ZStack(alignment: .leading) {
                        Capsule().fill(.quaternary)
                        Capsule().fill(node.category.color.gradient).frame(width: max(2, g.size.width * f))
                    }
                }
                .frame(height: 4)
            }
            Text(Fmt.percent(node.size, of: total))
                .font(.caption2.monospacedDigit()).foregroundStyle(.tertiary)
                .frame(width: 42, alignment: .trailing)
        }
        .padding(.vertical, 2)
    }
}

/// Lista em árvore com barras de proporção (estilo TreeSize).
struct FolderTreeList: View {
    @Environment(AppModel.self) private var model
    let node: FileNode

    var body: some View {
        @Bindable var model = model
        let _ = model.treeVersion
        List(node.children.filter { $0.size > 0 }, children: \.childrenOrNil, selection: $model.selected) { child in
            SizeRow(node: child, total: node.size)
                .tag(child)
                .contextMenu { ItemActions(node: child) }
                .onTapGesture(count: 2) { model.open(child) }
                .simultaneousGesture(TapGesture().onEnded { model.selected = child })
        }
        .listStyle(.inset)
        .scrollContentBackground(.hidden)
    }
}

struct LargestFilesList: View {
    @Environment(AppModel.self) private var model
    let node: FileNode
    @State private var files: [FileNode] = []
    @State private var loading = true

    var body: some View {
        @Bindable var model = model
        Group {
            if loading {
                ProgressView().frame(maxHeight: .infinity)
            } else {
                List(files, selection: $model.selected) { f in
                    VStack(alignment: .leading, spacing: 2) {
                        SizeRow(node: f, total: files.first?.size ?? 1)
                        Text(f.parent.map { relativePath($0) } ?? "")
                            .font(.caption2).foregroundStyle(.tertiary).lineLimit(1).truncationMode(.head)
                            .padding(.leading, 24)
                    }
                    .tag(f)
                    .contextMenu { ItemActions(node: f) }
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
            }
        }
        .task(id: "\(ObjectIdentifier(node).hashValue)-\(model.treeVersion)") {
            loading = true
            let n = node
            files = await Task.detached { n.largestFiles(limit: 150) }.value
            loading = false
        }
    }

    private func relativePath(_ dir: FileNode) -> String {
        let base = node.path
        let p = dir.path
        if p == base { return L("in this folder", "nesta pasta") }
        return p.hasPrefix(base + "/") ? String(p.dropFirst(base.count + 1)) : p
    }
}

struct ItemActions: View {
    @Environment(AppModel.self) private var model
    let node: FileNode

    var body: some View {
        if node.canDrillDown {
            Button(L("Open in Map", "Abrir no mapa"), systemImage: "arrow.down.right.circle") { model.open(node) }
        }
        if node.isBlock {
            Button(L("What was left out", "O que ficou de fora"), systemImage: "lock.shield") { model.showProtected = true }
        } else {
            fileActions
        }
    }

    @ViewBuilder private var fileActions: some View {
        Button(L("Show in Finder", "Mostrar no Finder"), systemImage: "magnifyingglass") { model.revealInFinder(node) }
        Button(L("Open", "Abrir"), systemImage: "arrow.up.forward.app") { model.openItem(node) }
        Button(L("Copy Path", "Copiar caminho"), systemImage: "doc.on.doc") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(node.path, forType: .string)
        }
        if model.canTrash(node) {
            Divider()
            Button(L("Move to Trash…", "Mover para a Lixeira…"), systemImage: "trash", role: .destructive) { model.confirmTrash(node) }
        }
    }
}
