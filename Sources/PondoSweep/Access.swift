import AppKit
import SwiftUI

// MARK: - Acesso Total ao Disco

enum DiskAccess {
    static let dataPrefix = "/System/Volumes/Data"

    /// Caminho como o usuário conhece ("/Users/…"), mesmo quando a varredura parte do volume Data.
    static func logical(_ path: String) -> String {
        path.hasPrefix(dataPrefix + "/") ? String(path.dropFirst(dataPrefix.count)) : path
    }

    /// Pastas que só abrem com Acesso Total ao Disco. Tentar abrir não gera pergunta na tela e faz o app
    /// aparecer na lista dos Ajustes. São várias porque o lugar delas muda entre versões do macOS
    /// (o TCC.db, sonda clássica, não existe mais no macOS 27). Nada é lido.
    private static let probes = ["Library/Safari", "Library/Messages", "Library/Mail",
                                 "Library/Application Support/CallHistoryDB",
                                 "Library/Application Support/com.apple.TCC/TCC.db"]

    static var hasFull: Bool {
        probes.contains { rel in
            let fd = Darwin.open(NSHomeDirectory() + "/" + rel, O_RDONLY)
            guard fd >= 0 else { return false }
            Darwin.close(fd)
            return true
        }
    }

    /// Pastas de outros apps: o macOS pode perguntar uma vez para CADA app instalado.
    private static let perAppFolders: [String] = ["Containers", "Group Containers", "Daemon Containers"]
        .map { NSHomeDirectory() + "/Library/" + $0 }

    /// Pastas que geram pergunta (ou negação silenciosa) quando o app não tem Acesso Total.
    static let guarded: Set<String> = {
        let home = NSHomeDirectory()
        let rel = ["Desktop", "Documents", "Downloads", ".Trash", "Music/Music", "Movies/TV",
                   "Library/Mobile Documents", "Library/CloudStorage", "Library/Mail", "Library/Messages",
                   "Library/Safari", "Library/Calendars", "Library/Reminders",
                   "Library/Application Support/AddressBook"]
        return Set(rel.map { home + "/" + $0 } + perAppFolders)
    }()

    static func isGuarded(_ path: String) -> Bool {
        let p = logical(path)
        return guarded.contains(p) || p.hasSuffix(".photoslibrary")
    }

    /// Analisar este lugar sem Acesso Total deixaria áreas de fora ou encheria a tela de perguntas?
    static func isNeeded(for path: String) -> Bool {
        if path == "/" || path == dataPrefix { return true }
        let p = logical(path)
        if perAppFolders.contains(p) { return true }
        return guarded.contains { $0.hasPrefix(p + "/") }
    }
}

enum LockReason: Int, CaseIterable, Identifiable, Sendable {
    case fullDisk, admin, system, cloud
    var id: Int { rawValue }

    var title: String {
        switch self {
        case .fullDisk: L("Unlocked by Full Disk Access", "Liberadas com o Acesso Total ao Disco")
        case .admin: L("Administrator only", "Só do administrador do sistema")
        case .system: L("Locked by macOS itself", "Trancadas pelo próprio macOS")
        case .cloud: L("Cloud drives (option turned off)", "Nuvem (opção desligada)")
        }
    }

    var explanation: String {
        switch self {
        case .fullDisk: L("Your documents, iCloud, Mail, Messages, Photos and the data of every app. A single switch in System Settings opens them all.",
                          "Seus documentos, iCloud, Mail, Mensagens, Fotos e os dados de cada app. Uma única chave nos Ajustes abre todas.")
        case .admin: L("Service folders owned by the system’s root user: search index, logs, databases. No regular app can list them, even with Full Disk Access.",
                       "Pastas de serviços que pertencem ao usuário root: índice de busca, registros, bancos de dados. Nenhum app comum consegue listar, nem com Acesso Total.")
        case .system: L("Vaults protected by System Integrity Protection. Not even an administrator opens them, and they shouldn’t be cleaned by hand.",
                        "Cofres da Proteção de Integridade do Sistema. Nem o administrador abre, e não devem ser limpos à mão.")
        case .cloud: L("Google Drive, OneDrive and similar. Turn on the option in the sidebar to include what is downloaded.",
                       "Google Drive, OneDrive e parecidos. Ligue a opção na barra lateral para incluir o que está baixado.")
        }
    }

    var symbol: String {
        switch self {
        case .fullDisk: "lock.open"
        case .admin: "person.badge.key"
        case .system: "lock.shield"
        case .cloud: "cloud"
        }
    }
}

