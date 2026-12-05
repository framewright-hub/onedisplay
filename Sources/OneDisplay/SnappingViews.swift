import AppKit
import SwiftUI

/// Small drawing of a layout's zones.
struct LayoutPreview: View {
    let layout: SnapLayout
    var highlight = false
    var width: CGFloat = 78
    var height: CGFloat = 34

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(layout.zones.enumerated()), id: \.offset) { _, z in
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(highlight ? Brand.accent : Brand.cardIcon.opacity(0.75))
                    .frame(width: max(CGFloat(z.w) * width - 2, 1), height: max(CGFloat(z.h) * height - 2, 1))
                    .offset(x: CGFloat(z.x) * width + 1, y: CGFloat(z.y) * height + 1)
            }
        }
        .frame(width: width, height: height, alignment: .topLeading)
    }
}

struct LayoutChip: View {
    let layout: SnapLayout
    let selected: Bool
    var onDelete: (() -> Void)? = nil
    var onEdit: (() -> Void)? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                LayoutPreview(layout: layout, highlight: selected)
                Text(L(layout.name)).font(.system(size: 10.5, weight: selected ? .semibold : .regular)).foregroundStyle(Brand.cardText).lineLimit(1).minimumScaleFactor(0.8)
            }
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .background(Brand.card, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(selected ? Brand.state : Brand.cardEdgeBottom, lineWidth: selected ? 1.5 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .overlay(alignment: .topLeading) {
            if let onEdit {
                Button(action: onEdit) {
                    Image(systemName: "pencil.circle.fill").font(.system(size: 12)).foregroundStyle(Brand.cardMuted)
                }
                .buttonStyle(.plain)
                .padding(4)
                .help(L("Edit layout"))
            }
        }
        .overlay(alignment: .topTrailing) {
            if let onDelete {
                Button(action: onDelete) {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 12)).foregroundStyle(Brand.cardMuted)
                }
                .buttonStyle(.plain)
                .padding(4)
                .help(L("Delete layout"))
            }
        }
    }
}

struct SnapToggleCard: View {
    @ObservedObject private var store = SnapStore.shared
    @ObservedObject private var ui = PanelState.shared
    var showShortcuts = false

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 9) {
                CardToggle(title: L("Snap windows into zones"), isOn: $store.enabled)
                Text(L("Hold Shift while dragging a window to see the zones, or move the front window with Control + Option + arrow keys."))
                    .font(.system(size: 11)).foregroundStyle(Brand.cardMuted).fixedSize(horizontal: false, vertical: true)
                if store.enabled && !ui.trusted {
                    Text(L("Moving windows needs the Accessibility permission. macOS presents it as full control of this Mac."))
                        .font(.system(size: 11)).foregroundStyle(Brand.cardValue).fixedSize(horizontal: false, vertical: true)
                    Button(L("Open Accessibility settings")) {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Brand.cardAction)
                }
                if showShortcuts {
                    Divider().overlay(Brand.cardMuted.opacity(0.35))
                    ForEach([(L("Shift + drag"), L("Show zones and drop the window into one")),
                             ("⌃⌥ ← → ↑ ↓", L("Move the front window to the next zone")),
                             ("⌃⌥ Return", L("Fill the screen"))], id: \.0) { row in
                        HStack(alignment: .firstTextBaseline) {
                            Text(row.0).font(.system(size: 11.5, weight: .semibold).monospacedDigit()).foregroundStyle(Brand.cardValue).frame(width: 96, alignment: .leading)
                            Text(row.1).font(.system(size: 11.5)).foregroundStyle(Brand.cardText)
                        }
                    }
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .mediaKeysChanged)) { _ in ui.trusted = AXIsProcessTrusted() }
    }
}

/// Quick snapping settings shown next to the panel: on or off and the layout for this display or this Desktop.
struct SnappingQuickPane: View {
    @EnvironmentObject var manager: DisplayManager
    @ObservedObject private var store = SnapStore.shared
    @ObservedObject private var ui = PanelState.shared
    private let columns = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            SnapToggleCard().arrive(0, .side)
            if let display = manager.selected {
                let desktop = Desktops.current(for: display.id)
                let scopeDesktop = ui.snapDesktopScope ? desktop?.uuid : nil
                SectionLabel(text: L("Layout for")).padding(.top, 2)
                HStack(spacing: 8) {
                    ScopeButton(title: display.name, symbol: display.kind.symbol, selected: !ui.snapDesktopScope) { ui.snapDesktopScope = false }
                    if let desktop {
                        ScopeButton(title: L("Desktop %d", desktop.index), symbol: "rectangle.on.rectangle", selected: ui.snapDesktopScope) { ui.snapDesktopScope = true }
                    }
                }
                let own = store.assigned(display: display.key, desktop: scopeDesktop)
                let effective = store.effective(display: display.key, desktop: scopeDesktop)
                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(store.layouts) { layout in
                        LayoutChip(layout: layout, selected: layout.id == effective.id) { store.assign(layout, display: display.key, desktop: scopeDesktop) }
                    }
                }
                .arrive(1, .side)
                if ui.snapDesktopScope {
                    HStack {
                        Text(own == nil ? L("Uses the display's layout") : L("Has its own layout"))
                            .font(.system(size: 11.5)).foregroundStyle(Brand.muted).onBackdrop()
                        Spacer()
                        if own != nil {
                            SmallButton(title: L("Use display's")) { store.assign(nil, display: display.key, desktop: scopeDesktop) }
                        }
                    }
                    .padding(.horizontal, 2)
                }
            }
            Button { MainWindowController.shared.show(section: .snapping) } label: {
                HStack(spacing: 6) {
                    Image(systemName: "macwindow")
                    Text(L("All snapping settings and profiles"))
                }
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Brand.icon).onBackdrop()
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.plain)
            .padding(.top, 2)
        }
        .id(store.desktopTick)
    }
}

