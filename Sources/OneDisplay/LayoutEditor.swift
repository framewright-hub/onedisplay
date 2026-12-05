import AppKit
import SwiftUI

/// A layout under construction: a tree of splits. A leaf is one zone; a split divides its area in two,
/// side by side or stacked, at a ratio.
indirect enum SplitNode {
    case leaf
    case split(sideBySide: Bool, ratio: Double, SplitNode, SplitNode)

    /// Divides an area into `count` equal parts along one axis, each part built by `child`.
    static func equal(_ count: Int, sideBySide: Bool, child: () -> SplitNode = { .leaf }) -> SplitNode {
        guard count > 1 else { return child() }
        return .split(sideBySide: sideBySide, ratio: 1 / Double(count), child(), equal(count - 1, sideBySide: sideBySide, child: child))
    }

    static func grid(columns: Int, rows: Int) -> SplitNode {
        equal(rows, sideBySide: false) { equal(columns, sideBySide: true) }
    }

    /// Rebuilds the tree of splits from a saved layout's zones, so the layout can be edited again.
    /// Any layout made of straight cuts from edge to edge can be rebuilt; nil when the zones do not
    /// tile the area that way.
    static func from(zones: [SnapZone], in area: CGRect = CGRect(x: 0, y: 0, width: 1, height: 1)) -> SplitNode? {
        guard !zones.isEmpty else { return nil }
        if zones.count == 1 { return .leaf }
        let eps = 0.0005
        // A cut works when every zone lies entirely on one side of it.
        for sideBySide in [true, false] {
            let lo = sideBySide ? Double(area.minX) : Double(area.minY)
            let size = sideBySide ? Double(area.width) : Double(area.height)
            let cuts = Set(zones.map { ((sideBySide ? $0.x + $0.w : $0.y + $0.h) * 10_000).rounded() / 10_000 }).sorted()
            for cut in cuts where cut > lo + eps && cut < lo + size - eps {
                let first = zones.filter { (sideBySide ? $0.x + $0.w : $0.y + $0.h) <= cut + eps }
                let second = zones.filter { (sideBySide ? $0.x : $0.y) >= cut - eps }
                guard first.count + second.count == zones.count, !first.isEmpty, !second.isEmpty else { continue }
                let r = CGFloat((cut - lo) / size)
                let a = sideBySide ? CGRect(x: area.minX, y: area.minY, width: area.width * r, height: area.height)
                                   : CGRect(x: area.minX, y: area.minY, width: area.width, height: area.height * r)
                let b = sideBySide ? CGRect(x: area.minX + area.width * r, y: area.minY, width: area.width * (1 - r), height: area.height)
                                   : CGRect(x: area.minX, y: area.minY + area.height * r, width: area.width, height: area.height * (1 - r))
                guard let left = from(zones: first, in: a), let right = from(zones: second, in: b) else { continue }
                return .split(sideBySide: sideBySide, ratio: Double(r), left, right)
            }
        }
        return nil
    }
}

struct LayoutTemplate: Identifiable {
    let id: String
    let name: String
    let tree: SplitNode

    static let all: [LayoutTemplate] = [
        LayoutTemplate(id: "blank", name: "Blank", tree: .leaf),
        LayoutTemplate(id: "halves", name: "Halves", tree: .equal(2, sideBySide: true)),
        LayoutTemplate(id: "thirds", name: "Thirds", tree: .equal(3, sideBySide: true)),
        LayoutTemplate(id: "wide-centre", name: "Wide Centre", tree: .split(sideBySide: true, ratio: 0.25, .leaf, .split(sideBySide: true, ratio: 2.0 / 3, .leaf, .leaf))),
        LayoutTemplate(id: "two-thirds", name: "Two Thirds", tree: .split(sideBySide: true, ratio: 2.0 / 3, .leaf, .leaf)),
        LayoutTemplate(id: "main-stack", name: "Main + Stack", tree: .split(sideBySide: true, ratio: 0.6, .leaf, .equal(2, sideBySide: false))),
        LayoutTemplate(id: "quarters", name: "Quarters", tree: .grid(columns: 2, rows: 2)),
    ]
}