struct LockedArea: Identifiable, Hashable, Sendable {
    let path: String
    let reason: LockReason
    var id: String { path }
}

// MARK: - Divisão real do disco (volumes APFS)

/// O que o próprio APFS diz que está ocupado, inclusive o que nenhum app consegue listar.
struct DiskBreakdown: Sendable {
    var total: Int64
    var free: Int64
    var data: Int64        // volume Data: tudo que é seu + pastas de serviço + snapshots
    var vm: Int64          // swap e imagem de hibernação
    var snapshotCount: Int
    var used: Int64 { max(0, total - free) }
    var system: Int64 { max(0, used - data - vm) }   // macOS, Preboot, Recovery e reservas

    static func load() -> DiskBreakdown? {
        guard let info = diskutil(["info", "-plist", "/"]),
              let ref = info["APFSContainerReference"] as? String,
              let list = diskutil(["apfs", "list", "-plist", ref]),
              let container = (list["Containers"] as? [[String: Any]])?.first,
              let total = (container["CapacityCeiling"] as? NSNumber)?.int64Value,
              let free = (container["CapacityFree"] as? NSNumber)?.int64Value,
              let volumes = container["Volumes"] as? [[String: Any]] else { return nil }
        func inUse(_ role: String) -> Int64 {
            volumes.filter { ($0["Roles"] as? [String])?.contains(role) == true }
                .reduce(0) { $0 + (($1["CapacityInUse"] as? NSNumber)?.int64Value ?? 0) }
        }
        let snaps = diskutil(["apfs", "listSnapshots", "-plist", DiskAccess.dataPrefix])?["Snapshots"] as? [Any]
        return DiskBreakdown(total: total, free: free, data: inUse("Data"), vm: inUse("VM"),
                             snapshotCount: snaps?.count ?? 0)
    }

    private static func diskutil(_ args: [String]) -> [String: Any]? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/diskutil")
        p.arguments = args
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any]
    }

    /// Acrescenta ao mapa do Mac inteiro os blocos que não são arquivos listáveis,
    /// para o total bater com o espaço ocupado de verdade.
    func addBlocks(to root: FileNode) {
        let hidden = max(0, data - root.size)
        let blocks: [(String, Int64, String)] = [
            (L("Protected areas & snapshots", "Áreas protegidas e snapshots"), hidden,
             L("Space in use that the app can’t list: system service folders and local Time Machine snapshots (\(snapshotCount) right now). macOS deletes snapshots on its own when space runs low.",
               "Espaço ocupado que o app não consegue listar: pastas de serviço do sistema e snapshots locais do Time Machine (\(snapshotCount) agora). O macOS apaga os snapshots sozinho quando falta espaço.")),
            ("macOS", system,
             L("The operating system, its startup files and recovery. It can’t be reduced.",
               "O sistema operacional, os arquivos de inicialização e a recuperação. Não dá para reduzir.")),
            (L("Virtual memory (swap)", "Memória virtual (swap)"), vm,
             L("Disk space used as extra memory. Restarting the Mac usually frees most of it.",
               "Disco usado como memória extra. Reiniciar o Mac costuma liberar a maior parte.")),
        ]
        for (name, size, note) in blocks where size > 50_000_000 {
            root.addBlock(FileNode(name: name, size: size, note: note))
        }
    }
}

// MARK: - Tela que pede o acesso antes de analisar