struct ScopeButton: View {
    let title: String
    let symbol: String
    let selected: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.system(size: 12, weight: .semibold)).lineLimit(1)
                .foregroundStyle(selected ? Brand.onAccent : Brand.controlText)
                .padding(.horizontal, 11)
                .frame(maxWidth: .infinity)
                .frame(height: 28)
                .controlGlass(fill: selected ? Brand.accent : Brand.control)
        }
        .buttonStyle(.plain)
    }
}

/// Full snapping configuration in the main window: layouts, gap and profiles per display and Desktop.
struct SnappingSection: View {
    @EnvironmentObject var manager: DisplayManager
    @ObservedObject private var editor = LayoutEditor.shared
    @ObservedObject private var store = SnapStore.shared
    @ObservedObject private var ui = PanelState.shared
    private let columns = [GridItem(.adaptive(minimum: 104, maximum: 104), spacing: 10)]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SnapToggleCard(showShortcuts: true).frame(width: 460).arrive(0, .main)

            SectionLabel(text: L("Layouts"))
            LazyVGrid(columns: columns, alignment: .leading, spacing: 10) {
                ForEach(store.layouts) { layout in
                    LayoutChip(layout: layout, selected: LayoutEditor.shared.editingID == layout.id,
                               onDelete: layout.custom ? { if LayoutEditor.shared.editingID == layout.id { LayoutEditor.shared.stopEditing() }; store.remove(layout) } : nil,
                               onEdit: layout.custom ? { LayoutEditor.shared.edit(layout) } : nil) {
                        if layout.custom { LayoutEditor.shared.edit(layout) }
                    }
                }
            }
            .frame(maxWidth: 580, alignment: .leading)
            .arrive(1, .main)
            LayoutCreator()
                .arrive(2, .main)
            Card {
                HStack(spacing: 12) {
                    Text(L("Gap between windows")).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Brand.cardText)
                    Spacer()
                    SmallButton(title: "−") { store.gap = max(0, store.gap - 2) }
                    Text(verbatim: "\(Int(store.gap)) pt").font(.system(size: 12, weight: .medium).monospacedDigit()).foregroundStyle(Brand.cardValue).frame(width: 44)
                    SmallButton(title: "+") { store.gap = min(24, store.gap + 2) }
                }
            }
            .frame(width: 460)
            .arrive(3, .main)

            SectionLabel(text: L("Profiles")).padding(.top, 4)
            Text(L("Each display has a layout. A Desktop can keep its own layout, which is used whenever that Desktop is showing."))
                .font(.system(size: 12.5)).foregroundStyle(Brand.muted).onBackdrop().frame(maxWidth: 520, alignment: .leading)
            ForEach(manager.displays) { display in
                let current = Desktops.current(for: display.id)
                Card {
                    VStack(alignment: .leading, spacing: 9) {
                        HStack(spacing: 8) {
                            Image(systemName: display.kind.symbol).foregroundStyle(Brand.cardIcon)
                            Text(display.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(Brand.cardText)
                        }
                        ProfileRow(title: L("All Desktops"), note: nil, display: display.key, desktop: nil)
                        ForEach(Desktops.all(for: display.id), id: \.self) { desktop in
                            ProfileRow(title: L("Desktop %d", desktop.index), note: desktop == current ? L("showing now") : nil, display: display.key, desktop: desktop.uuid)
                        }
                    }
                }
                .frame(width: 460)
                .arrive(4, .main)
            }
        }
        .id(store.desktopTick)
    }
}

struct ProfileRow: View {
    let title: String
    let note: String?
    let display: String
    let desktop: String?
    @ObservedObject private var store = SnapStore.shared

    var body: some View {
        let own = store.assigned(display: display, desktop: desktop)
        let effective = store.effective(display: display, desktop: desktop)
        HStack(spacing: 10) {
            LayoutPreview(layout: effective, highlight: own != nil, width: 46, height: 20)
            Text(title).font(.system(size: 12.5)).foregroundStyle(Brand.cardText)
            if let note { Text(note).font(.system(size: 11)).foregroundStyle(Brand.cardValue) }
            Spacer()
            Menu {
                if desktop != nil {
                    Button { store.assign(nil, display: display, desktop: desktop) } label: { Label("Same as display", systemImage: own == nil ? "checkmark" : "") }
                    Divider()
                }
                ForEach(store.layouts) { layout in
                    Button { store.assign(layout, display: display, desktop: desktop) } label: { Label(L(layout.name), systemImage: own?.id == layout.id ? "checkmark" : "") }
                }
            } label: {
                HStack(spacing: 5) {
                    Text(own.map { L($0.name) } ?? (desktop == nil ? L(effective.name) : L("Same as display"))).font(.system(size: 12, weight: .medium))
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
    }
}

struct StepperField: View {
    let title: String
    @Binding var value: Int
    let range: ClosedRange<Int>
    var body: some View {
        HStack(spacing: 6) {
            Text(title).font(.system(size: 12)).foregroundStyle(Brand.cardMuted).fixedSize()
            SmallButton(title: "−") { value = max(range.lowerBound, value - 1) }
            Text(verbatim: "\(value)").font(.system(size: 12, weight: .semibold).monospacedDigit()).foregroundStyle(Brand.cardText).frame(width: 14)
            SmallButton(title: "+") { value = min(range.upperBound, value + 1) }
        }
        .fixedSize()
    }
}
