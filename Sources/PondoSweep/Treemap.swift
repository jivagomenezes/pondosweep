import SwiftUI

// MARK: - Layout "squarified" (Bruls, Huizing & van Wijk)

enum Squarify {
    static func layout(_ values: [Double], in rect: CGRect) -> [CGRect] {
        var out = [CGRect](repeating: .zero, count: values.count)
        let total = values.reduce(0, +)
        guard total > 0, rect.width > 0, rect.height > 0 else { return out }
        let scale = Double(rect.width * rect.height) / total
        let areas = values.map { $0 * scale }
        var r = rect
        var i = 0
        while i < areas.count {
            let side = Double(min(r.width, r.height))
            var rowEnd = i + 1
            var best = worst(areas[i..<rowEnd], side)
            while rowEnd < areas.count {
                let w = worst(areas[i..<(rowEnd + 1)], side)
                if w <= best { best = w; rowEnd += 1 } else { break }
            }
            let row = areas[i..<rowEnd]
            let sum = row.reduce(0, +)
            if r.width >= r.height {
                let w = CGFloat(sum / Double(r.height))
                var y = r.minY
                for (k, a) in row.enumerated() {
                    let h = CGFloat(a) / w
                    out[i + k] = CGRect(x: r.minX, y: y, width: w, height: h)
                    y += h
                }
                r = CGRect(x: r.minX + w, y: r.minY, width: max(0, r.width - w), height: r.height)
            } else {
                let h = CGFloat(sum / Double(r.width))
                var x = r.minX
                for (k, a) in row.enumerated() {
                    let w = CGFloat(a) / h
                    out[i + k] = CGRect(x: x, y: r.minY, width: w, height: h)
                    x += w
                }
                r = CGRect(x: r.minX, y: r.minY + h, width: r.width, height: max(0, r.height - h))
            }
            i = rowEnd
        }
        return out
    }

    private static func worst(_ row: ArraySlice<Double>, _ side: Double) -> Double {
        let s = row.reduce(0, +)
        guard let mx = row.max(), let mn = row.min(), s > 0, mn > 0 else { return .infinity }
        let s2 = s * s, w2 = side * side
        return max(w2 * mx / s2, s2 / (w2 * mn))
    }
}

// MARK: - Peças do mapa

struct Tile: Identifiable {
    let id: Int
    let node: FileNode?          // nil = "itens menores" agrupados
    let label: String
    let size: Int64
    let rect: CGRect
    let depth: Int
    let category: FileCategory
    let isFrame: Bool            // pasta com filhos desenhados dentro
    let hiddenCount: Int
}

enum TreemapBuilder {
    static let headerHeight: CGFloat = 20
    static let minTileArea: CGFloat = 36

    static func build(for node: FileNode, in rect: CGRect, maxDepth: Int = 2) -> [Tile] {
        var tiles: [Tile] = []
        var nextID = 0
        func add(_ n: FileNode, in rect: CGRect, depth: Int) {
            let items = n.children.filter { $0.size > 0 }
            guard !items.isEmpty, rect.width > 2, rect.height > 2 else { return }
            let total = Double(items.reduce(Int64(0)) { $0 + $1.size })
            let area = Double(rect.width * rect.height)
            // corta os itens que ficariam minúsculos e junta num bloco só
            var shown: [FileNode] = []
            var rest: Int64 = 0
            var restCount = 0
            for c in items {
                let a = Double(c.size) / total * area
                if (a >= Double(minTileArea) && shown.count < 600) || shown.isEmpty { shown.append(c) }
                else { rest += c.size; restCount += 1 }
            }
            var values = shown.map { Double($0.size) }
            if restCount > 0 { values.append(Double(rest)) }
            let rects = Squarify.layout(values, in: rect)
            for (k, c) in shown.enumerated() {
                let r = rects[k].insetBy(dx: depth == 0 ? 1.5 : 1, dy: depth == 0 ? 1.5 : 1)
                guard r.width > 0.5, r.height > 0.5 else { continue }
                let canNest = depth + 1 < maxDepth && c.canDrillDown && !c.isPackage && r.width > 70 && r.height > 46
                tiles.append(Tile(id: nextID, node: c, label: c.name, size: c.size, rect: r, depth: depth,
                                  category: c.category, isFrame: canNest, hiddenCount: 0))
                nextID += 1
                if canNest {
                    let inner = CGRect(x: r.minX + 3, y: r.minY + headerHeight,
                                       width: r.width - 6, height: r.height - headerHeight - 3)
                    add(c, in: inner, depth: depth + 1)
                }
            }
            if restCount > 0, let r = rects.last?.insetBy(dx: 1, dy: 1), r.width > 0.5, r.height > 0.5 {
                tiles.append(Tile(id: nextID, node: nil, label: L("\(Fmt.count(restCount)) smaller items", "\(Fmt.count(restCount)) itens menores"), size: rest,
                                  rect: r, depth: depth, category: .other, isFrame: false, hiddenCount: restCount))
                nextID += 1
            }
        }
        add(node, in: rect, depth: 0)
        return tiles
    }
}