struct AccessGateView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 20) {
            Image(systemName: "lock.open.display")
                .font(.system(size: 48, weight: .light))
                .foregroundStyle(LinearGradient(colors: [.cyan, .purple], startPoint: .top, endPoint: .bottom))
            VStack(spacing: 6) {
                Text(L("One switch instead of hundreds of questions", "Uma chave só, em vez de centenas de perguntas"))
                    .font(.title.weight(.semibold))
                Text(L("macOS protects each app’s data separately. With Full Disk Access, PondoSweep sees everything at once and nothing else is asked.",
                       "O macOS protege os dados de cada app separadamente. Com o Acesso Total ao Disco, o PondoSweep vê tudo de uma vez e nada mais é perguntado."))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            VStack(alignment: .leading, spacing: 12) {
                step(1, L("Click **Open Settings**.", "Clique em **Abrir Ajustes**."))
                step(2, L("Turn on **PondoSweep** in the list. If it isn’t there, click **+** and choose it in Applications.",
                          "Ligue o **PondoSweep** na lista. Se ele não aparecer, clique em **+** e escolha em Aplicativos."))
                step(3, L("Come back here: the analysis starts by itself. If it doesn’t, click **Reopen PondoSweep**.",
                          "Volte para cá: a análise começa sozinha. Se não começar, clique em **Reabrir o PondoSweep**."))
            }
            .frame(maxWidth: 460, alignment: .leading)
            Text(.init(L("Already on but still blocked? Remove PondoSweep from the list with **–** and add it again: the permission belonged to an older version.",
                   "Já está ligado e continua bloqueado? Tire o PondoSweep da lista com **–** e coloque de novo: a permissão era de uma versão antiga.")))
                .font(.caption).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 460)
            HStack(spacing: 12) {
                Button(L("Open Settings", "Abrir Ajustes"), systemImage: "gear") { model.openFullDiskAccessSettings() }
                    .buttonStyle(.glassProminent)
                Button(L("Reopen PondoSweep", "Reabrir o PondoSweep"), systemImage: "arrow.clockwise") { model.relaunch() }
                    .buttonStyle(.glass)
            }
            .controlSize(.large)
            Text(L("PondoSweep reads names and sizes, never the contents of your files. It has no network code, and its source is open.",
                   "O PondoSweep lê nomes e tamanhos, nunca o conteúdo dos seus arquivos. Ele não tem código de rede, e o código-fonte é aberto."))
                .font(.callout).multilineTextAlignment(.center).frame(maxWidth: 460)
            Button(L("See exactly what it accesses", "Ver exatamente o que ele acessa")) { model.showAccessInfo = true }
                .buttonStyle(.link)
            Button(L("Continue without access (partial analysis)", "Continuar sem acesso (análise parcial)")) { model.scanWithoutAccess() }
                .buttonStyle(.link)
        }
        .padding(36)
        .frame(maxWidth: 600)
        .card(28)
        .padding(30)
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: "\(n).circle.fill").foregroundStyle(.cyan)
            Text(.init(text)).fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct AccessBanner: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "lock.shield").foregroundStyle(.orange)
            Text(.init(L("**Partial analysis.** Without Full Disk Access, documents, iCloud, Mail, Photos and app data were left out.",
                         "**Análise parcial.** Sem o Acesso Total ao Disco, ficaram de fora documentos, iCloud, Mail, Fotos e dados dos apps.")))
                .font(.callout)
            Spacer()
            Button(L("Give Access", "Dar acesso")) { model.requestAccess() }
                .buttonStyle(.glass)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .card(14, tint: .orange)
    }
}

// MARK: - Lista das áreas que ficaram de fora

struct ProtectedAreasView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L("What was left out", "O que ficou de fora")).font(.title2.weight(.semibold))
                    Text(L("\(model.lockedAreas.count) folders couldn’t be listed", "\(model.lockedAreas.count) pastas não puderam ser listadas"))
                        .font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Button(L("Done", "Concluído")) { dismiss() }.keyboardShortcut(.defaultAction)
            }
            .padding(18)
            Divider()
            List {
                if model.location?.id == "mac", let b = model.breakdown {
                    Section(L("Disk, according to macOS", "Disco, segundo o macOS")) {
                        row(L("Your files, apps and service folders", "Seus arquivos, apps e pastas de serviço"), b.data)
                        row(L("macOS, startup and recovery", "macOS, inicialização e recuperação"), b.system)
                        row(L("Virtual memory (swap)", "Memória virtual (swap)"), b.vm)
                        row(L("Free", "Livre"), b.free)
                        Group {
                            if b.snapshotCount > 0 {
                                Text(L("Includes \(b.snapshotCount) local Time Machine snapshots, which macOS removes when space runs low. That’s why this figure can show less free space than the sidebar.",
                                       "Inclui \(b.snapshotCount) snapshots locais do Time Machine, que o macOS remove quando falta espaço. Por isso o livre aqui pode ser menor que o da barra lateral."))
                            }
                            if model.sharedBytes > 100_000_000 {
                                Text(L("\(Fmt.bytes(model.sharedBytes)) in copies that share the same space were counted only once.",
                                       "\(Fmt.bytes(model.sharedBytes)) em cópias que dividem o mesmo espaço foram contados uma vez só."))
                            }
                        }
                        .font(.caption).foregroundStyle(.secondary)
                    }
                }
                ForEach(LockReason.allCases) { reason in
                    let areas = model.lockedAreas.filter { $0.reason == reason }
                    if !areas.isEmpty {
                        Section {
                            Text(reason.explanation).font(.callout).foregroundStyle(.secondary)
                            if reason == .fullDisk {
                                Button(L("Give Access", "Dar acesso")) { dismiss(); model.requestAccess() }
                            }
                            DisclosureGroup(areas.count == 1 ? L("Show folder", "Mostrar pasta") : L("Show \(areas.count) folders", "Mostrar \(areas.count) pastas")) {
                                ForEach(areas) { a in
                                    Text(a.path).font(.caption.monospaced()).textSelection(.enabled)
                                        .lineLimit(1).truncationMode(.middle).help(a.path)
                                }
                            }
                        } header: {
                            Label("\(reason.title) · \(areas.count)", systemImage: reason.symbol)
                        }
                    }
                }
            }
            .listStyle(.inset)
        }
        .frame(width: 620, height: 560)
    }

    private func row(_ label: String, _ bytes: Int64) -> some View {
        HStack {
            Text(label)
            Spacer()
            Text(Fmt.bytes(bytes)).monospacedDigit().foregroundStyle(.secondary)
        }
    }
}