/// State of the layout creator in the main window.
final class LayoutEditor: ObservableObject {
    static let shared = LayoutEditor()

    struct Leaf: Identifiable {
        let path: [Bool]
        let rect: CGRect
        var id: String { path.map { $0 ? "1" : "0" }.joined() + "L" }
    }

    struct Divider: Identifiable {
        let path: [Bool]
        let sideBySide: Bool
        /// Area of the split this divider belongs to, as fractions of the canvas.
        let area: CGRect
        let ratio: Double
        var id: String { path.map { $0 ? "1" : "0" }.joined() + "D" }
    }

    @Published var root: SplitNode = LayoutTemplate.all[2].tree
    @Published var selected: [Bool]? = nil
    @Published var name = ""
    @Published var status: String?
    /// Id of the saved layout being edited, or nil while a new one is being made.
    @Published var editingID: String?

    /// Ratios a dragged divider settles on when it comes close.
    private let snaps: [Double] = [0.2, 0.25, 1.0 / 3, 0.4, 0.5, 0.6, 2.0 / 3, 0.75, 0.8]

    // MARK: Reading the tree

    var leaves: [Leaf] {
        var out: [Leaf] = []
        walk(root, [], CGRect(x: 0, y: 0, width: 1, height: 1), leaf: { out.append(Leaf(path: $0, rect: $1)) }, divider: { _ in })
        return out
    }

    var dividers: [Divider] {
        var out: [Divider] = []
        walk(root, [], CGRect(x: 0, y: 0, width: 1, height: 1), leaf: { _, _ in }, divider: { out.append($0) })
        return out
    }

    var zones: [SnapZone] { leaves.map { SnapZone(x: $0.rect.minX, y: $0.rect.minY, w: $0.rect.width, h: $0.rect.height) } }

    static func zones(of tree: SplitNode) -> [SnapZone] {
        let editor = LayoutEditor()
        editor.root = tree
        return editor.zones
    }