// MARK: - View

struct TreemapView: View {
    @Environment(AppModel.self) private var model
    let node: FileNode

    @State private var cache = LayoutCache()
    @State private var hoverPoint: CGPoint?

    private var tiles: [Tile] { cache.tiles }

    var body: some View {
        GeometryReader { geo in
            let key = "\(ObjectIdentifier(node).hashValue)-\(Int(geo.size.width))x\(Int(geo.size.height))-\(model.treeVersion)"
            let current = cache.tiles(for: key) {
                TreemapBuilder.build(for: node, in: CGRect(origin: .zero, size: geo.size))
            }
            Canvas(rendersAsynchronously: false) { ctx, size in
                draw(current, ctx: ctx)
            }
            .onContinuousHover(coordinateSpace: .local) { phase in
                switch phase {
                case .active(let p):
                    hoverPoint = p
                    let t = hit(p)
                    if model.hovered !== t?.node { model.hovered = t?.node }
                case .ended:
                    hoverPoint = nil
                    model.hovered = nil
                }
            }
            .onTapGesture(count: 2, coordinateSpace: .local) { p in
                if let n = hitDrillTarget(p) { model.open(n) }
            }
            .onTapGesture(count: 1, coordinateSpace: .local) { p in
                model.selected = hit(p)?.node
            }
            .contextMenu {
                if let n = model.hovered ?? model.selected {
                    ItemActions(node: n)
                }
            }
            .overlay(alignment: .topLeading) {
                if let p = hoverPoint, let t = hit(p) {
                    HoverCard(tile: t, parentSize: tileParentSize(t))
                        .offset(x: min(p.x + 16, max(0, geo.size.width - 260)),
                                y: min(p.y + 18, max(0, geo.size.height - 90)))
                        .allowsHitTesting(false)
                }
            }
        }
        .clipShape(.rect(cornerRadius: 14))
    }

    private func hit(_ p: CGPoint) -> Tile? {
        tiles.last { $0.rect.contains(p) }
    }

    /// Duplo clique abre a pasta do nível mais alto sob o cursor.
    private func hitDrillTarget(_ p: CGPoint) -> FileNode? {
        let hits = tiles.filter { $0.rect.contains(p) && $0.node?.canDrillDown == true }
        return hits.first?.node
    }

    private func tileParentSize(_ t: Tile) -> Int64 {
        t.node?.parent?.size ?? node.size
    }