// MARK: - Transparência: o que o app acessa

enum Project {
    static let repository = URL(string: "https://github.com/jivagomenezes/pondosweep")!
}

/// O mesmo texto do README (seção de transparência). Mudou o comportamento do app? Mude os dois.
struct AccessInfoView: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(L("What PondoSweep accesses", "O que o PondoSweep acessa")).font(.title2.weight(.semibold))
                Spacer()
                Button(L("Done", "Concluído")) { dismiss() }.keyboardShortcut(.defaultAction)
            }
            .padding(18)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 8) {
                        Image(systemName: DiskAccess.hasFull ? "lock.open" : "lock")
                        Text(DiskAccess.hasFull ? L("Full Disk Access is on", "Acesso Total ao Disco ligado")
                                                : L("Full Disk Access is off", "Acesso Total ao Disco desligado"))
                            .font(.callout.weight(.semibold))
                    }
                    item("eye", L("Reads", "Lê"),
                         L("Name, type, size and folder of each file, plus the disk figures reported by Apple’s diskutil. This stays in memory and disappears when you quit. The only thing it saves is your preferred view.",
                           "Nome, tipo, tamanho e pasta de cada arquivo, mais os números do disco informados pelo diskutil, da Apple. Isso fica na memória e some quando você fecha o app. A única coisa que ele grava é a sua visualização preferida."))
                    item("doc.text.magnifyingglass", L("Doesn’t read", "Não lê"),
                         L("The contents of your files: documents, photos, messages, emails or passwords.",
                           "O conteúdo dos seus arquivos: documentos, fotos, mensagens, e-mails ou senhas."))
                    item("network.slash", L("Doesn’t send", "Não envia"),
                         L("There is no network code, account, analytics or automatic update. The link below opens in your browser, and only if you click it.",
                           "Não há código de rede, conta, estatísticas de uso nem atualização automática. O link abaixo abre no seu navegador, e só se você clicar."))
                    item("trash", L("Changes only what you confirm", "Só muda o que você confirma"),
                         L("The only change it makes is moving an item to the Trash, one at a time and after you confirm. It never deletes for good and never empties the Trash.",
                           "A única mudança que ele faz é mover um item para a Lixeira, um por vez e depois de você confirmar. Nunca apaga de vez nem esvazia a Lixeira."))
                    item("exclamationmark.shield", L("What the permission really allows", "O que a permissão permite de verdade"),
                         L("macOS has no “sizes only” option: Full Disk Access would let any app read protected files. The limits above come from PondoSweep’s code, which you can check and build yourself. The access is optional and you can turn it off at any time in System Settings.",
                           "O macOS não tem uma opção “só tamanhos”: o Acesso Total ao Disco permitiria a qualquer app ler arquivos protegidos. Os limites acima vêm do código do PondoSweep, que você pode conferir e compilar. O acesso é opcional, e você pode desligá-lo quando quiser nos Ajustes."))
                    Link(destination: Project.repository) {
                        Label(L("Check the source code", "Conferir o código-fonte"), systemImage: "chevron.left.forwardslash.chevron.right")
                    }
                }
                .padding(20)
            }
        }
        .frame(width: 560, height: 560)
    }

    private func item(_ symbol: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol).font(.title3).foregroundStyle(.cyan).frame(width: 26)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(text).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
