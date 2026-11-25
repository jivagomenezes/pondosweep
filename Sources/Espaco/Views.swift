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
                .navigationSplitViewColumnWidth(min: 210, ideal: 230, max: 280)
        } detail: {
            DetailView()
                .inspector(isPresented: $showInspector) {
                    InspectorView()
                        .inspectorColumnWidth(min: 300, ideal: 360, max: 460)
                }
        }
        .toolbar(removing: .title)
        .toolbar {
            ToolbarItemGroup(placement: .navigation) {
                Button { model.goUp() } label: { Image(systemName: "chevron.left") }
                    .help("Voltar para a pasta de cima")
                    .disabled(model.current?.parent == nil)
            }
            ToolbarItem(placement: .principal) {
                BreadcrumbView()
            }
            ToolbarItemGroup(placement: .primaryAction) {
                if model.state == .scanning {
                    Button("Parar", systemImage: "stop.fill") { model.cancelScan() }
                } else {
                    Button("Analisar de novo", systemImage: "arrow.clockwise") { model.rescan() }
                        .disabled(model.location == nil)
                }
                Button("Detalhes", systemImage: "sidebar.trailing") { showInspector.toggle() }
            }
        }
        .confirmationDialog(
            "Mover para a Lixeira?",
            isPresented: Binding(get: { model.pendingTrash != nil }, set: { if !$0 { model.pendingTrash = nil } }),
            presenting: model.pendingTrash
        ) { node in
            Button("Mover “\(node.name)” para a Lixeira", role: .destructive) { model.performTrash() }
            Button("Cancelar", role: .cancel) { model.pendingTrash = nil }
        } message: { node in
            Text("\(Fmt.bytes(node.size)) · \(node.path)\n\nVocê pode recuperar pela Lixeira até esvaziá-la.")
        }
        .alert("Algo deu errado",
               isPresented: Binding(get: { model.lastError != nil }, set: { if !$0 { model.lastError = nil } })) {
            Button("OK") { model.lastError = nil }
        } message: {
            Text(model.lastError ?? "")
        }
    }
}

// MARK: - Barra lateral

struct SidebarView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        List {
            Section("Analisar") {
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
                    Label("Escolher pasta…", systemImage: "folder.badge.plus")
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .padding(.vertical, 3)
            }
            Section("Opções") {
                Toggle(isOn: $model.options.includeCloudStorage) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Incluir Google Drive e OneDrive")
                        Text("Mais lento; só conta o que está baixado")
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
                    Text("\(Fmt.bytes(v.used)) usados").font(.caption)
                    Spacer()
                    Text("\(Fmt.bytes(v.available)) livres").font(.caption.weight(.semibold))
                        .foregroundStyle(v.available < v.total / 10 ? .red : .green)
                }
                .foregroundStyle(.secondary)
            }
            .padding(12)
            .glassEffect(.regular, in: .rect(cornerRadius: 16))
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
                .padding(.horizontal, 10)
            }
            .frame(maxWidth: 520)
        } else {
            Text("Espaço").font(.headline)
        }
    }
}

// MARK: - Área central