    private func walk(_ node: SplitNode, _ path: [Bool], _ rect: CGRect, leaf: ([Bool], CGRect) -> Void, divider: (Divider) -> Void) {
        switch node {
        case .leaf:
            leaf(path, rect)
        case let .split(sideBySide, ratio, a, b):
            divider(Divider(path: path, sideBySide: sideBySide, area: rect, ratio: ratio))
            let r = CGFloat(ratio)
            let first = sideBySide ? CGRect(x: rect.minX, y: rect.minY, width: rect.width * r, height: rect.height)
                                   : CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height * r)
            let second = sideBySide ? CGRect(x: rect.minX + rect.width * r, y: rect.minY, width: rect.width * (1 - r), height: rect.height)
                                    : CGRect(x: rect.minX, y: rect.minY + rect.height * r, width: rect.width, height: rect.height * (1 - r))
            walk(a, path + [false], first, leaf: leaf, divider: divider)
            walk(b, path + [true], second, leaf: leaf, divider: divider)
        }
    }

    // MARK: Editing

    private func replacing(_ node: SplitNode, at path: ArraySlice<Bool>, with transform: (SplitNode) -> SplitNode) -> SplitNode {
        guard let step = path.first else { return transform(node) }
        guard case let .split(sideBySide, ratio, a, b) = node else { return node }
        return step ? .split(sideBySide: sideBySide, ratio: ratio, a, replacing(b, at: path.dropFirst(), with: transform))
                    : .split(sideBySide: sideBySide, ratio: ratio, replacing(a, at: path.dropFirst(), with: transform), b)
    }

    /// Opens a saved custom layout in the creator. Saving then updates that layout in place.
    @discardableResult
    func edit(_ layout: SnapLayout) -> Bool {
        guard let tree = SplitNode.from(zones: layout.zones) else {
            status = L("“%@” cannot be opened for editing.", layout.name)
            return false
        }
        root = tree
        selected = nil
        name = layout.name
        editingID = layout.id
        status = nil
        return true
    }

    func stopEditing() {
        editingID = nil
        name = ""
        status = nil
    }

    func use(_ template: LayoutTemplate) {
        root = template.tree
        selected = nil
        status = nil
        if name.isEmpty || LayoutTemplate.all.contains(where: { $0.name == name }) { name = template.id == "blank" ? "" : template.name }
    }

    func useGrid(columns: Int, rows: Int) {
        root = .grid(columns: columns, rows: rows)
        selected = nil
        status = nil
    }

    /// Splits the selected zone in two halves. With nothing selected the first zone is split.
    func split(sideBySide: Bool) {
        let path = selected ?? leaves.first?.path ?? []
        root = replacing(root, at: path[...]) { _ in .split(sideBySide: sideBySide, ratio: 0.5, .leaf, .leaf) }
        selected = path + [false]
        status = nil
    }

    /// Removes the selected zone; its neighbour in the same split takes over the space.
    func removeSelected() {
        guard let path = selected, let last = path.last else { return }
        root = replacing(root, at: path.dropLast()[...]) { parent in
            guard case let .split(_, _, a, b) = parent else { return parent }
            return last ? a : b
        }
        selected = nil
        status = nil
    }

    func setRatio(_ value: Double, at path: [Bool]) {
        var ratio = min(max(value, 0.1), 0.9)
        if let near = snaps.first(where: { abs($0 - ratio) < 0.018 }) { ratio = near }
        root = replacing(root, at: path[...]) { node in
            guard case let .split(sideBySide, _, a, b) = node else { return node }
            return .split(sideBySide: sideBySide, ratio: ratio, a, b)
        }
    }

    func save() {
        let zones = self.zones
        guard zones.count > 1 else { status = L("Split the screen into at least two zones first."); return }
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        if let id = editingID, let index = SnapStore.shared.customLayouts.firstIndex(where: { $0.id == id }) {
            // Same id, so displays and Desktops that use this layout keep using it.
            let title = trimmed.isEmpty ? SnapStore.shared.customLayouts[index].name : trimmed
            SnapStore.shared.customLayouts[index] = SnapLayout(id: id, name: title, zones: zones, custom: true)
            status = L("Updated “%@”.", title)
            editingID = nil
            name = ""
            return
        }
        let title = trimmed.isEmpty ? "Custom \(SnapStore.shared.customLayouts.count + 1)" : trimmed
        SnapStore.shared.customLayouts.append(SnapLayout(id: "custom-\(UUID().uuidString.prefix(8))", name: title, zones: zones, custom: true))
        status = L("Saved as “%@”.", title)
        name = ""
    }
}

/// Layout creator: pick a starting point, split zones, drag the dividers, save under a name.
struct LayoutCreator: View {
    @EnvironmentObject var manager: DisplayManager
    @ObservedObject private var editor = LayoutEditor.shared
    @ObservedObject private var ui = PanelState.shared
    private let canvasWidth: CGFloat = 532

    private var aspect: CGFloat {
        guard let m = manager.selected?.current, m.res.height > 0 else { return 16.0 / 9 }
        return min(max(CGFloat(m.res.width) / CGFloat(m.res.height), 1.2), 3.6)
    }