    private func draw(_ tiles: [Tile], ctx: GraphicsContext) {
        for t in tiles {
            let radius: CGFloat = t.depth == 0 ? 7 : 4
            let path = Path(roundedRect: t.rect, cornerRadius: radius, style: .continuous)
            let base = t.node.map { t.category.shaded(seed: $0.name) } ?? t.category.color
            let isHover = t.node != nil && t.node === model.hovered
            let isSel = t.node != nil && t.node === model.selected
            if t.isFrame {
                ctx.fill(path, with: .color(base.opacity(0.28)))
                ctx.stroke(path, with: .color(base.opacity(0.55)), lineWidth: 1)
            } else {
                let top = t.node == nil ? base.opacity(0.35) : base.opacity(t.depth == 0 ? 0.95 : 0.85)
                let bottom = t.node == nil ? base.opacity(0.22) : base.opacity(t.depth == 0 ? 0.70 : 0.62)
                ctx.fill(path, with: .linearGradient(Gradient(colors: [top, bottom]),
                                                    startPoint: CGPoint(x: t.rect.minX, y: t.rect.minY),
                                                    endPoint: CGPoint(x: t.rect.minX, y: t.rect.maxY)))
                // brilho no topo, toque de "vidro"
                if t.rect.height > 14 {
                    let shine = Path(roundedRect: CGRect(x: t.rect.minX, y: t.rect.minY,
                                                         width: t.rect.width, height: min(t.rect.height * 0.45, 40)),
                                     cornerRadius: radius, style: .continuous)
                    ctx.fill(shine, with: .linearGradient(Gradient(colors: [.white.opacity(0.18), .white.opacity(0)]),
                                                          startPoint: CGPoint(x: 0, y: t.rect.minY),
                                                          endPoint: CGPoint(x: 0, y: t.rect.minY + min(t.rect.height * 0.45, 40))))
                }
                ctx.stroke(path, with: .color(.black.opacity(0.18)), lineWidth: 0.5)
            }
            if isSel {
                ctx.stroke(path, with: .color(.white), lineWidth: 2.5)
            } else if isHover {
                ctx.stroke(path, with: .color(.white.opacity(0.85)), lineWidth: 1.5)
            }
            drawLabel(t, ctx: ctx)
        }
    }

    private func drawLabel(_ t: Tile, ctx: GraphicsContext) {
        let r = t.rect
        if t.isFrame {
            guard r.width > 60 else { return }
            let name = Text(t.label).font(.system(size: 11, weight: .semibold))
            let size = Text(Fmt.bytes(t.size)).font(.system(size: 10, weight: .regular))
            let text = Text("\(name)  \(size)")
            ctx.draw(text.foregroundStyle(.primary),
                     in: CGRect(x: r.minX + 7, y: r.minY + 3, width: r.width - 12, height: 15))
            return
        }
        guard r.width > 46, r.height > 22 else { return }
        let big = r.width > 140 && r.height > 60
        let nameFont: Font = .system(size: big ? 13 : 10.5, weight: .semibold)
        let sizeFont: Font = .system(size: big ? 11.5 : 9.5, weight: .medium)
        let pad: CGFloat = big ? 9 : 5
        ctx.draw(Text(t.label).font(nameFont).foregroundStyle(.white),
                 in: CGRect(x: r.minX + pad, y: r.minY + pad - 2, width: r.width - pad * 2, height: big ? 17 : 14))
        if r.height > (big ? 46 : 34) {
            ctx.draw(Text(Fmt.bytes(t.size)).font(sizeFont).foregroundStyle(.white.opacity(0.85)),
                     in: CGRect(x: r.minX + pad, y: r.minY + pad + (big ? 15 : 11), width: r.width - pad * 2, height: 14))
        }
    }
}

/// Guarda o último layout calculado (classe, para poder atualizar durante o desenho sem re-render).
final class LayoutCache {
    private var key = ""
    private(set) var tiles: [Tile] = []

    func tiles(for key: String, build: () -> [Tile]) -> [Tile] {
        if key != self.key {
            self.key = key
            tiles = build()
        }
        return tiles
    }
}

struct HoverCard: View {
    let tile: Tile
    let parentSize: Int64

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Image(systemName: tile.node?.isDirectory == true ? "folder.fill" : tile.category.symbol)
                    .foregroundStyle(tile.category.color)
                Text(tile.label).font(.callout.weight(.semibold)).lineLimit(1)
            }
            Text(L("\(Fmt.bytes(tile.size)) · \(Fmt.percent(tile.size, of: parentSize)) of folder", "\(Fmt.bytes(tile.size)) · \(Fmt.percent(tile.size, of: parentSize)) da pasta"))
                .font(.caption).foregroundStyle(.secondary)
            if let n = tile.node, n.isDirectory {
                Text(L("\(Fmt.count(n.fileCount)) files · double-click to open", "\(Fmt.count(n.fileCount)) arquivos · duplo clique para abrir"))
                    .font(.caption2).foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(maxWidth: 250, alignment: .leading)
        .glassEffect(.regular, in: .rect(cornerRadius: 12))
    }
}