struct DetailView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ZStack {
            BackdropView()
            switch model.state {
            case .idle:
                WelcomeView()
            case .scanning:
                ScanningView()
            case .done:
                if let cur = model.current {
                    VStack(spacing: 14) {
                        SummaryStrip(node: cur)
                        if model.unreadableCount > 0 && model.location?.id == "mac" {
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
                Text("O que está ocupando seu Mac?")
                    .font(.largeTitle.weight(.semibold))
                Text("Escolha um lugar para analisar. Nada é apagado sem você confirmar.")
                    .foregroundStyle(.secondary)
            }
            if let v = model.volume {
                VStack(spacing: 8) {
                    CapacityBar(used: v.used, total: v.total).frame(width: 360, height: 10)
                    Text("\(Fmt.bytes(v.used)) usados de \(Fmt.bytes(v.total)) · \(Fmt.bytes(v.available)) livres")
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
            Button("Escolher outra pasta…", systemImage: "folder") { model.chooseFolder() }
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
            Text("Analisando \(model.location?.title ?? "")…")
                .font(.title2.weight(.semibold))
            HStack(spacing: 28) {
                StatView(value: Fmt.count(model.scannedFiles), label: "arquivos")
                StatView(value: Fmt.bytes(model.scannedBytes), label: "contados")
                TimelineView(.periodic(from: .now, by: 1)) { _ in
                    StatView(value: "\(Int(Date().timeIntervalSince(model.scanStarted)))s", label: "tempo")
                }
            }
            Text(model.currentPath)
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: 520)
            Button("Parar", role: .cancel) { model.cancelScan() }
                .buttonStyle(.glass)
        }
        .padding(36)
        .glassEffect(.regular, in: .rect(cornerRadius: 28))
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

struct AccessBanner: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "lock.shield").foregroundStyle(.orange)
            Text("\(model.unreadableCount) pastas não puderam ser lidas. Para ver tudo, dê **Acesso Total ao Disco** ao Espaço e analise de novo.")
                .font(.callout)
            Spacer()
            Button("Abrir Ajustes") { model.openFullDiskAccessSettings() }
                .buttonStyle(.glass)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .glassEffect(.regular.tint(.orange.opacity(0.15)), in: .rect(cornerRadius: 14))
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
                    Text("\(Fmt.count(node.fileCount)) arquivos").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if model.location?.id == "mac", node === model.root, let v = model.volume {
                    let hidden = max(0, v.used - node.size)
                    VStack(alignment: .trailing, spacing: 1) {
                        Text("\(Fmt.bytes(hidden)) fora da análise").font(.callout.weight(.semibold))
                        Text("macOS, snapshots e pastas sem acesso").font(.caption).foregroundStyle(.secondary)
                    }
                    .help("Diferença entre o espaço usado no disco e o que o app conseguiu ler: sistema, snapshots locais do Time Machine, memória virtual e pastas protegidas.")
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
                    ForEach(cats.prefix(9), id: \.0) { c, s in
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
                Text("Pastas").tag(0)
                Text("Maiores arquivos").tag(1)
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
                ContentUnavailableView("Nada analisado ainda", systemImage: "chart.bar.doc.horizontal",
                                       description: Text("Escolha um lugar na barra lateral."))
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
                Image(nsImage: NSWorkspace.shared.icon(forFile: node.path))
                    .resizable().frame(width: 40, height: 40)
                VStack(alignment: .leading, spacing: 2) {
                    Text(node.name).font(.headline).lineLimit(2)
                    Text(node.path).font(.caption2).foregroundStyle(.secondary)
                        .lineLimit(2).truncationMode(.middle).textSelection(.enabled)
                }
            }
            HStack {
                Label(Fmt.bytes(node.size), systemImage: "scalemass").font(.callout.weight(.semibold))
                if let p = node.parent {
                    Text("· \(Fmt.percent(node.size, of: p.size)) de \(p.name)")
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
            }
            if node.isDirectory {
                Text("\(Fmt.count(node.fileCount)) arquivos\(node.unreadable ? " · sem permissão de leitura" : "")")
                    .font(.caption).foregroundStyle(.secondary)
            }
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    if node.canDrillDown {
                        Button("Abrir", systemImage: "arrow.down.right.circle") { model.open(node) }
                    }
                    Button("Finder", systemImage: "magnifyingglass") { model.revealInFinder(node) }
                    Spacer()
                    if model.canTrash(node) {
                        Button("Lixeira", systemImage: "trash", role: .destructive) { model.confirmTrash(node) }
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
        if p == base { return "nesta pasta" }
        return p.hasPrefix(base + "/") ? String(p.dropFirst(base.count + 1)) : p
    }
}

struct ItemActions: View {
    @Environment(AppModel.self) private var model
    let node: FileNode

    var body: some View {
        if node.canDrillDown {
            Button("Abrir no mapa", systemImage: "arrow.down.right.circle") { model.open(node) }
        }
        Button("Mostrar no Finder", systemImage: "magnifyingglass") { model.revealInFinder(node) }
        Button("Abrir", systemImage: "arrow.up.forward.app") { model.openItem(node) }
        Button("Copiar caminho", systemImage: "doc.on.doc") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(node.path, forType: .string)
        }
        if model.canTrash(node) {
            Divider()
            Button("Mover para a Lixeira…", systemImage: "trash", role: .destructive) { model.confirmTrash(node) }
        }
    }
}