    var body: some View {
        let height = canvasWidth / aspect
        Card {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Text(editor.editingID == nil ? L("Layout creator") : L("Editing a saved layout")).font(.system(size: 13, weight: .semibold)).foregroundStyle(Brand.cardText).fixedSize()
                    Spacer(minLength: 0)
                    Menu {
                        ForEach(LayoutTemplate.all) { template in
                            Button(L(template.name)) { editor.use(template) }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Text(L("Start from")).font(.system(size: 12, weight: .medium))
                            Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold))
                        }
                        .foregroundStyle(Brand.cardControlText)
                        .padding(.horizontal, 10)
                        .frame(height: 26)
                        .background(Brand.cardControl, in: Capsule())
                    }
                    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden)
                    .fixedSize()
                }
                HStack(spacing: 12) {
                    Text(L("Even grid")).font(.system(size: 12)).foregroundStyle(Brand.cardMuted).fixedSize()
                    StepperField(title: L("Columns"), value: $ui.newColumns, range: 1...6)
                    StepperField(title: L("Rows"), value: $ui.newRows, range: 1...4)
                    Spacer(minLength: 0)
                    SmallButton(title: L("Use grid")) { editor.useGrid(columns: ui.newColumns, rows: ui.newRows) }
                }

                canvas(height: height)

                HStack(spacing: 8) {
                    SmallButton(title: L("Split left | right")) { editor.split(sideBySide: true) }
                    SmallButton(title: L("Split top / bottom")) { editor.split(sideBySide: false) }
                    if editor.selected != nil && editor.leaves.count > 1 {
                        SmallButton(title: L("Remove zone")) { editor.removeSelected() }
                    }
                    Spacer(minLength: 0)
                    Text(verbatim: L("%d zones", editor.leaves.count)).font(.system(size: 11.5, weight: .medium).monospacedDigit()).foregroundStyle(Brand.cardValue)
                }
                Text(L("Click a zone to select it, split it, and drag the lines between zones to resize. Lines settle on common ratios such as a half, a third and a quarter."))
                    .font(.system(size: 11)).foregroundStyle(Brand.cardMuted).fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 10) {
                    TextField(L("Layout name"), text: $editor.name)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12.5))
                        .foregroundStyle(Brand.cardText)
                        .padding(.horizontal, 10)
                        .frame(height: 28)
                        .background(Brand.track, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    if editor.editingID != nil {
                        SmallButton(title: L("Cancel")) { editor.stopEditing() }
                    }
                    SmallButton(title: editor.editingID == nil ? L("Save layout") : L("Update layout"), primary: true) { editor.save() }
                }
                if let status = editor.status {
                    Text(status).font(.system(size: 11.5, weight: .medium)).foregroundStyle(Brand.cardValue)
                }
            }
        }
        .frame(width: 560)
    }

    private func canvas(height: CGFloat) -> some View {
        let w = canvasWidth, h = height
        return ZStack(alignment: .topLeading) {
            ForEach(editor.leaves) { leaf in
                let on = editor.selected == leaf.path
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(on ? Brand.accent.opacity(0.75) : Brand.cardIcon.opacity(0.32))
                    .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(on ? Brand.state : Brand.cardEdgeTop, lineWidth: on ? 2 : 1))
                    .overlay(
                        Text(verbatim: "\(Int((leaf.rect.width * 100).rounded())) × \(Int((leaf.rect.height * 100).rounded()))")
                            .font(.system(size: 10.5, weight: .medium).monospacedDigit())
                            .foregroundStyle(on ? Brand.onAccent : Brand.cardText))
                    .frame(width: max(leaf.rect.width * w - 4, 1), height: max(leaf.rect.height * h - 4, 1))
                    .offset(x: leaf.rect.minX * w + 2, y: leaf.rect.minY * h + 2)
                    .onTapGesture { editor.selected = on ? nil : leaf.path }
            }
            ForEach(editor.dividers) { d in
                let r = CGFloat(d.ratio)
                let along = d.sideBySide ? d.area.minX * w + d.area.width * w * r : d.area.minY * h + d.area.height * h * r
                Capsule()
                    .fill(Brand.cardText.opacity(0.9))
                    .frame(width: d.sideBySide ? 4 : min(d.area.width * w * 0.3, 44), height: d.sideBySide ? min(d.area.height * h * 0.3, 44) : 4)
                    .frame(width: d.sideBySide ? 14 : d.area.width * w, height: d.sideBySide ? d.area.height * h : 14)
                    .contentShape(Rectangle())
                    .offset(x: d.sideBySide ? along - 7 : d.area.minX * w, y: d.sideBySide ? d.area.minY * h : along - 7)
                    .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .named("layoutCanvas")).onChanged { g in
                        let value = d.sideBySide ? (g.location.x - d.area.minX * w) / (d.area.width * w) : (g.location.y - d.area.minY * h) / (d.area.height * h)
                        editor.setRatio(Double(value), at: d.path)
                    })
                    .help(L("Drag to resize"))
            }
        }
        .frame(width: w, height: h, alignment: .topLeading)
        .coordinateSpace(name: "layoutCanvas")
        .background(Brand.track, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}
